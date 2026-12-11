/**
 * R3 — pure scheduling rules. Nothing here reads or writes Firestore.
 *
 * A site's work is scheduled ONLY from its published Safety Plan baseline:
 * an activity is a verified, active `activity` item of the site's
 * `activeBaseline` version. Activities blocked by an outstanding gap
 * (`activeBaseline.blockedActivityItemIds`, R2) or under an active Stop
 * Work cannot be normally scheduled or executed; the only exception is an
 * URGENT MAKE-SAFE entry, which is recorded and flagged but never
 * authorises normal work.
 */

import {HttpsError} from "firebase-functions/v2/https";
import {isBaselineActivitySchedulable} from "./safety_plan_model";

/** The time zone used when a site has none configured. */
export const SCHEDULE_TIME_ZONE = "Africa/Nairobi";

/**
 * Whether [value] is an IANA time zone this runtime understands.
 *
 * @param {unknown} value the candidate.
 * @return {boolean} true for a valid zone.
 */
export function isValidTimeZone(value: unknown): value is string {
  if (typeof value !== "string" || !value.trim() || value.length > 64) {
    return false;
  }
  try {
    new Intl.DateTimeFormat("en-CA", {timeZone: value});
    return true;
  } catch {
    return false;
  }
}

/**
 * A site's scheduling time zone: its configured `timeZone`, or
 * [SCHEDULE_TIME_ZONE].
 *
 * @param {Record<string, unknown> | undefined} site the site document.
 * @return {string} the zone.
 */
export function siteTimeZone(
  site: Record<string, unknown> | undefined
): string {
  return isValidTimeZone(site?.timeZone) ?
    site?.timeZone as string :
    SCHEDULE_TIME_ZONE;
}

/**
 * An `invalid-argument` error.
 *
 * @param {string} message the message.
 * @return {HttpsError} the error.
 */
function invalid(message: string): HttpsError {
  return new HttpsError("invalid-argument", message);
}

/**
 * Parses a `yyyy-MM-dd` calendar date (UTC midnight), or null.
 *
 * @param {unknown} value the candidate.
 * @return {Date | null} the date.
 */
export function parseDay(value: unknown): Date | null {
  if (typeof value !== "string") return null;
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value);
  if (!match) return null;
  const date = new Date(Date.UTC(+match[1], +match[2] - 1, +match[3]));
  return date.toISOString().slice(0, 10) === value ? date : null;
}

/**
 * Formats a date as `yyyy-MM-dd` (UTC).
 *
 * @param {Date} date the date.
 * @return {string} the day.
 */
export function formatDay(date: Date): string {
  return date.toISOString().slice(0, 10);
}

/**
 * Today in [timeZone] (default [SCHEDULE_TIME_ZONE]), as `yyyy-MM-dd`.
 *
 * @param {Date} [now] the current time.
 * @param {string} [timeZone] the site's zone.
 * @return {string} today.
 */
export function todayInSiteZone(
  now: Date = new Date(),
  timeZone: string = SCHEDULE_TIME_ZONE
): string {
  return now.toLocaleDateString("en-CA", {timeZone});
}

/**
 * The Monday of the week containing [day].
 *
 * @param {string} day a `yyyy-MM-dd` day.
 * @return {string} that week's Monday.
 */
export function mondayOf(day: string): string {
  const date = parseDay(day) as Date;
  return formatDay(new Date(date.getTime() -
    ((date.getUTCDay() + 6) % 7) * 86400000));
}

/**
 * Validates a week start: a Monday, as `yyyy-MM-dd`.
 *
 * @param {unknown} value the candidate.
 * @return {string} the Monday.
 */
export function requireWeekStart(value: unknown): string {
  const date = parseDay(value);
  if (!date || date.getUTCDay() !== 1) {
    throw invalid("weekStart must be a Monday, as yyyy-MM-dd.");
  }
  return value as string;
}

/**
 * The seven days of the week starting [weekStart].
 *
 * @param {string} weekStart the Monday.
 * @return {string[]} Monday..Sunday.
 */
export function weekDays(weekStart: string): string[] {
  const start = parseDay(weekStart) as Date;
  return Array.from({length: 7}, (_, i) =>
    formatDay(new Date(start.getTime() + i * 86400000)));
}

/**
 * Validates the scheduled days: 1–7 distinct days inside the week, none
 * before [today].
 *
 * @param {unknown} raw the untrusted days.
 * @param {string} weekStart the week.
 * @param {string} today today in the site's zone.
 * @return {string[]} the sorted days.
 */
