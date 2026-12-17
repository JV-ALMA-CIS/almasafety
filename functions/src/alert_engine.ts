/**
 * UPGRADE PHASE 2 — the alert engine (spec §7): acknowledgement, the
 * acknowledgement view, escalation and category C reminders. The taxonomy
 * and grouping rule are in `alert_model.ts`; grouping and alert history
 * are written by the notification pipeline (`publishNotification`), so
 * delivery, push retries and recipient checks are exactly as before.
 *
 * ACKNOWLEDGEMENT — `acknowledgeAlert`
 *   Only the alert's own recipient acknowledges it; it records that they
 *   SAW it. It reads and writes nothing but their own notification, the
 *   alert history and the audit log. It does not control a hazard,
 *   complete or approve a corrective action, satisfy a briefing, training
 *   or video record, resume a Stop Work or clear any work — those stay
 *   with their own workflows and the people who own them.
 *
 * ACKNOWLEDGEMENT VIEW — `getAlertAcknowledgements`
 *   For one immediate (B) alert source, who was alerted, who opened it and
 *   who acknowledged it. Active Site Managers (organisation scope) and
 *   Safety Officers (oversight) of the organisation only.
 *
 * ESCALATION — `escalateAlerts`
 *   Re-alerts named roles about an alert still unacknowledged after a set
 *   time, once per step, with history. THE POLICY IS NOT DECIDED: the spec
 *   asks for escalation but sets no timings, recipients or levels, so
 *   [ESCALATION_POLICY] is empty and nothing escalates until it is filled
 *   in. The mechanism is tested with a policy supplied by the tests.
 *
 * CATEGORY C — activity-specific reminders
 *   When the Site Manager publishes (issues) a week, each assigned person
 *   gets ONE alert listing each of their activities with its PPE, hazards
 *   and controls as verified in the baseline (snapshotted on the entry —
 *   quoted, never rewritten or machine-translated). A person added to an
 *   activity of an already published week gets that activity added.
 */

import {FieldValue, getFirestore} from "firebase-admin/firestore";
import * as logger from "firebase-functions/logger";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {onDocumentUpdated, onDocumentWritten} from
  "firebase-functions/v2/firestore";
import {onSchedule} from "firebase-functions/v2/scheduler";
import {AlertKind, listMessage} from "./alert_model";
import {crewLines, isForCrew} from "./crew_text";
import {createNotification} from "./notification_callable";
import {eligibleRecipients} from "./notification_pipeline";
import {foremenAt, managersOf, safetyOfficersOf} from
  "./notification_triggers";
import {operationalScope, oversightScope} from "./permissions";
import {
  DayWeather,
  UNKNOWN_WEATHER_LINES,
  siteWeatherLines,
  stormSoon,
} from "./weather";

type Data = FirebaseFirestore.DocumentData;

const ID_RE = /^[A-Za-z0-9_-]{1,128}$/;

/**
 * The opaque refusal.
 *
 * @return {HttpsError} permission-denied.
 */
function denied(): HttpsError {
  return new HttpsError("permission-denied",
    "You do not have permission to do that.");
}

/**
 * A required plain id argument.
 *
 * @param {unknown} data the request data.
 * @param {string} field the argument.
 * @return {string} the id.
 */
function idArg(data: unknown, field: string): string {
  const value = (data as Record<string, unknown> | null)?.[field];
  if (typeof value !== "string" || !ID_RE.test(value.trim())) {
    throw new HttpsError("invalid-argument", `${field} is not a valid id.`);
  }
  return value.trim();
}

// ---------------------------------------------------------------------------
// Acknowledgement
// ---------------------------------------------------------------------------

/**
 * The recipient acknowledges their own alert: they have SEEN it. Nothing
 * else changes — see this file's header.
 */
