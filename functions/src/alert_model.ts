/**
 * UPGRADE PHASE 2 — the alert taxonomy (spec §7, categories A–D).
 *
 * An ALERT is a notification that carries an `alert` map on its inbox
 * document (`organizations/{org}/notifications/{id}`), so its recipient —
 * and only its recipient, under the existing notification read rule — sees
 * its category, the items grouped into it and whether they acknowledged it.
 * Plain workflow notifications (corrective-action assignment, AHA drafts,
 * Safety Plan hand-over) stay exactly as before, with no `alert` map.
 *
 *   A  Scheduled activity briefings — the reviewed daily briefings built
 *      from the issued programme, the adopted AHA and the crew assignment.
 *   B  Immediate safety alerts — hazards, incidents, Stop Work (raised and
 *      resumed: a change of restriction), failed inspections, Safety Alerts,
 *      Pre-Start and crew STOPs, and the existing overdue incident reporting
 *      reminder.
 *   C  Activity-specific reminders — the hazards, controls and PPE of the
 *      activities a person is assigned to, from the verified baseline.
 *   D  Training and acknowledgement alerts — a new briefing assignment, a
 *      revised (republished) briefing video, a changed work assignment,
 *      outstanding briefings and the Foreman's meeting reminder.
 *   (E, occupant protection, is Phase 5b.)
 *
 * GROUPING — only A, C and D group, as the spec asks ("avoid sending
 * separate notifications for every individual hazard when they can be
 * grouped into one briefing"). While a recipient's alert of a group is
 * still UNREAD and UNACKNOWLEDGED, a further item of the same group is
 * added to it (its title and list are updated, no second push is sent).
 * Once they have read or acknowledged it, the next item starts a new alert.
 * The rule uses only the recipient's own state — no time window or count
 * threshold is invented. B alerts NEVER group: every Stop Work, incident or
 * hazard keeps its own immediate notification and push.
 *
 * ACKNOWLEDGEMENT (`acknowledgeAlert`) records only that the recipient saw
 * the alert. It never controls a hazard, completes or approves a corrective
 * action, satisfies a briefing or training record, resumes a Stop Work or
 * clears work: none of those records is read or written by it.
 */

import {createHash} from "crypto";

export type AlertCategory = "A" | "B" | "C" | "D";

/** One kind's category (null: taken from the alert) and grouping. */
interface KindInfo {
  category: AlertCategory | null;
  grouped: boolean;
}

const KINDS = {
  // A — scheduled activity briefings.
  activityBriefing: {category: "A", grouped: true},
  // B — immediate safety alerts (never grouped).
  hazardReported: {category: "B", grouped: false},
  incidentReported: {category: "B", grouped: false},
  incidentReportingOverdue: {category: "B", grouped: false},
  stopWork: {category: "B", grouped: false},
  safetyAlert: {category: "B", grouped: false},
  inspectionFailed: {category: "B", grouped: false},
  preStartStop: {category: "B", grouped: false},
  crewStop: {category: "B", grouped: false},
  // C — activity-specific reminders.
  activityReminder: {category: "C", grouped: true},
  // Work the Site Manager marked urgent: its own notice, never folded in.
  urgentWork: {category: "C", grouped: false},
  // D — training and acknowledgement alerts.
  briefingAssigned: {category: "D", grouped: true},
  videoRevised: {category: "D", grouped: true},
  workChanged: {category: "D", grouped: true},
  briefingsOutstanding: {category: "D", grouped: false},
  meetingReminder: {category: "D", grouped: false},
  // UPGRADE PHASE 3a: project induction (never grouped — each is one
  // person's own induction on one project).
  inductionInvited: {category: "D", grouped: false},
  inductionReacknowledgementDue: {category: "D", grouped: false},
  // An escalation of an unacknowledged alert keeps the original category.
  alertEscalated: {category: null, grouped: false},
};

export type AlertKind = keyof typeof KINDS;

/** Every alert kind, its category and whether it groups. */
export const ALERT_KINDS: Record<AlertKind, KindInfo> =
  KINDS as Record<AlertKind, KindInfo>;

/** One item folded into a grouped alert. */
export interface AlertGroupItem {
  key: string;
  label: string;
}

/** How a grouped alert reads once it holds [count] items. */
export interface AlertGroup {
  /** Groups per recipient: the recipient is added to the key. */
  key: string;
  item: AlertGroupItem;
  title: (count: number) => string;
  message: (labels: string[]) => string;
}

/** What makes a notification an alert. */
export interface AlertSpec {
  kind: AlertKind;
  siteId?: string | null;
  projectId?: string | null;
  /** For A, C and D kinds: the group this alert belongs to. */
  group?: AlertGroup;
  /** Only for `alertEscalated`: the escalated alert's category. */
  category?: AlertCategory;
  /** Only for `alertEscalated`: the escalated notification. */
  escalatedFrom?: string;
}

/** A grouped alert lists at most this many items (document size bound). */
export const MAX_GROUP_ITEMS = 50;

/** Labels are stored as given, cut to this length. */
export const MAX_ITEM_LABEL = 300;

/**
 * The category of [spec], or null when it is not a valid alert.
 *
 * @param {AlertSpec} spec the alert.
 * @return {AlertCategory | null} its category.
 */
export function alertCategoryOf(spec: AlertSpec): AlertCategory | null {
  const kind = ALERT_KINDS[spec.kind];
  if (!kind) return null;
  return kind.category ?? spec.category ?? null;
}

/**
 * Whether [spec] folds into an open alert of its group.
 *
 * @param {AlertSpec} spec the alert.
 * @return {boolean} true for a grouped kind with a group.
 */
export function isGrouped(spec: AlertSpec): boolean {
  return ALERT_KINDS[spec.kind]?.grouped === true && spec.group !== undefined;
}

/**
 * The server-only group pointer id of [groupKey] for [recipientUid].
 *
 * @param {string} recipientUid the recipient.
 * @param {string} groupKey the group.
 * @return {string} the document id.
 */
export function alertGroupId(recipientUid: string, groupKey: string): string {
  return createHash("sha256").update(`${recipientUid}|${groupKey}`)
    .digest("hex").slice(0, 40);
}

/**
 * Plain list text: one item per line, at most [max] lines, then a count.
 *
 * @param {string[]} labels the items.
 * @param {number} [max] the most lines shown.
 * @return {string} the text.
 */
export function listMessage(labels: string[], max = 5): string {
  const shown = labels.slice(0, max).map((l) => `• ${l}`);
  const more = labels.length - shown.length;
  return [...shown, ...(more > 0 ? [`+ ${more} more`] : [])].join("\n");
}
