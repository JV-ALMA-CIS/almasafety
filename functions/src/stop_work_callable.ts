/**
 * R1 FOUNDATION — Stop Work.
 *
 * `organizations/{orgId}/stop_work_events/{eventId}` records one stop of
 * work at a site. Every write goes through these callables (the rules deny
 * all client writes), and every transition appends an `audit_logs` entry
 * in the SAME transaction, so a change can never be saved without its
 * audit record.
 *
 * RULES (settled decisions):
 *  - On site, ANYONE may call a stop: a Worker, a Foreman, the Site
 *    Manager, a Safety Officer, an occupant or a visitor. Every member
 *    records one here themselves (`stopWork.record`) — Workers and Foremen
 *    at their own sites, Site Managers and Safety Officers at any site.
 *    Occupants, visitors and clients have no account, so anyone with the
 *    app records the stop in their name (`reportedBy`). The system-only
 *    Admin does not record stops. (Revised 2026-12-16.)
 *  - WHAT HAPPENED is kept on the same record: `emergency` (was anyone in
 *    danger, what was done, how many were hurt or taken to hospital) and
 *    `headcounts` (each Foreman's own crew, or the whole site counted by a
 *    Site Manager or Safety Officer). Numbers only: no injured person's name
 *    or medical detail. Work cannot resume until `emergency` is recorded
 *    and, when anyone was in danger, everyone is accounted for.
 *  - `reportedBy` (optional) names who ORIGINALLY called the stop,
 *    separately from `recordedBy` (the member who recorded
 *    it): a platform member by `uid`, or anyone else — e.g. a visitor or
 *    the client — by name and relationship only. No account is created for
 *    them and they have no reporting workflow; no contact details are kept.
 *  - A Site Manager COORDINATES: links blocking corrective actions across
 *    their operational scope and arranges the corrective work and its
 *    independent verification — but never authorises resumption.
 *  - ONLY a Safety Officer may authorise resumption
 *    (`stopWork.authorizeResumption`), at EVERY severity — `severity` is
 *    recorded for reporting and has no effect on who may resume. If no
 *    Safety Officer is available, work REMAINS STOPPED: there is no
 *    timeout, fallback approver or automatic resumption.
 *  - Corrective actions linked as BLOCKING must be `completed` — i.e.
 *    verified through the corrective-action flow by someone other than the
 *    person who did the work — before resumption. The resuming Safety
 *    Officer must not have performed any of that work either.
 *
 * States: `stopped` -> `resumed` (terminal). There is no cancel or delete:
 * a stop is a permanent part of the safety record.
 *
 * OFFLINE: an optional `clientSubmissionId` makes `recordStopWork`
 * idempotent — the event id is `{uid}_{clientSubmissionId}`, created
 * atomically, so an outbox retry returns the existing event instead of
 * recording a second one.
 *
 * Notifications (urgent) go to the organization's Safety Officers and Site
 * Managers and the site's Foremen when work is stopped and when it is
 * resumed (plus the recorder on resumption). They are sent after the
 * transaction commits, best effort: a failed notification never undoes the
 * stop.
 */

import {FieldValue, Timestamp, getFirestore} from
  "firebase-admin/firestore";
import {logger} from "firebase-functions";
import {CallableRequest, HttpsError, onCall} from "firebase-functions/v2/https";
import {createNotification} from "./notification_callable";
import {eligibleRecipients} from "./notification_pipeline";
import {scheduledEntriesOn} from "./field_operations";
import {siteTimeZone, todayInSiteZone} from "./schedule_model";
import {
  assertIndependentVerifier,
  coversSite,
  hasRoleCapability,
  RoleCapability,
} from "./permissions";
import {
  EMERGENCY_KINDS,
  EmergencyKind,
  SAME_EMERGENCY_MS,
  emergencyAlert,
  emergencyName,
} from "./site_emergency_alert";

export const STOP_WORK_SEVERITIES = [
  "low",
  "medium",
  "high",
  "critical",
] as const;
type StopWorkSeverity = (typeof STOP_WORK_SEVERITIES)[number];

const COLLECTION = "stop_work_events";

/**
 * Reads the optional `emergencyKind` argument: an emergency rather than an
 * ordinary stop.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @return {EmergencyKind | null} the kind, or null.
 */
function optionalEmergencyKind(request: CallableRequest):
  EmergencyKind | null {
  const value = (request.data ?? {}).emergencyKind;
  if (value === undefined || value === null) return null;
  if (!(EMERGENCY_KINDS as readonly unknown[]).includes(value)) {
    throw new HttpsError("invalid-argument",
      "emergencyKind must be one of: " + EMERGENCY_KINDS.join(", "));
  }
  return value as EmergencyKind;
}

/**
 * When the person raised the emergency, by their phone; null when absent
 * or unreadable (it must never stop the alert).
 *
 * @param {CallableRequest} request the incoming callable request.
 * @return {Date | null} the time.
 */
function optionalRaisedAt(request: CallableRequest): Date | null {
  const value = (request.data ?? {}).raisedAt;
  if (typeof value !== "string") return null;
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? null : date;
}

/** How the original reporter of a stop relates to the site. */
export const STOP_WORK_REPORTER_RELATIONSHIPS = [
  "worker",
  "foreman",
  "siteManager",
  "safetyOfficer",
  "subcontractor",
  "occupant",
  "visitor",
  "client",
  "other",
] as const;
type ReporterRelationship = (typeof STOP_WORK_REPORTER_RELATIONSHIPS)[number];

