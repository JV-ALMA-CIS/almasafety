/**
 * IN-APP NOTIFICATIONS for the events someone has to act on, sent by
 * watching the records themselves (Firestore triggers) rather than from
 * inside each callable — so the callables stay as they are, and a failure
 * here can never stop the action that caused it.
 *
 * Instant:
 * - a corrective action assigned to you → the assignee;
 * - evidence submitted for review → whoever assigned it;
 * - your corrective action approved or sent back → the assignee;
 * - a hazard / near-miss reported → Site Managers/Admins and the site's
 *   Foremen;
 * - an incident reported → Site Managers/Admins and the site's Foremen
 *   (set its reporting level);
 * - an inspection submitted → Site Managers and Safety Officers (not the
 *   inspector);
 * - a new AHA draft → the other Site Managers/Admins (to accept);
 * - a Safety Alert raised → everyone at its site (Workers, Foremen) and
 *   every Site Manager/Admin.
 *
 * Daily at 06:00 (Nairobi) — `sendDailyReminders`, for corrective-action
 * and incident-reporting reminders. Safety learning reminders run separately
 * at 07:00 and 19:00 through `sendBriefingReminders`.
 * - a corrective action due tomorrow or overdue → the assignee;
 * - an incident reporting step overdue → Site Managers/Admins.
 *
 * Nobody is notified about their own action. The handlers are exported
 * separately from the triggers so they can be tested directly.
 */

import {Timestamp, getFirestore} from "firebase-admin/firestore";
import {onDocumentCreated, onDocumentUpdated} from
  "firebase-functions/v2/firestore";
import {onSchedule} from "firebase-functions/v2/scheduler";
import * as logger from "firebase-functions/logger";
import {NotificationType, createNotification} from "./notification_callable";
import {AlertSpec} from "./alert_model";
import {eligibleRecipients, withActiveAccounts} from
  "./notification_pipeline";
import {openAdvisoryNotes} from "./safety_plan_callable";
import {notifyManagersPackageReady} from
  "./safety_plan_handover_notifications";

type Data = FirebaseFirestore.DocumentData;

/**
 * Active Site Managers of [organizationId] whose user account is also
 * active (P2a, Q9). The system-only Admin receives no operational safety
 * notification.
 *
 * @param {string} organizationId the organization.
 * @return {Promise<string[]>} their uids.
 */
export async function managersOf(organizationId: string): Promise<string[]> {
  const memberships = await getFirestore()
    .collectionGroup("memberships")
    .where("organizationId", "==", organizationId)
    .get();
  return withActiveAccounts(memberships.docs
    .filter((doc) => {
      const data = doc.data();
      return data.status === "active" &&
        data.role === "siteManager";
    })
    .map((doc) => doc.ref.parent.parent?.id)
    .filter((uid): uid is string => typeof uid === "string"));
}

/**
 * Active organization-wide Safety Officers.
 * @param {string} organizationId the organization.
 * @return {Promise<string[]>} their uids.
 */
export async function safetyOfficersOf(
  organizationId: string
): Promise<string[]> {
  const memberships = await getFirestore()
    .collectionGroup("memberships")
    .where("organizationId", "==", organizationId)
    .get();
  return withActiveAccounts(memberships.docs
    .filter((doc) => doc.data().status === "active" &&
      doc.data().role === "safetyOfficer")
    .map((doc) => doc.ref.parent.parent?.id)
    .filter((uid): uid is string => typeof uid === "string"));
}

/**
 * Active members of [organizationId] with one of [roles] who are assigned
 * to [siteId] and whose user account is active (P2a, Q9).
 *
 * @param {string} organizationId the organization.
 * @param {string} siteId the site.
 * @param {string[]} roles the roles to include.
 * @return {Promise<string[]>} their uids.
 */
