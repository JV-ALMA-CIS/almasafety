/**
 * P1 — WEEKLY SAFETY COORDINATION: the Safety Officer's independent review
 * of scheduled NORMAL entries (proposal v2 §S.3.2–§S.3.3; approved D1, D2,
 * D5 in §S.2 #13–#15).
 *
 * Who does what
 *  - Site Manager: prepares, changes and issues the week (unchanged R3
 *    authority, `schedule_callable.ts`); responds to OPERATIONAL findings.
 *  - Safety Officer (`verification.siteSafety`, existing capability):
 *    reviews entries, confirms the applicable approved learning content,
 *    raises findings, and is the ONLY role that closes them. Never
 *    schedules, reorders, cancels or issues, and gains no Stop Work power.
 *  - Admin (content governance): responds to LEARNING-CONTENT findings
 *    through a content-only record (`learning_content_issues`) — never the
 *    schedule, crews or operational details.
 *  - Foreman / Worker: no access; they see only the displayed clearance
 *    reason strings (R3 `entryStatus`).
 *
 * Records (all server-only; `firestore.rules` denies clients):
 *   organizations/{org}/work_schedules/{scheduleId}/
 *     safety_reviews/{entryId}         — the review of one entry
 *     safety_findings/{findingId}      — findings and responses
 *     safety_review_history/{id}       — every review event (NOT the
 *                                        crew-readable R3 `history`)
 *   organizations/{org}/learning_content_issues/{findingId}
 *                                      — content-only mirror for the Admin
 * Every write also appends an `audit_logs` entry in the same transaction.
 *
 * Clearance (D1) is computed by R3's single calculation (`entryStatus`),
 * which calls [entrySafetyBlocks]. It is a DISPLAYED status: nothing here
 * prevents work in the field (enforcement is Readiness / Field Operations).
 */

import {FieldValue, getFirestore, Timestamp, Transaction} from
  "firebase-admin/firestore";
import {CallableRequest, HttpsError, onCall} from "firebase-functions/v2/https";
import {logger} from "firebase-functions";
import {
  hasRoleCapability,
  isContentGovernanceAdmin,
  operationalScope,
} from "./permissions";
import {requiredString} from "./safety_plan_model";
import {
  BaselineItem,
  ScheduleBlock,
  formatDay,
  mondayOf,
  siteTimeZone,
  todayInSiteZone,
} from "./schedule_model";
import {
  activityContentHash,
  buildActivityBrief,
  versionCovers,
  VIDEO_LANGUAGES,
} from
  "./video_model";
import {loadCitedBaseline, publishedVideoFor} from "./briefing_satisfaction";
import {createHash} from "crypto";
import {
  FINDING_CATEGORIES,
  FINDING_SEVERITIES,
  FindingKind,
  ReviewStatus,
  confirmationStaleReason,
  currentSiteMonday,
  reopenSignals,
  reviewApplies,
  safetyReviewBlocks,
} from "./safety_review_model";

type Data = FirebaseFirestore.DocumentData;
type Ref = FirebaseFirestore.DocumentReference;

// ------------------------------------------------------------- helpers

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
 * A failed-precondition error.
 *
 * @param {string} message the message.
 * @return {HttpsError} the error.
 */
function precondition(message: string): HttpsError {
  return new HttpsError("failed-precondition", message);
}

/**
 * A required string argument.
 *
 * @param {CallableRequest} request the request.
 * @param {string} field the argument.
 * @param {number} [max] the longest value.
 * @return {string} the value.
 */
function arg(request: CallableRequest, field: string, max = 200): string {
  return requiredString((request.data ?? {})[field], field, max);
}

/** The caller, as far as P1 needs. */
interface Caller {
  uid: string;
  officer: boolean;
  manager: boolean;
  admin: boolean;
}

/**
 * Loads the caller; refuses anyone without an active account.
 *
 * @param {CallableRequest} request the request.
 * @param {string} organizationId the organization.
 * @return {Promise<Caller>} the caller.
 */
async function loadCaller(request: CallableRequest, organizationId: string):
  Promise<Caller> {
  const uid = request.auth?.uid;
  if (!uid) throw denied();
  const db = getFirestore();
  const [profile, membership] = await Promise.all([
    db.doc(`users/${uid}`).get(),
    db.doc(`users/${uid}/memberships/${organizationId}`).get(),
  ]);
  if (profile.data()?.accountStatus !== "active") throw denied();
  return {
    uid,
    officer: hasRoleCapability(membership.data(), "verification.siteSafety"),
    manager: operationalScope(membership.data())?.kind === "organization",
    admin: isContentGovernanceAdmin(profile.data()),
  };
}

/**
 * Authorizes an active Safety Officer (any site of the organization —
 * the existing organisation-wide oversight scope).
 *
 * @param {CallableRequest} request the request.
 * @param {string} organizationId the organization.
 * @return {Promise<string>} the Safety Officer's uid.
 */
async function requireOfficer(request: CallableRequest,
  organizationId: string): Promise<string> {
  const caller = await loadCaller(request, organizationId);
  if (!caller.officer) throw denied();
  return caller.uid;
}

/**
 * Paths for one week.
 *
 * @param {string} organizationId the organization.
 * @param {string} scheduleId the week.
 * @return {object} the references.
 */
function weekRefs(organizationId: string, scheduleId: string) {
  const db = getFirestore();
  const week = db.doc(
    `organizations/${organizationId}/work_schedules/${scheduleId}`);
  return {
    week,
    entry: (entryId: string) => week.collection("entries").doc(entryId),
    review: (entryId: string) =>
      week.collection("safety_reviews").doc(entryId),
    findings: week.collection("safety_findings"),
    history: week.collection("safety_review_history"),
  };
}

/**
 * The content-only issue mirror for the Admin.
 *
 * @param {string} organizationId the organization.
 * @param {string} findingId the finding (same id).
 * @return {Ref} the issue document.
 */