/** Relationships that can never be a platform account. */
const EXTERNAL_RELATIONSHIPS: readonly ReporterRelationship[] = [
  "occupant",
  "visitor",
  "client",
];

/** Who originally called a stop, as stored on the event. */
interface ReportedBy {
  name: string;
  relationship: ReporterRelationship;
  uid: string | null;
  organizationName: string | null;
}

/**
 * The single opaque refusal for every authorization failure.
 *
 * @return {HttpsError} the permission-denied error.
 */
function denied(): HttpsError {
  return new HttpsError(
    "permission-denied",
    "You do not have permission to do that."
  );
}

/**
 * Reads a required string argument, trimmed and capped at [maxLength].
 *
 * @param {CallableRequest} request the incoming callable request.
 * @param {string} field the argument name.
 * @param {number} maxLength the longest accepted value.
 * @return {string} the validated value.
 */
function requireText(
  request: CallableRequest,
  field: string,
  maxLength = 200
): string {
  const value = (request.data ?? {})[field];
  if (typeof value !== "string" || !value.trim()) {
    throw new HttpsError("invalid-argument", `${field} is required.`);
  }
  if (value.trim().length > maxLength) {
    throw new HttpsError(
      "invalid-argument",
      `${field} must be at most ${maxLength} characters.`
    );
  }
  return value.trim();
}

/**
 * Reads an optional string argument; absent or blank gives null.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @param {string} field the argument name.
 * @param {number} maxLength the longest accepted value.
 * @return {string | null} the value, or null.
 */
function optionalText(
  request: CallableRequest,
  field: string,
  maxLength = 200
): string | null {
  const value = (request.data ?? {})[field];
  if (value === undefined || value === null) return null;
  if (typeof value !== "string") {
    throw new HttpsError("invalid-argument", `${field} must be text.`);
  }
  if (!value.trim()) return null;
  return requireText(request, field, maxLength);
}

/**
 * Reads the required `severity` argument.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @return {StopWorkSeverity} the validated severity.
 */
function requireSeverity(request: CallableRequest): StopWorkSeverity {
  const value = (request.data ?? {}).severity;
  if (!(STOP_WORK_SEVERITIES as readonly unknown[]).includes(value)) {
    throw new HttpsError(
      "invalid-argument",
      "severity must be one of: " + STOP_WORK_SEVERITIES.join(", ")
    );
  }
  return value as StopWorkSeverity;
}

/**
 * Reads the optional `clientSubmissionId` used for offline idempotency.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @return {string | null} the id, or null.
 */
function optionalSubmissionId(request: CallableRequest): string | null {
  const value = (request.data ?? {}).clientSubmissionId;
  if (value === undefined || value === null) return null;
  if (typeof value !== "string" || !/^[A-Za-z0-9_-]{8,64}$/.test(value)) {
    throw new HttpsError(
      "invalid-argument",
      "clientSubmissionId must be 8-64 letters, digits, '-' or '_'."
    );
  }
  return value;
}

/**
 * Reads the optional `reportedBy` argument. Absent or null gives null. A
 * `uid`, when given, must be an active member of [organizationId] with an
 * active account (their profile name is used when no name is given);
 * visitors and clients can never be referenced by `uid`. Without a `uid`,
 * a name is required.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @param {string} organizationId the organization.
 * @return {Promise<ReportedBy | null>} the validated reporter, or null.
 */
async function optionalReportedBy(
  request: CallableRequest,
  organizationId: string
): Promise<ReportedBy | null> {
  const value = (request.data ?? {}).reportedBy;
  if (value === undefined || value === null) return null;
  if (typeof value !== "object" || Array.isArray(value)) {
    throw new HttpsError("invalid-argument", "reportedBy must be an object.");
  }
  const input = value as Record<string, unknown>;
  const allowedKeys = ["name", "relationship", "uid", "organizationName"];
  if (Object.keys(input).some((key) => !allowedKeys.includes(key))) {
    throw new HttpsError(
      "invalid-argument",
      "reportedBy may only contain: " + allowedKeys.join(", ")
    );
  }
  const relationship = input.relationship;
  if (
    !(STOP_WORK_REPORTER_RELATIONSHIPS as readonly unknown[])
      .includes(relationship)
  ) {
    throw new HttpsError(
      "invalid-argument",
      "reportedBy.relationship must be one of: " +
        STOP_WORK_REPORTER_RELATIONSHIPS.join(", ")
    );
  }
  const text = (raw: unknown, field: string): string | null => {
    if (raw === undefined || raw === null) return null;
    if (typeof raw !== "string") {
      throw new HttpsError("invalid-argument", `${field} must be text.`);
    }
    const trimmed = raw.trim();
    if (trimmed.length > 120) {
      throw new HttpsError(
        "invalid-argument",
        `${field} must be at most 120 characters.`
      );
    }
    return trimmed || null;
  };
  let name = text(input.name, "reportedBy.name");
  const organizationName = text(
    input.organizationName,
    "reportedBy.organizationName"
  );
  const uid = text(input.uid, "reportedBy.uid");

  if (uid) {
    if (
      EXTERNAL_RELATIONSHIPS.includes(relationship as ReporterRelationship)
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Occupants, visitors and clients are recorded by name only — " +
          "they have no platform account."
      );
    }
    const db = getFirestore();
    const [profile, membership] = await Promise.all([
      db.doc(`users/${uid}`).get(),
      db.doc(`users/${uid}/memberships/${organizationId}`).get(),
    ]);
    if (
      profile.data()?.accountStatus !== "active" ||
      membership.data()?.status !== "active"
    ) {
      throw new HttpsError(
        "invalid-argument",
        "reportedBy.uid must be an active member of this organization."
      );
    }
    const profileName = profile.data()?.name;
    name = name ?? (typeof profileName === "string" ? profileName : null);
  }
  if (!name) {
    throw new HttpsError("invalid-argument", "reportedBy.name is required.");
  }
  return {
    name,
    relationship: relationship as ReporterRelationship,
    uid,
    organizationName,
  };
}

