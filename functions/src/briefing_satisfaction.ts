/**
 * R4 — settles R3 BRIEFING REQUIREMENTS from evidence.
 *
 * A requirement (`briefing_requirements/{versionId}_{activityId}_{uid}`)
 * is `satisfied` only by that person's OWN acknowledgement of:
 *  1. a video version that covers the activity and is accurate for the
 *     requirement's baseline (`versionCovers`) — published, possibly
 *     since superseded, never withdrawn; or
 *  2. an in-person alternative briefing for the same baseline and
 *     activity, which they acknowledged themselves
 *     (`alternative_briefings/{id}/acknowledgements/{uid}`) — recorded as
 *     such, with `videoWatched: false`; the video stays due as a
 *     NON-blocking follow-up (`videoFollowUp`). It meets only that one
 *     requirement: Stop Work, plan gaps and every other block still apply.
 * Otherwise it stays (or returns to) `required`, which keeps blocking the
 * work in R3 (`getScheduledActivityStatus`).
 *
 * Reconciliation runs AFTER the writes that create or change evidence or
 * requirements, so a failure leaves a requirement `required` — the safe
 * side. Every status change is written to the requirement's `history`;
 * a satisfied requirement that is re-opened (e.g. its video was
 * withdrawn) is also audited.
 */

import {FieldValue, getFirestore} from "firebase-admin/firestore";
import {logger} from "firebase-functions";
import {BaselineItem} from "./schedule_model";
import {activityWorkTypeKeys, sharesWorkType} from "./activity_work_types";
import {
  CitedItem,
  RequirementOutcome,
  activityContentHash,
  requirementOutcome,
  versionCovers,
} from "./video_model";

type Data = FirebaseFirestore.DocumentData;
type Snapshot = FirebaseFirestore.QueryDocumentSnapshot |
  FirebaseFirestore.DocumentSnapshot;

/**
 * The site, its active baseline and that version's items, with their
 * source citations.
 *
 * @param {string} organizationId the organization.
 * @param {string} siteId the site.
 * @return {Promise<object>} the site, baseline and items.
 */
export async function loadCitedBaseline(
  organizationId: string,
  siteId: string
): Promise<{site: Data | undefined; baseline: Data | null;
  items: CitedItem[]}> {
  const db = getFirestore();
  const site = (await db.doc(`organizations/${organizationId}/sites/${siteId}`)
    .get()).data();
  const baseline = site?.activeBaseline ?? null;
  if (!baseline) return {site, baseline: null, items: []};
  const snapshot = await db.collection(`organizations/${organizationId}/` +
    `safety_plans/${baseline.planId}/versions/${baseline.versionId}/items`)
    .get();
  return {
    site,
    baseline,
    items: snapshot.docs.map((d) => toCitedItem(d.id, d.data())),
  };
}

/**
 * The evidence view of one baseline item.
 *
 * @param {string} id the item id.
 * @param {Data} data the item document.
 * @return {CitedItem} the view.
 */
export function toCitedItem(id: string, data: Data): CitedItem {
  return {
    id,
    type: data.type,
    parentItemId: data.parentItemId ?? null,
    status: data.status,
    verificationStatus: data.verificationStatus,
    fields: data.fields ?? {},
    carriedFromVersionId: data.carriedFromVersionId ?? null,
    correctionCount: data.correctionCount ?? 0,
    citations: Array.isArray(data.citations) ? data.citations : [],
  };
}

/** Caches shared by one reconciliation run. */
class EvidenceCache {
  private acks = new Map<string, Promise<Data[]>>();
  private alternative = new Map<string, Promise<Data[]>>();
  private versions = new Map<string, Promise<Data | undefined>>();
  private videos = new Map<string, Promise<Data[]>>();
  private workTypes = new Map<string, Promise<string[]>>();
  private daily = new Map<string, Promise<Data[]>>();

  /**
   * @param {string} organizationId the organization.
   */
  constructor(private readonly organizationId: string) {}