function contentIssueRef(organizationId: string, findingId: string): Ref {
  return getFirestore().doc(
    `organizations/${organizationId}/learning_content_issues/${findingId}`);
}

/**
 * Adds a review-history entry (server-only) and an audit entry to [tx].
 *
 * @param {Transaction} tx the transaction.
 * @param {object} event the event.
 * @param {string} event.organizationId the organization.
 * @param {string} event.scheduleId the week.
 * @param {string} event.kind the event kind.
 * @param {string} event.action the audit action.
 * @param {string | null} event.actorUid who (null: the system).
 * @param {string | null} event.entryId the entry.
 * @param {string | null} event.findingId the finding.
 * @param {Record<string, unknown>} event.details details.
 */
function recordEvent(tx: Transaction, event: {
  organizationId: string;
  scheduleId: string;
  kind: string;
  action: string;
  actorUid: string | null;
  entryId: string | null;
  findingId: string | null;
  details: Record<string, unknown>;
}): void {
  const refs = weekRefs(event.organizationId, event.scheduleId);
  tx.create(refs.history.doc(), {
    kind: event.kind,
    entryId: event.entryId,
    findingId: event.findingId,
    actorUid: event.actorUid,
    details: event.details,
    at: FieldValue.serverTimestamp(),
  });
  tx.set(getFirestore().collection("audit_logs").doc(), {
    organizationId: event.organizationId,
    actorUid: event.actorUid,
    action: event.action,
    targetCollection: "work_schedules",
    targetDocId: event.scheduleId,
    metadata: {entryId: event.entryId, findingId: event.findingId,
      ...event.details},
    createdAt: FieldValue.serverTimestamp(),
  });
}

/**
 * Loads a week and one of its NORMAL, scheduled entries in [tx].
 *
 * @param {Transaction} tx the transaction.
 * @param {string} organizationId the organization.
 * @param {string} scheduleId the week.
 * @param {string} entryId the entry.
 * @return {Promise<object>} the week and entry.
 */
async function loadReviewableEntry(tx: Transaction, organizationId: string,
  scheduleId: string, entryId: string): Promise<{week: Data; entry: Data}> {
  const refs = weekRefs(organizationId, scheduleId);
  const [weekSnap, entrySnap] = await Promise.all([
    tx.get(refs.week), tx.get(refs.entry(entryId)),
  ]);
  const week = weekSnap.data();
  const entry = entrySnap.data();
  if (!week || !entry) {
    throw new HttpsError("not-found", "That scheduled entry does not exist.");
  }
  if (entry.kind !== "normal") {
    throw precondition("Urgent make-safe entries have their own review.");
  }
  if (entry.status !== "scheduled") {
    throw precondition("Only scheduled work is reviewed.");
  }
  // Approved P1 clarification (§S.2 #16): only the current or a future
  // site-local week; past weeks are history.
  const site = (await tx.get(getFirestore().doc(
    `organizations/${organizationId}/sites/${week.siteId}`))).data();
  if (week.weekStart < currentSiteMonday(site)) {
    throw precondition("That week is in the past; its work is no longer " +
      "reviewed. Earlier review records stay as they are.");
  }
  return {week, entry};
}

/**
 * The text of a response or note: 1–1000 characters.
 *
 * @param {CallableRequest} request the request.
 * @param {string} field the argument.
 * @return {string} the text.
 */
function text(request: CallableRequest, field: string): string {
  return arg(request, field, 1000);
}

/**
 * An optional note.
 *
 * @param {unknown} raw the value.
 * @return {string | null} the note.
 */
function optionalNote(raw: unknown): string | null {
  if (raw === undefined || raw === null) return null;
  if (typeof raw !== "string") {
    throw new HttpsError("invalid-argument", "note must be text.");
  }
  const note = raw.trim();
  if (note.length > 1000) {
    throw new HttpsError("invalid-argument",
      "note must be at most 1000 characters.");
  }
  return note || null;
}

// ------------------------------------------------ clearance (R3 hook)

/**
 * An entry's week Monday: its `weekStart`, or (older entries) the date at
 * the end of its `{siteId}_{weekStart}` schedule id.
 *
 * @param {Data} entry the entry.
 * @param {string} scheduleId its week.
 * @return {string} `yyyy-MM-dd`.
 */
function entryWeekStart(entry: Data, scheduleId: string): string {
  return typeof entry.weekStart === "string" ?
    entry.weekStart : scheduleId.slice(-10);
}

/**
 * SERVER-INTERNAL, used by R3's week view: the review summary of one entry
 * for Site Managers and Safety Officers — its status (with the plan-version
 * safety net), whether the review APPLIES (§S.2 #16), the EFFECTIVE
 * confirmation staleness (stored flag or detected now — the same
 * calculation as the queue and entry detail) and open findings.
 *
 * @param {object} p the inputs.
 * @param {string} p.organizationId the organization.
 * @param {string} p.scheduleId the week.
 * @param {string} p.entryId the entry.
 * @param {Data} p.entry the entry.
 * @param {string} p.currentMonday the site's current Monday.
 * @param {Data | undefined} p.review the entry's review record.
 * @param {Data[]} p.findings the entry's findings.
 * @return {Promise<object | null>} the summary (null for make-safe).
 */
export async function entryReviewSummary(p: {
  organizationId: string;
  scheduleId: string;
  entryId: string;
  entry: Data;
  currentMonday: string;
  review: Data | undefined;
  findings: Data[];
}): Promise<Record<string, unknown> | null> {
  if (p.entry.kind !== "normal") return null;
  const status = !p.review ? "pending" :
    p.review.status === "reviewed" &&
      p.review.reviewedBaselineVersionId !== p.entry.baselineVersionId ?
      "pending" : p.review.status;
  const open = p.findings.filter((f) => f.status === "open");
  const stale = await effectiveStaleReason(p.organizationId,
    p.review?.confirmation);
  return {
    status,
    applies: reviewApplies({kind: p.entry.kind, status: p.entry.status,
      weekStart: entryWeekStart(p.entry, p.scheduleId),
      currentMonday: p.currentMonday}),
    confirmationRoute: p.review?.confirmation?.route ?? null,
    confirmationStale: stale !== null,
    openBlocking: open.filter((f) => f.severity === "blocking").length,
    openAdvisory: open.filter((f) => f.severity === "advisory").length,
  };
}