/** The authorized caller of a Stop Work callable. */
interface StopWorkActor {
  uid: string;
  role: string;
  name: string | null;
  membership: Record<string, unknown>;
}

/**
 * Authorizes the caller as an active member of [organizationId] holding
 * [capability], reading their profile and membership fresh.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @param {string} organizationId the organization.
 * @param {RoleCapability} capability the capability required.
 * @return {Promise<StopWorkActor>} the authorized caller.
 */
async function requireActor(
  request: CallableRequest,
  organizationId: string,
  capability: RoleCapability
): Promise<StopWorkActor> {
  const uid = request.auth?.uid;
  if (!uid) throw denied();
  const db = getFirestore();
  const [profileSnapshot, membershipSnapshot] = await Promise.all([
    db.doc(`users/${uid}`).get(),
    db.doc(`users/${uid}/memberships/${organizationId}`).get(),
  ]);
  const profile = profileSnapshot.data();
  if (!profile || profile.accountStatus !== "active") throw denied();
  if (profile.platformRole === "admin") throw denied();
  const membership = membershipSnapshot.data();
  if (!membership || !hasRoleCapability(membership, capability)) {
    throw denied();
  }
  const name = typeof profile.name === "string" && profile.name.trim() ?
    profile.name.trim() :
    null;
  return {uid, role: String(membership.role), name, membership};
}

/**
 * A new audit entry for a Stop Work event, for the caller's transaction.
 *
 * @param {object} event what happened.
 * @param {string} event.organizationId the organization.
 * @param {string} event.stopWorkId the event.
 * @param {string} event.actorUid who did it.
 * @param {string} event.action the audit action.
 * @param {Record<string, unknown>} event.metadata details.
 * @return {object} the reference and data to write.
 */
function auditEntry(event: {
  organizationId: string;
  stopWorkId: string;
  actorUid: string;
  action:
    | "stopWork.recorded"
    | "stopWork.blockingActionLinked"
    | "stopWork.blockingActionUnlinked"
    | "stopWork.emergencyRecorded"
    | "stopWork.headcountRecorded"
    | "stopWork.resumed";
  metadata: Record<string, unknown>;
}): {
  ref: FirebaseFirestore.DocumentReference;
  data: FirebaseFirestore.DocumentData;
} {
  return {
    ref: getFirestore().collection("audit_logs").doc(),
    data: {
      organizationId: event.organizationId,
      actorUid: event.actorUid,
      action: event.action,
      targetCollection: COLLECTION,
      targetDocId: event.stopWorkId,
      metadata: event.metadata,
      createdAt: FieldValue.serverTimestamp(),
    },
  };
}

/**
 * Who is told about a stop at [siteId]: active Safety Officers and Site
 * Managers of the organization, and active Foremen assigned to the site —
 * each with an ACTIVE account. An EMERGENCY, and its all-clear, also go to
 * the site's crew.
 *
 * @param {string} organizationId the organization.
 * @param {string} siteId the site.
 * @param {boolean} [withCrew] whether the site's Workers are told too.
 * @return {Promise<string[]>} their uids, without duplicates.
 */
export async function stopWorkRecipients(
  organizationId: string,
  siteId: string,
  withCrew = false
): Promise<string[]> {
  const memberships = await getFirestore()
    .collectionGroup("memberships")
    .where("organizationId", "==", organizationId)
    .get();
  const uids = new Set<string>();
  for (const doc of memberships.docs) {
    const data = doc.data();
    if (data.status !== "active") continue;
    const siteIds = Array.isArray(data.siteIds) ? data.siteIds : [];
    const wanted =
      data.role === "safetyOfficer" ||
      data.role === "siteManager" ||
      ((data.role === "foreman" || (withCrew && data.role === "worker")) &&
        siteIds.includes(siteId));
    const uid = doc.ref.parent.parent?.id;
    if (wanted && uid) uids.add(uid);
  }
  // Only ACTIVE accounts — a pending, suspended or rejected account is
  // never notified even if its membership document says active.
  const candidates = Array.from(uids);
  if (candidates.length === 0) return [];
  const profiles = await getFirestore().getAll(
    ...candidates.map((uid) => getFirestore().doc(`users/${uid}`))
  );
  return profiles
    .filter((snapshot) => snapshot.data()?.accountStatus === "active")
    .map((snapshot) => snapshot.id);
}

/**
 * Sends one urgent notification to each of [recipients]. Best effort.
 *
 * @param {string} organizationId the organization.
 * @param {string[]} recipients who to notify.
 * @param {string} stopWorkId the event.
 * @param {string} title the title.
 * @param {string} message the body.
 * @param {string | null} siteId the site (UPGRADE PHASE 2: the alert's).
 */
