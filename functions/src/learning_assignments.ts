/**
 * R4 completion — which people are CURRENTLY assigned to which activity,
 * read from the R3 weekly schedule (the Site Manager's assignments; this
 * module never writes the schedule).
 *
 * "Currently assigned" means: on a `scheduled` (not cancelled or
 * completed) entry of the site's current or next site-local week, as its
 * Foreman or crew, with at least one scheduled day from today on.
 *
 * It is used to tell a person's learning apart honestly:
 *  - outstanding  — required, on the current baseline, and still assigned;
 *  - completed    — satisfied (by a video or an in-person briefing);
 *  - superseded   — required under a baseline that is no longer current
 *                   (the new baseline's requirement replaces it);
 *  - reassigned   — required on the current baseline but the person is no
 *                   longer assigned to that work (removed from the crew,
 *                   entry cancelled or moved). Kept for the record; it no
 *                   longer stands for upcoming work.
 * The requirement document's own `status` is never changed here, so
 * schedule clearance (which checks only the people on an entry) is
 * unaffected.
 */

import {getFirestore} from "firebase-admin/firestore";
import {
  formatDay,
  mondayOf,
  parseDay,
  siteTimeZone,
  todayInSiteZone,
} from "./schedule_model";

type Data = FirebaseFirestore.DocumentData;

/** One scheduled entry from today on. */
export interface UpcomingEntry {
  entryId: string;
  scheduleId: string;
  activityItemId: string;
  activityName: string;
  baselineVersionId: string | null;
  foremanUid: string | null;
  people: string[];
  /** Scheduled days from today on, sorted. */
  days: string[];
}

/**
 * Adds [days] to a `yyyy-MM-dd` day.
 *
 * @param {string} day the day.
 * @param {number} days the offset.
 * @return {string} the new day.
 */
export function addDays(day: string, days: number): string {
  const d = parseDay(day) as Date;
  d.setUTCDate(d.getUTCDate() + days);
  return formatDay(d);
}

/**
 * The site's scheduled entries (current and next site-local week) with a
 * day from today on.
 *
 * @param {string} organizationId the organization.
 * @param {string} siteId the site.
 * @param {Data | undefined} site the site document.
 * @param {Date} now the current time.
 * @return {Promise<object>} today (site-local) and the entries.
 */
export async function upcomingEntries(
  organizationId: string,
  siteId: string,
  site: Data | undefined,
  now: Date = new Date()
): Promise<{today: string; entries: UpcomingEntry[]}> {
  const db = getFirestore();
  const today = todayInSiteZone(now, siteTimeZone(site ?? {}));
  const monday = mondayOf(today);
  const entries: UpcomingEntry[] = [];
  for (const week of [monday, addDays(monday, 7)]) {
    const scheduleId = `${siteId}_${week}`;
    const weekRef = db.doc(
      `organizations/${organizationId}/work_schedules/${scheduleId}`);
    if (!(await weekRef.get()).exists) continue;
    for (const e of (await weekRef.collection("entries").get()).docs) {
      const d = e.data();
      if (d.status !== "scheduled") continue;
      const days = (Array.isArray(d.days) ? d.days : [])
        .filter((x: unknown) => typeof x === "string" && x >= today).sort();
      if (days.length === 0) continue;
      const people = [d.foremanUid, ...(d.crewUids ?? [])]
        .filter((u): u is string => typeof u === "string");
      entries.push({entryId: e.id, scheduleId,
        activityItemId: String(d.activityItemId ?? ""),
        activityName: String(d.activityName ?? ""),
        baselineVersionId: d.baselineVersionId ?? null,
        foremanUid: typeof d.foremanUid === "string" ? d.foremanUid : null,
        people, days});
    }
  }
  return {today, entries};
}

/**
 * The assignment key of a person on an activity under a baseline.
 *
 * @param {string | null} baselineVersionId the baseline.
 * @param {string} activityItemId the activity.
 * @param {string} uid the person.
 * @return {string} the key.
 */
export function assignmentKey(baselineVersionId: string | null,
  activityItemId: string, uid: string): string {
  return `${baselineVersionId ?? ""}|${activityItemId}|${uid}`;
}

/**
 * Every current assignment at the site, as [assignmentKey]s.
 *
 * @param {UpcomingEntry[]} entries the upcoming entries.
 * @return {Set<string>} the keys.
 */
export function assignmentKeys(entries: UpcomingEntry[]): Set<string> {
  const keys = new Set<string>();
  for (const e of entries) {
    for (const uid of e.people) {
      keys.add(assignmentKey(e.baselineVersionId, e.activityItemId, uid));
    }
  }
  return keys;
}

/** A person's learning state for one requirement. */
export type LearningState =
  "outstanding" | "completed" | "superseded" | "reassigned";

/**
 * Classifies one requirement (see the module comment).
 *
 * @param {object} r the requirement facts.
 * @param {string} r.status the requirement's status.
 * @param {boolean} r.onCurrentBaseline whether its baseline is current.
 * @param {boolean} r.assigned whether the person is currently assigned.
 * @return {LearningState} the state.
 */
export function learningState(r: {status: string;
  onCurrentBaseline: boolean; assigned: boolean}): LearningState {
  if (r.status === "satisfied") return "completed";
  if (!r.onCurrentBaseline) return "superseded";
  if (!r.assigned) return "reassigned";
  return "outstanding";
}