export const acknowledgeAlert = onCall(async (request) => {
  const organizationId = idArg(request.data, "organizationId");
  const notificationId = idArg(request.data, "notificationId");
  const uid = request.auth?.uid;
  if (!uid) throw denied();
  const db = getFirestore();
  const profile = (await db.doc(`users/${uid}`).get()).data();
  if (profile?.accountStatus !== "active") throw denied();
  const ref = db.doc(
    `organizations/${organizationId}/notifications/${notificationId}`);
  const result = await db.runTransaction(async (tx) => {
    const n = (await tx.get(ref)).data();
    if (!n || n.organizationId !== organizationId) {
      throw new HttpsError("not-found", "That alert no longer exists.");
    }
    if (n.recipientUid !== uid) throw denied();
    if (!n.alert || typeof n.alert !== "object") {
      throw new HttpsError("failed-precondition",
        "This notification is not an alert.");
    }
    if (n.alert.acknowledgedAt != null) return {already: true};
    const now = FieldValue.serverTimestamp();
    tx.update(ref, {
      "alert.acknowledgedAt": now,
      "alert.open": false,
      ...(n.isRead === true ? {} : {isRead: true, readAt: now}),
    });
    tx.create(db.collection(`organizations/${organizationId}/alert_history`)
      .doc(), {
      organizationId, notificationId, recipientUid: uid,
      kind: n.alert.kind ?? null, category: n.alert.category ?? null,
      action: "acknowledged", actorUid: uid, at: now,
    });
    tx.create(db.collection("audit_logs").doc(), {
      organizationId, actorUid: uid, action: "alert.acknowledged",
      targetCollection: "notifications", targetDocId: notificationId,
      metadata: {
        kind: n.alert.kind ?? null, category: n.alert.category ?? null,
        relatedEntityType: n.relatedEntityType ?? null,
        relatedEntityId: n.relatedEntityId ?? null,
        // Seen only: never a control, approval, completion or clearance.
        meaning: "seen",
      },
      createdAt: now,
    });
    return {already: false};
  });
  return {organizationId, notificationId, ...result};
});

/** The B alert sources whose acknowledgements can be viewed. */
const ACK_VIEW_SOURCES = new Set([
  "hazard", "incident", "stopWork", "safetyAlert", "inspection",
  "preStartCheck", "dailySafetyMeeting",
]);

/**
 * Site Manager or Safety Officer: who was alerted about one immediate (B)
 * alert source, who opened it and who acknowledged it.
 */
export const getAlertAcknowledgements = onCall(async (request) => {
  const organizationId = idArg(request.data, "organizationId");
  const relatedEntityId = idArg(request.data, "relatedEntityId");
  const relatedEntityType = String(
    (request.data ?? {}).relatedEntityType ?? "");
  if (!ACK_VIEW_SOURCES.has(relatedEntityType)) {
    throw new HttpsError("invalid-argument",
      "That kind of record has no alert acknowledgements.");
  }
  const uid = request.auth?.uid;
  if (!uid) throw denied();
  const db = getFirestore();
  const [profile, membership] = await Promise.all([
    db.doc(`users/${uid}`).get(),
    db.doc(`users/${uid}/memberships/${organizationId}`).get(),
  ]);
  const m = membership.data();
  if (profile.data()?.accountStatus !== "active" ||
    !(operationalScope(m)?.kind === "organization" || oversightScope(m))) {
    throw denied();
  }
  const sent = await db.collection(
    `organizations/${organizationId}/notifications`)
    .where("relatedEntityId", "==", relatedEntityId).get();
  const alerts = sent.docs.map((d) => ({id: d.id, ...d.data()} as Data))
    .filter((n) => n.relatedEntityType === relatedEntityType &&
      n.alert && n.alert.category === "B" &&
      n.alert.kind !== "alertEscalated");
  const people = [...new Set(alerts.map((n) => String(n.recipientUid)))];
  const profiles = people.length ? await db.getAll(
    ...people.map((p) => db.doc(`users/${p}`))) : [];
  const names = new Map(profiles.map((p) =>
    [p.id, String(p.data()?.name ?? "")]));
  const millis = (v: unknown) =>
    v && typeof (v as {toMillis?: unknown}).toMillis === "function" ?
      (v as FirebaseFirestore.Timestamp).toMillis() : null;
  const recipients = alerts.map((n) => ({
    uid: n.recipientUid,
    name: names.get(String(n.recipientUid)) || "",
    alertedAt: millis(n.createdAt),
    readAt: millis(n.readAt),
    acknowledgedAt: millis(n.alert.acknowledgedAt),
  })).sort((a, b) => a.name.localeCompare(b.name));
  return {
    organizationId, relatedEntityType, relatedEntityId,
    alerted: recipients.length,
    acknowledged: recipients.filter((r) => r.acknowledgedAt !== null).length,
    recipients,
  };
});

// ---------------------------------------------------------------------------
// Escalation
// ---------------------------------------------------------------------------

/** Who an escalation step re-alerts. */
export type EscalationRole = "siteManager" | "safetyOfficer" | "siteForemen";

/** One step: after [afterMinutes] unacknowledged, alert [notify]. */
export interface EscalationStep {
  afterMinutes: number;
  notify: EscalationRole[];
}

/**
 * DECISION PENDING — the escalation policy per alert kind. The spec asks
 * for escalation but defines no timings, recipients or levels, and none
 * may be invented, so this is EMPTY: `escalateAlerts` does nothing until
 * the organisation's safety lead approves the steps.
 */
let ESCALATION_POLICY: Partial<Record<AlertKind, EscalationStep[]>> = {};

/**
 * Tests only: supplies a policy for the escalation mechanism.
 *
 * @param {object} policy the policy, or {} to clear it.
 */