async function notifyAll(
  organizationId: string,
  recipients: string[],
  stopWorkId: string,
  title: string,
  message: string,
  siteId: string | null = null
): Promise<void> {
  // P2a (Q9): every recipient — including the directly named recorder on
  // resumption — must hold an active, non-Admin membership here and an
  // active account.
  let eligible: string[];
  try {
    eligible = await eligibleRecipients(organizationId, recipients);
  } catch (e) {
    logger.error("stopWork recipients could not be checked", {
      organizationId, stopWorkId, error: String(e),
    });
    return;
  }
  const results = await Promise.allSettled(
    eligible.map((recipientUid) =>
      createNotification({
        organizationId,
        recipientUid,
        type: "stopWork",
        title,
        message,
        relatedEntityType: "stopWork",
        relatedEntityId: stopWorkId,
        urgent: true,
        // UPGRADE PHASE 2: an immediate alert (B) — raised or resumed, a
        // change of restriction. Never grouped; acknowledging it never
        // resumes work (only the Safety Officer's resumption does).
        alert: {kind: "stopWork", siteId},
      })
    )
  );
  const failed = results.filter((r) => r.status === "rejected").length;
  if (failed > 0) {
    logger.error("stopWork notifications failed", {
      organizationId,
      stopWorkId,
      failed,
    });
  }
}

/**
 * Creates the site-wide Stop Work automatically for a dangerous occurrence
 * or an incident classified serious. The deterministic id makes reporting
 * and later classification idempotent for the same incident.
 * @param {object} input the incident and authorized actor.
 * @return {Promise<string>} the Stop Work id.
 */
export async function recordIncidentStopWork(input: {
  organizationId: string;
  incidentId: string;
  siteId: string;
  description: string;
  actorUid: string;
  actorRole: "incidentReporter" | "incidentReviewer";
}): Promise<string> {
  const db = getFirestore();
  const site = (await db.doc(
    `organizations/${input.organizationId}/sites/${input.siteId}`
  ).get()).data();
  if (!site || site.organizationId !== input.organizationId) {
    throw new HttpsError("failed-precondition",
      "The incident site could not be loaded for Stop Work.");
  }
  const stopWorkId = `incident_${input.incidentId}`;
  const ref = db.doc(`organizations/${input.organizationId}/` +
    `${COLLECTION}/${stopWorkId}`);
  const actor = (await db.doc(`users/${input.actorUid}`).get()).data();
  const name = typeof actor?.name === "string" ? actor.name : null;
  const created = await db.runTransaction(async (tx) => {
    if ((await tx.get(ref)).exists) return false;
    const now = FieldValue.serverTimestamp();
    tx.create(ref, {
      organizationId: input.organizationId,
      projectId: typeof site.projectId === "string" ? site.projectId : null,
      siteId: input.siteId,
      siteName: typeof site.name === "string" ? site.name : null,
      activityId: null,
      baselineActivityItemId: null,
      location: null,
      description: `Serious or dangerous incident ${input.incidentId}: ` +
        input.description.slice(0, 1500),
      severity: "high",
      status: "stopped",
      recordedBy: input.actorUid,
      recordedByName: name,
      recordedByRole: input.actorRole,
      recordedAt: now,
      clientSubmissionId: null,
      reportedBy: null,
      source: "incident",
      incidentId: input.incidentId,
      responseMeetingRequired: true,
      responseMeetingPurpose: "Foreman-led headcount and emergency response",
      blockingCorrectiveActionIds: [],
      resumedBy: null,
      resumedByName: null,
      resumedAt: null,
      resumptionNote: null,
      createdAt: now,
      updatedAt: now,
    });
    const audit = auditEntry({
      organizationId: input.organizationId,
      stopWorkId,
      actorUid: input.actorUid,
      action: "stopWork.recorded",
      metadata: {siteId: input.siteId, severity: "high",
        source: "incident", incidentId: input.incidentId},
    });
    tx.set(audit.ref, audit.data);
    return true;
  });
  if (created) {
    await notifyAll(
      input.organizationId,
      await stopWorkRecipients(input.organizationId, input.siteId),
      stopWorkId,
      `STOP WORK — ${site.name ?? "site"}`,
      "A serious or dangerous incident requires work to stop. The Foreman " +
        "must assemble the crew, confirm everyone's headcount and arrange " +
        "evacuation or emergency services if needed. Incident: " +
        input.description.slice(0, 140),
      input.siteId
    );
  }
  return stopWorkId;
}

/**
 * Loads a Stop Work event inside [transaction], or throws.
 *
 * @param {FirebaseFirestore.Transaction} transaction the transaction.
 * @param {FirebaseFirestore.DocumentReference} ref the event.
 * @param {string} organizationId the organization it must belong to.
 * @return {Promise<FirebaseFirestore.DocumentData>} its data.
 */
async function loadEvent(
  transaction: FirebaseFirestore.Transaction,
  ref: FirebaseFirestore.DocumentReference,
  organizationId: string
): Promise<FirebaseFirestore.DocumentData> {
  const snapshot = await transaction.get(ref);
  const data = snapshot.data();
  if (!snapshot.exists || !data || data.organizationId !== organizationId) {
    throw new HttpsError("not-found", "That Stop Work no longer exists.");
  }
  return data;
}

/**
 * Records a stop of work at a site. A Worker or Foreman may record one at
 * their own sites; a Site Manager or Safety Officer at any site.
 *
 * With `emergencyKind` it is an EMERGENCY (`site_emergency_alert.ts`): the
 * whole site stops, the severity is critical, no description is needed, and
 * the crew is alerted as well. Several people pressing the button for the
 * same emergency make ONE record and one alert; details a later person adds
 * are kept and passed on.
 */