async function siteMembersAt(
  organizationId: string,
  siteId: string,
  roles: string[]
): Promise<string[]> {
  const memberships = await getFirestore()
    .collectionGroup("memberships")
    .where("organizationId", "==", organizationId)
    .get();
  return withActiveAccounts(memberships.docs
    .filter((doc) => {
      const data = doc.data();
      return data.status === "active" && roles.includes(data.role) &&
        Array.isArray(data.siteIds) && data.siteIds.includes(siteId);
    })
    .map((doc) => doc.ref.parent.parent?.id)
    .filter((uid): uid is string => typeof uid === "string"));
}

/**
 * Active Foremen of [organizationId] assigned to [siteId].
 *
 * @param {string} organizationId the organization.
 * @param {string} siteId the site.
 * @return {Promise<string[]>} their uids.
 */
export async function foremenAt(
  organizationId: string,
  siteId: string
): Promise<string[]> {
  return siteMembersAt(organizationId, siteId, ["foreman"]);
}

/**
 * Sends one notification to each of [recipients] (duplicates and
 * [exclude] — the person who caused it — left out). P2a (Q9): only
 * recipients with an active, non-Admin membership in the organisation and
 * an active account ([eligibleRecipients]) — this also covers recipients a
 * record names directly (corrective-action assignee/assigner, reminders).
 * Never throws: a notification problem is logged, not passed on.
 *
 * @param {string[]} recipients who to notify.
 * @param {string | null | undefined} exclude who not to notify.
 * @param {object} message the notification.
 * @return {Promise<number>} how many were sent.
 */
export async function notify(
  recipients: string[],
  exclude: string | null | undefined,
  message: {
    organizationId: string;
    type: NotificationType;
    title: string;
    message: string;
    relatedEntityType: string;
    relatedEntityId: string;
    route?: string;
    idPrefix?: string;
    urgent?: boolean;
    /** UPGRADE PHASE 2: the alert category A–D, when this is an alert. */
    alert?: AlertSpec;
  }
): Promise<number> {
  let uids: string[];
  try {
    uids = await eligibleRecipients(message.organizationId,
      [...new Set(recipients)].filter((uid) => uid && uid !== exclude));
  } catch (e) {
    logger.error("Could not check notification recipients", e);
    return 0;
  }
  let sent = 0;
  for (const recipientUid of uids) {
    try {
      await createNotification({
        organizationId: message.organizationId,
        recipientUid,
        type: message.type,
        title: message.title,
        message: message.message,
        relatedEntityType: message.relatedEntityType,
        relatedEntityId: message.relatedEntityId,
        route: message.route,
        id: message.idPrefix ?
          `${message.idPrefix}-${recipientUid}` :
          undefined,
        urgent: message.urgent,
        alert: message.alert,
      });
      sent++;
    } catch (e) {
      logger.error("Could not send a notification", e);
    }
  }
  return sent;
}

/**
 * [value] (a Firestore Timestamp or Date) as a Date, or null.
 *
 * @param {unknown} value the value.
 * @return {Date | null} the date.
 */
function asDate(value: unknown): Date | null {
  if (value instanceof Timestamp) return value.toDate();
  if (value instanceof Date) return value;
  return null;
}

/**
 * "Fri 16 Oct" for [date] in Nairobi time.
 *
 * @param {Date} date the date.
 * @return {string} the label.
 */
function dayLabel(date: Date): string {
  return date.toLocaleDateString("en-GB", {
    weekday: "short",
    day: "numeric",
    month: "short",
    timeZone: "Africa/Nairobi",
  });
}

/**
 * The site's name, or "a site".
 *
 * @param {string} organizationId the organization.
 * @param {string} siteId the site.
 * @return {Promise<string>} its name.
 */
async function siteName(
  organizationId: string,
  siteId: string
): Promise<string> {
  const site = (
    await getFirestore().doc(`organizations/${organizationId}/sites/${siteId}`)
      .get()
  ).data();
  return typeof site?.name === "string" ? site.name : "a site";
}