export function setEscalationPolicyForTesting(
  policy: Partial<Record<AlertKind, EscalationStep[]>>
): void {
  ESCALATION_POLICY = policy;
}

/**
 * Who [roles] are for an alert at [siteId].
 *
 * @param {string} organizationId the organization.
 * @param {string | null} siteId the alert's site.
 * @param {EscalationRole[]} roles the roles.
 * @return {Promise<string[]>} their uids.
 */
async function escalationRecipients(organizationId: string,
  siteId: string | null, roles: EscalationRole[]): Promise<string[]> {
  const uids: string[] = [];
  if (roles.includes("siteManager")) {
    uids.push(...await managersOf(organizationId));
  }
  if (roles.includes("safetyOfficer")) {
    uids.push(...await safetyOfficersOf(organizationId));
  }
  if (roles.includes("siteForemen") && siteId) {
    uids.push(...await foremenAt(organizationId, siteId));
  }
  return [...new Set(uids)];
}

/**
 * Escalates [organizationId]'s unacknowledged alerts due at [now].
 *
 * @param {string} organizationId the organization.
 * @param {Date} now the current time.
 * @return {Promise<number>} escalation alerts sent.
 */
export async function escalateOrganization(
  organizationId: string, now: Date
): Promise<number> {
  const kinds = Object.keys(ESCALATION_POLICY).filter((k) =>
    (ESCALATION_POLICY[k as AlertKind] ?? []).length > 0);
  if (kinds.length === 0) return 0;
  const db = getFirestore();
  const open = await db.collection(
    `organizations/${organizationId}/notifications`)
    .where("alert.open", "==", true).get();
  let sent = 0;
  for (const doc of open.docs) {
    const n = doc.data();
    const steps = ESCALATION_POLICY[n.alert?.kind as AlertKind];
    if (!steps || steps.length === 0) continue;
    const created = n.createdAt?.toMillis?.() as number | undefined;
    if (typeof created !== "number") continue;
    const ageMinutes = (now.getTime() - created) / 60000;
    let level = Number(n.alert.escalationLevel ?? 0);
    while (level < steps.length && ageMinutes >= steps[level].afterMinutes) {
      const step = steps[level];
      level++;
      const siteId = typeof n.alert.siteId === "string" ?
        n.alert.siteId : null;
      const who = (await escalationRecipients(organizationId, siteId,
        step.notify)).filter((uid) => uid !== n.recipientUid);
      const recipientName = String((await db.doc(
        `users/${n.recipientUid}`).get()).data()?.name ?? "") ||
        "A recipient";
      for (const uid of who) {
        try {
          await createNotification({
            organizationId, recipientUid: uid, type: n.type,
            title: `Not yet acknowledged: ${String(n.title)}`.slice(0, 160),
            message: `${recipientName} has not acknowledged this alert. ` +
              "Check that they know about it.",
            relatedEntityType: n.relatedEntityType ?? undefined,
            relatedEntityId: n.relatedEntityId ?? undefined,
            id: `escalation-${doc.id}-${level}-${uid}`.slice(0, 128),
            alert: {kind: "alertEscalated", category: n.alert.category,
              siteId, escalatedFrom: doc.id},
          });
          sent++;
        } catch (e) {
          logger.error("Could not send an alert escalation", e);
        }
      }
      await doc.ref.update({"alert.escalationLevel": level});
      await db.collection(`organizations/${organizationId}/alert_history`)
        .add({organizationId, notificationId: doc.id,
          recipientUid: n.recipientUid, kind: n.alert.kind,
          category: n.alert.category, action: "escalated", level,
          escalatedTo: who, actorUid: null,
          at: FieldValue.serverTimestamp()});
    }
  }
  return sent;
}

/** Every 15 minutes: does nothing while the policy is empty. */
export const escalateAlerts = onSchedule(
  {schedule: "every 15 minutes", timeoutSeconds: 120}, async () => {
    if (Object.keys(ESCALATION_POLICY).length === 0) return;
    const orgs = await getFirestore().collection("organizations").get();
    for (const org of orgs.docs) {
      try {
        await escalateOrganization(org.id, new Date());
      } catch (e) {
        logger.error("Alert escalation failed", {org: org.id, error: e});
      }
    }
  });

// ---------------------------------------------------------------------------
// Category C — activity-specific reminders
// ---------------------------------------------------------------------------

/**
 * One activity's reminder line: its requirements as verified, quoted.
 *
 * @param {Data} entry the schedule entry.
 * @return {string} the line.
 */