export function requireDays(
  raw: unknown,
  weekStart: string,
  today: string
): string[] {
  if (!Array.isArray(raw) || raw.length === 0) {
    throw invalid("Schedule at least one day.");
  }
  const week = weekDays(weekStart);
  const days = Array.from(new Set(raw));
  for (const day of days) {
    if (typeof day !== "string" || !week.includes(day)) {
      throw invalid("Every day must fall within the scheduled week.");
    }
    if (day < today) {
      throw invalid("Work cannot be scheduled on a day that has passed.");
    }
  }
  return (days as string[]).sort();
}

/** The minimal baseline item view the scheduling rules need. */
export interface BaselineItem {
  id: string;
  type: string;
  parentItemId: string | null;
  status: string;
  verificationStatus: string;
  fields: Record<string, string>;
  carriedFromVersionId?: string | null;
  correctionCount?: number;
}

/** What a scheduled activity requires, snapshotted from the baseline. */
export interface ActivityRequirements {
  workPackageItemId: string | null;
  workPackageName: string | null;
  trade: string | null;
  ahas: Array<{
    id: string;
    title: string;
    siteWide: boolean;
    description?: string;
  }>;
  hazards: Array<{id: string; ahaId: string; description: string;
    riskRating: string | null}>;
  controls: Array<{id: string; hazardId: string; description: string;
    controlType: string | null}>;
  /** The PPE named by `ppe`-type controls. */
  ppe: string[];
}

/**
 * The AHAs, hazards, controls and PPE that apply to [activityId], from the
 * baseline's active items.
 *
 * @param {BaselineItem[]} items the baseline version's items.
 * @param {string} activityId the activity item.
 * @return {ActivityRequirements} the requirements.
 */
export function activityRequirements(
  items: readonly BaselineItem[],
  activityId: string
): ActivityRequirements {
  const active = items.filter((i) => i.status === "active");
  const byId = new Map(active.map((i) => [i.id, i]));
  const children = (id: string, type: string) =>
    active.filter((i) => i.parentItemId === id && i.type === type);
  const activity = byId.get(activityId);
  const workPackage = activity?.parentItemId ?
    byId.get(activity.parentItemId) :
    undefined;
  const site = workPackage?.parentItemId ?
    byId.get(workPackage.parentItemId) :
    undefined;
  const ahas = [
    ...(site ? children(site.id, "aha") : []),
    ...children(activityId, "aha"),
  ];
  const hazards = ahas.flatMap((aha) => children(aha.id, "hazard")
    .map((h) => ({id: h.id, ahaId: aha.id,
      description: h.fields.description ?? "",
      riskRating: h.fields.riskRating ?? null})));
  const controls = hazards.flatMap((hazard) =>
    children(hazard.id, "control").map((c) => ({id: c.id,
      hazardId: hazard.id, description: c.fields.description ?? "",
      controlType: c.fields.controlType ?? null})));
  return {
    workPackageItemId: workPackage?.id ?? null,
    workPackageName: workPackage?.fields.name ?? null,
    trade: workPackage?.fields.trade ?? null,
    ahas: ahas.map((a) => ({
      id: a.id,
      title: a.fields.title ?? "",
      siteWide: a.parentItemId === site?.id,
      ...(a.fields.description ? {description: a.fields.description} : {}),
    })),
    hazards,
    controls,
    ppe: Array.from(new Set(controls
      .filter((c) => c.controlType === "ppe")
      .map((c) => c.description))),
  };
}

/** An active Stop Work, as far as scheduling is concerned. */
export interface ActiveStop {
  id: string;
  baselineActivityItemId: string | null;
  /** A legacy (pre-R2) activity reference, which cannot be mapped. */
  legacyActivityId: string | null;
}

/** Why an activity cannot be normally scheduled or executed. */
export type ScheduleBlock =
  | "noBaseline"
  | "supersededBaseline"
  | "notInBaseline"
  | "notVerified"
  | "outstandingGap"
  | "stopWork"
  // P1 (D1): clearance-only reasons added by `entryStatus` for NORMAL
  // entries. Never returned by [scheduleBlocks], so planning and issuing
  // are unaffected. Displayed status, not field enforcement.
  | "awaitingSafetyReview"
  | "safetyReviewReopened"
  | "safetyFinding";

