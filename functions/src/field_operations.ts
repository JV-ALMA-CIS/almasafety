/**
 * P5 (bounded) — the R3 WEEKLY SCHEDULE as the source of truth for the
 * field day: which scheduled activities a Foreman runs today, who their
 * crew is, and what a worker's Pre-Start Check covers.
 *
 * RECORD-ONLY. Nothing here blocks or clears work: the PPE effect (D-6) and
 * meeting attendance as a pre-work gate (D-11) are undecided, and field
 * clearance enforcement is not part of this change. Statuses (briefings,
 * Stop Work, open hazards, corrective actions) are SHOWN and SNAPSHOTTED,
 * never enforced. Stop Work and independent verification are unchanged.
 *
 * "Today" is the existing field day (`todaysMeetingDate`, Africa/Nairobi),
 * shared by meetings, Pre-Start Checks and STOP linking. An entry belongs
 * to today when its ISSUED week lists that date in `days` and it is
 * `scheduled` (cancelled and needs-replanning entries are not field work).
 *
 * Pure helpers plus Firestore reads; no client-facing writes here — the
 * callables live in `field_operations_callable.ts` and the extended
 * meeting/pre-start callables.
 */

import {getFirestore} from "firebase-admin/firestore";
import {mondayOf} from "./schedule_model";

type Data = FirebaseFirestore.DocumentData;

/** A scheduled entry that is field work on a given day. */
export interface TodaysEntry {
  scheduleId: string;
  entryId: string;
  siteId: string;
  activityItemId: string;
  activityName: string;
  kind: string;
  foremanUid: string;
  crewUids: string[];
  baselineVersionId: string | null;
  sequence: number;
  ahas: Array<{id: string; title: string}>;
  hazards: Array<{id: string; ahaId: string | null; description: string;
    riskRating: string | null}>;
  controls: Array<{id: string; hazardId: string | null; description: string;
    controlType: string | null}>;
  ppe: string[];
}

/**
 * The deterministic id of a Foreman's schedule-linked meeting for one site
 * and day — so a retried or replayed start never creates a second meeting.
 *
 * @param {string} siteId the site.
 * @param {string} date the field day (yyyy-MM-dd).
 * @param {string} foremanUid the Foreman.
 * @return {string} the meeting id.
 */
export function scheduledMeetingId(
  siteId: string, date: string, foremanUid: string
): string {
  return `sched-${siteId}-${date}-${foremanUid}`;
}

/**
 * Reads an entry document into a [TodaysEntry].
 *
 * @param {string} scheduleId the week.
 * @param {string} siteId the site.
 * @param {string} entryId the entry.
 * @param {Data} d the entry data.
 * @return {TodaysEntry} the entry.
 */
export function toTodaysEntry(
  scheduleId: string, siteId: string, entryId: string, d: Data
): TodaysEntry {
  const req = (d.requirements ?? {}) as Data;
  const list = (v: unknown) => (Array.isArray(v) ? v : []) as Data[];
  return {
    scheduleId, entryId, siteId,
    activityItemId: String(d.activityItemId ?? ""),
    activityName: String(d.activityName ?? "Scheduled activity"),
    kind: String(d.kind ?? "normal"),
    foremanUid: String(d.foremanUid ?? ""),
    crewUids: Array.isArray(d.crewUids) ?
      d.crewUids.filter((u: unknown): u is string => typeof u === "string") :
      [],
    baselineVersionId: typeof d.baselineVersionId === "string" ?
      d.baselineVersionId : null,
    sequence: typeof d.sequence === "number" ? d.sequence : 0,
    ahas: list(req.ahas).map((a) => ({id: String(a.id),
      title: String(a.title ?? "")})),
    hazards: list(req.hazards).map((h) => ({id: String(h.id),
      ahaId: h.ahaId ? String(h.ahaId) : null,
      description: String(h.description ?? ""),
      riskRating: h.riskRating ? String(h.riskRating) : null})),
    controls: list(req.controls).map((c) => ({id: String(c.id),
      hazardId: c.hazardId ? String(c.hazardId) : null,
      description: String(c.description ?? ""),
      controlType: c.controlType ? String(c.controlType) : null})),
    ppe: Array.isArray(req.ppe) ?
      req.ppe.filter((p: unknown): p is string => typeof p === "string") :
      [],
  };
}