export function activityReminderLine(entry: Data): string {
  const req = (entry.requirements ?? {}) as Data;
  const text = (xs: unknown) => (Array.isArray(xs) ? xs : [])
    .map((x) => typeof x === "string" ? x : String(x?.description ?? ""))
    .map((s) => s.trim()).filter(Boolean);
  const ppe = text(req.ppe);
  const ppeSet = new Set(ppe);
  const hazards = text(req.hazards);
  const controls = text(req.controls).filter((c) => !ppeSet.has(c));
  const parts = [
    ...(ppe.length ? [`PPE: ${ppe.join(", ")}`] : []),
    ...(hazards.length ? [`Hazards: ${hazards.join("; ")}`] : []),
    ...(controls.length ? [`Controls: ${controls.join("; ")}`] : []),
  ];
  const subs = text(entry.subActivities);
  const name = (String(entry.activityName ?? "") || "Activity") +
    (subs.length ? ` (${subs.join(", ")})` : "");
  return parts.length ? `${name} — ${parts.join(" · ")}` : name;
}

/** A plan line may hold several sentences: each gets its own line. */
const SENTENCE_END = /(?<=[.!?])\s+(?=[A-Z])/;

/**
 * One activity's reminder as the crew reads it: what to wear, what to watch
 * out for and what to do, one point per line, quoted from the plan. The
 * plan's own paperwork is left out (crew_text.ts).
 *
 * @param {Data} entry the schedule entry.
 * @return {string} the text.
 */
export function activityReminderText(entry: Data): string {
  const req = (entry.requirements ?? {}) as Data;
  const lines = (xs: unknown) => crewLines((Array.isArray(xs) ? xs : [])
    .map((x) => typeof x === "string" ? x : String(x?.description ?? "")));
  const ppe = lines(req.ppe);
  const worn = new Set(ppe);
  const section = (title: string, points: string[]) => points.length ?
    [`${title}:\n${points.map((p) => `• ${p}`).join("\n")}`] : [];
  const subs = (Array.isArray(entry.subActivities) ?
    entry.subActivities : []).map(String).filter(Boolean);
  return [
    ...section("Work", subs),
    ...section("Wear", ppe.flatMap((p) => p.split(SENTENCE_END))),
    ...section("Watch out for", lines(req.hazards)),
    ...section("Do this", lines(req.controls).filter((c) => !worn.has(c))),
    "If anything is unsafe, stop and tell your Foreman.",
  ].join("\n\n");
}

/**
 * Sends the category C reminders of a published week: each assigned
 * person gets one grouped alert of their activities.
 *
 * @param {string} organizationId the organization.
 * @param {string} scheduleId the week.
 * @param {object} [only] limit to these people on this entry.
 * @param {string} only.entryId the entry.
 * @param {string[]} only.people the people added to it.
 * @return {Promise<number>} reminders sent.
 */
export async function sendActivityReminders(
  organizationId: string, scheduleId: string,
  only?: {entryId: string; people: string[]},
): Promise<number> {
  const db = getFirestore();
  const weekRef = db.doc(
    `organizations/${organizationId}/work_schedules/${scheduleId}`);
  const week = (await weekRef.get()).data();
  if (week?.status !== "issued") return 0;
  const entries = only ?
    [await weekRef.collection("entries").doc(only.entryId).get()] :
    (await weekRef.collection("entries")
      .where("status", "==", "scheduled").get()).docs;
  const site = typeof week.siteId === "string" ? week.siteId : null;
  let sent = 0;
  for (const doc of entries) {
    const entry = doc.data();
    if (!entry || entry.status !== "scheduled") continue;
    const assigned = [entry.foremanUid, ...(entry.crewUids ?? [])]
      .filter((u): u is string => typeof u === "string" && u.length > 0);
    const people = only ?
      assigned.filter((u) => only.people.includes(u)) : assigned;
    if (people.length === 0) continue;
    const recipients = await eligibleRecipients(organizationId, people);
    const body = activityReminderText(entry);
    const urgent = entry.urgent === true;
    const name = String(entry.activityName ?? "");
    for (const uid of recipients) {
      try {
        await createNotification({
          organizationId, recipientUid: uid, type: "riskAssessment",
          title: (urgent ? `URGENT work: ${name}` :
            `Safety reminder: ${name}`).slice(0, 140),
          message: urgent ?
            `Days: ${(entry.days ?? []).join(", ")}\n\n${body}` : body,
          relatedEntityType: "workSchedule",
          relatedEntityId: scheduleId,
          id: (`${urgent ? "urgent-work" : "activity-reminder"}-` +
            `${scheduleId}-${doc.id}-${uid}`)
            .replace(/[^A-Za-z0-9_-]/g, "_").slice(0, 128),
          alert: urgent ? {kind: "urgentWork", siteId: site} : {
            kind: "activityReminder", siteId: site,
            group: {
              key: `activityReminder:${scheduleId}`,
              item: {key: doc.id, label: name || "Activity"},
              title: (count) => count === 1 ?
                `Safety reminder: ${String(entry.activityName ?? "")}` :
                `${count} activity safety reminders this week`,
              // Several activities: the crew briefing of each has the
              // detail, so this stays short enough to read.
              message: (labels) => `${listMessage(labels, 8)}\n\n` +
                "Read the crew briefing for each one before you start.",
            }},
        });
        sent++;
      } catch (e) {
        logger.error("Could not send an activity reminder", e);
      }
    }
  }
  return sent;
}