export const recordStopWork = onCall(async (request) => {
  const organizationId = requireText(request, "organizationId");
  const siteId = requireText(request, "siteId");
  const emergencyKind = optionalEmergencyKind(request);
  const details = emergencyKind ?
    optionalText(request, "description", 2000) : null;
  const description = emergencyKind ?
    details ?? emergencyName(emergencyKind) :
    requireText(request, "description", 2000);
  const severity = emergencyKind ? "critical" : requireSeverity(request);
  const activityId = emergencyKind ? null :
    optionalText(request, "activityId");
  // R3: the published-baseline activity the stop applies to. Without one,
  // the stop applies to the whole site (and blocks all its scheduled work).
  const baselineActivityItemId = emergencyKind ? null :
    optionalText(request, "baselineActivityItemId");
  const location = optionalText(request, "location");
  const clientSubmissionId = optionalSubmissionId(request);
  const raisedAt = optionalRaisedAt(request);

  const actor = await requireActor(
    request,
    organizationId,
    "stopWork.record"
  );
  const reportedBy = await optionalReportedBy(request, organizationId);
  // A Worker or Foreman records only within their assigned sites.
  if (!coversSite(actor.membership, siteId)) throw denied();

  const db = getFirestore();
  const site = (
    await db.doc(`organizations/${organizationId}/sites/${siteId}`).get()
  ).data();
  if (!site || site.organizationId !== organizationId) {
    throw new HttpsError("not-found", "That site does not exist.");
  }
  if (baselineActivityItemId) {
    const baseline = site.activeBaseline;
    const item = baseline ?
      (await db.doc(`organizations/${organizationId}/safety_plans/` +
        `${baseline.planId}/versions/${baseline.versionId}/items/` +
        `${baselineActivityItemId}`).get()).data() :
      undefined;
    if (!item || item.type !== "activity" || item.status !== "active") {
      throw new HttpsError("invalid-argument",
        "That activity is not in this site's published baseline.");
    }
  }
  if (activityId) {
    const activity = (
      await db
        .doc(`organizations/${organizationId}/activities/${activityId}`)
        .get()
    ).data();
    if (!activity || activity.siteId !== siteId) {
      throw new HttpsError(
        "invalid-argument",
        "That activity is not at this site."
      );
    }
  }

  const collection = db.collection(
    `organizations/${organizationId}/${COLLECTION}`
  );
  const ref = clientSubmissionId ?
    collection.doc(`${actor.uid}_${clientSubmissionId}`) :
    collection.doc();

  const {id, created, added} = await db.runTransaction(async (
    transaction): Promise<{id: string; created: boolean; added: boolean}> => {
    const existing = await transaction.get(ref);
    if (existing.exists) return {id: ref.id, created: false, added: false};
    // "Other" may be a different danger each time, so it is never merged.
    const same = emergencyKind && emergencyKind !== "other" ?
      (await transaction.get(collection.where("siteId", "==", siteId)
        .where("status", "==", "stopped"))).docs.find((doc) =>
        doc.data().emergencyKind === emergencyKind &&
        Date.now() - (doc.data().recordedAt?.toMillis?.() ?? 0) <
          SAME_EMERGENCY_MS) : undefined;
    if (same) {
      const others = (same.data().alsoRaisedBy ?? []) as Array<{
        submission: string}>;
      const submission = ref.id;
      if (others.some((o) => o.submission === submission)) {
        return {id: same.id, created: false, added: false};
      }
      transaction.update(same.ref, {
        alsoRaisedBy: FieldValue.arrayUnion({submission, uid: actor.uid,
          name: actor.name, details, location, at: Timestamp.now()}),
        updatedAt: FieldValue.serverTimestamp(),
      });
      return {id: same.id, created: false,
        added: details !== null || location !== null};
    }
    const now = FieldValue.serverTimestamp();
    transaction.create(ref, {
      organizationId,
      projectId: typeof site.projectId === "string" ? site.projectId : null,
      siteId,
      siteName: typeof site.name === "string" ? site.name : null,
      emergencyKind,
      raisedAt: emergencyKind && raisedAt ? Timestamp.fromDate(raisedAt) :
        null,
      activityId,
      baselineActivityItemId,
      location,
      description,
      severity,
      status: "stopped",
      recordedBy: actor.uid,
      recordedByName: actor.name,
      recordedByRole: actor.role,
      recordedAt: now,
      clientSubmissionId,
      // Who originally called the stop — separate from who recorded it.
      reportedBy,
      blockingCorrectiveActionIds: [],
      resumedBy: null,
      resumedByName: null,
      resumedAt: null,
      resumptionNote: null,
      createdAt: now,
      updatedAt: now,
    });
    const audit = auditEntry({
      organizationId,
      stopWorkId: ref.id,
      actorUid: actor.uid,
      action: "stopWork.recorded",
      // The reporter's relationship only — their name stays on the event.
      metadata: {
        siteId,
        activityId,
        severity,
        role: actor.role,
        reportedByRelationship: reportedBy?.relationship ?? null,
        ...(emergencyKind ? {emergencyKind} : {}),
      },
    });
    transaction.set(audit.ref, audit.data);
    return {id: ref.id, created: true, added: false};
  });

  const siteName = typeof site.name === "string" ? site.name : "site";
  if (created && emergencyKind) {
    const assemblyPoint: unknown = site.emergency?.assemblyPoint;
    const alert = emergencyAlert({kind: emergencyKind, site: siteName,
      details, location, by: actor.name, raisedAt,
      assemblyPoint: typeof assemblyPoint === "string" &&
        assemblyPoint.trim() ? assemblyPoint.trim() : null,
      timeZone: siteTimeZone(site), now: new Date()});
    await notifyAll(
      organizationId,
      (await stopWorkRecipients(organizationId, siteId, true))
        .filter((uid) => uid !== actor.uid),
      id, alert.title, alert.message, siteId
    );
  } else if (added) {
    await notifyAll(
      organizationId,
      (await stopWorkRecipients(organizationId, siteId))
        .filter((uid) => uid !== actor.uid),
      id, `EMERGENCY - more information - ${siteName}`,
      `${actor.name ?? "Someone"}: ` +
        [location, details].filter(Boolean).join(" - ").slice(0, 500),
      siteId
    );
  } else if (created) {
    const recipients = (
      await stopWorkRecipients(organizationId, siteId)
    ).filter((uid) => uid !== actor.uid);
    await notifyAll(
      organizationId,
      recipients,
      ref.id,
      `STOP WORK — ${site.name ?? "site"}`,
      `${actor.name ?? "Someone"} stopped work: ${description}\n` +
        "Foremen: if anyone may be in danger, count your crew now and " +
        "record it in the app.",
      siteId
    );
  }

  return {id, organizationId, alreadyRecorded: !created};
});