/**
 * Whether an entry is field work on [date].
 *
 * @param {Data} d the entry data.
 * @param {string} date the day.
 * @return {boolean} true when scheduled for that day.
 */
export function isFieldWorkOn(d: Data, date: string): boolean {
  return d.status === "scheduled" && Array.isArray(d.days) &&
    d.days.includes(date);
}

/**
 * The scheduled entries at [siteId] that are field work on [date] — from
 * the site's ISSUED week only — ordered by sequence.
 *
 * @param {string} organizationId the organization.
 * @param {string} siteId the site.
 * @param {string} date the field day.
 * @return {Promise<TodaysEntry[]>} the entries.
 */
export async function scheduledEntriesOn(
  organizationId: string, siteId: string, date: string
): Promise<TodaysEntry[]> {
  const scheduleId = `${siteId}_${mondayOf(date)}`;
  const week = await getFirestore()
    .doc(`organizations/${organizationId}/work_schedules/${scheduleId}`).get();
  if (!week.exists || week.data()?.status !== "issued") return [];
  const entries = await week.ref.collection("entries").get();
  return entries.docs
    .filter((e) => isFieldWorkOn(e.data(), date))
    .map((e) => toTodaysEntry(scheduleId, siteId, e.id, e.data()))
    .sort((a, b) => a.sequence - b.sequence ||
      (a.entryId < b.entryId ? -1 : 1));
}

/**
 * Loads specific entries and confirms each is field work today at
 * [siteId]. Throws a message naming the first that is not.
 *
 * @param {string} organizationId the organization.
 * @param {string} siteId the site.
 * @param {string} date the field day.
 * @param {Array<{scheduleId: string, entryId: string}>} refs the entries.
 * @return {Promise<TodaysEntry[]>} the entries, as requested.
 */
export async function loadTodaysEntries(
  organizationId: string, siteId: string, date: string,
  refs: Array<{scheduleId: string; entryId: string}>
): Promise<TodaysEntry[]> {
  const db = getFirestore();
  const expected = `${siteId}_${mondayOf(date)}`;
  const out: TodaysEntry[] = [];
  for (const ref of refs) {
    if (ref.scheduleId !== expected) {
      throw new Error("That activity is not on this site's schedule for " +
        "today.");
    }
    const [week, entry] = await Promise.all([
      db.doc(`organizations/${organizationId}/work_schedules/` +
        ref.scheduleId).get(),
      db.doc(`organizations/${organizationId}/work_schedules/` +
        `${ref.scheduleId}/entries/${ref.entryId}`).get(),
    ]);
    const data = entry.data();
    if (week.data()?.status !== "issued" || !data ||
      !isFieldWorkOn(data, date)) {
      throw new Error("That activity is not scheduled for today (the week " +
        "must be issued and the activity scheduled on this day).");
    }
    out.push(toTodaysEntry(ref.scheduleId, siteId, ref.entryId, data));
  }
  return out;
}

/** What a worker's field status was for one entry. */
export interface EntryFieldStatus {
  scheduleId: string;
  entryId: string;
  activityItemId: string;
  activityName: string;
  kind: string;
  foremanUid: string;
  /** R4 briefing requirement for this worker: satisfied/required/none. */
  briefing: "satisfied" | "required" | "none";
  ppe: string[];
  /** An unresumed Stop Work naming this activity or the whole site. */
  stopWorkActive: boolean;
}

/**
 * Stop Work events still in force at [siteId].
 *
 * @param {string} organizationId the organization.
 * @param {string} siteId the site.
 * @return {Promise<Data[]>} the active events.
 */
export async function activeStopWork(
  organizationId: string, siteId: string
): Promise<Data[]> {
  const events = await getFirestore()
    .collection(`organizations/${organizationId}/stop_work_events`)
    .where("siteId", "==", siteId).get();
  return events.docs.map((d) => d.data())
    .filter((e) => e.status === "stopped");
}

/**
 * Whether [entry] is under an active Stop Work (activity-specific or
 * site-wide — the same rule as R3 `scheduleBlocks`).
 *
 * @param {TodaysEntry} entry the entry.
 * @param {Data[]} stops the site's active Stop Work events.
 * @return {boolean} true when stopped.
 */