/** A week was published: remind each assigned person of their activities. */
export const onWeekPublishedSendActivityReminders = onDocumentUpdated(
  "organizations/{orgId}/work_schedules/{scheduleId}", async (event) => {
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    if (after?.status !== "issued" || before?.status === "issued") return;
    await sendActivityReminders(event.params.orgId, event.params.scheduleId);
  });

/**
 * Someone was added to an activity of an already published week: remind
 * them (only them) of it. When the activity becomes urgent, tell everyone
 * on it.
 */
export const onPublishedEntryAssignmentChanged = onDocumentWritten(
  "organizations/{orgId}/work_schedules/{scheduleId}/entries/{entryId}",
  async (event) => {
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    if (!after || after.status !== "scheduled") return;
    const people = (d: Data | undefined) => new Set(
      [d?.foremanUid, ...(d?.crewUids ?? [])]
        .filter((u): u is string => typeof u === "string"));
    const was = people(before);
    const nowUrgent = after.urgent === true && before?.urgent !== true;
    const added = [...people(after)].filter((u) =>
      nowUrgent || !was.has(u));
    if (added.length === 0) return;
    await sendActivityReminders(event.params.orgId, event.params.scheduleId,
      {entryId: event.params.entryId, people: added});
  });

/**
 * A Safety Officer sends a safety alert NOW (category B): e.g. a
 * harness reminder because today's work is scaffolding. Recipients
 * default to the site's Foremen and crew (active, assigned to the
 * site); named recipients must be active members assigned to the
 * site. The sender is recorded in the audit log; the alert is
 * acknowledged ("seen") by each recipient like any other alert.
 */
export const sendSafetyAlert = onCall(async (request) => {
  const organizationId = idArg(request.data, "organizationId");
  const siteId = idArg(request.data, "siteId");
  const uid = request.auth?.uid;
  if (!uid) throw denied();
  const title = String(request.data?.title ?? "").trim();
  const message = String(request.data?.message ?? "").trim();
  if (!title || title.length > 140 || !message || message.length > 2000) {
    throw new HttpsError("invalid-argument",
      "A safety alert needs a title and a message.");
  }
  const db = getFirestore();
  const [profile, membership] = await Promise.all([
    db.doc(`users/${uid}`).get(),
    db.doc(`users/${uid}/memberships/${organizationId}`).get(),
  ]);
  const m = membership.data();
  if (profile.data()?.accountStatus !== "active" ||
    !oversightScope(m)) throw denied();
  let recipients: string[];
  const named = (request.data as Data | undefined)?.recipientUids;
  if (Array.isArray(named) && named.length > 0) {
    if (named.length > 200 || named.some((u) => typeof u !== "string" ||
      !ID_RE.test(u))) {
      throw new HttpsError("invalid-argument",
        "recipientUids is not a valid list.");
    }
    recipients = await eligibleRecipients(organizationId, named as string[]);
    const siteOk = await Promise.all(recipients.map(async (r) => {
      const rm = (await db.doc(
        `users/${r}/memberships/${organizationId}`).get()).data();
      return rm?.status === "active" && Array.isArray(rm.siteIds) &&
        rm.siteIds.includes(siteId);
    }));
    recipients = recipients.filter((_, i) => siteOk[i]);
  } else {
    recipients = await eligibleRecipients(organizationId, [
      ...(await foremenAt(organizationId, siteId)),
      // The site's crew: active workers assigned to the site.
      ...(await siteCrewUids(organizationId, siteId)),
    ]);
  }
  let sent = 0;
  for (const recipient of recipients) {
    if (recipient === uid) continue;
    try {
      await createNotification({
        organizationId, recipientUid: recipient, type: "safetyAlert",
        title, message,
        relatedEntityType: "safetyAlert", relatedEntityId: siteId,
        alert: {kind: "safetyAlert", siteId},
      });
      sent++;
    } catch (e) {
      logger.error("Could not send a Safety Officer alert", e);
    }
  }
  await db.collection("audit_logs").add({
    organizationId, actorUid: uid, action: "alert.sentByOfficer",
    targetCollection: "notifications", targetDocId: siteId,
    metadata: {siteId, recipients: sent, title},
    createdAt: FieldValue.serverTimestamp(),
  });
  return {organizationId, siteId, sent};
});

