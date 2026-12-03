/**
 * R4 completion (Area E) — CROSS-SITE LEARNING COMPLIANCE for oversight.
 *
 * [getLearningCompliance] summarises every R4 briefing requirement of the
 * organisation (optionally one site) per SITE, per ACTIVITY (under its
 * baseline) and per WORKER, from the same per-requirement classification
 * the people themselves see (`describeRequirements` in
 * `video_callable.ts`, states from `learning_assignments.ts`):
 *   - completed by VIDEO (watched and acknowledged) is told apart from
 *     completed by an IN-PERSON (alternative) briefing — and an in-person
 *     completion whose video is now available is flagged "video still due"
 *     (never blocking);
 *   - outstanding, reassigned and superseded are counted separately;
 *   - LANGUAGE GAPS: the activity's current published video lacks English
 *     or Kiswahili, and open "not in my language" concerns;
 *   - UNSUITABLE CONTENT: open learning concerns on the activity's video;
 *   - P1 INTEGRATION: open learning-content issues (P1 findings) for the
 *     activity, and the next scheduled entry, so the Safety Officer raises
 *     a learning-content finding through the EXISTING P1 route
 *     (`raiseSafetyFinding`) — no parallel finding system.
 *
 * READ-ONLY. Safety Officer (org-wide oversight) and Site Manager. It
 * confers no scheduling, approval or publication power. The Admin has no
 * access (worker-level operational records).
 */

import {getFirestore} from "firebase-admin/firestore";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {upcomingEntries} from "./learning_assignments";
import {publishedVideoFor} from "./briefing_satisfaction";
import {VIDEO_LANGUAGES} from "./video_model";
import {
  describeRequirements,
  isManager,
  isOfficer,
  loadCaller,
  namesOf,
} from "./video_callable";

type Data = FirebaseFirestore.DocumentData;
const ID_RE = /^[A-Za-z0-9_-]{1,128}$/;

/** Per-state counts. */
interface Counts {
  outstanding: number;
  completedByVideo: number;
  completedInPerson: number;
  inPersonVideoStillDue: number;
  reassigned: number;
  superseded: number;
}

/**
 * Empty counts.
 *
 * @return {Counts} zeros.
 */
function zero(): Counts {
  return {outstanding: 0, completedByVideo: 0, completedInPerson: 0,
    inPersonVideoStillDue: 0, reassigned: 0, superseded: 0};
}

/**
 * Adds one described requirement to [c].
 *
 * @param {Counts} c the counts.
 * @param {Data} r the described requirement.
 */
function add(c: Counts, r: Data): void {
  switch (r.learningState) {
  case "outstanding": c.outstanding++; break;
  case "reassigned": c.reassigned++; break;
  case "superseded": c.superseded++; break;
  case "completed":
    if (r.satisfiedBy?.kind === "alternativeBriefing") {
      c.completedInPerson++;
      if (r.videoFollowUp === "videoAvailable") c.inPersonVideoStillDue++;
    } else {
      c.completedByVideo++;
    }
    break;
  }
}

/**
 * Safety Officer or Site Manager: cross-site R4 learning compliance.
 */