/**
 * SERVER-INTERNAL, called by R3's `entryStatus` (the single clearance
 * calculation): the P1 reasons for one entry (D1).
 *
 * @param {string} organizationId the organization.
 * @param {string} scheduleId the week.
 * @param {string} entryId the entry.
 * @param {Data} entry the entry document.
 * @param {string} currentMonday the site's current Monday
 * ([currentSiteMonday]).
 * @return {Promise<ScheduleBlock[]>} the reasons.
 */
export async function entrySafetyBlocks(organizationId: string,
  scheduleId: string, entryId: string, entry: Data, currentMonday: string):
  Promise<ScheduleBlock[]> {
  if (!reviewApplies({kind: entry.kind, status: entry.status,
    weekStart: entryWeekStart(entry, scheduleId), currentMonday})) {
    return [];
  }
  const refs = weekRefs(organizationId, scheduleId);
  const [review, findings] = await Promise.all([
    refs.review(entryId).get(),
    refs.findings.where("entryId", "==", entryId).get(),
  ]);
  const r = review.data();
  return safetyReviewBlocks({
    kind: entry.kind,
    applies: true,
    entryBaselineVersionId: entry.baselineVersionId,
    review: r ? {status: r.status as ReviewStatus,
      reviewedBaselineVersionId: r.reviewedBaselineVersionId ?? null} :
      undefined,
    openBlockingFindings: findings.docs.filter((d) =>
      d.data().status === "open" && d.data().severity === "blocking").length,
  });
}

/**
 * SERVER-INTERNAL, called by R3's re-base inside the transaction that
 * pins an entry to a new baseline (D2). Reads first; returns the writes.
 * A reviewed entry RE-OPENS when R3 classed its activity
 * `changedActivity` OR its R4 fingerprint changed; otherwise the review
 * is CARRIED FORWARD to the new baseline. Pending or already re-opened
 * reviews are left as they are.
 *
 * @param {Transaction} tx the transaction.
 * @param {object} params the re-base.
 * @param {string} params.organizationId the organization.
 * @param {string} params.scheduleId the week.
 * @param {string} params.entryId the entry.
 * @param {Data} params.entry the entry (before the re-base).
 * @param {string} params.newBaselineVersionId the new baseline.
 * @param {boolean} params.r3ChangedActivity R3's classification.
 * @param {BaselineItem[]} params.items the new baseline's items.
 * @return {Promise<Function>} the writes, to run after other reads.
 */
export async function prepareSafetyReviewRebase(tx: Transaction, params: {
  organizationId: string;
  scheduleId: string;
  entryId: string;
  entry: Data;
  newBaselineVersionId: string;
  r3ChangedActivity: boolean;
  items: BaselineItem[];
}): Promise<() => void> {
  if (params.entry.kind !== "normal") return () => undefined;
  const refs = weekRefs(params.organizationId, params.scheduleId);
  const reviewRef = refs.review(params.entryId);
  const review = (await tx.get(reviewRef)).data();
  if (!review || review.status !== "reviewed") return () => undefined;
  const currentHash = activityContentHash(params.items,
    params.entry.activityItemId);
  const signals = reopenSignals({
    r3ChangedActivity: params.r3ChangedActivity,
    reviewedHash: review.reviewedActivityHash ?? null,
    currentHash,
  });
  return () => {
    if (signals.length > 0) {
      tx.update(reviewRef, {
        status: "reopened",
        reopened: {signals, baselineVersionId: params.newBaselineVersionId,
          at: FieldValue.serverTimestamp()},
        updatedAt: FieldValue.serverTimestamp(),
      });
      recordEvent(tx, {organizationId: params.organizationId,
        scheduleId: params.scheduleId, kind: "reviewReopened",
        action: "safetyReview.reopened", actorUid: null,
        entryId: params.entryId, findingId: null,
        details: {signals, fromBaselineVersionId:
          review.reviewedBaselineVersionId ?? null,
        toBaselineVersionId: params.newBaselineVersionId}});
    } else {
      tx.update(reviewRef, {
        reviewedBaselineVersionId: params.newBaselineVersionId,
        carriedFromBaselineVersionIds: FieldValue.arrayUnion(
          review.reviewedBaselineVersionId ?? null),
        updatedAt: FieldValue.serverTimestamp(),
      });
      recordEvent(tx, {organizationId: params.organizationId,
        scheduleId: params.scheduleId, kind: "reviewCarriedForward",
        action: "safetyReview.carriedForward", actorUid: null,
        entryId: params.entryId, findingId: null,
        details: {fromBaselineVersionId:
          review.reviewedBaselineVersionId ?? null,
        toBaselineVersionId: params.newBaselineVersionId}});
    }
  };
}

/**
 * SERVER-INTERNAL, called after a video version is withdrawn or
 * superseded (D2): marks every CURRENT or FUTURE review confirming
 * [versionId] at [siteId] as stale, returning those entries to the Safety
 * Officer's queue. Never a clearance block. Best effort — the queue also
 * detects staleness itself when it is read.
 *
 * @param {object} params the change.
 * @param {string} params.organizationId the organization.
 * @param {string} params.siteId the video's site.
 * @param {string} params.versionId the version no longer current.
 * @param {string} params.reason why (`videoWithdrawn` | `videoSuperseded`).
 * @param {string | null} params.actorUid who.
 * @return {Promise<number>} how many confirmations were marked.
 */