/**
 * Active crew (workers, incl. subcontractor safety officers acting
 * as crew) of [organizationId] assigned to [siteId].
 *
 * @param {string} organizationId the organization.
 * @param {string} siteId the site.
 * @return {Promise<string[]>} their uids.
 */
async function siteCrewUids(
  organizationId: string, siteId: string): Promise<string[]> {
  const memberships = await getFirestore()
    .collectionGroup("memberships")
    .where("organizationId", "==", organizationId).get();
  const uids = memberships.docs
    .filter((doc) => {
      const data = doc.data();
      return data.status === "active" && data.role === "worker" &&
        Array.isArray(data.siteIds) && data.siteIds.includes(siteId);
    })
    .map((doc) => doc.ref.parent.parent?.id)
    .filter((u): u is string => typeof u === "string");
  return eligibleRecipients(organizationId, uids);
}

/**
 * Work at height in today's text (an activity name, or one of its
 * verified PPE/hazard/control lines): scaffolding, roofing, ladders,
 * facades and the like. This is risk-triggered alerting only — the
 * wording never changes the underlying requirements reminders.
 */
const HEIGHT_RISK = /scaffold|roof|height|ladder|facade|cladding|demolition/i;

/**
 * Work that puts other people on site at risk — renovation, demolition,
 * roofing or scaffolding on an occupied or visited site — prompting
 * the Safety Officer to check occupants and visitors.
 */
const OCCUPANCY_RISK =
  /renovation|refurb|demolition|scaffold|roof|fit.?out|alteration/i;

/**
 * Short general reminders by kind of work. They only prompt: the plan's
 * own hazards and controls are in the crew briefing.
 */
const WORK_TIPS: ReadonlyArray<[RegExp, string]> = [
  [HEIGHT_RISK, "Height: check your harness and clip on before you climb."],
  [/excavat|trench|digging/i,
    "Digging: never enter a trench that is not supported."],
  [/electric|wiring|cable/i,
    "Electricity: treat every cable as live until it is isolated and tested."],
  [/\bcrane|hoist|lifting/i, "Lifting: never stand under a load."],
  [/weld|hot work|grinding/i,
    "Hot work: keep a fire extinguisher next to you."],
  [/paint|solvent|cement|chemical|dust|fumes/i,
    "Dust and chemicals: wear the mask and gloves given for the job."],
];

/** The most PPE items and work tips one reminder lists. */
const MAX_REMINDER_PPE = 8;
const MAX_REMINDER_TIPS = 4;

/**
 * One person's short safety reminder for a day: what they are doing, what
 * to wear (the plan's PPE, quoted), a tip per kind of work, and the weather.
 *
 * @param {Data[]} entries the person's activities that day.
 * @param {string[]} weather the day's weather lines.
 * @param {string} slot morning (today's work) or evening (tomorrow's).
 * @return {object} the title and message.
 */
export function dailyReminder(
  entries: Data[], weather: readonly string[] = UNKNOWN_WEATHER_LINES,
  slot: "morning" | "evening" = "morning",
): {title: string; message: string} {
  const name = (e: Data) => String(e.activityName ?? "") || "Activity";
  const urgent = entries.some((e) => e.urgent === true);
  const ppe = new Map<string, string>();
  for (const e of entries) {
    for (const item of Array.isArray(e.requirements?.ppe) ?
      e.requirements.ppe : []) {
      const label = String(typeof item === "string" ? item :
        item?.description ?? "").trim();
      if (isForCrew(label) && !ppe.has(label.toLowerCase())) {
        ppe.set(label.toLowerCase(), label);
      }
    }
  }
  const all = entries.map(activityReminderLine).join("\n");
  const tips = WORK_TIPS.filter(([work]) => work.test(all))
    .map(([, tip]) => tip).slice(0, MAX_REMINDER_TIPS);
  const work = entries.map((e) =>
    `${name(e)}${e.urgent === true ? " (urgent)" : ""}`);
  return {
    title: ((slot === "evening" ?
      `${urgent ? "URGENT work tomorrow" : "Get ready for tomorrow"}: ` :
      `${urgent ? "URGENT work today" : "Stay safe today"}: `) +
      (entries.length === 1 ? name(entries[0]) :
        `${entries.length} activities`)).slice(0, 140),
    message: [
      ...(entries.length > 1 ? [`${slot === "evening" ?
        "Tomorrow" : "Today"}: ${work.join(", ")}`] : []),
      ...(ppe.size > 0 ? [`Wear: ${[...ppe.values()]
        .slice(0, MAX_REMINDER_PPE).join(", ")}`] : []),
      ...tips,
      ...weather,
      ...(slot === "evening" ? ["If you are sick or hurt, tell your " +
        "Foreman and go to a clinic. Do not come to work unwell."] : []),
      "If anything is unsafe, stop and tell your Foreman.",
      ...(entries.some((e) => e.kind !== "manual") ?
        ["Read your crew briefing before you start."] : []),
    ].join("\n").slice(0, 2000),
  };
}