/**
 * The person's name from their profile, or null.
 *
 * @param {unknown} uid the person.
 * @return {Promise<string | null>} their name.
 */
async function nameOf(uid: unknown): Promise<string | null> {
  if (typeof uid !== "string" || !uid) return null;
  const name = (await getFirestore().doc(`users/${uid}`).get()).data()?.name;
  return typeof name === "string" && name.trim() ? name.trim() : null;
}

/**
 * [text] as a message from [from] — "Jane Doe: Loose scaffold board" — the
 * way a messaging app shows who wrote what; just [text] when [from] is not
 * known.
 *
 * @param {string | null} sender who it is from.
 * @param {string} text what they wrote.
 * @return {string} the message line.
 */
function from(sender: string | null, text: string): string {
  return sender ? `${sender}: ${text}` : text;
}

// ---------------------------------------------------------------------------
// Handlers (exported for tests)
// ---------------------------------------------------------------------------

/**
 * A corrective action was created or changed.
 *
 * @param {string} organizationId the organization.
 * @param {string} actionId the corrective action.
 * @param {Data | undefined} before its data before (undefined = created).
 * @param {Data} after its data now.
 * @return {Promise<number>} notifications sent.
 */
export async function correctiveActionChanged(
  organizationId: string,
  actionId: string,
  before: Data | undefined,
  after: Data
): Promise<number> {
  const base = {
    organizationId,
    type: "correctiveAction" as const,
    relatedEntityType: "correctiveAction",
    relatedEntityId: actionId,
  };
  const title = String(after.title ?? "Corrective action");
  if (!before) {
    const due = asDate(after.dueDate);
    return notify([after.assignedTo], after.assignedBy, {
      ...base,
      title: "New corrective action for you",
      message: from(
        typeof after.assignedByName === "string" ? after.assignedByName : null,
        `${title}${due ? ` — due ${dayLabel(due)}` : ""}.`
      ),
    });
  }
  if (before.status === after.status) return 0;
  if (after.status === "submittedForReview") {
    return notify([after.assignedBy], after.assignedTo, {
      ...base,
      title: "Evidence submitted for your review",
      message:
        `${after.assignedToName ?? "The assignee"} finished "${title}". ` +
        "Check the evidence and approve it or send it back.",
    });
  }
  if (after.status === "completed") {
    return notify([after.assignedTo], after.completedBy, {
      ...base,
      title: "Corrective action approved",
      message: `"${title}" was checked and closed. Thank you.`,
    });
  }
  if (
    before.status === "submittedForReview" &&
    (after.status === "open" || after.status === "inProgress")
  ) {
    return notify([after.assignedTo], null, {
      ...base,
      title: "Corrective action sent back",
      message: `"${title}" needs more work` +
        (after.reviewFeedback ? `: ${after.reviewFeedback}` : "."),
    });
  }
  return 0;
}

/**
 * Whether [uid] is an active Safety Officer of [organizationId].
 *
 * @param {string} organizationId the organization.
 * @param {unknown} uid the person.
 * @return {Promise<boolean>} true for a Safety Officer.
 */
async function isSafetyOfficer(
  organizationId: string,
  uid: unknown
): Promise<boolean> {
  if (typeof uid !== "string" || !uid) return false;
  const membership = (await getFirestore()
    .doc(`users/${uid}/memberships/${organizationId}`).get()).data();
  return membership?.status === "active" &&
    membership.role === "safetyOfficer";
}

/**
 * A hazard or near-miss was reported. One a Safety Officer reports directly
 * also goes to the site's Workers; an inspection deficiency does not (one
 * inspection can raise many).
 *
 * @param {string} organizationId the organization.
 * @param {string} hazardId the hazard.
 * @param {Data} hazard its data.
 * @return {Promise<number>} notifications sent.
 */
