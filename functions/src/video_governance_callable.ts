/**
 * R4 completion — video CONTENT GOVERNANCE additions (Admin only; content
 * governance, no operational authority):
 *
 *  - [setVideoVersionDetails]: a DRAFT version's description and learning
 *    objectives (required before it can be submitted for review).
 *  - [archiveVideo] / [restoreVideo]: take a video out of (or back into)
 *    the active library. Only when no version is in progress or published —
 *    archiving never removes evidence, and a published version must first
 *    be withdrawn (which has its own reason and audit).
 *  - [getVideoPreparationQueue]: scheduled activities in the current and
 *    next site-local week that have no suitable PUBLISHED video for their
 *    baseline (or lack a Kiswahili/English file), so the Admin can prepare
 *    content before the work — WITHOUT blocking the scheduled work (the
 *    alternative in-person briefing route remains). The queue shows
 *    activity, site, first scheduled day and HOW MANY people need it — no
 *    worker names (the Admin has no operational access).
 *
 * Separation of duties for approval lives in `recordVideoDecision`
 * (`video_callable.ts`): the Admin who uploaded or submitted a version
 * cannot record its formal decision.
 */

import {FieldValue, getFirestore} from "firebase-admin/firestore";
import {CallableRequest, HttpsError, onCall} from "firebase-functions/v2/https";
import {loadCitedBaseline, publishedVideoFor} from "./briefing_satisfaction";
import {isContentGovernanceAdmin} from "./permissions";
import {upcomingEntries} from "./learning_assignments";
import {parseDay} from "./schedule_model";
import {recordVideoEvent} from "./video_callable";
import {buildActivityBrief, VIDEO_LANGUAGES} from "./video_model";

type Data = FirebaseFirestore.DocumentData;
const ID_RE = /^[A-Za-z0-9_-]{1,128}$/;
export const MAX_OBJECTIVES = 10;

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
 * A required identifier argument.
 *
 * @param {CallableRequest} request the request.
 * @param {string} field the field.
 * @return {string} the value.
 */
function idArg(request: CallableRequest, field: string): string {
  const v = (request.data ?? {})[field];
  if (typeof v !== "string" || !ID_RE.test(v)) {
    throw new HttpsError("invalid-argument", `${field} is required.`);
  }
  return v;
}

/**
 * Bounded text.
 *
 * @param {unknown} v the value.
 * @param {string} field the field name.
 * @param {number} max the limit.
 * @return {string} the trimmed text.
 */
function text(v: unknown, field: string, max: number): string {
  if (typeof v !== "string" || !v.trim() || v.trim().length > max) {
    throw new HttpsError("invalid-argument",
      `${field} is required (at most ${max} characters).`);
  }
  return v.trim();
}

/**
 * Authorises an active Admin (content governance).
 *
 * @param {CallableRequest} request the request.
 * @return {Promise<string>} the Admin's uid.
 */
async function requireAdmin(request: CallableRequest): Promise<string> {
  const uid = request.auth?.uid;
  if (!uid) throw denied();
  const profile = (await getFirestore().doc(`users/${uid}`).get()).data();
  if (!isContentGovernanceAdmin(profile)) throw denied();
  return uid;
}

/**
 * Admin: sets a DRAFT version's description and learning objectives.
 */
export const setVideoVersionDetails = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const videoId = idArg(request, "videoId");
  const versionId = idArg(request, "versionId");
  const description = text((request.data ?? {}).description, "description",
    2000);
  const raw = (request.data ?? {}).learningObjectives;
  if (!Array.isArray(raw) || raw.length === 0 ||
    raw.length > MAX_OBJECTIVES) {
    throw new HttpsError("invalid-argument",
      `learningObjectives must list 1 to ${MAX_OBJECTIVES} objectives.`);
  }
  const learningObjectives = raw.map((o, i) =>
    text(o, `learningObjectives[${i}]`, 300));
  const uid = await requireAdmin(request);
  const db = getFirestore();
  const ref = db.doc(`organizations/${organizationId}/learning_videos/` +
    `${videoId}/video_versions/${versionId}`);
  await db.runTransaction(async (tx) => {
    const v = (await tx.get(ref)).data();
    if (!v) throw new HttpsError("not-found", "That version does not exist.");
    if (v.status !== "draft") {
      throw new HttpsError("failed-precondition",
        "Details can only be changed on a draft version.");
    }
    tx.update(ref, {description, learningObjectives,
      detailsUpdatedBy: uid, updatedAt: FieldValue.serverTimestamp()});
    recordVideoEvent(tx, {organizationId, videoId, versionId, actorUid: uid,
      kind: "detailsUpdated", action: "video.detailsUpdated",
      details: {objectiveCount: learningObjectives.length}});
  });
  return {videoId, versionId};
});

/**
 * Admin: archives a video (no version in progress, none published).
 */
export const archiveVideo = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const videoId = idArg(request, "videoId");
  const reason = text((request.data ?? {}).reason, "reason", 1000);
  const uid = await requireAdmin(request);
  const db = getFirestore();
  const ref = db.doc(`organizations/${organizationId}/learning_videos/` +
    videoId);
  await db.runTransaction(async (tx) => {
    const v = (await tx.get(ref)).data();
    if (!v) throw new HttpsError("not-found", "That video does not exist.");
    if (v.archived) {
      throw new HttpsError("failed-precondition", "Already archived.");
    }
    if (["draft", "inReview", "approved"].includes(v.latestStatus)) {
      throw new HttpsError("failed-precondition",
        "Finish or reject the version in progress first.");
    }
    if (v.published) {
      throw new HttpsError("failed-precondition",
        "Withdraw the published version first (with its reason).");
    }
    tx.update(ref, {archived: {by: uid, reason,
      at: FieldValue.serverTimestamp()},
    updatedAt: FieldValue.serverTimestamp()});
    recordVideoEvent(tx, {organizationId, videoId, versionId: null,
      actorUid: uid,
      kind: "archived", action: "video.archived", details: {reason}});
  });
  return {videoId, archived: true};
});