/**
 * Sends each person on a day's activities their one reminder.
 *
 * @param {string} organizationId the organization.
 * @param {string | null} siteId the site.
 * @param {string} scheduleId the week's id.
 * @param {string} day yyyy-MM-dd, the day of the work.
 * @param {Data[]} entries that day's activities.
 * @param {string[]} weather the day's weather lines.
 * @param {string} slot morning or evening.
 */
async function sendDailyReminders(
  organizationId: string, siteId: string | null, scheduleId: string,
  day: string, entries: Data[], weather: readonly string[],
  slot: "morning" | "evening",
): Promise<void> {
  const byPerson = new Map<string, Data[]>();
  for (const entry of entries) {
    for (const uid of new Set([entry.foremanUid, ...(entry.crewUids ?? [])])) {
      if (typeof uid !== "string" || !uid) continue;
      byPerson.set(uid, [...(byPerson.get(uid) ?? []), entry]);
    }
  }
  if (byPerson.size === 0) return;
  for (const uid of await eligibleRecipients(organizationId,
    [...byPerson.keys()])) {
    try {
      await createNotification({
        organizationId, recipientUid: uid, type: "safetyAlert",
        ...dailyReminder(byPerson.get(uid) ?? [], weather, slot),
        relatedEntityType: "workSchedule",
        relatedEntityId: scheduleId,
        id: `daily-safety-${scheduleId}-${day}-${slot}-${uid}`
          .replace(/[^A-Za-z0-9_-]/g, "_").slice(0, 128),
        alert: {kind: "activityReminder", siteId},
      });
    } catch (e) {
      logger.error("Could not send a daily safety reminder", e);
    }
  }
}

/**
 * Daily reminders for the scheduled activities of TODAY (07:00 run) or
 * TOMORROW (19:00 run): each assigned person
 * gets ONE short safety reminder ([dailyReminder]; the crew briefing has the
 * detail), and the organisation's Safety Officers get one digest per site
 * listing the day's activities — with an occupants/visitors/access-controls
 * prompt only when the work is renovation-, demolition- or height-type
 * work. One notification id per person, week, day and run, so a re-run of the
 * same run never double-sends.
 *
 * @param {Date} now the instant to take "today" (Africa/Nairobi) from.
 * @param {string} slot morning or evening.
 */
export async function runDailyActivityReminders(
  now: Date, slot: "morning" | "evening" = "morning",
): Promise<void> {
  const db = getFirestore();
  const evening = slot === "evening";
  const day = new Date(now.getTime() + (evening ? 86400000 : 0))
    .toLocaleDateString("en-CA", {timeZone: "Africa/Nairobi"});
  const weather = new Map<string, Promise<DayWeather | null>>();
  const orgs = await db.collection("organizations").get();
  for (const orgDoc of orgs.docs) {
    const organizationId = orgDoc.id;
    try {
      const weeks = await db.collection(
        `organizations/${organizationId}/work_schedules`)
        .where("status", "==", "issued").get();
      const officers = await safetyOfficersOf(organizationId);
      for (const weekDoc of weeks.docs) {
        const week = weekDoc.data();
        const siteId = typeof week.siteId === "string" ?
          week.siteId : null;
        const entries = await weekDoc.ref.collection("entries")
          .where("status", "==", "scheduled").get();
        const todays = entries.docs.filter((d) => {
          const days = d.data().days;
          return Array.isArray(days) && days.includes(day);
        });
        if (todays.length === 0) continue;
        const site = siteId ? (await db.doc(
          `organizations/${organizationId}/sites/${siteId}`).get()).data() :
          null;
        await sendDailyReminders(organizationId, siteId, weekDoc.id, day,
          todays.map((d) => d.data()),
          await siteWeatherLines(site?.location, day, weather,
            evening ? "Tomorrow" : "Today"), slot);
        const lines = todays.map((d) => activityReminderLine(d.data()));
        const todayText = lines.join("\n");
        if (siteId && officers.length > 0) {
          const message = [
            ...todays.map((d) => `• ${String(d.data().activityName ?? "") ||
              "Activity"}`),
            ...(OCCUPANCY_RISK.test(todayText) ?
              ["Reminder: check occupants, visitors, access controls " +
              "and welfare facilities for " +
              `${evening ? "tomorrow" : "today"}'s work.`] : []),
          ].join("\n");
          for (const officer of officers) {
            try {
              await createNotification({
                organizationId, recipientUid: officer,
                type: "safetyAlert",
                title: `${evening ? "Tomorrow" : "Today"} on site: ` +
                  `${todays.length} ` +
                  (todays.length === 1 ? "activity" : "activities"),
                message: message.slice(0, 2000),
                relatedEntityType: "workSchedule",
                relatedEntityId: weekDoc.id,
                id: `daily-officer-${weekDoc.id}-${day}-${slot}-${officer}`
                  .replace(/[^A-Za-z0-9_-]/g, "_").slice(0, 128),
                alert: {kind: "activityReminder", siteId},
              });
            } catch (e) {
              logger.error("Could not send the daily officer reminder", e);
            }
          }
        }
      }
    } catch (e) {
      logger.error("Daily activity reminders failed", e);
    }
  }
}