export const getLearningCompliance = onCall(async (request) => {
  const data = request.data ?? {};
  const organizationId = data.organizationId;
  if (typeof organizationId !== "string" || !ID_RE.test(organizationId)) {
    throw new HttpsError("invalid-argument", "organizationId is required.");
  }
  const siteFilter = data.siteId === undefined || data.siteId === null ?
    null : data.siteId;
  if (siteFilter !== null &&
    (typeof siteFilter !== "string" || !ID_RE.test(siteFilter))) {
    throw new HttpsError("invalid-argument", "siteId is not valid.");
  }
  const caller = await loadCaller(request, organizationId);
  if (caller.isAdmin || !(isOfficer(caller) || isManager(caller))) {
    throw new HttpsError("permission-denied",
      "You do not have permission to do that.");
  }
  const db = getFirestore();
  const org = `organizations/${organizationId}`;
  let q: FirebaseFirestore.Query =
    db.collection(`${org}/briefing_requirements`);
  if (siteFilter) q = q.where("siteId", "==", siteFilter);
  const requirements = (await q.get()).docs;
  const described = await describeRequirements(organizationId, requirements,
    [], []) as Data[];

  const siteIds = Array.from(new Set(described.map((r) => r.siteId)));
  const organizationVideos = (await db.collection(`${org}/learning_videos`)
    .get()).docs.map((d) => ({...d.data(), id: d.id} as Data));
  const sites = new Map<string, {site: Data | undefined; videos: Data[];
    concerns: Data[]; issues: Data[];
    entries: Awaited<ReturnType<typeof upcomingEntries>>["entries"]}>();
  for (const siteId of siteIds) {
    const site = (await db.doc(`${org}/sites/${siteId}`).get()).data();
    const [concerns, issues, upcoming] = await Promise.all([
      db.collection(`${org}/learning_concerns`).where("siteId", "==", siteId)
        .get(),
      db.collection(`${org}/learning_content_issues`)
        .where("siteId", "==", siteId).get(),
      upcomingEntries(organizationId, siteId, site),
    ]);
    sites.set(siteId, {site,
      videos: organizationVideos,
      concerns: concerns.docs.map((d) => ({...d.data(), id: d.id} as Data))
        .filter((c) => c.status === "open"),
      issues: issues.docs.map((d) => ({...d.data(), id: d.id} as Data))
        .filter((i) => i.status !== "closed"),
      entries: upcoming.entries});
  }

  // ---------------------------------------------------------- per site
  const bySite = new Map<string, Counts>();
  // ------------------------------------------------------ per activity
  const byActivity = new Map<string, {r: Data; counts: Counts}>();
  // -------------------------------------------------------- per worker
  const byWorker = new Map<string, {uid: string; siteIds: Set<string>;
    counts: Counts; outstanding: string[]; inPersonVideoDue: string[]}>();
  for (const r of described) {
    const s = bySite.get(r.siteId) ?? zero();
    add(s, r);
    bySite.set(r.siteId, s);
    const key = `${r.siteId}|${r.activityItemId}|${r.baselineVersionId}`;
    const a = byActivity.get(key) ?? {r, counts: zero()};
    add(a.counts, r);
    byActivity.set(key, a);
    const w = byWorker.get(r.workerUid) ?? {uid: r.workerUid,
      siteIds: new Set<string>(), counts: zero(), outstanding: [] as string[],
      inPersonVideoDue: [] as string[]};
    w.siteIds.add(r.siteId);
    add(w.counts, r);
    if (r.learningState === "outstanding") w.outstanding.push(r.activityName);
    if (r.learningState === "completed" &&
      r.satisfiedBy?.kind === "alternativeBriefing" &&
      r.videoFollowUp === "videoAvailable") {
      w.inPersonVideoDue.push(r.activityName);
    }
    byWorker.set(r.workerUid, w);
  }

  const activities = Array.from(byActivity.values()).map(({r, counts}) => {
    const s = sites.get(r.siteId);
    const current = s?.site?.activeBaseline?.versionId === r.baselineVersionId;
    const covering = publishedVideoFor(s?.videos ?? [], r.baselineVersionId,
      r.activityItemId, r.workTypeKeys ?? [], r.siteId);
    const videoDoc = covering ?
      (s?.videos ?? []).find((v) => v.id === covering.videoId) : undefined;
    const languages = covering ? Object.keys(covering.languages ?? {}) : [];
    const concerns = (s?.concerns ?? []).filter((c) => covering &&
      c.subject?.kind === "video" && c.subject?.videoId === covering.videoId);
    const next = current ? (s?.entries ?? []).find((e) =>
      e.activityItemId === r.activityItemId &&
      e.baselineVersionId === r.baselineVersionId) : undefined;
    return {
      siteId: r.siteId,
      siteName: r.siteName,
      activityItemId: r.activityItemId,
      activityName: r.activityName,
      baselineVersionId: r.baselineVersionId,
      onCurrentBaseline: current,
      counts,
      video: covering ? {videoId: covering.videoId,
        versionId: covering.versionId,
        versionNumber: covering.versionNumber,
        title: videoDoc?.title ?? "",
        languages,
        missingLanguages: VIDEO_LANGUAGES.filter((l) =>
          !languages.includes(l))} : null,
      openConcerns: {
        unsuitable: concerns.filter((c) => c.kind !== "languageUnavailable")
          .length,
        language: concerns.filter((c) => c.kind === "languageUnavailable")
          .length,
      },
      openP1Issues: (s?.issues ?? []).filter((i) =>
        i.activityItemId === r.activityItemId).length,
      // For raising a P1 learning-content finding on the next scheduled
      // entry (existing route; the Safety Officer only).
      nextEntry: next ? {scheduleId: next.scheduleId, entryId: next.entryId,
        day: next.days[0]} : null,
    };
  }).sort((a, b) =>
    Number(b.onCurrentBaseline) - Number(a.onCurrentBaseline) ||
    b.counts.outstanding - a.counts.outstanding ||
    a.siteName.localeCompare(b.siteName) ||
    a.activityName.localeCompare(b.activityName));

  const names = await namesOf(byWorker.keys());
  const workers = Array.from(byWorker.values()).map((w) => ({
    uid: w.uid,
    name: names[w.uid] || w.uid,
    siteIds: Array.from(w.siteIds).sort(),
    counts: w.counts,
    outstanding: w.outstanding.sort(),
    inPersonVideoDue: w.inPersonVideoDue.sort(),
  })).sort((a, b) => b.counts.outstanding - a.counts.outstanding ||
    a.name.localeCompare(b.name));

  const openLanguageConcerns = Array.from(sites.values()).reduce((n, s) =>
    n + s.concerns.filter((c) => c.kind === "languageUnavailable").length, 0);
  return {
    canRaiseFindings: isOfficer(caller),
    sites: siteIds.map((siteId) => ({siteId,
      siteName: String(sites.get(siteId)?.site?.name ?? ""),
      counts: bySite.get(siteId) ?? zero(),
      openConcerns: sites.get(siteId)?.concerns.length ?? 0,
      openP1Issues: sites.get(siteId)?.issues.length ?? 0}))
      .sort((a, b) => a.siteName.localeCompare(b.siteName)),
    activities,
    workers,
    languageGaps: {
      activitiesMissingALanguage: activities.filter((a) => a.video &&
        a.onCurrentBaseline && a.video.missingLanguages.length > 0).length,
      openLanguageConcerns,
    },
  };
});