/**
 * Every reason [activityId] cannot be NORMALLY scheduled or executed
 * under the site's active baseline. Empty when it can.
 *
 * A Stop Work blocks the activity it names; a Stop Work naming no
 * activity — or only a legacy activity that cannot be mapped to the
 * baseline — blocks the WHOLE site (the conservative reading).
 *
 * @param {object} params the inputs.
 * @param {object | null} params.activeBaseline the site's `activeBaseline`.
 * @param {BaselineItem[]} params.items the baseline version's items.
 * @param {string} params.activityId the activity item.
 * @param {ActiveStop[]} params.activeStops stopped events at the site.
 * @return {ScheduleBlock[]} the blocks.
 */
export function scheduleBlocks(params: {
  activeBaseline: {versionId?: unknown; blockedActivityItemIds?: unknown} |
    null | undefined;
  items: readonly BaselineItem[];
  activityId: string;
  activeStops: readonly ActiveStop[];
}): ScheduleBlock[] {
  if (!params.activeBaseline) return ["noBaseline"];
  const activity = params.items.find((i) => i.id === params.activityId);
  if (!activity || activity.type !== "activity" ||
    activity.status !== "active") {
    return ["notInBaseline"];
  }
  const blocks: ScheduleBlock[] = [];
  if (activity.verificationStatus !== "verified") blocks.push("notVerified");
  if (!isBaselineActivitySchedulable(params.activeBaseline,
    params.activityId)) {
    blocks.push("outstandingGap");
  }
  const stopped = params.activeStops.some((stop) =>
    stop.baselineActivityItemId === params.activityId ||
    stop.baselineActivityItemId === null);
  if (stopped) blocks.push("stopWork");
  return blocks;
}

/** Human-readable text for a block. */
export const BLOCK_MESSAGES: Readonly<Record<ScheduleBlock, string>> = {
  noBaseline: "This site has no published Safety Plan baseline.",
  supersededBaseline: "It was planned against a superseded baseline; the " +
    "schedule switch-over must complete first.",
  notInBaseline: "That activity is not in the site's published baseline.",
  notVerified: "That activity is not verified in the baseline.",
  outstandingGap: "An outstanding Safety Plan gap blocks this activity " +
    "until an approved amendment resolves it.",
  stopWork: "Work is stopped here; only a Safety Officer can authorise " +
    "resumption.",
  awaitingSafetyReview: "Awaiting the Safety Officer's safety review.",
  safetyReviewReopened: "The activity's safety content changed; the " +
    "Safety Officer must review it again.",
  safetyFinding: "A blocking safety finding is open; only a Safety " +
    "Officer can close it.",
};

/**
 * The activity items that are NEW or MATERIALLY CHANGED in [next] compared
 * with the version it amends: an activity counts when it, or anything
 * beneath it (AHA, hazard, control), was newly transcribed, corrected or
 * withdrawn in this version.
 *
 * @param {BaselineItem[]} next the new version's items (all statuses).
 * @return {object} the new and the changed activity ids.
 */
export function changedActivities(next: readonly BaselineItem[]): {
  added: string[];
  changed: string[];
} {
  const byId = new Map(next.map((i) => [i.id, i]));
  const affectedActivities = (item: BaselineItem): string[] => {
    let cursor: BaselineItem | undefined = item;
    while (cursor && cursor.type !== "activity" && cursor.type !== "site") {
      cursor = cursor.parentItemId ? byId.get(cursor.parentItemId) : undefined;
    }
    if (cursor?.type === "activity") return [cursor.id];
    if (cursor?.type === "site") {
      return next
        .filter((candidate) => {
          if (candidate.type !== "activity" || candidate.status !== "active") {
            return false;
          }
          let parent: BaselineItem | undefined = candidate;
          while (parent && parent.type !== "site") {
            parent = parent.parentItemId ?
              byId.get(parent.parentItemId) :
              undefined;
          }
          return parent?.id === cursor?.id;
        })
        .map((candidate) => candidate.id);
    }
    return [];
  };
  const added = new Set<string>();
  const changed = new Set<string>();
  for (const item of next) {
    const isNew = !item.carriedFromVersionId;
    const touched = isNew || (item.correctionCount ?? 0) > 0 ||
      item.status === "withdrawn";
    if (!touched) continue;
    if (item.type === "activity" && isNew && item.status === "active") {
      added.add(item.id);
      continue;
    }
    for (const activityId of affectedActivities(item)) {
      changed.add(activityId);
    }
  }
  for (const id of added) changed.delete(id);
  return {added: Array.from(added).sort(), changed: Array.from(changed).sort()};
}