/** The 07:00 and 19:00 Nairobi runs — see [runDailyActivityReminders]. */
export const sendDailyActivityReminders = onSchedule(
  {schedule: "0 7,19 * * *", timeZone: "Africa/Nairobi"},
  async () => {
    const now = new Date();
    const hour = new Date(now.getTime() + 3 * 3600000).getUTCHours();
    await runDailyActivityReminders(now, hour < 12 ? "morning" : "evening");
  });

/**
 * STORM WATCH: warns the people at work today when hail or a likely
 * thunderstorm is forecast for their site's town in the next three hours.
 * One warning per site and half day, so a long wet day does not repeat it.
 * It is advice: only a person on site stops work or raises an emergency.
 *
 * @param {Date} now the time of the check.
 */
export async function runStormWatch(now: Date): Promise<void> {
  const db = getFirestore();
  const local = new Date(now.getTime() + 3 * 3600000).toISOString();
  const day = local.slice(0, 10);
  const half = Number(local.slice(11, 13)) < 12 ? "am" : "pm";
  const cache = new Map<string, Promise<boolean>>();
  for (const org of (await db.collection("organizations").get()).docs) {
    const organizationId = org.id;
    try {
      const weeks = await db.collection(
        `organizations/${organizationId}/work_schedules`)
        .where("status", "==", "issued").get();
      const bySite = new Map<string, Set<string>>();
      for (const week of weeks.docs) {
        const siteId: unknown = week.data().siteId;
        if (typeof siteId !== "string" || !siteId) continue;
        const entries = await week.ref.collection("entries")
          .where("status", "==", "scheduled").get();
        for (const entry of entries.docs) {
          const days: unknown = entry.data().days;
          if (!Array.isArray(days) || !days.includes(day)) continue;
          const people = bySite.get(siteId) ?? new Set<string>();
          const {foremanUid, crewUids} = entry.data();
          for (const uid of [foremanUid, ...(crewUids ?? [])]) {
            if (typeof uid === "string" && uid) people.add(uid);
          }
          bySite.set(siteId, people);
        }
      }
      for (const [siteId, people] of bySite) {
        const site = (await db.doc(
          `organizations/${organizationId}/sites/${siteId}`).get()).data();
        if (!await stormSoon(site?.location, cache)) continue;
        const recipients = await eligibleRecipients(organizationId,
          [...people, ...await safetyOfficersOf(organizationId)]);
        const results = await Promise.allSettled(recipients.map((uid) =>
          createNotification({
            organizationId, recipientUid: uid, type: "safetyAlert",
            title: "Storm may be coming / Dhoruba inaweza kuja - " +
              `${site?.name ?? "your site"}`.slice(0, 80),
            message: "Get ready to come down from heights and stop lifting. " +
              "Tie down loose materials. If you see lightning or hail, take " +
              "shelter in a strong building.\n" +
              "Jitayarishe kushuka kutoka juu na kuacha kuinua mizigo. " +
              "Funga vifaa vilivyolegea. Ukiona radi au mvua ya mawe, " +
              "jikinge ndani ya jengo imara.\n" +
              "Weather: Google Maps.",
            relatedEntityType: "safetyAlert", relatedEntityId: siteId,
            id: `storm-${siteId}-${day}-${half}-${uid}`
              .replace(/[^A-Za-z0-9_-]/g, "_").slice(0, 128),
            urgent: true,
            alert: {kind: "safetyAlert", siteId},
          })));
        const failed = results.filter((r) => r.status === "rejected").length;
        if (failed > 0) {
          logger.error("Storm warnings failed", {organizationId, siteId,
            failed});
        }
      }
    } catch (e) {
      logger.error(`The storm watch failed for ${organizationId}`, e);
    }
  }
}

/** Every hour of the working day, 06:00 to 17:00 — see [runStormWatch]. */
export const watchForStorms = onSchedule(
  {schedule: "0 6-17 * * *", timeZone: "Africa/Nairobi"},
  () => runStormWatch(new Date()));