  /**
   * A person's acknowledgements.
   *
   * @param {string} uid the person.
   * @return {Promise<Data[]>} their acknowledgements, with ids.
   */
  acknowledgements(uid: string): Promise<Data[]> {
    let found = this.acks.get(uid);
    if (!found) {
      found = getFirestore()
        .collection(
          `organizations/${this.organizationId}/learning_acknowledgements`)
        .where("workerUid", "==", uid).get()
        .then((s) => s.docs.map((d) => ({id: d.id, ...d.data()})));
      this.acks.set(uid, found);
    }
    return found;
  }

  /**
   * The in-person briefings that name a person.
   *
   * @param {string} uid the person.
   * @return {Promise<Data[]>} the briefings, with ids.
   */
  briefings(uid: string): Promise<Data[]> {
    let found = this.alternative.get(uid);
    if (!found) {
      found = getFirestore()
        .collection(
          `organizations/${this.organizationId}/alternative_briefings`)
        .where("workerUids", "array-contains", uid).get()
        .then((s) => s.docs.map((d) => ({id: d.id, ...d.data()})));
      this.alternative.set(uid, found);
    }
    return found;
  }

  /**
   * Published daily text briefings for a site and Safety Plan baseline.
   * @param {string} siteId The site.
   * @param {string} baselineVersionId The verified Safety Plan baseline.
   * @return {Promise<Data[]>} The briefings, with their document ids.
   */
  dailyBriefings(siteId: string, baselineVersionId: string): Promise<Data[]> {
    const key = `${siteId}/${baselineVersionId}`;
    let found = this.daily.get(key);
    if (!found) {
      found = getFirestore().collection(
        `organizations/${this.organizationId}/sites/${siteId}/daily_briefings`)
        .where("baselineVersionId", "==", baselineVersionId).get()
        .then((s) => s.docs.map((d) => ({id: d.id, ...d.data()})));
      this.daily.set(key, found);
    }
    return found;
  }

  /**
   * Whether [uid] acknowledged [briefingId].
   * @param {string} siteId The site.
   * @param {string} briefingId The daily briefing.
   * @param {string} uid The assigned crew member.
   * @return {Promise<boolean>} Whether an acknowledgement exists.
   */
  async dailyBriefingAcknowledged(siteId: string, briefingId: string,
    uid: string): Promise<boolean> {
    return (await getFirestore().doc(`organizations/${this.organizationId}/` +
      `sites/${siteId}/daily_briefings/${briefingId}/acknowledgements/${uid}`)
      .get()).exists;
  }

  /**
   * One video version.
   *
   * @param {string} videoId the video.
   * @param {string} versionId the version.
   * @return {Promise<Data | undefined>} the version.
   */
  version(videoId: string, versionId: string): Promise<Data | undefined> {
    const key = `${videoId}/${versionId}`;
    let found = this.versions.get(key);
    if (!found) {
      found = getFirestore().doc(`organizations/${this.organizationId}/` +
        `learning_videos/${videoId}/video_versions/${versionId}`).get()
        .then((s) => s.data());
      this.versions.set(key, found);
    }
    return found;
  }

  /**
   * A site's videos.
   *
   * @param {string} siteId the site.
   * @return {Promise<Data[]>} the video documents.
   */
  siteVideos(siteId: string): Promise<Data[]> {
    let found = this.videos.get(siteId);
    if (!found) {
      found = getFirestore()
        .collection(`organizations/${this.organizationId}/learning_videos`)
        .get()
        .then((s) => s.docs.map((d) => ({id: d.id, ...d.data()})));
      this.videos.set(siteId, found);
    }
    return found;
  }