/**
 * Admin: returns an archived video to the active library.
 */
export const restoreVideo = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const videoId = idArg(request, "videoId");
  const reason = text((request.data ?? {}).reason, "reason", 1000);
  const uid = await requireAdmin(request);
  const db = getFirestore();
  const ref = db.doc(`organizations/${organizationId}/learning_videos/` +
    videoId);
  await db.runTransaction(async (tx) => {
    const v = (await tx.get(ref)).data();
    if (!v) throw new HttpsError("not-found", "That video does not exist.");
    if (!v.archived) {
      throw new HttpsError("failed-precondition", "It is not archived.");
    }
    tx.update(ref, {archived: null, updatedAt: FieldValue.serverTimestamp()});
    recordVideoEvent(tx, {organizationId, videoId, versionId: null,
      actorUid: uid,
      kind: "restored", action: "video.restored", details: {reason}});
  });
  return {videoId, archived: false};
});

/** One activity needing learning content soon. */
export interface PreparationItem {
  siteId: string;
  siteName: string;
  activityItemId: string;
  activityName: string;
  baselineVersionId: string | null;
  firstScheduledDay: string;
  daysUntil: number;
  peopleCount: number;
  /** noVideo | draft | inReview | approved | rejected | reviewRequired |
   * withdrawn | archived | languageGap */
  state: string;
  videoId: string | null;
  missingLanguages: string[];
}

/**
 * Admin: scheduled activities (current and next site-local week, today
 * onwards) without suitable published learning, soonest first.
 */
export const getVideoPreparationQueue = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  await requireAdmin(request);
  const db = getFirestore();
  const org = `organizations/${organizationId}`;
  const sites = await db.collection(`${org}/sites`).get();
  const items: PreparationItem[] = [];
  for (const siteDoc of sites.docs) {
    const site = siteDoc.data();
    const project = typeof site.projectId === "string" ?
      (await db.doc(`${org}/projects/${site.projectId}`).get()).data() :
      undefined;
    const projectName = typeof project?.name === "string" ?
      project.name : "";
    const rawSiteName = String(site.name ?? "");
    const siteName = projectName ?
      `${projectName} · ${rawSiteName}` : rawSiteName;
    const {today, entries} = await upcomingEntries(organizationId,
      siteDoc.id, site);
    const [{items: baselineItems}, videoSnapshot] = await Promise.all([
      loadCitedBaseline(organizationId, siteDoc.id),
      db.collection(`${org}/learning_videos`).get(),
    ]);
    const videos = videoSnapshot.docs
      .map((d) => ({...d.data(), id: d.id} as Data));
    const groups = new Map<string, {activityItemId: string;
      activityName: string; baselineVersionId: string | null;
      firstDay: string; people: Set<string>}>();
    for (const e of entries) {
      const key = `${e.activityItemId}|${e.baselineVersionId ?? ""}`;
      const g = groups.get(key) ?? {activityItemId: e.activityItemId,
        activityName: e.activityName,
        baselineVersionId: e.baselineVersionId,
        firstDay: e.days[0], people: new Set<string>()};
      if (e.days[0] < g.firstDay) g.firstDay = e.days[0];
      e.people.forEach((u) => g.people.add(u));
      groups.set(key, g);
    }
    for (const g of groups.values()) {
      const workTypeKeys = buildActivityBrief(baselineItems,
        g.activityItemId)
        .workTypeKeys;
      const covering = g.baselineVersionId ?
        publishedVideoFor(videos, g.baselineVersionId, g.activityItemId,
          workTypeKeys, siteDoc.id) :
        undefined;
      const video = videos.find((v) =>
        (v.activityItemIds ?? []).includes(g.activityItemId));
      let state: string;
      let missingLanguages: string[] = [];
      if (covering) {
        missingLanguages = VIDEO_LANGUAGES.filter((l) =>
          !Object.keys(covering.languages ?? {}).includes(l));
        if (missingLanguages.length === 0) continue;
        state = "languageGap";
      } else if (!video) {
        state = "noVideo";
      } else if (video.archived) {
        state = "archived";
      } else if (video.reviewRequired) {
        state = "reviewRequired";
      } else {
        state = String(video.latestStatus ?? "noVideo");
      }
      const daysUntil = Math.round(((parseDay(g.firstDay) as Date).getTime() -
        (parseDay(today) as Date).getTime()) / 86400000);
      items.push({siteId: siteDoc.id, siteName,
        activityItemId: g.activityItemId, activityName: g.activityName,
        baselineVersionId: g.baselineVersionId, firstScheduledDay: g.firstDay,
        daysUntil, peopleCount: g.people.size, state,
        videoId: video ? video.id : null, missingLanguages});
    }
  }
  items.sort((a, b) => a.daysUntil - b.daysUntil ||
    (a.state === "languageGap" ? 1 : 0) - (b.state === "languageGap" ? 1 : 0));
  return {items};
});