export async function hazardReported(
  organizationId: string,
  hazardId: string,
  hazard: Data
): Promise<number> {
  const siteId = String(hazard.siteId ?? "");
  const where = await siteName(organizationId, siteId);
  const nearMiss = hazard.kind === "nearMiss";
  const fromInspection = typeof hazard.inspectionId === "string";
  const alertCrew = !fromInspection &&
    await isSafetyOfficer(organizationId, hazard.reportedByUid);
  return notify(
    [...new Set([
      ...await managersOf(organizationId),
      ...await safetyOfficersOf(organizationId),
      ...await siteMembersAt(organizationId, siteId,
        alertCrew ? ["foreman", "worker"] : ["foreman"]),
    ])],
    hazard.reportedByUid,
    {
      organizationId,
      type: "hazard",
      relatedEntityType: "hazard",
      relatedEntityId: hazardId,
      alert: {kind: "hazardReported", siteId: siteId || null,
        projectId: typeof hazard.projectId === "string" ?
          hazard.projectId : null},
      title: fromInspection ?
        `Inspection deficiency at ${where}` :
        nearMiss ? `Near-miss reported at ${where}` :
          `Hazard reported at ${where}`,
      message: from(
        await nameOf(hazard.reportedByUid),
        String(hazard.description ?? "").slice(0, 200)
      ),
    }
  );
}

/**
 * An incident was reported. When a Safety Officer reports it, the site's
 * Workers get a plain safety alert: that something happened, never the
 * description or who was hurt (Workers cannot read incident records).
 *
 * @param {string} organizationId the organization.
 * @param {string} incidentId the incident.
 * @param {Data} incident its data.
 * @return {Promise<number>} notifications sent.
 */
export async function incidentReported(
  organizationId: string,
  incidentId: string,
  incident: Data
): Promise<number> {
  const siteId = String(incident.siteId ?? "");
  const where = await siteName(organizationId, siteId);
  const projectId = typeof incident.projectId === "string" ?
    incident.projectId : null;
  let crewSent = 0;
  if (await isSafetyOfficer(organizationId, incident.reportedByUid)) {
    crewSent = await notify(
      await siteMembersAt(organizationId, siteId, ["worker"]),
      incident.reportedByUid,
      {
        organizationId,
        type: "safetyAlert",
        relatedEntityType: "safetyAlert",
        relatedEntityId: incidentId,
        urgent: true,
        alert: {kind: "safetyAlert", siteId: siteId || null, projectId},
        title: `SAFETY ALERT at ${where}`,
        message: "The Safety Officer has reported an incident at your site. " +
          "Take care, and follow your Foreman's instructions before you " +
          "continue work.",
      }
    );
  }
  return crewSent + await notify(
    [...new Set([
      ...await managersOf(organizationId),
      ...await safetyOfficersOf(organizationId),
      ...await foremenAt(organizationId, siteId),
    ])],
    incident.reportedByUid,
    {
      organizationId,
      type: "incident",
      relatedEntityType: "incident",
      relatedEntityId: incidentId,
      urgent: true,
      alert: {kind: "incidentReported", siteId: siteId || null, projectId},
      title: `INCIDENT reported at ${where}`,
      message: from(
        await nameOf(incident.reportedByUid),
        `${String(incident.description ?? "").slice(0, 160)} — tell the ` +
          "COR now and set the reporting level. The Safety Officer should " +
          "review whether Stop Work or a safety video is required."
      ),
    }
  );
}

/**
 * An inspection changed — notifies when it is submitted for sign-off.
 *
 * @param {string} organizationId the organization.
 * @param {string} inspectionId the inspection.
 * @param {Data} before its data before.
 * @param {Data} after its data now.
 * @return {Promise<number>} notifications sent.
 */