/**
 * Links a corrective action that must be verified before work may resume.
 * A Safety Officer, a Site Manager, or a Foreman assigned to the site may
 * link one; it must belong to the same site.
 */
export const linkStopWorkBlockingAction = onCall(async (request) => {
  const organizationId = requireText(request, "organizationId");
  const stopWorkId = requireText(request, "stopWorkId");
  const correctiveActionId = requireText(request, "correctiveActionId");

  const actor = await requireActor(
    request,
    organizationId,
    "stopWork.linkBlockingAction"
  );

  const db = getFirestore();
  const ref = db.doc(
    `organizations/${organizationId}/${COLLECTION}/${stopWorkId}`
  );
  const actionRef = db.doc(
    `organizations/${organizationId}/corrective_actions/${correctiveActionId}`
  );

  await db.runTransaction(async (transaction) => {
    const event = await loadEvent(transaction, ref, organizationId);
    if (!coversSite(actor.membership, event.siteId)) throw denied();
    if (event.status !== "stopped") {
      throw new HttpsError(
        "failed-precondition",
        "Work has already resumed."
      );
    }
    const linked: string[] = Array.isArray(event.blockingCorrectiveActionIds) ?
      event.blockingCorrectiveActionIds :
      [];
    if (linked.includes(correctiveActionId)) {
      throw new HttpsError(
        "already-exists",
        "That corrective action is already linked."
      );
    }
    const action = (await transaction.get(actionRef)).data();
    if (!action || action.organizationId !== organizationId) {
      throw new HttpsError(
        "not-found",
        "That corrective action does not exist."
      );
    }
    if (action.siteId !== event.siteId) {
      throw new HttpsError(
        "failed-precondition",
        "That corrective action is for a different site."
      );
    }
    transaction.update(ref, {
      blockingCorrectiveActionIds: FieldValue.arrayUnion(correctiveActionId),
      updatedAt: FieldValue.serverTimestamp(),
    });
    const audit = auditEntry({
      organizationId,
      stopWorkId,
      actorUid: actor.uid,
      action: "stopWork.blockingActionLinked",
      metadata: {correctiveActionId},
    });
    transaction.set(audit.ref, audit.data);
  });

  return {id: stopWorkId, organizationId, correctiveActionId};
});

/**
 * Unlinks a blocking corrective action (e.g. linked in error). Safety
 * Officer only, with a recorded reason.
 */
export const unlinkStopWorkBlockingAction = onCall(async (request) => {
  const organizationId = requireText(request, "organizationId");
  const stopWorkId = requireText(request, "stopWorkId");
  const correctiveActionId = requireText(request, "correctiveActionId");
  const reason = requireText(request, "reason", 1000);

  const actor = await requireActor(
    request,
    organizationId,
    "stopWork.authorizeResumption"
  );

  const db = getFirestore();
  const ref = db.doc(
    `organizations/${organizationId}/${COLLECTION}/${stopWorkId}`
  );

  await db.runTransaction(async (transaction) => {
    const event = await loadEvent(transaction, ref, organizationId);
    if (event.status !== "stopped") {
      throw new HttpsError(
        "failed-precondition",
        "Work has already resumed."
      );
    }
    const linked: string[] = Array.isArray(event.blockingCorrectiveActionIds) ?
      event.blockingCorrectiveActionIds :
      [];
    if (!linked.includes(correctiveActionId)) {
      throw new HttpsError(
        "not-found",
        "That corrective action is not linked."
      );
    }
    transaction.update(ref, {
      blockingCorrectiveActionIds: FieldValue.arrayRemove(correctiveActionId),
      updatedAt: FieldValue.serverTimestamp(),
    });
    const audit = auditEntry({
      organizationId,
      stopWorkId,
      actorUid: actor.uid,
      action: "stopWork.blockingActionUnlinked",
      metadata: {correctiveActionId, reason},
    });
    transaction.set(audit.ref, audit.data);
  });

  return {id: stopWorkId, organizationId, correctiveActionId};
});

/** What may be recorded as done in an emergency. */
export const EMERGENCY_ACTIONS = ["evacuated", "areaClosed", "firstAid",
  "ambulance", "fireService", "police", "powerOff"] as const;

