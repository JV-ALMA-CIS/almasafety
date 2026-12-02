/**
 * P1 — pure rules for the Safety Officer's weekly safety review of
 * scheduled entries (no Firestore). See `safety_review_callable.ts`.
 *
 * Approved decisions (proposal v2 §S.2 #13–#15, 2026-12-01):
 *  - D1: a NORMAL entry is displayed as not cleared until its review is
 *    complete and it has no open blocking finding. Issuing is unaffected.
 *    Displayed status only — no field enforcement in P1.
 *  - D2: the review re-opens when EITHER R3 `changedActivity` OR the R4
 *    content fingerprint indicates a change; crew/day/sequence changes do
 *    not; a withdrawn or superseded confirmed video makes the confirmation
 *    stale (queue only — never a clearance block).
 *  - D5: Site Manager responds to operational findings, Admin to
 *    learning-content findings; only a Safety Officer closes.
 */

import {
  ScheduleBlock,
  mondayOf,
  siteTimeZone,
  todayInSiteZone,
} from "./schedule_model";

/** A finding's severity: only `blocking` affects clearance (D1). */
export const FINDING_SEVERITIES = ["blocking", "advisory"] as const;
export type FindingSeverity = (typeof FINDING_SEVERITIES)[number];

/**
 * Finding kinds and their categories. The kind decides who responds (D5):
 * `operational` → the Site Manager; `learningContent` → the Admin.
 */
export const FINDING_CATEGORIES = {
  operational: ["planCoverage", "schedule", "other"],
  learningContent: [
    "videoMissing",
    "videoOutdated",
    "videoUnsuitable",
    "languageMissing",
    "other",
  ],
} as const;
export type FindingKind = keyof typeof FINDING_CATEGORIES;

/** A review's state. A missing review record means `pending`. */
export type ReviewStatus = "pending" | "reviewed" | "reopened";

/**
 * The Monday of the site's CURRENT week, in the site's own time zone —
 * the same R3 week-boundary calculation the switch-over and the review
 * queue use (no separate date logic).
 *
 * @param {object | undefined} site the site document.
 * @param {Date} [now] the current time.
 * @return {string} `yyyy-MM-dd`.
 */
export function currentSiteMonday(
  site: {timeZone?: unknown} | undefined,
  now: Date = new Date()
): string {
  return mondayOf(todayInSiteZone(now, siteTimeZone(site)));
}

/**
 * Whether the weekly safety review APPLIES to an entry (approved P1
 * clarification, proposal v2 §S.2 #16): a NORMAL entry that is
 * `scheduled` and belongs to the current or a future site-local week.
 * Completed, cancelled, needs-replanning and other non-scheduled entries,
 * and entries of past weeks, are outside it; their existing review and
 * finding records stay as they are.
 *
 * @param {object} params the entry.
 * @param {string} params.kind its kind.
 * @param {string} params.status its status.
 * @param {string} params.weekStart its week's Monday.
 * @param {string} params.currentMonday the site's current Monday.
 * @return {boolean} true when the review applies.
 */
export function reviewApplies(params: {
  kind: string;
  status: string;
  weekStart: string;
  currentMonday: string;
}): boolean {
  return params.kind === "normal" && params.status === "scheduled" &&
    params.weekStart >= params.currentMonday;
}

/** What the clearance calculation needs from a review record. */
export interface ReviewClearanceView {
  status: ReviewStatus;
  reviewedBaselineVersionId: string | null;
}

/**
 * The P1 clearance reasons for one entry (D1). Only NORMAL entries are
 * reviewed — urgent make-safe entries keep their own after-the-fact review
 * and are never normal work anyway.
 *
 * A review counts only for the baseline it was made (or carried forward)
 * against: a review recorded under another baseline than the entry's is
 * treated as not done — an integrity guard, so a missed switch-over step
 * can never leave an entry looking reviewed.
 *
 * @param {object} params the inputs.
 * @param {string} params.kind the entry's kind.
 * @param {boolean} params.applies whether the review applies at all
 * ([reviewApplies]).
 * @param {string} params.entryBaselineVersionId the entry's baseline.
 * @param {ReviewClearanceView | undefined} params.review its review.
 * @param {number} params.openBlockingFindings open blocking findings.
 * @return {ScheduleBlock[]} the reasons (empty when none apply).
 */
export function safetyReviewBlocks(params: {
  kind: string;
  applies: boolean;
  entryBaselineVersionId: string;
  review: ReviewClearanceView | undefined;
  openBlockingFindings: number;
}): ScheduleBlock[] {
  if (params.kind !== "normal" || !params.applies) return [];
  const blocks: ScheduleBlock[] = [];
  const review = params.review;
  if (!review || review.status === "pending" ||
    (review.status === "reviewed" &&
      review.reviewedBaselineVersionId !== params.entryBaselineVersionId)) {
    blocks.push("awaitingSafetyReview");
  } else if (review.status === "reopened") {
    blocks.push("safetyReviewReopened");
  }
  if (params.openBlockingFindings > 0) blocks.push("safetyFinding");
  return blocks;
}

/** Why a review re-opens (D2). */
export type ReopenSignal = "changedActivity" | "contentFingerprint";

/**
 * D2's conservative union: the signals that re-open a review when the
 * entry moves to a new baseline. Neither underlying definition is changed
 * here: `changedActivity` is R3's (`changedActivities`), the fingerprint is
 * R4's (`activityContentHash`).
 *
 * @param {object} params the inputs.
 * @param {boolean} params.r3ChangedActivity R3 classed it changedActivity.
 * @param {string | null} params.reviewedHash the fingerprint reviewed.
 * @param {string | null} params.currentHash the fingerprint now.
 * @return {ReopenSignal[]} the signals (empty: carry the review forward).
 */
export function reopenSignals(params: {
  r3ChangedActivity: boolean;
  reviewedHash: string | null;
  currentHash: string | null;
}): ReopenSignal[] {
  const signals: ReopenSignal[] = [];
  if (params.r3ChangedActivity) signals.push("changedActivity");
  if (params.reviewedHash !== params.currentHash) {
    signals.push("contentFingerprint");
  }
  return signals;
}

/** Why a video confirmation is stale (D2). */
export type StaleReason = "videoWithdrawn" | "videoSuperseded";

/**
 * Whether a video confirmation no longer points at the video's current
 * published version. Queue information only — never a clearance block.
 *
 * @param {object} params the inputs.
 * @param {string | null} params.confirmedVersionId the confirmed version.
 * @param {string | null | undefined} params.versionStatus that version's
 * status now (undefined: gone).
 * @param {string | null | undefined} params.publishedVersionId the video's
 * current published version.
 * @return {StaleReason | null} why it is stale, or null.
 */
export function confirmationStaleReason(params: {
  confirmedVersionId: string | null;
  versionStatus: string | null | undefined;
  publishedVersionId: string | null | undefined;
}): StaleReason | null {
  if (!params.confirmedVersionId) return null;
  if (!params.versionStatus || params.versionStatus === "withdrawn") {
    return "videoWithdrawn";
  }
  if (params.publishedVersionId !== params.confirmedVersionId) {
    return "videoSuperseded";
  }
  return null;
}
