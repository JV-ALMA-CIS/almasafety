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
 *  - On site, ANYONE may call a stop. On the platform it is RECORDED by a
 *    Foreman (at their own assigned sites) and/or a Safety Officer (any
 *    site) — `stopWork.record`. Workers, Site Managers and the system-only
 *    Admin do not record stops; visitors and clients have no platform
 *    reporting workflow at all.
 *  - `reportedBy` (optional) names who ORIGINALLY called the stop,
 *    separately from `recordedBy` (the Foreman/Safety Officer who recorded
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

import {FieldValue, getFirestore} from "firebase-admin/firestore";
import {logger} from "firebase-functions";
import {CallableRequest, HttpsError, onCall} from "firebase-functions/v2/https";
import {createNotification} from "./notification_callable";
import {eligibleRecipients} from "./notification_pipeline";
import {
  assertIndependentVerifier,
  coversSite,
  hasRoleCapability,
  RoleCapability,
} from "./permissions";

export const STOP_WORK_SEVERITIES = [
  "low",
  "medium",
  "high",
  "critical",
] as const;
type StopWorkSeverity = (typeof STOP_WORK_SEVERITIES)[number];

const COLLECTION = "stop_work_events";

/** How the original reporter of a stop relates to the site. */
export const STOP_WORK_REPORTER_RELATIONSHIPS = [
  "worker",
  "foreman",
  "siteManager",
  "safetyOfficer",
  "subcontractor",
  "visitor",
  "client",
  "other",
] as const;
type ReporterRelationship = (typeof STOP_WORK_REPORTER_RELATIONSHIPS)[number];

/** Relationships that can never be a platform account. */
const EXTERNAL_RELATIONSHIPS: readonly ReporterRelationship[] = [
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
        "Visitors and clients are recorded by name only — they have no " +
          "platform account."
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
 * each with an ACTIVE account.
 *
 * @param {string} organizationId the organization.
 * @param {string} siteId the site.
 * @return {Promise<string[]>} their uids, without duplicates.
 */
export async function stopWorkRecipients(
  organizationId: string,
  siteId: string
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
      (data.role === "foreman" && siteIds.includes(siteId));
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
 * Records a stop of work at a site. A Foreman may record one at their own
 * assigned sites; a Safety Officer at any site of the organization.
 */
export const recordStopWork = onCall(async (request) => {
  const organizationId = requireText(request, "organizationId");
  const siteId = requireText(request, "siteId");
  const description = requireText(request, "description", 2000);
  const severity = requireSeverity(request);
  const activityId = optionalText(request, "activityId");
  // R3: the published-baseline activity the stop applies to. Without one,
  // the stop applies to the whole site (and blocks all its scheduled work).
  const baselineActivityItemId = optionalText(request,
    "baselineActivityItemId");
  const location = optionalText(request, "location");
  const clientSubmissionId = optionalSubmissionId(request);

  const actor = await requireActor(
    request,
    organizationId,
    "stopWork.record"
  );
  const reportedBy = await optionalReportedBy(request, organizationId);
  // A Foreman records only within their assigned sites; a Safety Officer
  // covers every site.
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

  const created = await db.runTransaction(async (transaction) => {
    const existing = await transaction.get(ref);
    if (existing.exists) return false;
    const now = FieldValue.serverTimestamp();
    transaction.create(ref, {
      organizationId,
      projectId: typeof site.projectId === "string" ? site.projectId : null,
      siteId,
      siteName: typeof site.name === "string" ? site.name : null,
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
      },
    });
    transaction.set(audit.ref, audit.data);
    return true;
  });

  if (created) {
    const recipients = (
      await stopWorkRecipients(organizationId, siteId)
    ).filter((uid) => uid !== actor.uid);
    await notifyAll(
      organizationId,
      recipients,
      ref.id,
      `STOP WORK — ${site.name ?? "site"}`,
      `${actor.name ?? "Someone"} stopped work: ${description}`,
      siteId
    );
  }

  return {id: ref.id, organizationId, alreadyRecorded: !created};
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

/**
 * Authorises work to resume. SAFETY OFFICER ONLY, at every severity. Every
 * blocking corrective action must be completed (independently verified),
 * and the Safety Officer must not have carried out any of that work.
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

  const event = await db.runTransaction(async (transaction) => {
    const data = await loadEvent(transaction, ref, organizationId);
    if (data.status !== "stopped") {
      throw new HttpsError(
        "failed-precondition",
        "Work has already resumed."
      );
    }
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
    await stopWorkRecipients(organizationId, event.siteId)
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