/**
 * A whole number from 0 to [max].
 *
 * @param {CallableRequest} request the request.
 * @param {string} field the argument.
 * @param {number} max the largest accepted value.
 * @return {number} the value.
 */
function requireCount(request: CallableRequest, field: string,
  max = 5000): number {
  const value = (request.data ?? {})[field];
  if (typeof value !== "number" || !Number.isInteger(value) || value < 0 ||
    value > max) {
    throw new HttpsError("invalid-argument",
      `${field} must be a whole number from 0 to ${max}.`);
  }
  return value;
}

/**
 * Authorizes a Foreman of the site, a Site Manager or a Safety Officer and
 * runs [change] on a stop that is still in force.
 *
 * @param {CallableRequest} request the request.
 * @param {Function} change the fields to write and the audit details.
 * @return {Promise<object>} the stop's id.
 */
async function updateActiveStop(
  request: CallableRequest,
  change: (actor: StopWorkActor) => {
    action: "stopWork.emergencyRecorded" | "stopWork.headcountRecorded";
    update: FirebaseFirestore.UpdateData<FirebaseFirestore.DocumentData>;
    metadata: Record<string, unknown>;
  }
): Promise<{id: string; organizationId: string}> {
  const organizationId = requireText(request, "organizationId");
  const stopWorkId = requireText(request, "stopWorkId");
  const actor = await requireActor(request, organizationId,
    "stopWork.linkBlockingAction");
  const ref = getFirestore().doc(
    `organizations/${organizationId}/${COLLECTION}/${stopWorkId}`);
  const {action, update, metadata} = change(actor);
  await getFirestore().runTransaction(async (transaction) => {
    const event = await loadEvent(transaction, ref, organizationId);
    if (!coversSite(actor.membership, event.siteId)) throw denied();
    if (event.status !== "stopped") {
      throw new HttpsError("failed-precondition", "Work has already resumed.");
    }
    transaction.update(ref,
      {...update, updatedAt: FieldValue.serverTimestamp()});
    const audit = auditEntry({organizationId, stopWorkId,
      actorUid: actor.uid, action, metadata});
    transaction.set(audit.ref, audit.data);
  });
  return {id: stopWorkId, organizationId};
}

/**
 * Records what happened: whether anyone was in danger, what was done, and
 * how many people were hurt or taken to hospital. The site's Foremen, the
 * Site Manager and Safety Officers; the latest answer replaces the one
 * before, and every answer stays in the audit log.
 */
export const recordStopWorkEmergency = onCall(async (request) => {
  const danger = (request.data ?? {}).danger;
  if (typeof danger !== "boolean") {
    throw new HttpsError("invalid-argument",
      "Say whether anyone was in danger or hurt.");
  }
  const rawActions = (request.data ?? {}).actions ?? [];
  if (!Array.isArray(rawActions) || rawActions.some((a) =>
    !(EMERGENCY_ACTIONS as readonly unknown[]).includes(a))) {
    throw new HttpsError("invalid-argument",
      "actions may only contain: " + EMERGENCY_ACTIONS.join(", "));
  }
  const actions = danger ? [...new Set(rawActions as string[])] : [];
  const hurtCount = danger ? requireCount(request, "hurtCount") : 0;
  const hospitalCount = danger ? requireCount(request, "hospitalCount") : 0;
  if (hospitalCount > hurtCount) {
    throw new HttpsError("invalid-argument",
      "More people were taken to hospital than were hurt.");
  }
  const hospital = hospitalCount > 0 ?
    optionalText(request, "hospital", 200) : null;
  const note = optionalText(request, "note", 2000);
  return updateActiveStop(request, (actor) => ({
    action: "stopWork.emergencyRecorded",
    update: {emergency: {danger, actions, hurtCount, hospitalCount, hospital,
      note, recordedBy: actor.uid, recordedByName: actor.name,
      recordedAt: FieldValue.serverTimestamp()}},
    metadata: {danger, actions, hurtCount, hospitalCount},
  }));
});

/**
 * Records a headcount. A Foreman counts their own crew; a Site Manager or
 * Safety Officer counts the whole site. Counting again replaces that
 * person's own count.
 */
export const recordStopWorkHeadcount = onCall(async (request) => {
  const expected = requireCount(request, "expected");
  const accounted = requireCount(request, "accounted");
  if (expected < 1 || accounted > expected) {
    throw new HttpsError("invalid-argument",
      "The number accounted for cannot be more than the number on site.");
  }
  const note = optionalText(request, "note", 1000);
  return updateActiveStop(request, (actor) => {
    const wholeSite = actor.role !== "foreman";
    return {
      action: "stopWork.headcountRecorded",
      update: {[`headcounts.${actor.uid}`]: {name: actor.name, wholeSite,
        expected, accounted, note, at: FieldValue.serverTimestamp()}},
      metadata: {expected, accounted, wholeSite},
    };
  });
});

/** One recorded headcount. */
interface Headcount {
  name: string | null;
  wholeSite: boolean;
  expected: number;
  accounted: number;
}

/**
 * Refuses resumption while the record of what happened is incomplete: it
 * must say whether anyone was in danger and, if so, that everyone is
 * accounted for — by a whole-site count, or by every Foreman who had work
 * at the site that day.
 *
 * @param {FirebaseFirestore.DocumentData} event the stop.
 * @param {Array<object>} foremen the Foremen scheduled at the site that day.
 */