export async function markVideoConfirmationsStale(params: {
  organizationId: string;
  siteId: string;
  versionId: string;
  reason: "videoWithdrawn" | "videoSuperseded";
  actorUid: string | null;
}): Promise<number> {
  const db = getFirestore();
  const site = (await db.doc(
    `organizations/${params.organizationId}/sites/${params.siteId}`).get())
    .data();
  const monday = mondayOf(todayInSiteZone(new Date(), siteTimeZone(site)));
  const weeks = await db
    .collection(`organizations/${params.organizationId}/work_schedules`)
    .where("siteId", "==", params.siteId)
    .where("weekStart", ">=", monday)
    .get();
  let marked = 0;
  for (const week of weeks.docs) {
    const reviews = await week.ref.collection("safety_reviews")
      .where("confirmation.versionId", "==", params.versionId).get();
    for (const review of reviews.docs) {
      if (await markConfirmationStaleIfCurrent(review.ref, {
        organizationId: params.organizationId, scheduleId: week.id,
        entryId: review.id, versionId: params.versionId,
        reason: params.reason, actorUid: params.actorUid})) {
        marked++;
      }
    }
  }
  return marked;
}

/**
 * Marks ONE review's confirmation stale — but only if, re-read inside the
 * transaction, it still confirms [versionId] and is not already stale. A
 * confirmation the Safety Officer has meanwhile renewed to another version
 * is left untouched (no race). Safe to retry.
 *
 * @param {Ref} reviewRef the review.
 * @param {object} p the change.
 * @param {string} p.organizationId the organization.
 * @param {string} p.scheduleId the week.
 * @param {string} p.entryId the entry.
 * @param {string} p.versionId the version no longer current.
 * @param {string} p.reason why.
 * @param {string | null} p.actorUid who.
 * @return {Promise<boolean>} whether it was marked.
 */
export async function markConfirmationStaleIfCurrent(reviewRef: Ref, p: {
  organizationId: string;
  scheduleId: string;
  entryId: string;
  versionId: string;
  reason: "videoWithdrawn" | "videoSuperseded";
  actorUid: string | null;
}): Promise<boolean> {
  return getFirestore().runTransaction(async (tx) => {
    const current = (await tx.get(reviewRef)).data()?.confirmation;
    if (!current || current.route !== "video" ||
      current.versionId !== p.versionId || current.stale === true) {
      return false;
    }
    tx.update(reviewRef, {
      "confirmation.stale": true,
      "confirmation.staleReason": p.reason,
      "confirmation.staleAt": FieldValue.serverTimestamp(),
      "updatedAt": FieldValue.serverTimestamp(),
    });
    recordEvent(tx, {organizationId: p.organizationId,
      scheduleId: p.scheduleId, kind: "confirmationStale",
      action: "safetyReview.confirmationStale", actorUid: p.actorUid,
      entryId: p.entryId, findingId: null,
      details: {versionId: p.versionId, reason: p.reason}});
    return true;
  });
}

/**
 * Best-effort wrapper for [markVideoConfirmationsStale].
 *
 * @param {object} params as for [markVideoConfirmationsStale].
 */
export async function markVideoConfirmationsStaleQuietly(
  params: Parameters<typeof markVideoConfirmationsStale>[0]
): Promise<void> {
  try {
    await markVideoConfirmationsStale(params);
  } catch (error) {
    logger.error("marking video confirmations stale failed",
      {...params, error: String(error)});
  }
}

/**
 * The confirmation's EFFECTIVE staleness: the stored flag, or detected
 * now from the video's current state.
 *
 * @param {string} organizationId the organization.
 * @param {Data | null | undefined} confirmation the confirmation.
 * @return {Promise<string | null>} the stale reason, or null.
 */
async function effectiveStaleReason(organizationId: string,
  confirmation: Data | null | undefined): Promise<string | null> {
  if (!confirmation || confirmation.route !== "video") return null;
  if (confirmation.stale === true) {
    return confirmation.staleReason ?? "videoSuperseded";
  }
  const db = getFirestore();
  const base = `organizations/${organizationId}/learning_videos/` +
    confirmation.videoId;
  const [video, version] = await Promise.all([
    db.doc(base).get(),
    db.doc(`${base}/video_versions/${confirmation.versionId}`).get(),
  ]);
  return confirmationStaleReason({
    confirmedVersionId: confirmation.versionId,
    versionStatus: version.data()?.status,
    publishedVersionId: video.data()?.published?.versionId,
  });
}

// ------------------------------------------------------------- queue

/**
 * Safety Officer: the review queue — current and future weeks' scheduled
 * NORMAL entries, across every site of the organization (or one site),
 * with their review state, confirmation staleness and open findings.
 * `includeReviewed` adds entries that need nothing now.
 */