  /**
   * The normalized work types of a requirement, including legacy plans.
   *
   * @param {Data} requirement the requirement.
   * @return {Promise<string[]>} the work-type keys.
   */
  requirementWorkTypes(requirement: Data): Promise<string[]> {
    if (Array.isArray(requirement.workTypeKeys) &&
      requirement.workTypeKeys.length > 0) {
      return Promise.resolve(requirement.workTypeKeys);
    }
    const key = `${requirement.planId}/${requirement.baselineVersionId}/` +
      requirement.activityItemId;
    let found = this.workTypes.get(key);
    if (!found) {
      found = (async () => {
        const base = `organizations/${this.organizationId}/safety_plans/` +
          `${requirement.planId}/versions/${requirement.baselineVersionId}` +
          "/items";
        const activity = (await getFirestore().doc(
          `${base}/${requirement.activityItemId}`).get()).data();
        if (!activity) return [];
        const packageItem = activity.parentItemId ?
          (await getFirestore().doc(
            `${base}/${activity.parentItemId}`).get()).data() : undefined;
        return activityWorkTypeKeys(activity.fields ?? {},
          packageItem?.fields);
      })();
      this.workTypes.set(key, found);
    }
    return found;
  }
}

/**
 * The published video of [siteId] that covers [activityId] under
 * [baselineVersionId], if any.
 *
 * @param {Data[]} videos the site's videos.
 * @param {string} baselineVersionId the baseline.
 * @param {string} activityId the activity.
 * @param {string[]} workTypeKeys the activity's normalized work types.
 * @param {string} siteId the activity's site.
 * @return {Data | undefined} the video's `published` summary, with its id.
 */
export function publishedVideoFor(
  videos: readonly Data[],
  baselineVersionId: string,
  activityId: string,
  workTypeKeys: readonly string[] = [],
  siteId?: string
): (Data & {videoId: string}) | undefined {
  let sharedMatch: (Data & {videoId: string}) | undefined;
  for (const video of videos) {
    const published = video.published;
    const shared = published &&
      published.versionId === video.sharedWorkTypeApprovalVersionId &&
      Array.isArray(published.sharedWorkTypeKeys) &&
      typeof published.sharedWorkTypeApprovedBy === "string";
    const direct = published && (!siteId || video.siteId === siteId) &&
      versionCovers({status: "published",
        activityItemIds: published.activityItemIds ?? [],
        coveredBaselineVersionIds: published.coveredBaselineVersionIds ?? []},
      baselineVersionId, activityId);
    const crossProject = published && shared && sharesWorkType(
      published.sharedWorkTypeKeys, workTypeKeys);
    if (published && direct) {
      return {...published, videoId: video.id};
    }
    if (published && crossProject && !sharedMatch) {
      sharedMatch = {...published, videoId: video.id};
    }
  }
  return sharedMatch;
}

/**
 * Evaluates one requirement's evidence.
 *
 * @param {EvidenceCache} cache the run's cache.
 * @param {Data} requirement the requirement document.
 * @return {Promise<RequirementOutcome>} the outcome.
 */
async function evaluate(
  cache: EvidenceCache,
  requirement: Data
): Promise<RequirementOutcome> {
  const {workerUid, baselineVersionId, activityItemId, siteId} = requirement;
  const workTypeKeys = await cache.requirementWorkTypes(requirement);
  const acks = await cache.acknowledgements(workerUid);
  let video: {acknowledgementId: string; videoId: string;
    versionId: string} | null = null;
  let briefing: {acknowledgementId: string; briefingId: string} | null = null;
  for (const ack of acks) {
    const subject = ack.subject ?? {};
    const matchesDirectly =
      (subject.activityItemIds ?? []).includes(activityItemId);
    const matchesShared = sharesWorkType(
      subject.sharedWorkTypeKeys ?? [], workTypeKeys);
    if (subject.kind === "video" && !video &&
      (matchesDirectly || matchesShared)) {
      const version = await cache.version(subject.videoId, subject.versionId);
      if (versionCovers(version as never, baselineVersionId,
        activityItemId, workTypeKeys)) {
        video = {acknowledgementId: ack.id, videoId: subject.videoId,
          versionId: subject.versionId};
      }
    }
  }
  // In-person briefings are a separate record: one counts only once THIS
  // person acknowledged it themselves, and only for its own baseline and
  // activity.
  for (const b of await cache.briefings(workerUid)) {
    if (!briefing && b.baselineVersionId === baselineVersionId &&
      b.activityItemId === activityItemId &&
      (b.acknowledgedBy ?? []).includes(workerUid)) {
      briefing = {acknowledgementId: `${b.id}/${workerUid}`,
        briefingId: b.id};
    }
  }
  let dailyBriefing: {acknowledgementId: string; briefingId: string} | null =
    null;
  for (const daily of await cache.dailyBriefings(siteId, baselineVersionId)) {
    if (dailyBriefing) break;
    if (daily.status === "published" &&
      daily.activityItemId === activityItemId &&
      (daily.recipients ?? []).includes(workerUid)) {
      const acknowledged = (daily.acknowledgedBy ?? []).includes(workerUid) ||
        await cache.dailyBriefingAcknowledged(siteId, daily.id, workerUid);
      if (!acknowledged) continue;
      dailyBriefing = {
        acknowledgementId: `${daily.id}/${workerUid}`,
        briefingId: daily.id,
      };
    }
  }
  const videoAvailable = !!publishedVideoFor(
    await cache.siteVideos(siteId), baselineVersionId, activityItemId,
    workTypeKeys, siteId);
  return requirementOutcome({video, briefing, dailyBriefing, videoAvailable});
}