export function entryStopped(entry: TodaysEntry, stops: Data[]): boolean {
  return stops.some((s) => !s.baselineActivityItemId ||
    s.baselineActivityItemId === entry.activityItemId);
}

/**
 * The R4 briefing status of [uid] for [entry].
 *
 * @param {string} organizationId the organization.
 * @param {TodaysEntry} entry the entry.
 * @param {string} uid the person.
 * @return {Promise<string>} satisfied, required or none.
 */
export async function briefingStatus(
  organizationId: string, entry: TodaysEntry, uid: string
): Promise<"satisfied" | "required" | "none"> {
  if (!entry.baselineVersionId) return "none";
  const req = await getFirestore().doc(
    `organizations/${organizationId}/briefing_requirements/` +
    `${entry.baselineVersionId}_${entry.activityItemId}_${uid}`).get();
  if (!req.exists) return "none";
  return req.data()?.status === "satisfied" ? "satisfied" : "required";
}

/**
 * Hazards at [siteId] that are not closed.
 *
 * @param {string} organizationId the organization.
 * @param {string} siteId the site.
 * @return {Promise<number>} the count.
 */
export async function openHazardCount(
  organizationId: string, siteId: string
): Promise<number> {
  const hazards = await getFirestore()
    .collection(`organizations/${organizationId}/hazards`)
    .where("siteId", "==", siteId).get();
  return hazards.docs.filter((d) => d.data().status !== "closed").length;
}

/**
 * Corrective actions assigned to [uid] that are not completed.
 *
 * @param {string} organizationId the organization.
 * @param {string} uid the person.
 * @return {Promise<number>} the count.
 */
export async function openCorrectiveActionCount(
  organizationId: string, uid: string
): Promise<number> {
  const actions = await getFirestore()
    .collection(`organizations/${organizationId}/corrective_actions`)
    .where("assignedTo", "==", uid).get();
  return actions.docs.filter((d) =>
    !["completed", "cancelled", "closed"].includes(d.data().status)).length;
}

/**
 * A worker's field status for each of [entries] (record-only snapshot).
 *
 * @param {string} organizationId the organization.
 * @param {string} uid the worker.
 * @param {TodaysEntry[]} entries the worker's entries today.
 * @return {Promise<EntryFieldStatus[]>} one status per entry.
 */
export async function workerEntryStatuses(
  organizationId: string, uid: string, entries: TodaysEntry[]
): Promise<EntryFieldStatus[]> {
  const stopsBySite = new Map<string, Data[]>();
  for (const siteId of new Set(entries.map((e) => e.siteId))) {
    stopsBySite.set(siteId, await activeStopWork(organizationId, siteId));
  }
  return Promise.all(entries.map(async (e) => ({
    scheduleId: e.scheduleId, entryId: e.entryId,
    activityItemId: e.activityItemId, activityName: e.activityName,
    kind: e.kind, foremanUid: e.foremanUid,
    briefing: await briefingStatus(organizationId, e, uid),
    ppe: e.ppe,
    stopWorkActive: entryStopped(e, stopsBySite.get(e.siteId) ?? []),
  })));
}

/**
 * The calling worker's record-only field status for today's scheduled
 * entries (used by the Pre-Start Check).
 *
 * @param {string} organizationId the organization.
 * @param {string} uid the worker.
 * @param {string[]} siteIds the worker's sites.
 * @param {string} date the field day.
 * @return {Promise<object | null>} null when not scheduled today.
 */
export async function workerScheduleContext(
  organizationId: string, uid: string, siteIds: string[], date: string
): Promise<{siteId: string; entries: TodaysEntry[];
  statuses: EntryFieldStatus[];
  openHazards: number; myOpenCorrectiveActions: number} | null> {
  for (const siteId of siteIds) {
    const entries = (await scheduledEntriesOn(organizationId, siteId, date))
      .filter((e) => e.crewUids.includes(uid));
    if (entries.length === 0) continue;
    return {
      siteId, entries,
      statuses: await workerEntryStatuses(organizationId, uid, entries),
      openHazards: await openHazardCount(organizationId, siteId),
      myOpenCorrectiveActions: await openCorrectiveActionCount(
        organizationId, uid),
    };
  }
  return null;
}