function assertEveryoneSafe(event: FirebaseFirestore.DocumentData,
  foremen: Array<{uid: string; name: string}>): void {
  const refuse = (message: string) => {
    throw new HttpsError("failed-precondition", message);
  };
  if (!event.emergency) {
    refuse("First record what happened: whether anyone was in danger or " +
      "hurt.");
  }
  if (event.emergency.danger !== true) return;
  const counts = (event.headcounts ?? {}) as Record<string, Headcount>;
  const missing = Object.values(counts).filter((c) =>
    c.accounted < c.expected);
  if (missing.length > 0) {
    refuse("Not everyone is accounted for yet: " + missing.map((c) =>
      `${c.name ?? "Headcount"} ${c.accounted}/${c.expected}`).join(", ") +
      ".");
  }
  if (Object.values(counts).some((c) => c.wholeSite)) return;
  const uncounted = foremen.filter((f) => !counts[f.uid]);
  if (uncounted.length > 0) {
    refuse("Waiting for the headcount from: " +
      uncounted.map((f) => f.name).join(", ") + ".");
  }
  if (Object.keys(counts).length === 0) {
    refuse("First record a headcount: confirm everyone is accounted for.");
  }
}

/**
 * The Foremen with published work at [siteId] on the day of the stop.
 *
 * @param {string} organizationId the organization.
 * @param {FirebaseFirestore.DocumentData | undefined} event the stop.
 * @return {Promise<Array<object>>} their uids and names.
 */
async function foremenOnTheDay(organizationId: string,
  event: FirebaseFirestore.DocumentData | undefined
): Promise<Array<{uid: string; name: string}>> {
  if (event?.emergency?.danger !== true || !event.recordedAt?.toDate) {
    return [];
  }
  const db = getFirestore();
  const site = (await db.doc(
    `organizations/${organizationId}/sites/${event.siteId}`).get()).data();
  const entries = await scheduledEntriesOn(organizationId, event.siteId,
    todayInSiteZone(event.recordedAt.toDate(), siteTimeZone(site)));
  const uids = [...new Set(entries.map((e) => e.foremanUid)
    .filter(Boolean))];
  if (uids.length === 0) return [];
  return (await db.getAll(...uids.map((uid) => db.doc(`users/${uid}`))))
    .map((p) => ({uid: p.id, name: String(p.data()?.name ?? p.id)}));
}

/**
 * Authorises work to resume. SAFETY OFFICER ONLY, at every severity. What
 * happened must be recorded and everyone accounted for
 * ([assertEveryoneSafe]); every blocking corrective action must be completed
 * (independently verified), and the Safety Officer must not have carried out
 * any of that work.
 */
export const authorizeStopWorkResumption = onCall(async (request) => {
  const organizationId = requireText(request, "organizationId");
  const stopWorkId = requireText(request, "stopWorkId");
  const resumptionNote = requireText(request, "resumptionNote", 2000);

  const actor = await requireActor(
    request,
    organizationId,
    "stopWork.authorizeResumption"
  );

  const db = getFirestore();
  const ref = db.doc(
    `organizations/${organizationId}/${COLLECTION}/${stopWorkId}`
  );

  const foremen = await foremenOnTheDay(organizationId,
    (await ref.get()).data());
  const event = await db.runTransaction(async (transaction) => {
    const data = await loadEvent(transaction, ref, organizationId);
    if (data.status !== "stopped") {
      throw new HttpsError(
        "failed-precondition",
        "Work has already resumed."
      );
    }
    assertEveryoneSafe(data, foremen);
    const linked: string[] = Array.isArray(data.blockingCorrectiveActionIds) ?
      data.blockingCorrectiveActionIds :
      [];
    for (const actionId of linked) {
      const action = (
        await transaction.get(
          db.doc(
            `organizations/${organizationId}/corrective_actions/${actionId}`
          )
        )
      ).data();
      if (!action || action.status !== "completed") {
        throw new HttpsError(
          "failed-precondition",
          "Every blocking corrective action must be completed and verified " +
            "before work can resume."
        );
      }
      const performedBy = [action.assignedTo, action.submittedBy];
      // Defensive: the corrective-action flow already refuses this.
      assertIndependentVerifier(String(action.completedBy ?? ""), performedBy);
      assertIndependentVerifier(actor.uid, performedBy);
    }
    transaction.update(ref, {
      status: "resumed",
      resumedBy: actor.uid,
      resumedByName: actor.name,
      resumedAt: FieldValue.serverTimestamp(),
      resumptionNote,
      updatedAt: FieldValue.serverTimestamp(),
    });
    const audit = auditEntry({
      organizationId,
      stopWorkId,
      actorUid: actor.uid,
      action: "stopWork.resumed",
      metadata: {
        severity: data.severity ?? null,
        blockingCorrectiveActionIds: linked,
      },
    });
    transaction.set(audit.ref, audit.data);
    return data;
  });

  const recipients = new Set(
    await stopWorkRecipients(organizationId, event.siteId,
      Boolean(event.emergencyKind))
  );
  if (typeof event.recordedBy === "string") recipients.add(event.recordedBy);
  recipients.delete(actor.uid);
  await notifyAll(
    organizationId,
    Array.from(recipients),
    stopWorkId,
    `Work may resume — ${event.siteName ?? "site"}`,
    `${actor.name ?? "The Safety Officer"} authorised work to resume.`,
    typeof event.siteId === "string" ? event.siteId : null
  );

  return {id: stopWorkId, organizationId, status: "resumed"};
});