/**
 * Re-decides each requirement in [snapshots] from its evidence and writes
 * any change, with a history entry (and an audit entry when a satisfied
 * requirement is re-opened).
 *
 * @param {string} organizationId the organization.
 * @param {Snapshot[]} snapshots the requirements.
 * @param {object} context why.
 * @param {string} context.cause what prompted it.
 * @param {string | null} context.actorUid who (null: the system).
 * @return {Promise<number>} how many changed.
 */
export async function reconcileRequirements(
  organizationId: string,
  snapshots: readonly Snapshot[],
  context: {cause: string; actorUid: string | null}
): Promise<number> {
  const cache = new EvidenceCache(organizationId);
  const db = getFirestore();
  let changed = 0;
  for (const snapshot of snapshots) {
    const current = snapshot.data();
    if (!current) continue;
    const outcome = await evaluate(cache, current);
    const same = current.status === outcome.status &&
      JSON.stringify(current.satisfiedBy ?? null) ===
        JSON.stringify(outcome.satisfiedBy) &&
      (current.videoFollowUp ?? null) === outcome.videoFollowUp &&
      (current.videoWatched ?? false) === outcome.videoWatched;
    if (same) continue;
    const batch = db.batch();
    batch.update(snapshot.ref, {
      ...outcome,
      settledAt: outcome.status === "satisfied" ?
        FieldValue.serverTimestamp() :
        null,
      updatedAt: FieldValue.serverTimestamp(),
    });
    batch.create(snapshot.ref.collection("history").doc(), {
      from: {status: current.status,
        satisfiedBy: current.satisfiedBy ?? null,
        videoFollowUp: current.videoFollowUp ?? null},
      to: {status: outcome.status, satisfiedBy: outcome.satisfiedBy,
        videoFollowUp: outcome.videoFollowUp},
      cause: context.cause,
      actorUid: context.actorUid,
      at: FieldValue.serverTimestamp(),
    });
    if (current.status === "satisfied" && outcome.status === "required") {
      batch.set(db.collection("audit_logs").doc(), {
        organizationId,
        actorUid: context.actorUid,
        action: "briefing.requirementReopened",
        targetCollection: "briefing_requirements",
        targetDocId: snapshot.id,
        metadata: {cause: context.cause,
          previous: current.satisfiedBy ?? null},
        createdAt: FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
    changed++;
  }
  return changed;
}

/**
 * Reconciles the requirements for [activityItemId] under
 * [baselineVersionId] — all of them, or only [workerUids]'.
 *
 * @param {string} organizationId the organization.
 * @param {object} scope which requirements.
 * @param {string} scope.baselineVersionId the baseline.
 * @param {string} scope.activityItemId the activity.
 * @param {string[]} [scope.workerUids] only these people.
 * @param {object} context why.
 * @param {string} context.cause what prompted it.
 * @param {string | null} context.actorUid who.
 * @return {Promise<number>} how many changed.
 */
export async function reconcileForActivity(
  organizationId: string,
  scope: {baselineVersionId: string; activityItemId: string;
    workerUids?: readonly string[]},
  context: {cause: string; actorUid: string | null}
): Promise<number> {
  const db = getFirestore();
  const base = `organizations/${organizationId}/briefing_requirements`;
  const snapshots = scope.workerUids ?
    await Promise.all(scope.workerUids.map((uid) => db.doc(
      `${base}/${scope.baselineVersionId}_${scope.activityItemId}_${uid}`)
      .get())) :
    (await db.collection(base)
      .where("baselineVersionId", "==", scope.baselineVersionId)
      .where("activityItemId", "==", scope.activityItemId).get()).docs;
  return reconcileRequirements(organizationId,
    snapshots.filter((s) => s.exists), context);
}

/**
 * Reconciles every requirement of one person.
 *
 * @param {string} organizationId the organization.
 * @param {string} uid the person.
 * @param {object} context why.
 * @param {string} context.cause what prompted it.
 * @param {string | null} context.actorUid who.
 * @return {Promise<number>} how many changed.
 */
export async function reconcileForWorker(
  organizationId: string,
  uid: string,
  context: {cause: string; actorUid: string | null}
): Promise<number> {
  const snapshot = await getFirestore()
    .collection(`organizations/${organizationId}/briefing_requirements`)
    .where("workerUid", "==", uid).get();
  return reconcileRequirements(organizationId, snapshot.docs, context);
}

/**
 * Reconciles every requirement a video version can affect: those for its
 * activities under the baselines it covers, and those it currently
 * satisfies (e.g. when it is withdrawn).
 *
 * @param {string} organizationId the organization.
 * @param {Data} version the version (`videoId`, `activityItemIds`,
 * `coveredBaselineVersionIds`).
 * @param {string} versionId the version id.
 * @param {object} context why.
 * @param {string} context.cause what prompted it.
 * @param {string | null} context.actorUid who.
 * @return {Promise<number>} how many changed.
 */
export async function reconcileForVideoVersion(
  organizationId: string,
  version: Data,
  versionId: string,
  context: {cause: string; actorUid: string | null}
): Promise<number> {
  const db = getFirestore();
  const base = db.collection(
    `organizations/${organizationId}/briefing_requirements`);
  const seen = new Map<string, Snapshot>();
  for (const baselineVersionId of version.coveredBaselineVersionIds ?? []) {
    for (const activityItemId of version.activityItemIds ?? []) {
      const found = await base
        .where("baselineVersionId", "==", baselineVersionId)
        .where("activityItemId", "==", activityItemId).get();
      found.docs.forEach((d) => seen.set(d.id, d));
    }
  }
  const satisfiedByIt = await base
    .where("satisfiedBy.versionId", "==", versionId).get();
  satisfiedByIt.docs.forEach((d) => seen.set(d.id, d));
  if (typeof version.sharedWorkTypeApprovedBy === "string" &&
    Array.isArray(version.sharedWorkTypeKeys) &&
    version.sharedWorkTypeKeys.length > 0) {
    const required = await base.where("status", "==", "required").get();
    const cache = new EvidenceCache(organizationId);
    for (const requirement of required.docs) {
      if (sharesWorkType(version.sharedWorkTypeKeys,
        await cache.requirementWorkTypes(requirement.data()))) {
        seen.set(requirement.id, requirement);
      }
    }
  }
  return reconcileRequirements(organizationId, Array.from(seen.values()),
    context);
}

/**
 * Best-effort reconciliation: logs instead of failing the caller, because
 * a requirement left unreconciled stays `required` (the safe side) and is
 * settled again the next time the person's briefings are loaded.
 *
 * @param {Function} run the reconciliation.
 * @param {object} details what to log on failure.
 */
export async function reconcileQuietly(
  run: () => Promise<unknown>,
  details: Record<string, unknown>
): Promise<void> {
  try {
    await run();
  } catch (error) {
    logger.error("briefing reconciliation failed",
      {...details, error: String(error)});
  }
}

/**
 * SERVER-INTERNAL (run before the schedule switch-over after a Safety
 * Plan publication): decides, for every published or superseded video
 * version at [siteId], whether it is still ACCURATE for the site's new
 * active baseline. A version whose activities' safety content is unchanged
 * (same `activityContentHash`) now covers the new baseline too, so existing
 * acknowledgements keep counting for carried-forward requirements. A
 * PUBLISHED version whose content changed is flagged `reviewRequired` on
 * its video for the Admin; it does not cover the new baseline, so people
 * on the changed activity must be briefed again. Idempotent.
 *
 * @param {object} params the site.
 * @param {string} params.organizationId the organization.
 * @param {string} params.siteId the site.
 * @return {Promise<object>} how many versions were carried or flagged.
 */
export async function updateVideoCoverageForBaseline(params: {
  organizationId: string;
  siteId: string;
}): Promise<{carried: number; reviewRequired: number}> {
  const {organizationId, siteId} = params;
  const db = getFirestore();
  const {baseline, items} = await loadCitedBaseline(organizationId, siteId);
  if (!baseline) return {carried: 0, reviewRequired: 0};
  const target: string = baseline.versionId;
  const videos = await db
    .collection(`organizations/${organizationId}/learning_videos`)
    .where("siteId", "==", siteId).get();
  let carried = 0;
  let reviewRequired = 0;
  for (const video of videos.docs) {
    const versions = await video.ref.collection("video_versions")
      .where("status", "in", ["published", "superseded"]).get();
    for (const versionDoc of versions.docs) {
      const version = versionDoc.data();
      if ((version.coveredBaselineVersionIds ?? []).includes(target)) {
        continue;
      }
      const changed = (version.activityItemIds as string[]).filter((id) =>
        activityContentHash(items as BaselineItem[], id) !==
          version.activityHashes?.[id]);
      const batch = db.batch();
      if (changed.length === 0) {
        batch.update(versionDoc.ref, {
          coveredBaselineVersionIds: FieldValue.arrayUnion(target),
          updatedAt: FieldValue.serverTimestamp(),
        });
        if (video.data().published?.versionId === versionDoc.id) {
          batch.update(video.ref, {
            "published.coveredBaselineVersionIds":
              FieldValue.arrayUnion(target),
            "updatedAt": FieldValue.serverTimestamp(),
          });
        }
        batch.create(video.ref.collection("video_history").doc(), {
          kind: "coverageCarried", versionId: versionDoc.id,
          actorUid: null, details: {baselineVersionId: target},
          at: FieldValue.serverTimestamp(),
        });
        carried++;
      } else if (version.status === "published" &&
        video.data().reviewRequired?.baselineVersionId !== target) {
        batch.update(video.ref, {
          reviewRequired: {
            baselineVersionId: target,
            baselineVersionNumber: baseline.versionNumber ?? null,
            versionId: versionDoc.id,
            changedActivityItemIds: changed,
            at: FieldValue.serverTimestamp(),
          },
          updatedAt: FieldValue.serverTimestamp(),
        });
        batch.create(video.ref.collection("video_history").doc(), {
          kind: "reviewRequired", versionId: versionDoc.id, actorUid: null,
          details: {baselineVersionId: target,
            changedActivityItemIds: changed},
          at: FieldValue.serverTimestamp(),
        });
        batch.set(db.collection("audit_logs").doc(), {
          organizationId,
          actorUid: null,
          action: "video.reviewRequired",
          targetCollection: "learning_videos",
          targetDocId: video.id,
          metadata: {versionId: versionDoc.id, baselineVersionId: target,
            changedActivityItemIds: changed},
          createdAt: FieldValue.serverTimestamp(),
        });
        reviewRequired++;
      } else {
        continue;
      }
      await batch.commit();
    }
  }
  return {carried, reviewRequired};
}