export const getSafetyReviewQueue = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const data = request.data ?? {};
  const siteFilter = typeof data.siteId === "string" && data.siteId.trim() ?
    data.siteId.trim() : null;
  const includeReviewed = data.includeReviewed === true;
  await requireOfficer(request, organizationId);
  const db = getFirestore();
  // A week starting up to 8 days before today (UTC) can still be current
  // in some site's time zone; each site's own Monday is applied below.
  const earliest = formatDay(new Date(Date.now() - 8 * 86400000));
  let weeksQuery: FirebaseFirestore.Query = db
    .collection(`organizations/${organizationId}/work_schedules`);
  weeksQuery = siteFilter ?
    weeksQuery.where("siteId", "==", siteFilter)
      .where("weekStart", ">=", earliest) :
    weeksQuery.where("weekStart", ">=", earliest);
  const weeks = await weeksQuery.get();
  const sites = new Map<string, Data | undefined>();
  const items: Record<string, unknown>[] = [];
  for (const week of weeks.docs) {
    const w = week.data();
    if (!sites.has(w.siteId)) {
      sites.set(w.siteId, (await db.doc(
        `organizations/${organizationId}/sites/${w.siteId}`).get()).data());
    }
    const site = sites.get(w.siteId);
    const monday = mondayOf(todayInSiteZone(new Date(), siteTimeZone(site)));
    if (w.weekStart < monday) continue;
    const [entries, reviews, findings] = await Promise.all([
      week.ref.collection("entries").where("status", "==", "scheduled").get(),
      week.ref.collection("safety_reviews").get(),
      week.ref.collection("safety_findings").get(),
    ]);
    const reviewById = new Map(reviews.docs.map((d) => [d.id, d.data()]));
    for (const e of entries.docs) {
      if (e.data().kind !== "normal") continue;
      const review = reviewById.get(e.id);
      const status: ReviewStatus = !review ? "pending" :
        review.status === "reviewed" &&
          review.reviewedBaselineVersionId !== e.data().baselineVersionId ?
          "pending" :
          review.status;
      const stale = await effectiveStaleReason(organizationId,
        review?.confirmation);
      const open = findings.docs.filter((f) =>
        f.data().entryId === e.id && f.data().status === "open");
      // An open BLOCKING finding keeps the entry in the queue until a
      // Safety Officer closes it — before AND after any Site Manager
      // response. Advisory findings show only once responded (unchanged).
      const needsAttention = status !== "reviewed" || stale !== null ||
        open.some((f) => f.data().severity === "blocking") ||
        open.some((f) => (f.data().responses ?? []).length > 0);
      if (!needsAttention && !includeReviewed) continue;
      items.push({
        scheduleId: week.id,
        siteId: w.siteId,
        siteName: site?.name ?? "",
        weekStart: w.weekStart,
        weekStatus: w.status,
        onCurrentBaseline: w.baselineVersionId ===
          site?.activeBaseline?.versionId,
        entryId: e.id,
        activityItemId: e.data().activityItemId,
        activityName: e.data().activityName,
        days: e.data().days ?? [],
        reviewStatus: status,
        reopenSignals: status === "reopened" ?
          review?.reopened?.signals ?? [] : [],
        confirmationStaleReason: stale,
        openBlocking: open.filter((f) => f.data().severity === "blocking")
          .length,
        openAdvisory: open.filter((f) => f.data().severity === "advisory")
          .length,
        awaitingClosure: open.filter((f) =>
          (f.data().responses ?? []).length > 0).length,
      });
    }
  }
  items.sort((a, b) => `${a.weekStart}${a.siteName}`
    .localeCompare(`${b.weekStart}${b.siteName}`));
  return {items};
});

// ------------------------------------------------------------- detail

/**
 * One entry's review, findings and the confirmable approved content. The
 * Safety Officer sees everything; the Site Manager sees the review state
 * and the findings (to respond). Nobody else — not the Admin (who uses the
 * content-only issues), not Foremen or Workers.
 */
export const getEntrySafetyReview = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const scheduleId = arg(request, "scheduleId");
  const entryId = arg(request, "entryId", 128);
  const caller = await loadCaller(request, organizationId);
  if (!caller.officer && !caller.manager) throw denied();
  const refs = weekRefs(organizationId, scheduleId);
  const [weekSnap, entrySnap, reviewSnap, findings, history] =
    await Promise.all([
      refs.week.get(), refs.entry(entryId).get(), refs.review(entryId).get(),
      refs.findings.where("entryId", "==", entryId).get(),
      refs.history.where("entryId", "==", entryId).get(),
    ]);
  const week = weekSnap.data();
  const entry = entrySnap.data();
  if (!week || !entry) {
    throw new HttpsError("not-found", "That scheduled entry does not exist.");
  }
  const review = reviewSnap.data();
  const {site, baseline, items} = await loadCitedBaseline(organizationId,
    week.siteId);
  const applies = reviewApplies({kind: entry.kind, status: entry.status,
    weekStart: week.weekStart, currentMonday: currentSiteMonday(site)});
  const videos = (await getFirestore()
    .collection(`organizations/${organizationId}/learning_videos`)
    .get()).docs
    .map((d) => ({id: d.id, ...d.data()} as Data));
  const workTypeKeys = buildActivityBrief(items, entry.activityItemId)
    .workTypeKeys;
  const covering = baseline ?
    publishedVideoFor(videos, baseline.versionId, entry.activityItemId,
      workTypeKeys, week.siteId) :
    undefined;
  const coveringDoc = covering ?
    videos.find((v) => v.id === covering.videoId) : undefined;
  const iso = (v: unknown) => v instanceof Timestamp ?
    v.toDate().toISOString() : null;
  return {
    scheduleId,
    entryId,
    siteId: week.siteId,
    weekStart: week.weekStart,
    activityItemId: entry.activityItemId,
    activityName: entry.activityName,
    kind: entry.kind,
    entryStatus: entry.status,
    requirements: entry.requirements ?? null,
    onCurrentBaseline: week.baselineVersionId === baseline?.versionId,
    // Past-week or non-scheduled entries stay readable but are no longer
    // reviewed (§S.2 #16); the server refuses new reviews and findings.
    applies,
    canReview: caller.officer && applies,
    canRespondOperational: caller.manager,
    review: review ? {
      status: review.status === "reviewed" &&
        review.reviewedBaselineVersionId !== entry.baselineVersionId ?
        "pending" : review.status,
      round: review.round ?? 0,
      reviewedBy: review.reviewedBy ?? null,
      reviewedAt: iso(review.reviewedAt),
      note: caller.officer ? review.note ?? null : null,
      reopenSignals: review.reopened?.signals ?? [],
      confirmation: review.confirmation ? {
        ...review.confirmation,
        staleAt: iso(review.confirmation.staleAt),
        stale: (await effectiveStaleReason(organizationId,
          review.confirmation)) !== null,
      } : null,
    } : {status: "pending", round: 0, confirmation: null},
    coveringVideo: covering ? {
      videoId: covering.videoId,
      versionId: covering.versionId,
      versionNumber: covering.versionNumber,
      title: coveringDoc?.title ?? "",
      languages: Object.keys(covering.languages ?? {}),
    } : null,
    findings: findings.docs.map((d) => {
      const f = d.data();
      return {
        findingId: d.id, kind: f.kind, category: f.category,
        severity: f.severity, text: f.text, status: f.status,
        videoId: f.videoId ?? null, versionId: f.versionId ?? null,
        raisedBy: f.raisedBy, raisedAt: iso(f.raisedAt),
        responses: (f.responses ?? []).map((r: Data) => ({
          by: r.by, role: r.role, text: r.text, at: iso(r.at)})),
        closedBy: f.closedBy ?? null, closedAt: iso(f.closedAt),
        closeNote: f.closeNote ?? null,
      };
    }),
    history: caller.officer ? history.docs.map((d) => ({
      kind: d.data().kind, actorUid: d.data().actorUid ?? null,
      findingId: d.data().findingId ?? null, at: iso(d.data().at),
      details: d.data().details ?? {},
    })).sort((a, b) => (a.at ?? "").localeCompare(b.at ?? "")) : [],
  };
});