export async function inspectionChanged(
  organizationId: string,
  inspectionId: string,
  before: Data,
  after: Data
): Promise<number> {
  if (before.status === after.status || after.status !== "submitted") {
    return 0;
  }
  const notOk = Number(after.notOkCount ?? 0);
  return notify([
    ...await managersOf(organizationId),
    ...await safetyOfficersOf(organizationId),
  ], after.inspectorUid, {
    organizationId,
    type: "inspection",
    relatedEntityType: "inspection",
    relatedEntityId: inspectionId,
    // A failed inspection (any item not OK) is an immediate alert (B); a
    // clean one stays a plain sign-off notification.
    ...(notOk > 0 ? {alert: {kind: "inspectionFailed" as const,
      siteId: typeof after.siteId === "string" ? after.siteId : null,
      projectId: typeof after.projectId === "string" ?
        after.projectId : null}} : {}),
    title: "Inspection awaiting your sign-off",
    message:
      `${after.templateName ?? "Inspection"} at ${after.siteName ?? "a site"}` +
      ` by ${after.inspectorName ?? "the inspector"}` +
      (notOk > 0 ? ` — ${notOk} deficienc${notOk === 1 ? "y" : "ies"}.` : "."),
  });
}

/**
 * A new AHA (or AHA revision) draft was prepared.
 *
 * @param {string} organizationId the organization.
 * @param {string} ahaId the AHA.
 * @param {Data} aha its data.
 * @return {Promise<number>} notifications sent.
 */
export async function riskAssessmentCreated(
  organizationId: string,
  ahaId: string,
  aha: Data
): Promise<number> {
  if (aha.status !== "draft") return 0;
  return notify(await managersOf(organizationId), aha.preparedByUid, {
    organizationId,
    type: "riskAssessment",
    relatedEntityType: "riskAssessment",
    relatedEntityId: ahaId,
    title: "AHA waiting for acceptance",
    message:
      `${aha.featureOfWork ?? "An AHA"} (${aha.siteName ?? "a site"}, ` +
      `revision ${aha.revision ?? 1}) prepared by ` +
      `${aha.preparedByName ?? "a Site Manager"}.`,
  });
}

/** How each severity reads at the start of an alert's title. */
const SEVERITY_LABELS: Record<string, string> = {
  critical: "CRITICAL SAFETY ALERT",
  high: "SAFETY ALERT (high)",
  medium: "Safety alert",
  low: "Safety notice",
};

/**
 * A Safety Alert was raised — everyone at its site must know: the site's
 * Workers and Foremen, and every Site Manager/Admin. Not the person who
 * raised it.
 *
 * @param {string} organizationId the organization.
 * @param {string} alertId the alert.
 * @param {Data} alert its data.
 * @return {Promise<number>} notifications sent.
 */
export async function safetyAlertCreated(
  organizationId: string,
  alertId: string,
  alert: Data
): Promise<number> {
  const siteId = String(alert.siteId ?? "");
  const where = await siteName(organizationId, siteId);
  const label = SEVERITY_LABELS[String(alert.severity)] ?? "Safety alert";
  return notify(
    [
      ...await managersOf(organizationId),
      ...await siteMembersAt(organizationId, siteId, ["foreman", "worker"]),
    ],
    alert.createdBy,
    {
      organizationId,
      type: "safetyAlert",
      relatedEntityType: "safetyAlert",
      relatedEntityId: alertId,
      alert: {kind: "safetyAlert", siteId: siteId || null,
        projectId: typeof alert.projectId === "string" ?
          alert.projectId : null},
      urgent: alert.severity === "critical" || alert.severity === "high",
      title: `${label} at ${where}: ${String(alert.title ?? "")}`
        .slice(0, 140),
      message: from(
        await nameOf(alert.createdBy),
        String(alert.description ?? "").slice(0, 200)
      ),
    }
  );
}

/**
 * The daily reminders for one organization at [now].
 *
 * @param {string} organizationId the organization.
 * @param {Date} now the current time.
 * @return {Promise<number>} notifications sent.
 */