// ------------------------------------------------------------- review

/**
 * Safety Officer: records the review of one scheduled NORMAL entry on the
 * site's CURRENT baseline, with the confirmation of the applicable
 * approved learning content: either the activity's CURRENT published
 * video version (that covers the activity under this baseline) and the
 * languages it applies in, or — with a reason — the in-person briefing
 * route. Confirming never changes a video (content approval is the
 * Admin's, after the in-person review). Records the baseline and R4
 * fingerprint reviewed, for D2. May be repeated (a new round).
 */
export const recordEntrySafetyReview = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const scheduleId = arg(request, "scheduleId");
  const entryId = arg(request, "entryId", 128);
  const data = request.data ?? {};
  const note = optionalNote(data.note);
  const raw = (data.confirmation ?? {}) as Record<string, unknown>;
  let confirmation: Record<string, unknown>;
  if (raw.route === "video") {
    const languages = raw.languages;
    if (!Array.isArray(languages) || languages.length === 0 ||
      !languages.every((l) => (VIDEO_LANGUAGES as readonly unknown[])
        .includes(l))) {
      throw new HttpsError("invalid-argument",
        "confirmation.languages must list en and/or sw.");
    }
    confirmation = {
      route: "video",
      videoId: requiredString(raw.videoId, "confirmation.videoId", 128),
      versionId: requiredString(raw.versionId, "confirmation.versionId",
        128),
      languages: Array.from(new Set(languages as string[])),
    };
  } else if (raw.route === "inPersonBriefing") {
    confirmation = {
      route: "inPersonBriefing",
      reason: requiredString(raw.reason, "confirmation.reason", 1000),
    };
  } else {
    throw new HttpsError("invalid-argument",
      "confirmation.route must be video or inPersonBriefing.");
  }
  const officer = await requireOfficer(request, organizationId);
  const db = getFirestore();
  const refs = weekRefs(organizationId, scheduleId);
  const result = await db.runTransaction(async (tx) => {
    const {week, entry} = await loadReviewableEntry(tx, organizationId,
      scheduleId, entryId);
    const siteSnap = await tx.get(db.doc(
      `organizations/${organizationId}/sites/${week.siteId}`));
    const baseline = siteSnap.data()?.activeBaseline ?? null;
    if (!baseline || week.baselineVersionId !== baseline.versionId ||
      entry.baselineVersionId !== baseline.versionId) {
      throw precondition("This week is not on the site's current baseline; " +
        "the schedule switch-over must complete first.");
    }
    const itemsSnap = await tx.get(db.collection(
      `organizations/${organizationId}/safety_plans/${baseline.planId}/` +
      `versions/${baseline.versionId}/items`));
    const items: BaselineItem[] = itemsSnap.docs.map((d) => ({
      id: d.id, type: d.data().type,
      parentItemId: d.data().parentItemId ?? null,
      status: d.data().status,
      verificationStatus: d.data().verificationStatus,
      fields: d.data().fields ?? {},
      carriedFromVersionId: d.data().carriedFromVersionId ?? null,
      correctionCount: d.data().correctionCount ?? 0,
    }));
    const hash = activityContentHash(items, entry.activityItemId);
    if (!hash) {
      throw precondition("That activity is not in the current baseline.");
    }
    if (confirmation.route === "video") {
      const videoPath = `organizations/${organizationId}/learning_videos/` +
        confirmation.videoId;
      const [video, version] = await Promise.all([
        tx.get(db.doc(videoPath)),
        tx.get(db.doc(`${videoPath}/video_versions/` +
          confirmation.versionId)),
      ]);
      const v = version.data();
      if (!video.exists || video.data()?.siteId !== week.siteId || !v ||
        v.status !== "published" ||
        video.data()?.published?.versionId !== confirmation.versionId ||
        !versionCovers(v as never, baseline.versionId,
          entry.activityItemId)) {
        throw precondition("Only the activity's current published video " +
          "version that covers this baseline can be confirmed.");
      }
      const missing = (confirmation.languages as string[])
        .filter((l) => !v.languages?.[l]);
      if (missing.length > 0) {
        throw precondition("That version has no video in: " +
          missing.join(", "));
      }
      confirmation = {...confirmation, versionNumber: v.versionNumber,
        stale: false, staleReason: null, staleAt: null};
    }
    const reviewRef = refs.review(entryId);
    const previous = (await tx.get(reviewRef)).data();
    const round = (previous?.round ?? 0) + 1;
    tx.set(reviewRef, {
      organizationId,
      siteId: week.siteId,
      scheduleId,
      entryId,
      activityItemId: entry.activityItemId,
      status: "reviewed",
      round,
      reviewedBy: officer,
      reviewedAt: FieldValue.serverTimestamp(),
      note,
      reviewedBaselineVersionId: baseline.versionId,
      reviewedActivityHash: hash,
      carriedFromBaselineVersionIds: [],
      reopened: null,
      confirmation,
      updatedAt: FieldValue.serverTimestamp(),
    });
    recordEvent(tx, {organizationId, scheduleId, kind: "reviewRecorded",
      action: "safetyReview.recorded", actorUid: officer, entryId,
      findingId: null, details: {round, route: confirmation.route,
        videoId: confirmation.videoId ?? null,
        versionId: confirmation.versionId ?? null,
        previousStatus: previous?.status ?? "pending",
        baselineVersionId: baseline.versionId}});
    return {round};
  });
  return {scheduleId, entryId, status: "reviewed", round: result.round};
});

// ------------------------------------------------------------- findings

/**
 * Safety Officer: raises a finding on one scheduled NORMAL entry —
 * `operational` (the Site Manager responds) or `learningContent` (the
 * Admin responds, through a content-only issue). `blocking` findings keep
 * the entry from being displayed as cleared until a Safety Officer closes
 * them (D1); `advisory` ones never affect clearance.
 */
export const raiseSafetyFinding = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const scheduleId = arg(request, "scheduleId");
  const entryId = arg(request, "entryId", 128);
  const data = request.data ?? {};
  const kind = data.kind as FindingKind;
  if (!Object.keys(FINDING_CATEGORIES).includes(kind)) {
    throw new HttpsError("invalid-argument",
      "kind must be operational or learningContent.");
  }
  const categories = FINDING_CATEGORIES[kind] as readonly string[];
  if (!categories.includes(data.category)) {
    throw new HttpsError("invalid-argument",
      "category must be one of: " + categories.join(", "));
  }
  if (!(FINDING_SEVERITIES as readonly unknown[]).includes(data.severity)) {
    throw new HttpsError("invalid-argument",
      "severity must be blocking or advisory.");
  }
  const findingText = text(request, "text");
  const videoId = kind === "learningContent" && typeof data.videoId ===
    "string" && data.videoId.trim() ? data.videoId.trim() : null;
  const requestId = data.requestId;
  if (typeof requestId !== "string" ||
    !/^[A-Za-z0-9_-]{8,64}$/.test(requestId)) {
    throw new HttpsError("invalid-argument",
      "requestId must be 8-64 letters, digits, '-' or '_' (generated once " +
        "per finding by the client and reused on retry).");
  }
  const officer = await requireOfficer(request, organizationId);
  const db = getFirestore();
  const refs = weekRefs(organizationId, scheduleId);
  // IDEMPOTENT: the finding id is derived from the Safety Officer, the
  // entry and the client's request id, so a retry after a lost reply
  // finds the original finding instead of creating a second one. Distinct
  // requests (distinct request ids) stay independently creatable.
  const findingId = createHash("sha256")
    .update(`${organizationId}|${officer}|${scheduleId}|${entryId}|` +
      requestId)
    .digest("hex").slice(0, 40);
  const findingRef = db.doc(
    `organizations/${organizationId}/learning_content_issues/${findingId}`);
  const outcome = await db.runTransaction(async (tx) => {
    const {week, entry} = await loadReviewableEntry(tx, organizationId,
      scheduleId, entryId);
    const existing = (await tx.get(refs.findings.doc(findingId))).data();
    if (existing) {
      const same = existing.kind === kind &&
        existing.category === data.category &&
        existing.severity === data.severity &&
        existing.text === findingText &&
        (existing.videoId ?? null) === videoId &&
        existing.raisedBy === officer;
      if (!same) {
        throw new HttpsError("already-exists",
          "That requestId was already used for a different finding.");
      }
      // A retry: nothing is written again (no duplicate audit either).
      return {alreadyRecorded: true};
    }
    let videoTitle: string | null = null;
    if (videoId) {
      const video = (await tx.get(db.doc(
        `organizations/${organizationId}/learning_videos/${videoId}`)))
        .data();
      if (!video || video.siteId !== week.siteId) {
        throw new HttpsError("invalid-argument",
          "That video is not a video of this site.");
      }
      videoTitle = video.title ?? null;
    }
    const finding = {
      organizationId,
      siteId: week.siteId,
      scheduleId,
      weekStart: week.weekStart,
      entryId,
      activityItemId: entry.activityItemId,
      activityName: entry.activityName ?? "",
      kind,
      category: data.category,
      severity: data.severity,
      text: findingText,
      videoId,
      status: "open",
      responses: [],
      raisedBy: officer,
      raisedAt: FieldValue.serverTimestamp(),
    };
    tx.create(refs.findings.doc(findingRef.id), finding);
    if (kind === "learningContent") {
      // Content only: no schedule, crew, dates or people.
      tx.create(findingRef, {
        organizationId,
        siteId: week.siteId,
        activityItemId: entry.activityItemId,
        activityName: entry.activityName ?? "",
        category: data.category,
        severity: data.severity,
        text: findingText,
        videoId,
        videoTitle,
        status: "open",
        responses: [],
        raisedAt: FieldValue.serverTimestamp(),
        // Server-side locator only; never returned to the Admin.
        scheduleId,
      });
    }
    recordEvent(tx, {organizationId, scheduleId, kind: "findingRaised",
      action: "safetyReview.findingRaised", actorUid: officer, entryId,
      findingId: findingRef.id, details: {kind, category: data.category,
        severity: data.severity, requestId}});
    return {alreadyRecorded: false};
  });
  return {scheduleId, entryId, findingId: findingRef.id,
    alreadyRecorded: outcome.alreadyRecorded};
});

/**
 * Appends a response to an open finding in [tx] (the finding stays OPEN —
 * only a Safety Officer closes it).
 *
 * @param {Transaction} tx the transaction.
 * @param {object} p the response.
 * @return {Promise<void>} when written.
 */