export async function remindOrganization(
  organizationId: string,
  now: Date
): Promise<number> {
  const db = getFirestore();
  const today = now.toISOString().slice(0, 10);
  const tomorrowEnd = new Date(now.getTime() + 48 * 60 * 60 * 1000);
  let sent = 0;

  const actions = await db
    .collection(`organizations/${organizationId}/corrective_actions`)
    .where("status", "in", ["open", "inProgress", "overdue"])
    .get();
  for (const doc of actions.docs) {
    const action = doc.data();
    const due = asDate(action.dueDate);
    if (!due || due > tomorrowEnd || !action.assignedTo) continue;
    const overdue = due < now;
    sent += await notify([action.assignedTo], null, {
      organizationId,
      type: "correctiveAction",
      relatedEntityType: "correctiveAction",
      relatedEntityId: doc.id,
      title: overdue ?
        "Corrective action OVERDUE" :
        "Corrective action due soon",
      message: `"${action.title}" ${overdue ? "was" : "is"} due ` +
        `${dayLabel(due)}.`,
      idPrefix: `due-${doc.id}-${today}`,
    });
  }

  const incidents = await db
    .collection(`organizations/${organizationId}/incidents`)
    .where("status", "in", ["reported", "underInvestigation"])
    .get();
  const overdueIncidents = incidents.docs.filter((doc) => {
    const steps = (doc.data().reportingSteps as Data[] | undefined) ?? [];
    return doc.data().reportingLevel == null ||
      steps.some((s) => !s.doneAt && (asDate(s.dueAt)?.getTime() ?? 0) <
        now.getTime());
  });
  if (overdueIncidents.length > 0) {
    const managers = await managersOf(organizationId);
    for (const doc of overdueIncidents) {
      const incident = doc.data();
      sent += await notify(managers, null, {
        organizationId,
        type: "incident",
        relatedEntityType: "incident",
        relatedEntityId: doc.id,
        alert: {kind: "incidentReportingOverdue",
          siteId: typeof incident.siteId === "string" ?
            incident.siteId : null},
        title: incident.reportingLevel == null ?
          "Incident still has no reporting level" :
          "Incident reporting OVERDUE",
        message:
          `${String(incident.description ?? "").slice(0, 120)} — open it ` +
          "to see what must still be reported.",
        idPrefix: `report-${doc.id}-${today}`,
      });
    }
  }
  return sent;
}

// ---------------------------------------------------------------------------
// Triggers
// ---------------------------------------------------------------------------

export const onCorrectiveActionWritten = onDocumentCreated(
  "organizations/{orgId}/corrective_actions/{id}",
  async (event) => {
    const data = event.data?.data();
    if (!data) return;
    await correctiveActionChanged(
      event.params.orgId, event.params.id, undefined, data
    );
  }
);

export const onCorrectiveActionUpdated = onDocumentUpdated(
  "organizations/{orgId}/corrective_actions/{id}",
  async (event) => {
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    if (!before || !after) return;
    await correctiveActionChanged(
      event.params.orgId, event.params.id, before, after
    );
  }
);

export const onHazardReported = onDocumentCreated(
  "organizations/{orgId}/hazards/{id}",
  async (event) => {
    const data = event.data?.data();
    if (data) await hazardReported(event.params.orgId, event.params.id, data);
  }
);

export const onIncidentReported = onDocumentCreated(
  "organizations/{orgId}/incidents/{id}",
  async (event) => {
    const data = event.data?.data();
    if (data) await incidentReported(event.params.orgId, event.params.id, data);
  }
);

export const onInspectionUpdated = onDocumentUpdated(
  "organizations/{orgId}/inspections/{id}",
  async (event) => {
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    if (before && after) {
      await inspectionChanged(
        event.params.orgId, event.params.id, before, after
      );
    }
  }
);

export const onRiskAssessmentCreated = onDocumentCreated(
  "organizations/{orgId}/risk_assessments/{id}",
  async (event) => {
    const data = event.data?.data();
    if (data) {
      await riskAssessmentCreated(event.params.orgId, event.params.id, data);
    }
  }
);