async function writeResponse(tx: Transaction, p: {
  organizationId: string;
  scheduleId: string;
  findingId: string;
  kind: FindingKind;
  role: "siteManager" | "admin";
  uid: string;
  response: string;
}): Promise<void> {
  const refs = weekRefs(p.organizationId, p.scheduleId);
  const findingRef = refs.findings.doc(p.findingId);
  const finding = (await tx.get(findingRef)).data();
  if (!finding || finding.kind !== p.kind) {
    throw new HttpsError("not-found", "That finding does not exist.");
  }
  if (finding.status !== "open") throw precondition("It is already closed.");
  const issueRef = contentIssueRef(p.organizationId, p.findingId);
  const issue = p.kind === "learningContent" ?
    (await tx.get(issueRef)).data() : undefined;
  const response = {by: p.uid, role: p.role, text: p.response,
    at: Timestamp.now()};
  tx.update(findingRef, {responses: FieldValue.arrayUnion(response),
    updatedAt: FieldValue.serverTimestamp()});
  if (issue) {
    tx.update(issueRef, {responses: FieldValue.arrayUnion(response),
      updatedAt: FieldValue.serverTimestamp()});
  }
  recordEvent(tx, {organizationId: p.organizationId,
    scheduleId: p.scheduleId, kind: "findingResponded",
    action: "safetyReview.findingResponded", actorUid: p.uid,
    entryId: finding.entryId, findingId: p.findingId,
    details: {role: p.role}});
}

/**
 * Site Manager: responds to an OPERATIONAL finding (D5). It stays open:
 * only a Safety Officer closes it.
 */
export const respondToSafetyFinding = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const scheduleId = arg(request, "scheduleId");
  const findingId = arg(request, "findingId", 128);
  const response = text(request, "response");
  const caller = await loadCaller(request, organizationId);
  if (!caller.manager) throw denied();
  await getFirestore().runTransaction((tx) => writeResponse(tx, {
    organizationId, scheduleId, findingId, kind: "operational",
    role: "siteManager", uid: caller.uid, response}));
  return {scheduleId, findingId, status: "open"};
});

/**
 * Admin (content governance): the LEARNING-CONTENT issues raised by Safety
 * Officers — content only (site, activity, video, category, text,
 * responses, status). Safety Officers may read them too.
 */
export const listLearningContentIssues = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const caller = await loadCaller(request, organizationId);
  if (!caller.admin && !caller.officer) throw denied();
  const snapshot = await getFirestore()
    .collection(`organizations/${organizationId}/learning_content_issues`)
    .get();
  const iso = (v: unknown) => v instanceof Timestamp ?
    v.toDate().toISOString() : null;
  return {
    canRespond: caller.admin,
    issues: snapshot.docs.map((d) => {
      const i = d.data();
      return {
        issueId: d.id, siteId: i.siteId, activityItemId: i.activityItemId,
        activityName: i.activityName, category: i.category,
        severity: i.severity, text: i.text, videoId: i.videoId ?? null,
        videoTitle: i.videoTitle ?? null, status: i.status,
        responses: (i.responses ?? []).map((r: Data) => ({
          role: r.role, text: r.text, at: iso(r.at)})),
        raisedAt: iso(i.raisedAt), closedAt: iso(i.closedAt),
        closeNote: i.closeNote ?? null,
      };
    }).sort((a, b) => (b.raisedAt ?? "").localeCompare(a.raisedAt ?? "")),
  };
});

/**
 * Admin: responds to a LEARNING-CONTENT issue (D5), e.g. "new version in
 * preparation". It stays open: only a Safety Officer closes it.
 */
export const respondToLearningContentIssue = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const issueId = arg(request, "issueId", 128);
  const response = text(request, "response");
  const caller = await loadCaller(request, organizationId);
  if (!caller.admin) throw denied();
  const issue = (await contentIssueRef(organizationId, issueId).get()).data();
  if (!issue) throw new HttpsError("not-found", "That issue does not exist.");
  await getFirestore().runTransaction((tx) => writeResponse(tx, {
    organizationId, scheduleId: issue.scheduleId, findingId: issueId,
    kind: "learningContent", role: "admin", uid: caller.uid, response}));
  return {issueId, status: "open"};
});

/**
 * Safety Officer ONLY: closes a finding (D5), with a note. Nobody else —
 * not the Site Manager, not the Admin — can close or override it.
 */
export const closeSafetyFinding = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const scheduleId = arg(request, "scheduleId");
  const findingId = arg(request, "findingId", 128);
  const note = text(request, "note");
  const officer = await requireOfficer(request, organizationId);
  const db = getFirestore();
  const refs = weekRefs(organizationId, scheduleId);
  await db.runTransaction(async (tx) => {
    const findingRef = refs.findings.doc(findingId);
    const finding = (await tx.get(findingRef)).data();
    if (!finding) {
      throw new HttpsError("not-found", "That finding does not exist.");
    }
    if (finding.status !== "open") throw precondition("It is already closed.");
    const issueRef = contentIssueRef(organizationId, findingId);
    const issue = finding.kind === "learningContent" ?
      (await tx.get(issueRef)).data() : undefined;
    const closed = {status: "closed", closedBy: officer,
      closedAt: FieldValue.serverTimestamp(), closeNote: note,
      updatedAt: FieldValue.serverTimestamp()};
    tx.update(findingRef, closed);
    if (issue) {
      tx.update(issueRef, {status: "closed",
        closeNote: note,
        closedAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp()});
    }
    recordEvent(tx, {organizationId, scheduleId, kind: "findingClosed",
      action: "safetyReview.findingClosed", actorUid: officer,
      entryId: finding.entryId, findingId,
      details: {severity: finding.severity, kind: finding.kind}});
  });
  return {scheduleId, findingId, status: "closed"};
});