export const onSafetyAlertCreated = onDocumentCreated(
  "organizations/{orgId}/safety_alerts/{id}",
  async (event) => {
    const data = event.data?.data();
    if (data) {
      await safetyAlertCreated(event.params.orgId, event.params.id, data);
    }
  }
);

export const sendDailyReminders = onSchedule(
  {schedule: "0 6 * * *", timeZone: "Africa/Nairobi"},
  async () => {
    const organizations = await getFirestore().collection("organizations")
      .get();
    const now = new Date();
    for (const org of organizations.docs) {
      try {
        await remindOrganization(org.id, now);
      } catch (e) {
        logger.error(`Daily reminders failed for ${org.id}`, e);
      }
    }
  }
);

/** Status-based Safety Plan handovers. Notifications are best effort and
 * deterministic per version/status/recipient. */
export const onSafetyPlanVersionTransition = onDocumentUpdated(
  "organizations/{orgId}/safety_plans/{planId}/versions/{versionId}",
  async (event) => {
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    if (!before || !after || before.status === after.status) return;
    const {orgId, planId, versionId} = event.params;
    const plan = (await getFirestore().doc(
      `organizations/${orgId}/safety_plans/${planId}`
    ).get()).data();
    const siteId = typeof plan?.siteId === "string" ? plan.siteId : null;
    const site = siteId ? await siteName(orgId, siteId) : "the project site";
    const prefix = `safetyPlan-${versionId}-${after.status}-${
      typeof event.id === "string" ? event.id : "transition"}`
      .replace(/[^A-Za-z0-9_-]/g, "_").slice(0, 100);
    const route = `/safety-plans/version?org=${orgId}&plan=${planId}` +
      `&version=${versionId}`;
    const related = {relatedEntityType: "safetyPlan", relatedEntityId: planId,
      route};
    if (after.status === "inReview") {
      const version = event.data?.after.ref;
      const notes = version ? (await openAdvisoryNotes(version)).length : 0;
      await notify(await safetyOfficersOf(orgId), after.submittedForReviewBy, {
        organizationId: orgId, type: "system",
        title: notes > 0 ? `Action required: ${notes} advisory ` +
          `${notes === 1 ? "note" : "notes"} to decide` :
          "Action required: verify safety extracts",
        message: notes > 0 ?
          `The Safety Plan and AHA for ${site} are ready. Write your ` +
            "decision on each advisory note first, then verify." :
          `Safety Plan and AHA extracts for ${site} are ready for ` +
            "independent verification.", ...related, idPrefix: prefix,
        urgent: true,
      });
    } else if (after.status === "reviewed") {
      await notifyManagersPackageReady({organizationId: orgId,
        planId, versionId});
    } else if (after.status === "draft" && before.status === "inReview") {
      const uid = typeof after.createdBy === "string" ? after.createdBy : null;
      if (uid && (await getFirestore().doc(`users/${uid}`).get())
        .data()?.accountStatus === "active") {
        try {
          const reason = String(after.returnedReason ??
            "Review the package.").slice(0, 500);
          await createNotification({organizationId: orgId, recipientUid: uid,
            type: "system", title: "Safety package returned for correction",
            message: `The Safety Officer returned the package for ${site}: ` +
              reason,
            ...related, id: `${prefix}-${uid}`, urgent: true});
        } catch (error) {
          logger.error("Safety Plan return notification failed", {orgId,
            planId, versionId, error});
        }
      }
    } else if (after.status === "published" && siteId) {
      await notify(await siteMembersAt(orgId, siteId, ["foreman", "worker"]),
        after.publishedBy, {organizationId: orgId, type: "system",
          title: "Safety package published",
          message: `The verified Safety Plan and AHA for ${site} are now ` +
            "available for assigned work.", ...related, idPrefix: prefix,
          urgent: true});
    }
  },
);
