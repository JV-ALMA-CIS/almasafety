/**
 * R4 — the safety learning VIDEO lifecycle and learning workflows.
 *
 * CONTENT (Admin — content governance; no operational access):
 *  - A video is prepared from the site's ACTIVE PUBLISHED Safety Plan
 *    baseline: [createVideo] builds a source-grounded BRIEF for one or more
 *    activities (activity, work package, AHAs, hazards, controls, PPE and
 *    every source citation) and fingerprints that safety content per
 *    activity (`activityHashes`). Nothing is invented: an activity with no
 *    AHA, or one blocked by an outstanding plan gap, cannot get a video.
 *    The video files are HUMAN-PRODUCED and uploaded in R4; AI generation
 *    (R10) will feed the same pipeline.
 *  - Each version carries an English and/or Kiswahili file, uploaded
 *    through the server in chunks (D2 Revision 5: no client Storage access,
 *    no download URL or token; create-only objects; server-side SHA-256).
 *  - `draft → inReview → approved → published → superseded`;
 *    `inReview → rejected`; `published|superseded → withdrawn`.
 *  - [recordVideoDecision]: after the MANDATORY in-person review by EITHER
 *    the CEO/Project Manager OR the Quality Analyst, an active Admin records
 *    the formal decision on the EXACT version (reviewer name, capacity,
 *    date/time for both outcomes; a reason for a rejection). The Admin and
 *    timestamp are server-derived. No other role or permission exists.
 *    SEPARATION OF DUTIES: the Admin who uploaded any file of the version
 *    or submitted it cannot record its decision — another active Admin
 *    must (every active Admin is a backup approver). A version must have a
 *    description and at least one learning objective to be submitted.
 *  - [publishVideoVersion] makes an approved version the video's current
 *    one; [withdrawVideoVersion] (with a reason) stops it counting.
 *  - When a new baseline is published, a version whose activities' safety
 *    content is unchanged carries forward; a changed one is flagged
 *    `reviewRequired` (`briefing_satisfaction.ts`).
 *
 * LEARNING (Workers and Foremen, each for THEMSELVES):
 *  - [getMyBriefings] lists the person's R3 briefing requirements and the
 *    approved video (or alternative briefing) that meets each.
 *  - [recordVideoPlayback] stores which parts were played;
 *    [acknowledgeLearning] records the person's own acknowledgement (four
 *    statements, optional question) once all but 2 s has been played
 *    (G5), on their own phone or a SHARED site device they signed in to.
 *  - [recordAssistedLearning]: where a worker has no phone, a Foreman of
 *    their site plays the video on the Foreman's device and the WORKER
 *    confirms by signing in with their OWN credentials there; the server
 *    verifies that fresh sign-in. The acknowledgement is the worker's
 *    (`declaredBy`), entered by the Foreman (`enteredBy`). A Foreman can
 *    never acknowledge for a worker.
 *  - [recordAlternativeBriefing]: a Foreman of the site or a Safety
 *    Officer may brief people in person on the activity's approved hazards
 *    and controls under the CURRENT baseline — whether no approved video
 *    exists yet (`noApprovedVideo`) or one exists that they have not
 *    watched (`videoNotWatched`). Each person then acknowledges it
 *    themselves. It satisfies the requirement WITHOUT marking any video
 *    played or acknowledged; an existing video stays a non-blocking
 *    follow-up.
 *  - [raiseLearningConcern] / [listLearningConcerns] /
 *    [respondToLearningConcern]: questions and concerns about content.
 *  - Acknowledgements are separate from Daily Safety Meeting attendance:
 *    neither records, implies or changes the other.
 *
 * Every R4 collection is server-only in `firestore.rules`; reads go
 * through these callables.
 */

import {createHash} from "crypto";
import {getAuth} from "firebase-admin/auth";
import {FieldValue, getFirestore, Timestamp} from "firebase-admin/firestore";
import {getStorage} from "firebase-admin/storage";
import {logger} from "firebase-functions";
import {saveCreateOnly} from "./storage_write";
import {markVideoConfirmationsStaleQuietly} from "./safety_review_callable";
import {CallableRequest, HttpsError, onCall} from "firebase-functions/v2/https";
import {
  hasRoleCapability,
  isActiveMembership,
  isContentGovernanceAdmin,
  operationalScope,
  validateVideoApprovalDecision,
} from "./permissions";
import {confirmWorkerPin} from "./login_pin_callable";
import {requiredString} from "./safety_plan_model";
import {BaselineItem} from "./schedule_model";
import {
  activityWorkTypeKeys,
  sharesWorkType,
  workTypeKeysFromBrief,
} from "./activity_work_types";
import {videoVersionPublished} from "./briefing_notifications";
import {
  assignmentKey,
  assignmentKeys,
  learningState,
  upcomingEntries,
} from "./learning_assignments";
import {
  loadCitedBaseline,
  publishedVideoFor,
  reconcileForVideoVersion,
  reconcileForWorker,
  reconcileQuietly,
} from "./briefing_satisfaction";
import {
  ACK_STATEMENTS,
  ACK_STATEMENT_VERSION,
  BRIEFING_ACK_STATEMENTS,
  BRIEFING_ACK_STATEMENT_VERSION,
  ASSISTED_CONFIRMATION_MAX_AGE_SECONDS,
  ActivityBrief,
  LANGUAGE_NAMES,
  MAX_DURATION_SECONDS,
  MAX_VIDEO_BYTES,
  MIN_DURATION_SECONDS,
  VIDEO_CHUNK_BYTES,
  VIDEO_CONTENT_TYPES,
  isFullyWatched,
  activityContentHash,
  buildActivityBrief,
  coverageOf,
  mergeSegments,
  parseYouTubeLink,
  requireConfirmedStatements,
  requireLanguage,
  videoContentMatches,
} from "./video_model";

type Data = FirebaseFirestore.DocumentData;

/** How long an unfinished upload session stays usable. */
const SESSION_TTL_MS = 3 * 60 * 60 * 1000;
/** Clock skew allowed on client-captured times. */
const SKEW_MS = 5 * 60 * 1000;
/** How far back an offline capture may be. */
const MAX_CAPTURE_AGE_MS = 14 * 24 * 60 * 60 * 1000;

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

/**
 * An optional free-text argument (trimmed; null when empty).
 *
 * @param {unknown} raw the value.
 * @param {string} field the argument.
 * @param {number} max the longest value.
 * @return {string | null} the text.
 */
function optionalText(raw: unknown, field: string, max: number):
  string | null {
  if (raw === undefined || raw === null) return null;
  if (typeof raw !== "string") {
    throw new HttpsError("invalid-argument", `${field} must be text.`);
  }
  const text = raw.trim();
  if (!text) return null;
  if (text.length > max) {
    throw new HttpsError("invalid-argument",
      `${field} must be at most ${max} characters.`);
  }
  return text;
}

/**
 * A client-captured moment (ISO-8601 with a zone), not in the future and
 * not older than [maxAgeMs]; null when absent.
 *
 * @param {unknown} raw the value.
 * @param {string} field the argument.
 * @param {number} maxAgeMs the oldest accepted age.
 * @return {Date | null} the moment.
 */
function capturedMoment(raw: unknown, field: string, maxAgeMs: number):
  Date | null {
  if (raw === undefined || raw === null) return null;
  const iso =
    /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d{1,6})?)?(Z|[+-]\d{2}:\d{2})$/;
  const date = typeof raw === "string" ? new Date(raw) : new Date(NaN);
  if (typeof raw !== "string" || !iso.test(raw) ||
    Number.isNaN(date.getTime())) {
    throw new HttpsError("invalid-argument",
      `${field} must be an ISO-8601 date-time with a timezone.`);
  }
  const now = Date.now();
  if (date.getTime() > now + SKEW_MS) {
    throw new HttpsError("invalid-argument", `${field} is in the future.`);
  }
  if (date.getTime() < now - maxAgeMs) {
    throw new HttpsError("invalid-argument", `${field} is too long ago.`);
  }
  return date;
}

/** The caller's account and membership. */
export interface Caller {
  uid: string;
  profile: Data | undefined;
  membership: Data | undefined;
  isAdmin: boolean;
}

/**
 * Loads the caller; refuses anyone without an active account.
 *
 * @param {CallableRequest} request the request.
 * @param {string} organizationId the organization.
 * @return {Promise<Caller>} the caller.
 */
export async function loadCaller(request: CallableRequest,
  organizationId: string):
  Promise<Caller> {
  const uid = request.auth?.uid;
  if (!uid) throw denied();
  const db = getFirestore();
  const [profile, membership] = await Promise.all([
    db.doc(`users/${uid}`).get(),
    db.doc(`users/${uid}/memberships/${organizationId}`).get(),
  ]);
  if (profile.data()?.accountStatus !== "active") throw denied();
  return {uid, profile: profile.data(), membership: membership.data(),
    isAdmin: isContentGovernanceAdmin(profile.data())};
}

/**
 * Authorizes an active Admin (content governance).
 *
 * @param {CallableRequest} request the request.
 * @param {string} organizationId the organization.
 * @return {Promise<Caller>} the Admin.
 */
async function requireAdmin(request: CallableRequest, organizationId: string):
  Promise<Caller> {
  const caller = await loadCaller(request, organizationId);
  if (!caller.isAdmin) throw denied();
  return caller;
}

/**
 * Whether [caller] is an active Safety Officer of the organization.
 *
 * @param {Caller} caller the caller.
 * @return {boolean} true when so.
 */
export function isOfficer(caller: Caller): boolean {
  return hasRoleCapability(caller.membership, "verification.siteSafety");
}

/**
 * Whether [caller] is an active Site Manager of the organization.
 *
 * @param {Caller} caller the caller.
 * @return {boolean} true when so.
 */
export function isManager(caller: Caller): boolean {
  return operationalScope(caller.membership)?.kind === "organization";
}

/**
 * Whether [caller] is an active Foreman or Worker assigned to [siteId].
 *
 * @param {Caller} caller the caller.
 * @param {string} siteId the site.
 * @param {string[]} [roles] the accepted roles.
 * @return {boolean} true when so.
 */
function isCrewAt(caller: Caller, siteId: string,
  roles: readonly string[] = ["foreman", "worker"]): boolean {
  const m = caller.membership;
  return isActiveMembership(m) && roles.includes(m?.role) &&
    Array.isArray(m?.siteIds) && m.siteIds.includes(siteId);
}

/**
 * Whether [caller] is an active Foreman or Worker (any site).
 *
 * @param {Caller} caller the caller.
 * @return {boolean} true when so.
 */
function isLearner(caller: Caller): boolean {
  return isActiveMembership(caller.membership) &&
    ["foreman", "worker"].includes(caller.membership?.role);
}

/**
 * Collection paths.
 *
 * @param {string} organizationId the organization.
 * @return {object} the paths.
 */
function paths(organizationId: string) {
  const org = `organizations/${organizationId}`;
  return {
    videos: `${org}/learning_videos`,
    video: (videoId: string) => `${org}/learning_videos/${videoId}`,
    version: (videoId: string, versionId: string) =>
      `${org}/learning_videos/${videoId}/video_versions/${versionId}`,
    sessions: `${org}/video_upload_sessions`,
    playback: `${org}/video_playback`,
    acks: `${org}/learning_acknowledgements`,
    briefings: `${org}/alternative_briefings`,
    concerns: `${org}/learning_concerns`,
    requirements: `${org}/briefing_requirements`,
  };
}

/**
 * Returns shared categories only when they belong to the current published
 * version and have an approving Safety Officer.
 *
 * @param {Data} video the video record.
 * @return {string[]} approved work-type keys.
 */
function sharedWorkTypesApprovedForCurrentVersion(video: Data): string[] {
  const published = video.published;
  if (!published ||
    published.versionId !== video.sharedWorkTypeApprovalVersionId ||
    typeof video.sharedWorkTypeApprovedBy !== "string") {
    return [];
  }
  const keys = Array.isArray(video.sharedWorkTypeKeys) ?
    video.sharedWorkTypeKeys.filter((key: unknown) =>
      typeof key === "string") : [];
  return keys;
}

/**
 * Reads stored work types or derives them for a legacy requirement.
 *
 * @param {string} organizationId the organization.
 * @param {Data} requirement the briefing requirement.
 * @return {Promise<string[]>} normalized work-type keys.
 */
async function requirementWorkTypeKeys(organizationId: string,
  requirement: Data): Promise<string[]> {
  if (Array.isArray(requirement.workTypeKeys) &&
    requirement.workTypeKeys.length > 0) {
    return requirement.workTypeKeys.filter((key: unknown) =>
      typeof key === "string");
  }
  const base = `organizations/${organizationId}/safety_plans/` +
    `${requirement.planId}/versions/${requirement.baselineVersionId}/items`;
  const activity = (await getFirestore().doc(
    `${base}/${requirement.activityItemId}`).get()).data();
  if (!activity) return [];
  const packageItem = activity.parentItemId ?
    (await getFirestore().doc(`${base}/${activity.parentItemId}`).get())
      .data() : undefined;
  return activityWorkTypeKeys(activity.fields ?? {}, packageItem?.fields);
}

/**
 * Checks whether a learner has an active matching assignment at any site.
 *
 * @param {string} organizationId the organization.
 * @param {Caller} learner the caller.
 * @param {Data} video the video record.
 * @return {Promise<boolean>} whether access is currently required.
 */
async function learnerHasSharedRequirement(
  organizationId: string,
  learner: Caller,
  video: Data
): Promise<boolean> {
  const approvedKeys = sharedWorkTypesApprovedForCurrentVersion(video);
  if (approvedKeys.length === 0 || !isLearner(learner)) return false;
  const siteIds: string[] = learner.membership?.siteIds ?? [];
  const requirements = await getFirestore()
    .collection(paths(organizationId).requirements)
    .where("workerUid", "==", learner.uid).get();
  const assignmentsBySite = new Map<string, Set<string>>();
  for (const requirement of requirements.docs) {
    const data = requirement.data();
    if (data.status !== "required" || !siteIds.includes(data.siteId)) continue;
    if (!assignmentsBySite.has(data.siteId)) {
      const site = (await getFirestore().doc(
        `organizations/${organizationId}/sites/${data.siteId}`).get())
        .data();
      if (!site || site.activeBaseline?.versionId !== data.baselineVersionId) {
        assignmentsBySite.set(data.siteId, new Set());
        continue;
      }
      const {entries} = await upcomingEntries(
        organizationId, data.siteId, site);
      assignmentsBySite.set(data.siteId, assignmentKeys(entries));
    }
    if (!assignmentsBySite.get(data.siteId)?.has(assignmentKey(
      data.baselineVersionId, data.activityItemId, learner.uid))) continue;
    if (sharesWorkType(approvedKeys,
      await requirementWorkTypeKeys(organizationId, data))) return true;
  }
  return false;
}

/**
 * The staging object for one upload chunk (server-only).
 *
 * @param {string} organizationId the organization.
 * @param {string} sessionId the session.
 * @param {number} index the chunk.
 * @return {string} the Storage path.
 */
function chunkPath(organizationId: string, sessionId: string, index: number):
  string {
  return `organizations/${organizationId}/learning_video_upload_staging/` +
    `${sessionId}/${String(index).padStart(5, "0")}`;
}

/**
 * Adds a video history entry and an audit entry to [batch].
 *
 * @param {FirebaseFirestore.WriteBatch | FirebaseFirestore.Transaction}
 * writer the batch or transaction.
 * @param {object} event the event.
 * @param {string} event.organizationId the organization.
 * @param {string} event.videoId the video.
 * @param {string | null} event.versionId the version.
 * @param {string | null} event.actorUid who.
 * @param {string} event.kind the history kind.
 * @param {string} event.action the audit action.
 * @param {Record<string, unknown>} event.details details.
 */
export function recordVideoEvent(
  writer: FirebaseFirestore.WriteBatch | FirebaseFirestore.Transaction,
  event: {
    organizationId: string;
    videoId: string;
    versionId: string | null;
    actorUid: string | null;
    kind: string;
    action: string;
    details: Record<string, unknown>;
  }
): void {
  const db = getFirestore();
  // A Transaction and a WriteBatch write the same way.
  const w = writer as FirebaseFirestore.WriteBatch;
  w.create(db.collection(
    `${paths(event.organizationId).video(event.videoId)}/video_history`)
    .doc(), {
    kind: event.kind,
    versionId: event.versionId,
    actorUid: event.actorUid,
    details: event.details,
    at: FieldValue.serverTimestamp(),
  });
  w.set(db.collection("audit_logs").doc(), {
    organizationId: event.organizationId,
    actorUid: event.actorUid,
    action: event.action,
    targetCollection: "learning_videos",
    targetDocId: event.videoId,
    metadata: {versionId: event.versionId, ...event.details},
    createdAt: FieldValue.serverTimestamp(),
  });
}

/**
 * Display names for [uids].
 *
 * @param {Iterable<string>} uids the people.
 * @return {Promise<Record<string, string>>} uid → name.
 */
export async function namesOf(uids: Iterable<string>):
  Promise<Record<string, string>> {
  const unique = Array.from(new Set(Array.from(uids).filter(Boolean)));
  if (unique.length === 0) return {};
  const db = getFirestore();
  const snaps = await db.getAll(...unique.map((u) => db.doc(`users/${u}`)));
  return Object.fromEntries(snaps.map((s) =>
    [s.id, (s.data()?.name as string) ?? ""]));
}

/**
 * Converts a Firestore timestamp to ISO text for callers.
 *
 * @param {unknown} value the value.
 * @return {string | null} the ISO text.
 */
function iso(value: unknown): string | null {
  return value instanceof Timestamp ? value.toDate().toISOString() : null;
}

// -------------------------------------------------- source-grounded brief

/**
 * Validates [activityItemIds] against the site's active baseline and
 * builds their brief and content fingerprints. Refuses an activity that
 * is not an active, verified baseline activity, is blocked by an
 * outstanding plan gap, or has no AHA hazard in the approved plan (a gap
 * the platform must not fill).
 *
 * @param {string} organizationId the organization.
 * @param {string} siteId the site.
 * @param {string[]} activityItemIds the activities.
 * @return {Promise<object>} the baseline, briefs and hashes.
 */
async function prepareBrief(
  organizationId: string,
  siteId: string,
  activityItemIds: readonly string[]
): Promise<{baseline: Data; briefs: ActivityBrief[];
  hashes: Record<string, string>}> {
  const {site, baseline, items} = await loadCitedBaseline(organizationId,
    siteId);
  if (!site) throw new HttpsError("not-found", "That site does not exist.");
  if (!baseline) {
    throw precondition("This site has no published Safety Plan baseline.");
  }
  const blocked: string[] = baseline.blockedActivityItemIds ?? [];
  const hashes: Record<string, string> = {};
  const briefs = activityItemIds.map((id) => {
    const activity = items.find((i) => i.id === id);
    if (!activity || activity.type !== "activity" ||
      activity.status !== "active") {
      throw new HttpsError("invalid-argument",
        "Every activity must be an active activity of the site's published " +
          "baseline.");
    }
    if (activity.verificationStatus !== "verified") {
      throw precondition(`"${activity.fields.name}" is not verified.`);
    }
    if (blocked.includes(id)) {
      throw precondition(`"${activity.fields.name}" is blocked by an ` +
        "outstanding plan gap; resolve it through an approved amendment " +
        "first.");
    }
    const brief = buildActivityBrief(items, id);
    if (!brief.ahas.some((a) => a.hazards.length > 0)) {
      throw precondition(`"${activity.fields.name}" has no AHA hazards in ` +
        "the approved plan. That is a plan gap; nothing will be invented.");
    }
    hashes[id] = activityContentHash(items as BaselineItem[], id) as string;
    return brief;
  });
  return {baseline, briefs, hashes};
}

/**
 * The validated activity list: 1–10 distinct ids.
 *
 * @param {unknown} raw the value.
 * @return {string[]} the ids.
 */
function requireActivityIds(raw: unknown): string[] {
  if (!Array.isArray(raw) || raw.length < 1 || raw.length > 10 ||
    !raw.every((v) => typeof v === "string" && v.trim())) {
    throw new HttpsError("invalid-argument",
      "activityItemIds must list 1 to 10 activities.");
  }
  return Array.from(new Set(raw as string[]));
}

// ------------------------------------------------------------- content

/**
 * Admin (content) or Safety Officer (read-only): the site's baseline
 * activities and their videos.
 */
export const getVideoWorkspace = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const siteId = arg(request, "siteId");
  const caller = await loadCaller(request, organizationId);
  if (!caller.isAdmin && !isOfficer(caller)) throw denied();
  const {site, baseline, items} = await loadCitedBaseline(organizationId,
    siteId);
  if (!site) throw new HttpsError("not-found", "That site does not exist.");
  const allVideos = (await getFirestore()
    .collection(paths(organizationId).videos).get()).docs;
  const activities = items
    .filter((i) => i.type === "activity" && i.status === "active")
    .map((a) => {
      const brief = buildActivityBrief(items, a.id);
      return {
        activityItemId: a.id,
        name: a.fields.name ?? "",
        workPackageName: brief.workPackageName,
        workTypeKeys: brief.workTypeKeys,
        verified: a.verificationStatus === "verified",
        gapBlocked: (baseline?.blockedActivityItemIds ?? []).includes(a.id),
        hasHazards: brief.ahas.some((x) => x.hazards.length > 0),
        videoId: null as string | null,
      };
    });
  const targetWorkTypes = Array.from(new Set(activities
    .flatMap((a) => a.workTypeKeys)));
  const videos = allVideos.filter((doc) => {
    const video = doc.data();
    if (video.siteId === siteId) return true;
    return sharesWorkType(sharedWorkTypesApprovedForCurrentVersion(video),
      targetWorkTypes);
  });
  for (const activity of activities) {
    const direct = videos.find((video) => {
      const data = video.data();
      return data.siteId === siteId &&
        (data.activityItemIds ?? []).includes(activity.activityItemId);
    });
    const shared = direct ? undefined : videos.find((video) =>
      sharesWorkType(sharedWorkTypesApprovedForCurrentVersion(
        video.data()), activity.workTypeKeys));
    activity.videoId = direct?.id ?? shared?.id ?? null;
  }
  return {
    siteId,
    siteName: site.name ?? "",
    baseline: baseline ? {planId: baseline.planId,
      versionId: baseline.versionId,
      versionNumber: baseline.versionNumber ?? null} : null,
    canManage: caller.isAdmin,
    activities,
    videos: await Promise.all(videos.map(async (v) =>
      contextualVideoSummary(organizationId, v.id, v.data()))),
  };
});

/**
 * The caller-facing summary of a video document.
 *
 * @param {string} id the video id.
 * @param {Data} v the video document.
 * @return {object} the summary.
 */
function videoSummary(id: string, v: Data) {
  return {
    videoId: id,
    title: v.title,
    siteId: v.siteId,
    activityItemIds: v.activityItemIds ?? [],
    activityNames: v.activityNames ?? [],
    workTypeKeys: v.workTypeKeys ?? [],
    sharedWorkTypeKeys: sharedWorkTypesApprovedForCurrentVersion(v),
    sharedWorkTypeApprovalVersionId:
      v.sharedWorkTypeApprovalVersionId ?? null,
    latestVersionId: v.latestVersionId ?? null,
    latestVersionNumber: v.latestVersionNumber ?? null,
    latestStatus: v.latestStatus ?? null,
    published: v.published ? {
      versionId: v.published.versionId,
      versionNumber: v.published.versionNumber,
      languages: Object.keys(v.published.languages ?? {}),
      coveredBaselineVersionIds: v.published.coveredBaselineVersionIds ?? [],
      sharedWorkTypeKeys: v.published.sharedWorkTypeKeys ?? [],
      sharedWorkTypeApprovedBy:
        v.published.sharedWorkTypeApprovedBy ?? null,
    } : null,
    archived: v.archived ? {reason: v.archived.reason ?? null,
      by: v.archived.by ?? null} : null,
    reviewRequired: v.reviewRequired ? {
      baselineVersionId: v.reviewRequired.baselineVersionId,
      baselineVersionNumber: v.reviewRequired.baselineVersionNumber ?? null,
      versionId: v.reviewRequired.versionId,
      changedActivityItemIds: v.reviewRequired.changedActivityItemIds ?? [],
    } : null,
  };
}

/**
 * Adds project and site names to a video summary.
 *
 * @param {string} organizationId the organization.
 * @param {string} id the video id.
 * @param {Data} video the video record.
 * @return {Promise<Data>} the contextual summary.
 */
async function contextualVideoSummary(organizationId: string, id: string,
  video: Data): Promise<Data> {
  const context = await videoProjectContext(organizationId, video);
  return {...videoSummary(id, video), ...context};
}

/**
 * Loads the project and site names associated with a video's site.
 *
 * @param {string} organizationId the organization.
 * @param {Data} video the video record.
 * @return {Promise<object>} the project and site identity.
 */
async function videoProjectContext(organizationId: string,
  video: Data): Promise<{projectId: string | null; projectName: string | null;
    siteName: string | null}> {
  if (typeof video.siteId !== "string") {
    return {projectId: null, projectName: null, siteName: null};
  }
  const site = (await getFirestore().doc(
    `organizations/${organizationId}/sites/${video.siteId}`).get()).data();
  if (!site) {
    return {projectId: null, projectName: null, siteName: null};
  }
  const projectId = typeof site.projectId === "string" ? site.projectId : null;
  const project = projectId ? (await getFirestore().doc(
    `organizations/${organizationId}/projects/${projectId}`).get()).data() :
    undefined;
  return {
    projectId,
    projectName: typeof project?.name === "string" ? project.name : null,
    siteName: typeof site.name === "string" ? site.name : null,
  };
}

/** Admin or Safety Officer: one video, every version and its history. */
export const getVideoDetail = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const videoId = arg(request, "videoId", 128);
  const caller = await loadCaller(request, organizationId);
  if (!caller.isAdmin && !isOfficer(caller)) throw denied();
  const db = getFirestore();
  const ref = db.doc(paths(organizationId).video(videoId));
  const video = (await ref.get()).data();
  if (!video) throw new HttpsError("not-found", "That video does not exist.");
  const [versions, history] = await Promise.all([
    ref.collection("video_versions").orderBy("versionNumber", "desc").get(),
    ref.collection("video_history").orderBy("at", "desc").limit(200).get(),
  ]);
  const people = new Set<string>();
  versions.docs.forEach((d) => {
    const v = d.data();
    [v.createdBy, v.submittedBy, v.decision?.decidedBy, v.publishedBy,
      v.withdrawal?.withdrawnBy].forEach((u) => u && people.add(u));
  });
  history.docs.forEach((d) => d.data().actorUid &&
    people.add(d.data().actorUid));
  return {
    video: await contextualVideoSummary(organizationId, videoId, video),
    canManage: caller.isAdmin,
    canApproveSharing: isOfficer(caller),
    names: await namesOf(people),
    versions: versions.docs.map((d) => {
      const v = d.data();
      return {
        versionId: d.id,
        versionNumber: v.versionNumber,
        status: v.status,
        briefBaselineVersionId: v.briefBaselineVersionId,
        briefBaselineVersionNumber: v.briefBaselineVersionNumber ?? null,
        coveredBaselineVersionIds: v.coveredBaselineVersionIds ?? [],
        workTypeKeys: v.workTypeKeys ?? [],
        sharedWorkTypeKeys: v.sharedWorkTypeKeys ?? [],
        sharedWorkTypeApprovedBy: v.sharedWorkTypeApprovedBy ?? null,
        sharedWorkTypeApprovedAt: iso(v.sharedWorkTypeApprovedAt),
        brief: v.brief,
        description: v.description ?? null,
        learningObjectives: v.learningObjectives ?? [],
        languages: Object.fromEntries(Object.entries(v.languages ?? {})
          .map(([lang, f]) => {
            const file = f as Data;
            return [lang, {fileName: file.fileName, sizeBytes: file.sizeBytes,
              sha256: file.sha256, contentType: file.contentType,
              durationSeconds: file.durationSeconds,
              sourceType: file.sourceType ?? "upload",
              url: file.url ?? null,
              uploadedAt: iso(file.uploadedAt)}];
          })),
        createdBy: v.createdBy,
        submittedBy: v.submittedBy ?? null,
        submittedAt: iso(v.submittedAt),
        decision: v.decision ? {...v.decision,
          decidedAt: iso(v.decision.decidedAt)} : null,
        publishedBy: v.publishedBy ?? null,
        publishedAt: iso(v.publishedAt),
        supersededAt: iso(v.supersededAt),
        withdrawal: v.withdrawal ? {...v.withdrawal,
          withdrawnAt: iso(v.withdrawal.withdrawnAt)} : null,
      };
    }),
    history: history.docs.map((d) => ({...d.data(), at: iso(d.data().at)})),
  };
});

/**
 * Admin: prepares a new video (version 1, draft) for one or more baseline
 * activities, with its source-grounded brief. One video per activity.
 */
export const createVideo = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const siteId = arg(request, "siteId");
  const title = arg(request, "title", 200);
  const activityItemIds = requireActivityIds(
    (request.data ?? {}).activityItemIds);
  const admin = await requireAdmin(request, organizationId);
  const {baseline, briefs, hashes} = await prepareBrief(organizationId,
    siteId, activityItemIds);
  const db = getFirestore();
  const p = paths(organizationId);
  const existing = await db.collection(p.videos)
    .where("siteId", "==", siteId).get();
  const taken = existing.docs.filter((d) =>
    (d.data().activityItemIds ?? []).some((a: string) =>
      activityItemIds.includes(a)));
  if (taken.length > 0) {
    throw new HttpsError("already-exists",
      "A video already exists for one of these activities; add a new " +
        "version to it instead.");
  }
  const videoRef = db.collection(p.videos).doc();
  const versionRef = videoRef.collection("video_versions").doc();
  const batch = db.batch();
  batch.create(videoRef, {
    organizationId,
    siteId,
    planId: baseline.planId,
    title,
    activityItemIds,
    activityNames: briefs.map((b) => b.name),
    workTypeKeys: workTypeKeysFromBrief(briefs),
    sharedWorkTypeKeys: [],
    sharedWorkTypeApprovalVersionId: null,
    sharedWorkTypeApprovedBy: null,
    sharedWorkTypeApprovedAt: null,
    latestVersionId: versionRef.id,
    latestVersionNumber: 1,
    latestStatus: "draft",
    published: null,
    reviewRequired: null,
    createdBy: admin.uid,
    createdAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
  });
  batch.create(versionRef, newVersion({organizationId, siteId,
    videoId: videoRef.id, versionNumber: 1, baseline, briefs, hashes,
    activityItemIds, createdBy: admin.uid}));
  recordVideoEvent(batch, {organizationId, videoId: videoRef.id,
    versionId: versionRef.id, actorUid: admin.uid, kind: "versionCreated",
    action: "video.versionCreated", details: {versionNumber: 1,
      briefBaselineVersionId: baseline.versionId, activityItemIds}});
  await batch.commit();
  return {videoId: videoRef.id, versionId: versionRef.id, versionNumber: 1};
});

/**
 * Admin: adds a video to the LIBRARY before any Safety Plan is published
 * (owner direction 2026-12-02). Title only: no site, no activities, no
 * brief. Its draft version takes an uploaded file or a YouTube link like
 * any other. It cannot be sent for review — so never reaches a worker —
 * until it is linked to adopted activities (`linkVideoToActivities`),
 * which builds the brief from the published baseline with every usual
 * check.
 */
export const createLibraryVideo = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const title = arg(request, "title", 200);
  const admin = await requireAdmin(request, organizationId);
  const db = getFirestore();
  const p = paths(organizationId);
  const videoRef = db.collection(p.videos).doc();
  const versionRef = videoRef.collection("video_versions").doc();
  const batch = db.batch();
  batch.create(videoRef, {
    organizationId,
    siteId: null,
    planId: null,
    title,
    activityItemIds: [],
    activityNames: [],
    workTypeKeys: [],
    sharedWorkTypeKeys: [],
    sharedWorkTypeApprovalVersionId: null,
    sharedWorkTypeApprovedBy: null,
    sharedWorkTypeApprovedAt: null,
    library: true,
    latestVersionId: versionRef.id,
    latestVersionNumber: 1,
    latestStatus: "draft",
    published: null,
    reviewRequired: null,
    createdBy: admin.uid,
    createdAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
  });
  batch.create(versionRef, {
    organizationId,
    siteId: null,
    videoId: videoRef.id,
    versionNumber: 1,
    status: "draft",
    planId: null,
    briefBaselineVersionId: null,
    briefBaselineVersionNumber: null,
    activityItemIds: [],
    brief: null,
    activityHashes: {},
    languages: {},
    coveredBaselineVersionIds: [],
    createdBy: admin.uid,
    createdAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
  });
  recordVideoEvent(batch, {organizationId, videoId: videoRef.id,
    versionId: versionRef.id, actorUid: admin.uid, kind: "versionCreated",
    action: "video.libraryVideoCreated", details: {versionNumber: 1}});
  await batch.commit();
  return {videoId: videoRef.id, versionId: versionRef.id, versionNumber: 1};
});

/**
 * Every account: the PUBLISHED (approved, current) safety videos it may
 * watch — Admin, Safety Officer and Site Manager: all of the organization;
 * a Foreman or Worker: those of their own sites. Archived videos are left
 * out. Watching here is viewing only: it never records a briefing (that is
 * Briefings, with its own playback and acknowledgement).
 */
export const getPublishedVideos = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const caller = await loadCaller(request, organizationId);
  const everything = caller.isAdmin || isOfficer(caller) || isManager(caller);
  if (!everything && !isLearner(caller)) throw denied();
  const allVideos = (await getFirestore()
    .collection(paths(organizationId).videos).get()).docs;
  const videos: FirebaseFirestore.QueryDocumentSnapshot[] = [];
  for (const d of allVideos) {
    const v = d.data();
    if (!v.published?.versionId || v.archived) continue;
    if (everything || (typeof v.siteId === "string" &&
      isCrewAt(caller, v.siteId)) ||
      await learnerHasSharedRequirement(organizationId, caller, v)) {
      videos.push(d);
    }
  }
  const listed = await Promise.all(videos.map(async (d) => {
    const v = d.data();
    const context = await videoProjectContext(organizationId, v);
    return {videoId: d.id, title: v.title ?? "", siteId: v.siteId ?? null,
      ...context,
      activityNames: v.activityNames ?? [],
      versionId: v.published.versionId,
      versionNumber: v.published.versionNumber ?? null,
      languages: Object.fromEntries(Object.entries(v.published.languages ??
        {}).map(([lang, f]) => [lang, {
        durationSeconds: (f as Data).durationSeconds ?? 0,
        sourceType: (f as Data).sourceType ?? "upload",
        url: (f as Data).url ?? null}]))};
  }));
  return {videos: listed.sort((a, b) =>
    String(a.title).localeCompare(String(b.title)))};
});

/**
 * Admin or Safety Officer: the library videos not yet linked to any
 * adopted activity.
 */
export const getVideoLibrary = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const caller = await loadCaller(request, organizationId);
  if (!caller.isAdmin && !isOfficer(caller)) throw denied();
  // EVERY uploaded video (linked or not, any status), unlinked first, so
  // nothing uploaded ever disappears from the library.
  const videos = (await getFirestore().collection(paths(organizationId).videos)
    .get()).docs.sort((a, b) => Number(a.data().siteId != null) -
      Number(b.data().siteId != null));
  return {canManage: caller.isAdmin,
    videos: await Promise.all(videos.map(async (v) =>
      contextualVideoSummary(organizationId, v.id, v.data())))};
});

/**
 * Admin: links a library video to adopted activities of a site's
 * published baseline (verified, not gap-blocked, with AHA hazards — the
 * same checks as preparing a video), building its draft version's brief.
 * Only while unlinked and its version is a draft.
 */
export const linkVideoToActivities = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const videoId = arg(request, "videoId", 128);
  const siteId = arg(request, "siteId");
  const activityItemIds = requireActivityIds(
    (request.data ?? {}).activityItemIds);
  const admin = await requireAdmin(request, organizationId);
  const {baseline, briefs, hashes} = await prepareBrief(organizationId,
    siteId, activityItemIds);
  const db = getFirestore();
  const p = paths(organizationId);
  const videoRef = db.doc(p.video(videoId));
  const taken = (await db.collection(p.videos)
    .where("siteId", "==", siteId).get()).docs.filter((d) =>
    (d.data().activityItemIds ?? []).some((a: string) =>
      activityItemIds.includes(a)));
  if (taken.length > 0) {
    throw new HttpsError("already-exists",
      "A video already exists for one of these activities; add a new " +
        "version to it instead.");
  }
  await db.runTransaction(async (tx) => {
    const video = (await tx.get(videoRef)).data();
    if (!video) {
      throw new HttpsError("not-found", "That video does not exist.");
    }
    if (video.siteId) {
      throw precondition("This video is already linked to activities.");
    }
    const versionRef = videoRef.collection("video_versions")
      .doc(video.latestVersionId);
    const version = (await tx.get(versionRef)).data();
    if (!version || version.status !== "draft") {
      throw precondition("Only a draft video can be linked.");
    }
    tx.update(videoRef, {siteId, planId: baseline.planId, activityItemIds,
      activityNames: briefs.map((b) => b.name),
      workTypeKeys: workTypeKeysFromBrief(briefs),
      updatedAt: FieldValue.serverTimestamp()});
    tx.update(versionRef, {siteId, planId: baseline.planId,
      briefBaselineVersionId: baseline.versionId,
      briefBaselineVersionNumber: baseline.versionNumber ?? null,
      activityItemIds,
      workTypeKeys: workTypeKeysFromBrief(briefs),
      brief: {activities: briefs, preparedFrom: "approvedSafetyPlan",
        generator: "sourceBrief", aiGenerated: false},
      activityHashes: hashes,
      updatedAt: FieldValue.serverTimestamp()});
    recordVideoEvent(tx, {organizationId, videoId,
      versionId: video.latestVersionId, actorUid: admin.uid,
      kind: "linkedToActivities", action: "video.linkedToActivities",
      details: {siteId, activityItemIds,
        briefBaselineVersionId: baseline.versionId}});
  });
  return {videoId, siteId, activityItemIds};
});

/**
 * A new draft version document.
 *
 * @param {object} p the parts.
 * @return {Data} the document.
 */
function newVersion(p: {
  organizationId: string;
  siteId: string;
  videoId: string;
  versionNumber: number;
  baseline: Data;
  briefs: ActivityBrief[];
  hashes: Record<string, string>;
  activityItemIds: string[];
  createdBy: string;
}): Data {
  return {
    organizationId: p.organizationId,
    siteId: p.siteId,
    videoId: p.videoId,
    versionNumber: p.versionNumber,
    status: "draft",
    planId: p.baseline.planId,
    briefBaselineVersionId: p.baseline.versionId,
    briefBaselineVersionNumber: p.baseline.versionNumber ?? null,
    activityItemIds: p.activityItemIds,
    workTypeKeys: workTypeKeysFromBrief(p.briefs),
    brief: {activities: p.briefs, preparedFrom: "approvedSafetyPlan",
      generator: "sourceBrief", aiGenerated: false},
    activityHashes: p.hashes,
    languages: {},
    coveredBaselineVersionIds: [],
    createdBy: p.createdBy,
    createdAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
  };
}

/**
 * Admin: starts the next version of a video, briefed from the site's
 * CURRENT baseline. Only once the latest version is finished (published,
 * superseded, rejected or withdrawn).
 */
export const createVideoVersion = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const videoId = arg(request, "videoId", 128);
  const admin = await requireAdmin(request, organizationId);
  const db = getFirestore();
  const videoRef = db.doc(paths(organizationId).video(videoId));
  const video = (await videoRef.get()).data();
  if (!video) throw new HttpsError("not-found", "That video does not exist.");
  if (["draft", "inReview", "approved"].includes(video.latestStatus)) {
    throw precondition("Finish the current version first: publish it, or " +
      "record its rejection.");
  }
  const {baseline, briefs, hashes} = await prepareBrief(organizationId,
    video.siteId, video.activityItemIds);
  return db.runTransaction(async (tx) => {
    const fresh = (await tx.get(videoRef)).data() as Data;
    if (["draft", "inReview", "approved"].includes(fresh.latestStatus)) {
      throw precondition("Finish the current version first.");
    }
    const versionNumber = (fresh.latestVersionNumber ?? 0) + 1;
    const versionRef = videoRef.collection("video_versions").doc();
    tx.create(versionRef, newVersion({organizationId, siteId: video.siteId,
      videoId, versionNumber, baseline, briefs, hashes,
      activityItemIds: video.activityItemIds, createdBy: admin.uid}));
    tx.update(videoRef, {latestVersionId: versionRef.id,
      latestVersionNumber: versionNumber, latestStatus: "draft",
      activityNames: briefs.map((b) => b.name),
      updatedAt: FieldValue.serverTimestamp()});
    recordVideoEvent(tx, {organizationId, videoId, versionId: versionRef.id,
      actorUid: admin.uid, kind: "versionCreated",
      action: "video.versionCreated", details: {versionNumber,
        briefBaselineVersionId: baseline.versionId}});
    return {videoId, versionId: versionRef.id, versionNumber};
  });
});

/**
 * Admin: opens a chunked upload of one language file of a DRAFT version.
 * The declared SHA-256, size, type and playing time are checked.
 */
export const startVideoUpload = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const videoId = arg(request, "videoId", 128);
  const versionId = arg(request, "versionId", 128);
  const language = requireLanguage((request.data ?? {}).language);
  const fileName = arg(request, "fileName", 200);
  const contentType = arg(request, "contentType", 120);
  const sha256 = arg(request, "sha256", 64).toLowerCase();
  const {sizeBytes, durationSeconds} = request.data ?? {};
  if (!VIDEO_CONTENT_TYPES[contentType]) {
    throw new HttpsError("invalid-argument", "Accepted files: MP4 or WebM.");
  }
  if (!/^[0-9a-f]{64}$/.test(sha256)) {
    throw new HttpsError("invalid-argument",
      "sha256 must be 64 hexadecimal characters.");
  }
  if (typeof sizeBytes !== "number" || !Number.isInteger(sizeBytes) ||
    sizeBytes < 1 || sizeBytes > MAX_VIDEO_BYTES) {
    throw new HttpsError("invalid-argument",
      "sizeBytes must be between 1 byte and 100 MB.");
  }
  if (typeof durationSeconds !== "number" ||
    !Number.isFinite(durationSeconds) ||
    durationSeconds < MIN_DURATION_SECONDS ||
    durationSeconds > MAX_DURATION_SECONDS) {
    throw new HttpsError("invalid-argument",
      "durationSeconds must be between 10 seconds and 30 minutes.");
  }
  const admin = await requireAdmin(request, organizationId);
  const db = getFirestore();
  const version = (await db.doc(paths(organizationId)
    .version(videoId, versionId)).get()).data();
  if (!version) {
    throw new HttpsError("not-found", "That video version does not exist.");
  }
  if (version.status !== "draft") {
    throw precondition("Files can only be added to a draft version.");
  }
  const ref = db.collection(paths(organizationId).sessions).doc();
  await ref.create({
    organizationId, videoId, versionId, language, fileName, contentType,
    sha256, sizeBytes, durationSeconds: Math.round(durationSeconds),
    receivedBytes: 0, nextIndex: 0, status: "open",
    uploaderUid: admin.uid,
    expiresAt: new Date(Date.now() + SESSION_TTL_MS),
    createdAt: FieldValue.serverTimestamp(),
  });
  return {sessionId: ref.id, chunkBytes: VIDEO_CHUNK_BYTES};
});

/**
 * Admin: sets one language of a DRAFT version to a YouTube video LINK
 * (Shorts, watch or youtu.be). Kept distinct from an uploaded file
 * (`sourceType: "youtube"`); nothing is downloaded or copied. The same
 * review, decision, publication and assignment steps apply. The Admin
 * confirms the use is permitted (licence/terms) — recorded with the link.
 */
export const attachVideoLink = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const videoId = arg(request, "videoId", 128);
  const versionId = arg(request, "versionId", 128);
  const language = requireLanguage((request.data ?? {}).language);
  const link = parseYouTubeLink((request.data ?? {}).url);
  if (!link) {
    throw new HttpsError("invalid-argument",
      "Enter a YouTube Shorts or video link (https://www.youtube.com/" +
        "shorts/…, https://www.youtube.com/watch?v=… or https://youtu.be/…).");
  }
  const {durationSeconds, usagePermitted} = request.data ?? {};
  if (typeof durationSeconds !== "number" ||
    !Number.isFinite(durationSeconds) ||
    durationSeconds < MIN_DURATION_SECONDS ||
    durationSeconds > MAX_DURATION_SECONDS) {
    throw new HttpsError("invalid-argument",
      "durationSeconds must be between 10 seconds and 30 minutes.");
  }
  if (usagePermitted !== true) {
    throw new HttpsError("invalid-argument",
      "Confirm that this video may be used for JVA Safety briefings " +
        "(its licence or terms allow it).");
  }
  const admin = await requireAdmin(request, organizationId);
  const db = getFirestore();
  const versionRef = db.doc(paths(organizationId).version(videoId, versionId));
  await db.runTransaction(async (tx) => {
    const version = (await tx.get(versionRef)).data();
    if (!version) {
      throw new HttpsError("not-found", "That video version does not exist.");
    }
    if (version.status !== "draft") {
      throw precondition("Videos can only be added to a draft version.");
    }
    const replaced = version.languages?.[language] ?? null;
    tx.update(versionRef, {
      [`languages.${language}`]: {
        sourceType: "youtube",
        youtubeId: link.youtubeId,
        url: link.url,
        fileName: `YouTube ${link.youtubeId}`,
        durationSeconds: Math.round(durationSeconds),
        usagePermittedConfirmedBy: admin.uid,
        uploadedBy: admin.uid,
        uploadedAt: FieldValue.serverTimestamp(),
      },
      updatedAt: FieldValue.serverTimestamp(),
    });
    recordVideoEvent(tx, {organizationId, videoId, versionId,
      actorUid: admin.uid, kind: replaced ? "fileReplaced" : "linkAttached",
      action: "video.linkAttached",
      details: {language, url: link.url,
        replacedSha256: replaced?.sha256 ?? null,
        replacedUrl: replaced?.url ?? null}});
  });
  return {videoId, versionId, language, url: link.url};
});

/** Admin: the next chunk (base64) of an open upload; in order. */
export const uploadVideoChunk = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const sessionId = arg(request, "sessionId", 128);
  const index = (request.data ?? {}).index;
  const encoded = (request.data ?? {}).data;
  if (typeof index !== "number" || !Number.isInteger(index) || index < 0) {
    throw new HttpsError("invalid-argument", "index must be a chunk number.");
  }
  if (typeof encoded !== "string" || !encoded) {
    throw new HttpsError("invalid-argument", "data is required.");
  }
  const bytes = Buffer.from(encoded, "base64");
  if (bytes.length === 0 || bytes.length > VIDEO_CHUNK_BYTES ||
    bytes.toString("base64") !== encoded.replace(/\s/g, "")) {
    throw new HttpsError("invalid-argument",
      "data must be base64 of at most 2 MB.");
  }
  const admin = await requireAdmin(request, organizationId);
  const db = getFirestore();
  const ref = db.doc(`${paths(organizationId).sessions}/${sessionId}`);
  const session = (await ref.get()).data();
  if (!session || session.uploaderUid !== admin.uid) {
    throw new HttpsError("not-found", "That upload does not exist.");
  }
  if (session.status !== "open" ||
    session.expiresAt.toMillis() < Date.now()) {
    throw precondition("That upload has closed.");
  }
  if (index === session.nextIndex - 1) {
    return {sessionId, receivedBytes: session.receivedBytes, duplicate: true};
  }
  if (index !== session.nextIndex) {
    throw precondition(`Expected chunk ${session.nextIndex}.`);
  }
  if (session.receivedBytes + bytes.length > session.sizeBytes) {
    throw new HttpsError("invalid-argument",
      "More data than the declared file size.");
  }
  await saveCreateOnly(getStorage().bucket()
    .file(chunkPath(organizationId, sessionId, index)), bytes,
  {metadata: {contentType: "application/octet-stream"}});
  await db.runTransaction(async (tx) => {
    const fresh = (await tx.get(ref)).data();
    if (!fresh || fresh.nextIndex !== index) {
      throw new HttpsError("aborted", "Upload changed; retry the chunk.");
    }
    tx.update(ref, {nextIndex: index + 1,
      receivedBytes: fresh.receivedBytes + bytes.length});
  });
  return {sessionId, receivedBytes: session.receivedBytes + bytes.length};
});

/**
 * Admin: completes an upload — assembles the chunks, checks size, SHA-256
 * and container type, writes the immutable object, and records the file
 * on the draft version (replacing that language's earlier file, which is
 * kept in Storage and in the history).
 */
export const completeVideoUpload = onCall(
  {memory: "1GiB", timeoutSeconds: 300},
  async (request) => {
    const organizationId = arg(request, "organizationId");
    const sessionId = arg(request, "sessionId", 128);
    const admin = await requireAdmin(request, organizationId);
    const db = getFirestore();
    const bucket = getStorage().bucket();
    const p = paths(organizationId);
    const ref = db.doc(`${p.sessions}/${sessionId}`);
    const session = (await ref.get()).data();
    if (!session || session.uploaderUid !== admin.uid) {
      throw new HttpsError("not-found", "That upload does not exist.");
    }
    if (session.status !== "open") {
      throw precondition("That upload has closed.");
    }
    if (session.receivedBytes !== session.sizeBytes) {
      throw precondition("Not all of the file has been received.");
    }
    const parts: Buffer[] = [];
    for (let i = 0; i < session.nextIndex; i++) {
      const [part] = await bucket
        .file(chunkPath(organizationId, sessionId, i)).download();
      parts.push(part);
    }
    const bytes = Buffer.concat(parts);
    const sha256 = createHash("sha256").update(bytes).digest("hex");
    const fail = async (message: string): Promise<never> => {
      await ref.update({status: "rejected", rejectedReason: message});
      await cleanUpStaging(organizationId, sessionId, session.nextIndex);
      throw new HttpsError("invalid-argument", message);
    };
    if (bytes.length !== session.sizeBytes) {
      await fail("The received file size does not match.");
    }
    if (sha256 !== session.sha256) {
      await fail("The file's SHA-256 does not match the declared one.");
    }
    if (!videoContentMatches(session.contentType, bytes)) {
      await fail("The file's content does not match its declared type.");
    }
    const extension = VIDEO_CONTENT_TYPES[session.contentType].extension;
    const storagePath = `organizations/${organizationId}/learning_videos/` +
      `${session.videoId}/${session.versionId}/${session.language}/` +
      `${sha256}.${extension}`;
    // Same bytes at the same content-addressed path are accepted (e.g. a
    // re-upload of an identical file, or a retried write).
    await saveCreateOnly(bucket.file(storagePath), bytes, {
      metadata: {contentType: session.contentType,
        cacheControl: "private, no-store, max-age=0",
        metadata: {sha256, uploadedBy: admin.uid}}});
    const versionRef = db.doc(p.version(session.videoId, session.versionId));
    await db.runTransaction(async (tx) => {
      const fresh = (await tx.get(ref)).data();
      if (!fresh || fresh.status !== "open") {
        throw precondition("That upload has closed.");
      }
      const version = (await tx.get(versionRef)).data();
      if (!version || version.status !== "draft") {
        throw precondition("Files can only be added to a draft version.");
      }
      const replaced = version.languages?.[session.language] ?? null;
      tx.update(versionRef, {
        [`languages.${session.language}`]: {
          storagePath, sha256, sizeBytes: bytes.length,
          contentType: session.contentType, fileName: session.fileName,
          durationSeconds: session.durationSeconds,
          uploadedBy: admin.uid, uploadedAt: FieldValue.serverTimestamp(),
        },
        updatedAt: FieldValue.serverTimestamp(),
      });
      tx.update(ref, {status: "completed"});
      recordVideoEvent(tx, {organizationId, videoId: session.videoId,
        versionId: session.versionId, actorUid: admin.uid,
        kind: replaced ? "fileReplaced" : "fileUploaded",
        action: "video.fileUploaded",
        details: {language: session.language, sha256,
          sizeBytes: bytes.length,
          replacedSha256: replaced?.sha256 ?? null}});
    });
    await cleanUpStaging(organizationId, sessionId, session.nextIndex);
    return {videoId: session.videoId, versionId: session.versionId,
      language: session.language, sha256};
  });

/**
 * Removes a session's temporary chunks (server-only staging, never a
 * video). Best effort.
 *
 * @param {string} organizationId the organization.
 * @param {string} sessionId the session.
 * @param {number} count how many chunks.
 */
async function cleanUpStaging(organizationId: string, sessionId: string,
  count: number): Promise<void> {
  const bucket = getStorage().bucket();
  await Promise.all(Array.from({length: count}, (_, i) =>
    bucket.file(chunkPath(organizationId, sessionId, i))
      .delete({ignoreNotFound: true})
      .catch((error) => logger.warn("video staging clean-up failed",
        {sessionId, error: String(error)}))));
}

/**
 * Admin: sends a draft version (with at least one language file) for its
 * in-person review. Its files are frozen from here on.
 */
export const submitVideoForReview = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const videoId = arg(request, "videoId", 128);
  const versionId = arg(request, "versionId", 128);
  const admin = await requireAdmin(request, organizationId);
  const db = getFirestore();
  const videoRef = db.doc(paths(organizationId).video(videoId));
  const versionRef = db.doc(paths(organizationId).version(videoId, versionId));
  await db.runTransaction(async (tx) => {
    const version = (await tx.get(versionRef)).data();
    if (!version) {
      throw new HttpsError("not-found", "That video version does not exist.");
    }
    if (version.status !== "draft") {
      throw precondition("Only a draft version can be sent for review.");
    }
    if (!version.siteId || (version.activityItemIds ?? []).length === 0) {
      throw precondition("Link this video to the adopted activities it " +
        "briefs before sending it for review.");
    }
    const languages = Object.keys(version.languages ?? {});
    if (languages.length === 0) {
      throw precondition("Upload the English or Kiswahili video first.");
    }
    if (typeof version.description !== "string" || !version.description ||
      !Array.isArray(version.learningObjectives) ||
      version.learningObjectives.length === 0) {
      throw precondition("Add the description and learning objectives " +
        "first.");
    }
    tx.update(versionRef, {status: "inReview", submittedBy: admin.uid,
      submittedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp()});
    tx.update(videoRef, {latestStatus: "inReview",
      updatedAt: FieldValue.serverTimestamp()});
    recordVideoEvent(tx, {organizationId, videoId, versionId,
      actorUid: admin.uid, kind: "submittedForReview",
      action: "video.submittedForReview", details: {languages}});
  });
  return {videoId, versionId, status: "inReview"};
});

/**
 * Admin: records the FORMAL decision on the exact version in review,
 * after its in-person review by the CEO/Project Manager OR the Quality
 * Analyst (either suffices). Reviewer evidence is required for both
 * outcomes; a rejection needs its reason. The review must have happened
 * after the files under review were uploaded. The Admin and time are
 * taken from the server.
 */
export const recordVideoDecision = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const decision = validateVideoApprovalDecision(request.data);
  const admin = await requireAdmin(request, organizationId);
  const db = getFirestore();
  const p = paths(organizationId);
  const videoRef = db.doc(p.video(decision.videoId));
  const versionRef = db.doc(p.version(decision.videoId, decision.versionId));
  const status = decision.decision === "approved" ? "approved" : "rejected";
  await db.runTransaction(async (tx) => {
    const version = (await tx.get(versionRef)).data();
    if (!version) {
      throw new HttpsError("not-found", "That video version does not exist.");
    }
    if (version.versionNumber !== decision.versionNumber) {
      throw new HttpsError("invalid-argument",
        "versionNumber does not match that version.");
    }
    if (version.status !== "inReview") {
      throw precondition("Only a version in review can be decided.");
    }
    const files = version.languages ?? {};
    // Separation of duties: whoever uploaded or submitted this version
    // cannot also record its formal decision.
    const preparers = new Set<string>([
      ...Object.values(files).map((f) => String((f as Data).uploadedBy)),
      String(version.submittedBy ?? ""),
    ]);
    if (preparers.has(admin.uid)) {
      throw new HttpsError("permission-denied",
        "Another Admin must record the decision on a version you uploaded " +
          "or submitted.");
    }
    const latestUpload = Math.max(...Object.values(files).map((f) =>
      ((f as Data).uploadedAt as Timestamp).toMillis()));
    if (new Date(decision.inPersonReview.reviewedAt).getTime() <
      latestUpload - SKEW_MS) {
      throw new HttpsError("invalid-argument",
        "The in-person review must be of this version's files, which were " +
          "uploaded after the review time given.");
    }
    tx.update(versionRef, {
      status,
      decision: {
        decision: decision.decision,
        inPersonReview: decision.inPersonReview,
        rejectionReason: decision.rejectionReason,
        note: decision.note,
        reviewedFiles: Object.fromEntries(Object.entries(files).map(
          ([lang, f]) => [lang, {sha256: (f as Data).sha256 ?? null,
            sizeBytes: (f as Data).sizeBytes ?? 0,
            sourceType: (f as Data).sourceType ?? "upload",
            url: (f as Data).url ?? null}])),
        decidedBy: admin.uid,
        decidedByName: admin.profile?.name ?? "",
        preparedBy: Array.from(preparers).filter((u) => u),
        decidedAt: FieldValue.serverTimestamp(),
      },
      updatedAt: FieldValue.serverTimestamp(),
    });
    tx.update(videoRef, {latestStatus: status,
      updatedAt: FieldValue.serverTimestamp()});
    recordVideoEvent(tx, {organizationId, videoId: decision.videoId,
      versionId: decision.versionId, actorUid: admin.uid,
      kind: decision.decision === "approved" ? "approved" : "rejected",
      action: decision.decision === "approved" ?
        "video.approved" : "video.rejected",
      details: {versionNumber: decision.versionNumber,
        inPersonReview: decision.inPersonReview,
        rejectionReason: decision.rejectionReason}});
  });
  return {videoId: decision.videoId, versionId: decision.versionId, status};
});

/**
 * Admin: publishes an approved version — it becomes the video's current
 * version (the previous one is superseded; its acknowledgements still
 * count while accurate). Refused when the site's baseline has since
 * changed this video's safety content: a new version is needed.
 */
export const publishVideoVersion = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const videoId = arg(request, "videoId", 128);
  const versionId = arg(request, "versionId", 128);
  const admin = await requireAdmin(request, organizationId);
  const db = getFirestore();
  const p = paths(organizationId);
  const videoRef = db.doc(p.video(videoId));
  const versionRef = db.doc(p.version(videoId, versionId));
  const before = (await versionRef.get()).data();
  if (!before) {
    throw new HttpsError("not-found", "That video version does not exist.");
  }
  const {baseline, items} = await loadCitedBaseline(organizationId,
    before.siteId);
  const covered = [before.briefBaselineVersionId];
  if (baseline && baseline.versionId !== before.briefBaselineVersionId) {
    const changed = (before.activityItemIds as string[]).filter((id) =>
      activityContentHash(items as BaselineItem[], id) !==
        before.activityHashes?.[id]);
    if (changed.length > 0) {
      throw precondition("The site's Safety Plan baseline has changed this " +
        "video's safety content since it was briefed. Create a new version.");
    }
    covered.push(baseline.versionId);
  }
  const published = await db.runTransaction(async (tx) => {
    const video = (await tx.get(videoRef)).data() as Data;
    const version = (await tx.get(versionRef)).data() as Data;
    if (version.status !== "approved") {
      throw precondition("Only an approved version can be published.");
    }
    const previousId = video.published?.versionId ?? null;
    const previousRef = previousId ?
      db.doc(p.version(videoId, previousId)) : null;
    const previousVersion = previousRef ?
      (await tx.get(previousRef)).data() : null;
    if (previousId) {
      tx.update(previousRef!, {
        status: "superseded", supersededBy: versionId,
        sharedWorkTypeKeys: [],
        sharedWorkTypeApprovedBy: null,
        sharedWorkTypeApprovedAt: null,
        supersededAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp()});
    }
    const summary = {
      versionId,
      versionNumber: version.versionNumber,
      activityItemIds: version.activityItemIds,
      coveredBaselineVersionIds: covered,
      sharedWorkTypeKeys: [],
      sharedWorkTypeApprovedBy: null,
      languages: Object.fromEntries(Object.entries(version.languages ?? {})
        .map(([lang, f]) => [lang, {
          durationSeconds: (f as Data).durationSeconds,
          sizeBytes: (f as Data).sizeBytes ?? 0,
          sourceType: (f as Data).sourceType ?? "upload",
          url: (f as Data).url ?? null}])),
    };
    tx.update(versionRef, {status: "published",
      coveredBaselineVersionIds: covered,
      sharedWorkTypeKeys: [],
      sharedWorkTypeApprovedBy: null,
      sharedWorkTypeApprovedAt: null,
      publishedBy: admin.uid, publishedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp()});
    const reviewCleared = video.reviewRequired &&
      covered.includes(video.reviewRequired.baselineVersionId);
    tx.update(videoRef, {published: summary, latestStatus: "published",
      sharedWorkTypeKeys: [],
      sharedWorkTypeApprovalVersionId: null,
      sharedWorkTypeApprovedBy: null,
      sharedWorkTypeApprovedAt: null,
      ...(reviewCleared ? {reviewRequired: null} : {}),
      updatedAt: FieldValue.serverTimestamp()});
    recordVideoEvent(tx, {organizationId, videoId, versionId,
      actorUid: admin.uid, kind: "published", action: "video.published",
      details: {versionNumber: version.versionNumber,
        supersededVersionId: previousId,
        coveredBaselineVersionIds: covered}});
    return {...version, coveredBaselineVersionIds: covered, previousId,
      previousVersion};
  });
  await reconcileQuietly(() => reconcileForVideoVersion(organizationId,
    published, versionId, {cause: "videoPublished", actorUid: admin.uid}),
  {organizationId, videoId, versionId});
  if (published.previousId && published.previousVersion) {
    await reconcileQuietly(() => reconcileForVideoVersion(organizationId,
      {...published.previousVersion, sharedWorkTypeKeys: [],
        sharedWorkTypeApprovedBy: null}, published.previousId,
      {cause: "videoReplaced", actorUid: admin.uid}),
    {organizationId, videoId, versionId: published.previousId});
  }
  if (published.previousId) {
    // P1 (D2): Safety Officer confirmations of the superseded version go
    // stale and return to the review queue (never a clearance block).
    await markVideoConfirmationsStaleQuietly({organizationId,
      siteId: before.siteId, versionId: published.previousId,
      reason: "videoSuperseded", actorUid: admin.uid});
  }
  return {videoId, versionId, status: "published",
    coveredBaselineVersionIds: covered};
});

/**
 * Safety Officer: approve the CURRENT published version for reuse wherever
 * its source-grounded work types match a required briefing. Approval is
 * version-specific and its categories are derived from the video brief.
 */
export const approveVideoSharedWorkTypes = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const videoId = arg(request, "videoId", 128);
  const versionId = arg(request, "versionId", 128);
  const caller = await loadCaller(request, organizationId);
  if (!isOfficer(caller)) throw denied();
  const db = getFirestore();
  const p = paths(organizationId);
  const videoRef = db.doc(p.video(videoId));
  const versionRef = db.doc(p.version(videoId, versionId));
  const result = await db.runTransaction(async (tx) => {
    const [videoSnapshot, versionSnapshot] = await Promise.all([
      tx.get(videoRef),
      tx.get(versionRef),
    ]);
    const video = videoSnapshot.data();
    const version = versionSnapshot.data();
    if (!video || !version) {
      throw new HttpsError("not-found", "That video version does not exist.");
    }
    if (version.status !== "published" ||
      video.published?.versionId !== versionId) {
      throw precondition("Only the current published version can be approved " +
        "for shared work-type coverage.");
    }
    const workTypeKeys = workTypeKeysFromBrief(version.brief?.activities);
    if (workTypeKeys.length === 0) {
      throw precondition("This video has no classifiable work types in its " +
        "approved Safety Plan brief.");
    }
    if (video.sharedWorkTypeApprovalVersionId === versionId) {
      if (JSON.stringify(video.sharedWorkTypeKeys ?? []) ===
        JSON.stringify(workTypeKeys)) {
        return {workTypeKeys, alreadyApproved: true, version};
      }
      throw precondition("This video version already has a different shared " +
        "work-type approval.");
    }
    tx.update(versionRef, {
      sharedWorkTypeKeys: workTypeKeys,
      sharedWorkTypeApprovedBy: caller.uid,
      sharedWorkTypeApprovedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    tx.update(videoRef, {
      "sharedWorkTypeKeys": workTypeKeys,
      "sharedWorkTypeApprovalVersionId": versionId,
      "sharedWorkTypeApprovedBy": caller.uid,
      "sharedWorkTypeApprovedAt": FieldValue.serverTimestamp(),
      "published.sharedWorkTypeKeys": workTypeKeys,
      "published.sharedWorkTypeApprovedBy": caller.uid,
      "updatedAt": FieldValue.serverTimestamp(),
    });
    recordVideoEvent(tx, {organizationId, videoId, versionId,
      actorUid: caller.uid, kind: "sharedWorkTypesApproved",
      action: "video.sharedWorkTypesApproved",
      details: {workTypeKeys}});
    return {workTypeKeys, alreadyApproved: false, version};
  });
  const approvedVersion = {...result.version,
    sharedWorkTypeKeys: result.workTypeKeys,
    sharedWorkTypeApprovedBy: caller.uid};
  await reconcileQuietly(() => reconcileForVideoVersion(organizationId,
    approvedVersion, versionId, {
      cause: "sharedWorkTypesApproved",
      actorUid: caller.uid,
    }), {organizationId, videoId, versionId});
  await videoVersionPublished(organizationId, videoId, versionId,
    approvedVersion);
  return {videoId, versionId, workTypeKeys: result.workTypeKeys,
    alreadyApproved: result.alreadyApproved};
});

/**
 * Admin: withdraws a published (or superseded) version, with a reason —
 * e.g. a factual safety error. Its acknowledgements stop counting: any
 * requirement they satisfied is re-opened (and keeps blocking the work)
 * until the person is briefed again.
 */
export const withdrawVideoVersion = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const videoId = arg(request, "videoId", 128);
  const versionId = arg(request, "versionId", 128);
  const reason = arg(request, "reason", 1000);
  const admin = await requireAdmin(request, organizationId);
  const db = getFirestore();
  const p = paths(organizationId);
  const videoRef = db.doc(p.video(videoId));
  const versionRef = db.doc(p.version(videoId, versionId));
  const withdrawn = await db.runTransaction(async (tx) => {
    const video = (await tx.get(videoRef)).data();
    const version = (await tx.get(versionRef)).data();
    if (!video || !version) {
      throw new HttpsError("not-found", "That video version does not exist.");
    }
    if (!["published", "superseded"].includes(version.status)) {
      throw precondition("Only a published or superseded version can be " +
        "withdrawn.");
    }
    tx.update(versionRef, {status: "withdrawn",
      withdrawal: {reason, withdrawnBy: admin.uid,
        withdrawnAt: FieldValue.serverTimestamp(),
        previousStatus: version.status},
      updatedAt: FieldValue.serverTimestamp()});
    if (video.published?.versionId === versionId) {
      tx.update(videoRef, {published: null, sharedWorkTypeKeys: [],
        sharedWorkTypeApprovalVersionId: null,
        sharedWorkTypeApprovedBy: null,
        sharedWorkTypeApprovedAt: null, latestStatus:
        video.latestVersionId === versionId ? "withdrawn" : video.latestStatus,
        updatedAt: FieldValue.serverTimestamp()});
    }
    recordVideoEvent(tx, {organizationId, videoId, versionId,
      actorUid: admin.uid, kind: "withdrawn", action: "video.withdrawn",
      details: {reason, previousStatus: version.status}});
    return version;
  });
  await reconcileQuietly(() => reconcileForVideoVersion(organizationId,
    withdrawn, versionId, {cause: "videoWithdrawn", actorUid: admin.uid}),
  {organizationId, videoId, versionId});
  // P1 (D2): confirmations of a withdrawn version go stale.
  await markVideoConfirmationsStaleQuietly({organizationId,
    siteId: withdrawn.siteId, versionId, reason: "videoWithdrawn",
    actorUid: admin.uid});
  return {videoId, versionId, status: "withdrawn"};
});

/**
 * One chunk (base64) of a video file. Access is re-checked on every call;
 * no URL is ever issued. Admin and Safety Officers: any version. Site
 * Managers: published or superseded versions. Foremen and Workers: the
 * CURRENT published version of a video for a site they are assigned to.
 */
export const readVideoChunk = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const videoId = arg(request, "videoId", 128);
  const versionId = arg(request, "versionId", 128);
  const language = requireLanguage((request.data ?? {}).language);
  const offset = (request.data ?? {}).offset ?? 0;
  if (typeof offset !== "number" || !Number.isInteger(offset) || offset < 0) {
    throw new HttpsError("invalid-argument", "offset must be a byte offset.");
  }
  const caller = await loadCaller(request, organizationId);
  const db = getFirestore();
  const p = paths(organizationId);
  const [videoSnap, versionSnap] = await Promise.all([
    db.doc(p.video(videoId)).get(),
    db.doc(p.version(videoId, versionId)).get(),
  ]);
  const video = videoSnap.data();
  const version = versionSnap.data();
  if (!video || !version) throw denied();
  const isCurrentPublished = version.status === "published" &&
    video.published?.versionId === versionId;
  const learnerMayWatch = isCurrentPublished && isLearner(caller) &&
    ((typeof video.siteId === "string" &&
      isCrewAt(caller, video.siteId)) ||
      await learnerHasSharedRequirement(organizationId, caller, video));
  const allowed = caller.isAdmin || isOfficer(caller) ||
    (isManager(caller) && ["published", "superseded"]
      .includes(version.status)) ||
    learnerMayWatch;
  if (!allowed) throw denied();
  const file = version.languages?.[language];
  if (!file) {
    throw new HttpsError("not-found",
      `There is no ${LANGUAGE_NAMES[language]} video for this version.`);
  }
  if (file.sourceType === "youtube") {
    throw precondition("This video is a YouTube link: open it on YouTube.");
  }
  if (offset >= file.sizeBytes) {
    throw new HttpsError("invalid-argument", "offset is past the end.");
  }
  const end = Math.min(offset + VIDEO_CHUNK_BYTES, file.sizeBytes) - 1;
  const [bytes] = await getStorage().bucket().file(file.storagePath)
    .download({start: offset, end});
  return {data: bytes.toString("base64"), offset, length: bytes.length,
    totalSize: file.sizeBytes, sha256: file.sha256,
    contentType: file.contentType, durationSeconds: file.durationSeconds};
});

// ------------------------------------------------------------ learning

/**
 * The person's playback of one version and language (merged across every
 * session), as stored.
 *
 * @param {string} organizationId the organization.
 * @param {string} versionId the version.
 * @param {string} language the language.
 * @param {string} uid the person.
 * @return {FirebaseFirestore.DocumentReference} the playback document.
 */
function playbackRef(organizationId: string, versionId: string,
  language: string, uid: string): FirebaseFirestore.DocumentReference {
  return getFirestore().doc(
    `${paths(organizationId).playback}/${versionId}_${language}_${uid}`);
}

/**
 * Loads a video and version a learner may watch and acknowledge: the
 * version is current and published, and is at a site the person is assigned
 * to or has approved matching work-type coverage for their requirements.
 *
 * @param {string} organizationId the organization.
 * @param {Caller | null} learner the learner (null: checked elsewhere).
 * @param {string} videoId the video.
 * @param {string} versionId the version.
 * @param {string} language the language.
 * @return {Promise<object>} the video, version and file.
 */
async function loadWatchable(organizationId: string, learner: Caller | null,
  videoId: string, versionId: string, language: string):
  Promise<{video: Data; version: Data; file: Data}> {
  const db = getFirestore();
  const p = paths(organizationId);
  const [videoSnap, versionSnap] = await Promise.all([
    db.doc(p.video(videoId)).get(),
    db.doc(p.version(videoId, versionId)).get(),
  ]);
  const video = videoSnap.data();
  const version = versionSnap.data();
  if (!video || !version) {
    throw new HttpsError("not-found", "That video does not exist.");
  }
  if (version.status !== "published" ||
    video.published?.versionId !== versionId) {
    throw precondition("That video version is not the current approved one.");
  }
  if (learner && !((typeof video.siteId === "string" &&
    isCrewAt(learner, video.siteId)) ||
    await learnerHasSharedRequirement(organizationId, learner, video))) {
    throw denied();
  }
  const file = version.languages?.[language];
  if (!file) {
    throw new HttpsError("not-found",
      `There is no ${LANGUAGE_NAMES[language as "en" | "sw"]} video for ` +
        "this version.");
  }
  return {video, version, file};
}

/**
 * Merges new segments into a person's playback document inside [tx].
 *
 * @param {FirebaseFirestore.Transaction} tx the transaction.
 * @param {object} p the playback.
 * @return {Promise<object>} the coverage.
 */
async function mergePlayback(tx: FirebaseFirestore.Transaction, p: {
  organizationId: string;
  videoId: string;
  versionId: string;
  language: string;
  workerUid: string;
  enteredBy: string;
  method: string;
  segments: number[][];
  durationSeconds: number;
  capturedAt: Date | null;
}): Promise<{coverage: number; watched: boolean}> {
  const ref = playbackRef(p.organizationId, p.versionId, p.language,
    p.workerUid);
  const existing = (await tx.get(ref)).data();
  const segments = mergeSegments([...(existing?.segments ?? [])
    .map((s: Data) => [s.start, s.end]), ...p.segments], p.durationSeconds);
  const coverage = coverageOf(segments, p.durationSeconds);
  // UPGRADE PHASE 3 (G5): at most 2 seconds left unplayed.
  const watched = isFullyWatched(segments, p.durationSeconds);
  const data = {
    workerUid: p.workerUid,
    videoId: p.videoId,
    versionId: p.versionId,
    language: p.language,
    durationSeconds: p.durationSeconds,
    // Firestore cannot store nested arrays.
    segments: segments.map(([start, end]) => ({start, end})),
    coverage,
    watched,
    methods: FieldValue.arrayUnion(p.method),
    enteredBy: FieldValue.arrayUnion(p.enteredBy),
    lastCapturedAt: p.capturedAt,
    updates: FieldValue.increment(1),
    updatedAt: FieldValue.serverTimestamp(),
  };
  if (existing) {
    tx.update(ref, data);
  } else {
    tx.create(ref, {...data, firstAt: FieldValue.serverTimestamp()});
  }
  return {coverage, watched};
}

/**
 * A Foreman or Worker records which parts of the current approved video
 * they played themselves (merged with earlier sessions). Safe to resend.
 */
export const recordVideoPlayback = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const videoId = arg(request, "videoId", 128);
  const versionId = arg(request, "versionId", 128);
  const language = requireLanguage((request.data ?? {}).language);
  const capturedAt = capturedMoment((request.data ?? {}).capturedAt,
    "capturedAt", MAX_CAPTURE_AGE_MS);
  const caller = await loadCaller(request, organizationId);
  if (!isLearner(caller)) throw denied();
  const {file} = await loadWatchable(organizationId, caller, videoId,
    versionId, language);
  // A YouTube link plays outside JVA Safety, so nothing can be measured:
  // the only playback evidence is the person's own explicit declaration
  // that they watched all of it, recorded as such ("declaredExternal").
  const external = file.sourceType === "youtube";
  if (external && (request.data ?? {}).declaredFullyWatched !== true) {
    throw new HttpsError("invalid-argument",
      "For a YouTube video, confirm that you watched all of it.");
  }
  const segments = external ? [[0, file.durationSeconds]] :
    mergeSegments((request.data ?? {}).segments, file.durationSeconds);
  const result = await getFirestore().runTransaction((tx) => mergePlayback(tx,
    {organizationId, videoId, versionId, language, workerUid: caller.uid,
      enteredBy: caller.uid, method: external ? "declaredExternal" : "self",
      segments, durationSeconds: file.durationSeconds, capturedAt}));
  return {videoId, versionId, language, ...result};
});

/** The video an acknowledgement is for. */
interface VideoSubject {
  videoId: string;
  versionId: string;
  language: "en" | "sw";
}

/**
 * Validates a VIDEO subject. An in-person briefing is never acknowledged
 * through the video route — it has its own callables and record.
 *
 * @param {unknown} raw the value.
 * @return {VideoSubject} the subject.
 */
function requireVideoSubject(raw: unknown): VideoSubject {
  const s = (raw ?? {}) as Record<string, unknown>;
  if (s.kind !== undefined && s.kind !== "video") {
    throw new HttpsError("invalid-argument",
      "Only a video is acknowledged here; an in-person briefing is " +
        "acknowledged separately (acknowledgeAlternativeBriefing).");
  }
  return {
    videoId: requiredString(s.videoId, "subject.videoId", 128),
    versionId: requiredString(s.versionId, "subject.versionId", 128),
    language: requireLanguage(s.language),
  };
}

/**
 * The self-acknowledgement device: own phone or a shared site device the
 * person signed in to.
 *
 * @param {unknown} raw the value.
 * @return {string} the method.
 */
function requireSelfMethod(raw: unknown): "ownDevice" | "sharedDevice" {
  if (raw === "sharedDevice") return "sharedDevice";
  if (raw === undefined || raw === "ownDevice") return "ownDevice";
  throw new HttpsError("invalid-argument",
    "method must be ownDevice or sharedDevice.");
}

/**
 * FOREMAN-ASSISTED confirmation: the caller is an active Foreman, the
 * worker is someone else on one of the Foreman's sites, and the worker
 * confirms with their own 4-digit PIN (`workerPin`), or, from an app made
 * before PINs, with THEIR ID token from a sign-in made in the last 10
 * minutes (`workerIdToken`; verified here, revocation checked).
 *
 * @param {CallableRequest} request the request.
 * @param {string} organizationId the organization.
 * @return {Promise<object>} the Foreman, the worker, and when and how the
 *     worker confirmed.
 */
async function requireWorkerConfirmation(
  request: CallableRequest,
  organizationId: string
): Promise<{foreman: Caller; worker: Caller; confirmedAt: Date;
  confirmedWith: "pin" | "password"}> {
  const workerUid = arg(request, "workerUid", 128);
  const workerPin = (request.data ?? {}).workerPin;
  const workerIdToken = workerPin === undefined ?
    arg(request, "workerIdToken", 8192) : null;
  const foreman = await loadCaller(request, organizationId);
  if (!isActiveMembership(foreman.membership) ||
    foreman.membership?.role !== "foreman") {
    throw denied();
  }
  if (workerUid === foreman.uid) {
    throw new HttpsError("invalid-argument",
      "Acknowledge your own learning on your own account.");
  }
  const db = getFirestore();
  const [workerProfile, workerMembership] = await Promise.all([
    db.doc(`users/${workerUid}`).get(),
    db.doc(`users/${workerUid}/memberships/${organizationId}`).get(),
  ]);
  const worker: Caller = {uid: workerUid, profile: workerProfile.data(),
    membership: workerMembership.data(), isAdmin: false};
  if (workerProfile.data()?.accountStatus !== "active" || !isLearner(worker)) {
    throw denied();
  }
  const workerSites: string[] = worker.membership?.siteIds ?? [];
  const foremanSites: string[] = foreman.membership?.siteIds ?? [];
  if (!workerSites.some((s) => foremanSites.includes(s))) throw denied();
  if (workerIdToken === null) {
    await confirmWorkerPin(workerUid, workerPin);
    return {foreman, worker, confirmedAt: new Date(), confirmedWith: "pin"};
  }
  let decoded;
  try {
    decoded = await getAuth().verifyIdToken(workerIdToken, true);
  } catch {
    throw new HttpsError("unauthenticated",
      "The worker's sign-in could not be confirmed. Ask them to sign in " +
        "again.");
  }
  const ageSeconds = Math.floor(Date.now() / 1000) - (decoded.auth_time ?? 0);
  if (decoded.uid !== workerUid ||
    ageSeconds > ASSISTED_CONFIRMATION_MAX_AGE_SECONDS) {
    throw new HttpsError("unauthenticated",
      "The worker must sign in themselves, just now, to confirm.");
  }
  return {foreman, worker, confirmedWith: "password",
    confirmedAt: new Date((decoded.auth_time ?? 0) * 1000)};
}

/**
 * Writes the person's OWN acknowledgement of a VIDEO (create-only; returns
 * the existing one when already recorded, so an offline resend is
 * harmless), then settles their briefing requirements.
 *
 * @param {object} p the acknowledgement.
 * @return {Promise<object>} the result.
 */
async function writeVideoAcknowledgement(p: {
  organizationId: string;
  worker: Caller;
  subject: VideoSubject;
  answers: Record<string, true>;
  question: string | null;
  method: "ownDevice" | "sharedDevice" | "assisted";
  enteredBy: string;
  credentialConfirmedAt: Date | null;
  confirmedWith?: "pin" | "password";
  capturedAt: Date | null;
  clientRequestId: string | null;
  assistedSegments?: number[][];
}): Promise<Record<string, unknown>> {
  const db = getFirestore();
  const pa = paths(p.organizationId);
  const workerUid = p.worker.uid;
  const loaded = await loadWatchable(p.organizationId, p.worker,
    p.subject.videoId, p.subject.versionId, p.subject.language);
  const siteId = loaded.video.siteId;
  const ackId = `video_${p.subject.versionId}_${workerUid}`;
  const subjectRecord = {kind: "video", videoId: p.subject.videoId,
    versionId: p.subject.versionId,
    versionNumber: loaded.version.versionNumber,
    language: p.subject.language,
    activityItemIds: loaded.version.activityItemIds,
    sharedWorkTypeKeys: sharedWorkTypesApprovedForCurrentVersion(
      loaded.video),
    fileSha256: loaded.file.sha256 ?? null,
    sourceType: loaded.file.sourceType ?? "upload",
    url: loaded.file.url ?? null};
  const ackRef = db.doc(`${pa.acks}/${ackId}`);
  const outcome = await db.runTransaction(async (tx) => {
    const existing = await tx.get(ackRef);
    if (existing.exists) return {alreadyRecorded: true, coverage: null};
    let coverage: number;
    let fullyWatched: boolean;
    if (p.assistedSegments) {
      const merged = await mergePlayback(tx, {
        organizationId: p.organizationId, videoId: p.subject.videoId,
        versionId: p.subject.versionId, language: p.subject.language,
        workerUid, enteredBy: p.enteredBy, method: "assisted",
        segments: p.assistedSegments,
        durationSeconds: loaded.file.durationSeconds,
        capturedAt: p.capturedAt});
      coverage = merged.coverage;
      fullyWatched = merged.watched;
    } else {
      const playback = (await tx.get(playbackRef(p.organizationId,
        p.subject.versionId, p.subject.language, workerUid))).data();
      coverage = playback?.coverage ?? 0;
      const played: number[][] = Array.isArray(playback?.segments) ?
        playback.segments.map((s: Data) => [Number(s.start), Number(s.end)]) :
        [];
      fullyWatched = isFullyWatched(played,
        Number(loaded.file.durationSeconds));
    }
    // UPGRADE PHASE 3 (G5, P3-8): at most 2 seconds may be left unplayed.
    if (!fullyWatched) {
      throw precondition("Watch the whole video before acknowledging it.");
    }
    tx.create(ackRef, {
      organizationId: p.organizationId,
      siteId,
      workerUid,
      declaredBy: workerUid,
      enteredBy: p.enteredBy,
      method: p.method,
      credentialConfirmedAt: p.credentialConfirmedAt,
      confirmedWith: p.confirmedWith ?? null,
      subject: subjectRecord,
      coverage,
      statementVersion: ACK_STATEMENT_VERSION,
      statements: ACK_STATEMENTS,
      answers: p.answers,
      question: p.question,
      capturedAt: p.capturedAt,
      clientRequestId: p.clientRequestId,
      receivedAt: FieldValue.serverTimestamp(),
    });
    tx.set(db.collection("audit_logs").doc(), {
      organizationId: p.organizationId,
      actorUid: p.enteredBy,
      action: "learning.videoAcknowledged",
      targetCollection: "learning_acknowledgements",
      targetDocId: ackId,
      metadata: {workerUid, method: p.method},
      createdAt: FieldValue.serverTimestamp(),
    });
    if (p.question) {
      tx.create(db.collection(pa.concerns).doc(), {
        organizationId: p.organizationId, siteId, raisedBy: workerUid,
        enteredBy: p.enteredBy, kind: "question", subject: subjectRecord,
        text: p.question, status: "open",
        createdAt: FieldValue.serverTimestamp()});
    }
    return {alreadyRecorded: false, coverage};
  });
  await reconcileQuietly(() => reconcileForWorker(p.organizationId,
    workerUid, {cause: "acknowledged", actorUid: p.enteredBy}),
  {organizationId: p.organizationId, workerUid});
  return {acknowledgementId: ackId, ...outcome};
}

/**
 * A Foreman or Worker acknowledges, FOR THEMSELVES, an approved VIDEO they
 * have played (all but 2 s, G5) — on their own phone or a shared site
 * device they signed in to. All four statements must be confirmed.
 * Resending (e.g. from the offline outbox) returns the existing
 * acknowledgement.
 */
export const acknowledgeLearning = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const data = request.data ?? {};
  const subject = requireVideoSubject(data.subject);
  const answers = requireConfirmedStatements(data.answers, ACK_STATEMENTS);
  const question = optionalText(data.question, "question", 1000);
  const method = requireSelfMethod(data.method);
  const capturedAt = capturedMoment(data.capturedAt, "capturedAt",
    MAX_CAPTURE_AGE_MS);
  const clientRequestId = optionalText(data.clientRequestId,
    "clientRequestId", 128);
  const caller = await loadCaller(request, organizationId);
  if (!isLearner(caller)) throw denied();
  return writeVideoAcknowledgement({organizationId, worker: caller, subject,
    answers, question, method, enteredBy: caller.uid,
    credentialConfirmedAt: null, capturedAt, clientRequestId});
});

/**
 * FOREMAN-ASSISTED video acknowledgement, for a worker without a phone:
 * the Foreman (of a site the worker is assigned to) played the video and
 * the WORKER confirms on the Foreman's device with their OWN PIN
 * ([requireWorkerConfirmation]). The acknowledgement is the
 * worker's (`declaredBy`), entered by the Foreman (`enteredBy`). Online only.
 */
export const recordAssistedLearning = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const data = request.data ?? {};
  const subject = requireVideoSubject(data.subject);
  const answers = requireConfirmedStatements(data.answers, ACK_STATEMENTS);
  const question = optionalText(data.question, "question", 1000);
  const capturedAt = capturedMoment(data.capturedAt, "capturedAt",
    60 * 60 * 1000);
  const {foreman, worker, confirmedAt, confirmedWith} =
    await requireWorkerConfirmation(request, organizationId);
  const {file} = await loadWatchable(organizationId, worker,
    subject.videoId, subject.versionId, subject.language);
  return writeVideoAcknowledgement({organizationId, worker, subject, answers,
    question, method: "assisted", enteredBy: foreman.uid,
    credentialConfirmedAt: confirmedAt, confirmedWith, capturedAt,
    clientRequestId: null,
    assistedSegments: mergeSegments(data.segments, file.durationSeconds)});
});

/**
 * Alternative activity-specific briefing — the existing decision that a
 * Foreman may brief in person someone who has not completed the required
 * lesson (the lesson stays due). A Foreman assigned to the site, or a
 * Safety Officer, records that they briefed the listed people in person on
 * the activity's APPROVED hazards and controls, which are snapshotted from
 * the site's current baseline. Refused when that content is not complete
 * and approved (unverified, or blocked by an outstanding plan gap) or has
 * no hazards. Only people with this activity's briefing requirement
 * outstanding under the current baseline; never the deliverer themself.
 *
 * It is NOT video learning: nothing is played, no video is marked watched,
 * and it is acknowledged through its own route
 * ([acknowledgeAlternativeBriefing]). It meets ONLY that briefing
 * requirement — every other block on the work (Stop Work, plan gaps,
 * scheduling, other activities' briefings) is unaffected.
 */
export const recordAlternativeBriefing = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const siteId = arg(request, "siteId");
  const activityItemId = arg(request, "activityItemId", 128);
  const data = request.data ?? {};
  const note = optionalText(data.note, "note", 1000);
  const deliveredAt = capturedMoment(data.deliveredAt, "deliveredAt",
    7 * 24 * 60 * 60 * 1000);
  if (!deliveredAt) {
    throw new HttpsError("invalid-argument", "deliveredAt is required.");
  }
  const raw = data.workerUids;
  if (!Array.isArray(raw) || raw.length < 1 || raw.length > 100 ||
    !raw.every((u) => typeof u === "string" && u.trim())) {
    throw new HttpsError("invalid-argument",
      "workerUids must list 1 to 100 people.");
  }
  const workerUids = Array.from(new Set(raw as string[]));
  const caller = await loadCaller(request, organizationId);
  const deliverer = isOfficer(caller) ? "safetyOfficer" :
    isCrewAt(caller, siteId, ["foreman"]) ? "foreman" : null;
  if (!deliverer) throw denied();
  if (workerUids.includes(caller.uid)) {
    throw new HttpsError("invalid-argument",
      "You cannot brief yourself; another Foreman or a Safety Officer must.");
  }
  // The same completeness checks as a video brief: approved content only.
  const {baseline, briefs, hashes} = await prepareBrief(organizationId,
    siteId, [activityItemId]);
  const brief = briefs[0];
  const db = getFirestore();
  const requirements = await db.getAll(...workerUids.map((u) => db.doc(
    `${paths(organizationId).requirements}/` +
    `${baseline.versionId}_${activityItemId}_${u}`)));
  if (requirements.some((r) => r.data()?.status !== "required")) {
    throw precondition("Everyone briefed must have this activity's " +
      "briefing outstanding under the current baseline.");
  }
  const videos = (await db.collection(paths(organizationId).videos)
    .get()).docs
    .map((d) => ({id: d.id, ...d.data()}));
  const video = publishedVideoFor(videos, baseline.versionId, activityItemId,
    brief.workTypeKeys, siteId);
  const ref = db.collection(paths(organizationId).briefings).doc();
  const batch = db.batch();
  batch.create(ref, {
    organizationId,
    siteId,
    planId: baseline.planId,
    baselineVersionId: baseline.versionId,
    activityItemId,
    activityName: brief.name,
    content: brief,
    contentHash: hashes[activityItemId],
    // Why it was given: no approved video yet, or a video exists that
    // these people have not watched (it stays due).
    reason: video ? "videoNotWatched" : "noApprovedVideo",
    videoAtTheTime: video ? {videoId: video.videoId,
      versionId: video.versionId} : null,
    method: "inPerson",
    workerUids,
    acknowledgedBy: [],
    deliveredBy: caller.uid,
    deliveredByRole: deliverer,
    deliveredAt,
    note,
    recordedAt: FieldValue.serverTimestamp(),
  });
  batch.set(db.collection("audit_logs").doc(), {
    organizationId,
    actorUid: caller.uid,
    action: "learning.alternativeBriefingRecorded",
    targetCollection: "alternative_briefings",
    targetDocId: ref.id,
    metadata: {siteId, activityItemId, baselineVersionId: baseline.versionId,
      workerUids, deliveredByRole: deliverer},
    createdAt: FieldValue.serverTimestamp(),
  });
  await batch.commit();
  return {briefingId: ref.id, awaitingAcknowledgement: workerUids};
});

/**
 * Writes a person's OWN acknowledgement of an in-person briefing, at
 * `alternative_briefings/{id}/acknowledgements/{uid}` (create-only;
 * returns the existing one when already recorded), then settles their
 * requirements. Separate from video acknowledgements and playback.
 *
 * @param {object} p the acknowledgement.
 * @return {Promise<object>} the result.
 */
async function writeBriefingAcknowledgement(p: {
  organizationId: string;
  briefingId: string;
  worker: Caller;
  answers: Record<string, true>;
  question: string | null;
  method: "ownDevice" | "sharedDevice" | "assisted";
  enteredBy: string;
  foremanSiteIds: string[] | null;
  credentialConfirmedAt: Date | null;
  confirmedWith?: "pin" | "password";
  capturedAt: Date | null;
  clientRequestId: string | null;
}): Promise<Record<string, unknown>> {
  const db = getFirestore();
  const pa = paths(p.organizationId);
  const workerUid = p.worker.uid;
  const briefingRef = db.doc(`${pa.briefings}/${p.briefingId}`);
  const ackRef = briefingRef.collection("acknowledgements").doc(workerUid);
  const outcome = await db.runTransaction(async (tx) => {
    const briefing = (await tx.get(briefingRef)).data();
    if (!briefing || !(briefing.workerUids ?? []).includes(workerUid)) {
      throw new HttpsError("not-found", "That briefing does not exist.");
    }
    if (!isCrewAt(p.worker, briefing.siteId)) throw denied();
    if (p.foremanSiteIds && !p.foremanSiteIds.includes(briefing.siteId)) {
      throw denied();
    }
    if ((await tx.get(ackRef)).exists) {
      return {alreadyRecorded: true};
    }
    tx.create(ackRef, {
      organizationId: p.organizationId,
      siteId: briefing.siteId,
      briefingId: p.briefingId,
      baselineVersionId: briefing.baselineVersionId,
      activityItemId: briefing.activityItemId,
      deliveredBy: briefing.deliveredBy,
      workerUid,
      declaredBy: workerUid,
      enteredBy: p.enteredBy,
      method: p.method,
      credentialConfirmedAt: p.credentialConfirmedAt,
      confirmedWith: p.confirmedWith ?? null,
      statementVersion: BRIEFING_ACK_STATEMENT_VERSION,
      statements: BRIEFING_ACK_STATEMENTS,
      answers: p.answers,
      question: p.question,
      capturedAt: p.capturedAt,
      clientRequestId: p.clientRequestId,
      receivedAt: FieldValue.serverTimestamp(),
    });
    tx.update(briefingRef, {
      acknowledgedBy: FieldValue.arrayUnion(workerUid),
      updatedAt: FieldValue.serverTimestamp()});
    tx.set(db.collection("audit_logs").doc(), {
      organizationId: p.organizationId,
      actorUid: p.enteredBy,
      action: "learning.alternativeBriefingAcknowledged",
      targetCollection: "alternative_briefings",
      targetDocId: p.briefingId,
      metadata: {workerUid, method: p.method},
      createdAt: FieldValue.serverTimestamp(),
    });
    if (p.question) {
      tx.create(db.collection(pa.concerns).doc(), {
        organizationId: p.organizationId, siteId: briefing.siteId,
        raisedBy: workerUid, enteredBy: p.enteredBy, kind: "question",
        subject: {kind: "alternativeBriefing", briefingId: p.briefingId,
          activityName: briefing.activityName},
        text: p.question, status: "open",
        createdAt: FieldValue.serverTimestamp()});
    }
    return {alreadyRecorded: false};
  });
  await reconcileQuietly(() => reconcileForWorker(p.organizationId,
    workerUid, {cause: "briefingAcknowledged", actorUid: p.enteredBy}),
  {organizationId: p.organizationId, workerUid});
  return {acknowledgementId: `${p.briefingId}/${workerUid}`, ...outcome};
}

/**
 * A Foreman or Worker acknowledges, FOR THEMSELVES, an in-person briefing
 * they received — four briefing statements, all confirmed — on their own
 * phone or a shared site device they signed in to. Resending returns the
 * existing acknowledgement.
 */
export const acknowledgeAlternativeBriefing = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const briefingId = arg(request, "briefingId", 128);
  const data = request.data ?? {};
  const answers = requireConfirmedStatements(data.answers,
    BRIEFING_ACK_STATEMENTS);
  const question = optionalText(data.question, "question", 1000);
  const method = requireSelfMethod(data.method);
  const capturedAt = capturedMoment(data.capturedAt, "capturedAt",
    MAX_CAPTURE_AGE_MS);
  const clientRequestId = optionalText(data.clientRequestId,
    "clientRequestId", 128);
  const caller = await loadCaller(request, organizationId);
  if (!isLearner(caller)) throw denied();
  return writeBriefingAcknowledgement({organizationId, briefingId,
    worker: caller, answers, question, method, enteredBy: caller.uid,
    foremanSiteIds: null, credentialConfirmedAt: null, capturedAt,
    clientRequestId});
});

/**
 * FOREMAN-ASSISTED acknowledgement of an in-person briefing: the worker
 * confirms on the Foreman's device with their OWN PIN
 * ([requireWorkerConfirmation]). Online only.
 */
export const recordAssistedBriefingAcknowledgement = onCall(
  async (request) => {
    const organizationId = arg(request, "organizationId");
    const briefingId = arg(request, "briefingId", 128);
    const data = request.data ?? {};
    const answers = requireConfirmedStatements(data.answers,
      BRIEFING_ACK_STATEMENTS);
    const question = optionalText(data.question, "question", 1000);
    const capturedAt = capturedMoment(data.capturedAt, "capturedAt",
      60 * 60 * 1000);
    const {foreman, worker, confirmedAt, confirmedWith} =
      await requireWorkerConfirmation(request, organizationId);
    return writeBriefingAcknowledgement({organizationId, briefingId, worker,
      answers, question, method: "assisted", enteredBy: foreman.uid,
      foremanSiteIds: foreman.membership?.siteIds ?? [],
      credentialConfirmedAt: confirmedAt, confirmedWith, capturedAt,
      clientRequestId: null});
  });

/**
 * A Foreman or Worker: their briefing requirements, each with the
 * approved video that meets it (or alternative briefings awaiting their
 * acknowledgement), their playback, and their own concerns. Settles their
 * requirements first.
 */
export const getMyBriefings = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const caller = await loadCaller(request, organizationId);
  if (!isLearner(caller)) throw denied();
  await reconcileQuietly(() => reconcileForWorker(organizationId, caller.uid,
    {cause: "viewed", actorUid: caller.uid}), {organizationId});
  const db = getFirestore();
  const p = paths(organizationId);
  const [requirements, briefings, playback, concerns] = await Promise.all([
    db.collection(p.requirements).where("workerUid", "==", caller.uid).get(),
    db.collection(p.briefings)
      .where("workerUids", "array-contains", caller.uid).get(),
    db.collection(p.playback).where("workerUid", "==", caller.uid).get(),
    db.collection(p.concerns).where("raisedBy", "==", caller.uid).get(),
  ]);
  return {
    briefings: await describeRequirements(organizationId,
      requirements.docs, briefings.docs, playback.docs),
    concerns: concerns.docs.map((d) => concernView(d.id, d.data())),
  };
});

/**
 * Describes requirements for a learner or a crew view.
 *
 * @param {string} organizationId the organization.
 * @param {FirebaseFirestore.QueryDocumentSnapshot[]} requirements them.
 * @param {FirebaseFirestore.QueryDocumentSnapshot[]} briefings alternative
 * briefings to consider.
 * @param {FirebaseFirestore.QueryDocumentSnapshot[]} playback playback.
 * @return {Promise<object[]>} the descriptions.
 */
export async function describeRequirements(
  organizationId: string,
  requirements: FirebaseFirestore.QueryDocumentSnapshot[],
  briefings: FirebaseFirestore.QueryDocumentSnapshot[],
  playback: FirebaseFirestore.QueryDocumentSnapshot[]
): Promise<Record<string, unknown>[]> {
  const db = getFirestore();
  const sites = new Map<string, Data | undefined>();
  const videosBySite = new Map<string, Data[]>();
  const activityNames = new Map<string, string>();
  const workTypesByRequirement = new Map<string, string[]>();
  const organizationVideos = (await db.collection(paths(organizationId)
    .videos).get()).docs.map((d) => ({id: d.id, ...d.data()}));
  // R4 completion: who is still assigned (R3 schedule, current and next
  // week) — to tell outstanding learning from reassigned learning.
  const assigned = new Set<string>();
  for (const r of requirements) {
    const siteId = r.data().siteId;
    if (!sites.has(siteId)) {
      const site = (await db.doc(
        `organizations/${organizationId}/sites/${siteId}`).get()).data();
      sites.set(siteId, site);
      videosBySite.set(siteId, organizationVideos);
      const {entries} = await upcomingEntries(organizationId, siteId, site);
      assignmentKeys(entries).forEach((k) => assigned.add(k));
    }
    const key = `${r.data().planId}/${r.data().baselineVersionId}/` +
      r.data().activityItemId;
    if (!activityNames.has(key)) {
      const item = (await db.doc(`organizations/${organizationId}/` +
        `safety_plans/${r.data().planId}/versions/` +
        `${r.data().baselineVersionId}/items/${r.data().activityItemId}`)
        .get()).data();
      activityNames.set(key, item?.fields?.name ?? "");
    }
    workTypesByRequirement.set(r.id,
      await requirementWorkTypeKeys(organizationId, r.data()));
  }
  return requirements.map((d) => {
    const r = d.data();
    const site = sites.get(r.siteId);
    const video = publishedVideoFor(videosBySite.get(r.siteId) ?? [],
      r.baselineVersionId, r.activityItemId,
      workTypesByRequirement.get(d.id) ?? [], r.siteId);
    const videoDoc = video ? (videosBySite.get(r.siteId) ?? [])
      .find((v) => v.id === video.videoId) : undefined;
    const watched = video ? Object.fromEntries(playback
      .filter((pb) => pb.data().versionId === video.versionId &&
        pb.data().workerUid === r.workerUid)
      .map((pb) => [pb.data().language, pb.data().coverage])) : {};
    const awaiting = briefings
      .filter((b) => b.data().baselineVersionId === r.baselineVersionId &&
        b.data().activityItemId === r.activityItemId &&
        (b.data().workerUids ?? []).includes(r.workerUid) &&
        !(b.data().acknowledgedBy ?? []).includes(r.workerUid))
      .map((b) => ({briefingId: b.id, deliveredBy: b.data().deliveredBy,
        deliveredAt: b.data().deliveredAt instanceof Timestamp ?
          b.data().deliveredAt.toDate().toISOString() : null,
        content: b.data().content}));
    const current = site?.activeBaseline?.versionId === r.baselineVersionId;
    const state = learningState({status: r.status,
      onCurrentBaseline: current,
      assigned: assigned.has(assignmentKey(r.baselineVersionId,
        r.activityItemId, r.workerUid))});
    return {
      requirementId: d.id,
      learningState: state,
      workerUid: r.workerUid,
      siteId: r.siteId,
      siteName: site?.name ?? "",
      baselineVersionId: r.baselineVersionId,
      onCurrentBaseline: current,
      activityItemId: r.activityItemId,
      activityName: activityNames.get(`${r.planId}/${r.baselineVersionId}/` +
        r.activityItemId) ?? "",
      workTypeKeys: workTypesByRequirement.get(d.id) ?? [],
      reason: r.reason,
      status: r.status,
      satisfiedBy: r.satisfiedBy ?? null,
      videoWatched: r.videoWatched ?? false,
      videoFollowUp: r.videoFollowUp ?? null,
      video: video ? {
        videoId: video.videoId,
        versionId: video.versionId,
        versionNumber: video.versionNumber,
        title: videoDoc?.title ?? "",
        languages: video.languages ?? {},
        coverage: watched,
      } : null,
      // The existing decision: anyone who has not completed the video may
      // be briefed in person on the activity (the video stays due).
      alternativeBriefingAllowed: state === "outstanding",
      alternativeBriefingsAwaitingAcknowledgement: awaiting,
    };
  });
}

/**
 * A Foreman of the site, a Site Manager or a Safety Officer: the site's
 * briefing requirements, who still needs which briefing, and whether an
 * approved video or an alternative briefing is the way to meet each.
 */
export const getCrewBriefings = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const siteId = arg(request, "siteId");
  const caller = await loadCaller(request, organizationId);
  if (!(isOfficer(caller) || isManager(caller) ||
    isCrewAt(caller, siteId, ["foreman"]))) {
    throw denied();
  }
  const db = getFirestore();
  const p = paths(organizationId);
  const [requirements, briefings] = await Promise.all([
    db.collection(p.requirements).where("siteId", "==", siteId).get(),
    db.collection(p.briefings).where("siteId", "==", siteId).get(),
  ]);
  const people = new Set<string>();
  requirements.docs.forEach((d) => people.add(d.data().workerUid));
  briefings.docs.forEach((d) => people.add(d.data().deliveredBy));
  return {
    siteId,
    canRecordAlternative: isOfficer(caller) ||
      isCrewAt(caller, siteId, ["foreman"]),
    canAssist: isCrewAt(caller, siteId, ["foreman"]),
    names: await namesOf(people),
    briefings: await describeRequirements(organizationId,
      requirements.docs, briefings.docs, []),
  };
});

// ------------------------------------------------------------ concerns

/**
 * The caller-facing view of a concern.
 *
 * @param {string} id the concern id.
 * @param {Data} c the concern.
 * @return {object} the view.
 */
function concernView(id: string, c: Data) {
  return {
    concernId: id,
    siteId: c.siteId,
    kind: c.kind,
    requestedLanguage: c.requestedLanguage ?? null,
    subject: c.subject,
    text: c.text,
    status: c.status,
    raisedBy: c.raisedBy,
    response: c.response ?? null,
    respondedBy: c.respondedBy ?? null,
    createdAt: iso(c.createdAt),
    respondedAt: iso(c.respondedAt),
  };
}

/** What a concern is about. */
const CONCERN_KINDS = ["concern", "languageUnavailable"] as const;

/**
 * A Foreman or Worker raises a concern about a video or an in-person
 * briefing — e.g. they cannot confirm they understood it, or the approved
 * video is not in a language they understand (`languageUnavailable`, with
 * the `requestedLanguage` the version lacks). It never satisfies anything;
 * the Safety Officer reviews it, and the person can be briefed in person.
 */
export const raiseLearningConcern = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const data = request.data ?? {};
  const kind = data.kind ?? "concern";
  if (!(CONCERN_KINDS as readonly unknown[]).includes(kind)) {
    throw new HttpsError("invalid-argument",
      "kind must be one of: " + CONCERN_KINDS.join(", "));
  }
  const subject = (data.subject ?? {}) as Record<string, unknown>;
  const caller = await loadCaller(request, organizationId);
  if (!isLearner(caller)) throw denied();
  const db = getFirestore();
  let siteId: string;
  let subjectRecord: Record<string, unknown>;
  let requestedLanguage: string | null = null;
  let text: string;
  if (subject.kind === "alternativeBriefing") {
    if (kind !== "concern") {
      throw new HttpsError("invalid-argument",
        "A language request is about a video.");
    }
    const briefingId = requiredString(subject.briefingId,
      "subject.briefingId", 128);
    const briefing = (await db.doc(`${paths(organizationId).briefings}/` +
      briefingId).get()).data();
    if (!briefing || !(briefing.workerUids ?? []).includes(caller.uid)) {
      throw new HttpsError("not-found", "That briefing does not exist.");
    }
    siteId = briefing.siteId;
    subjectRecord = {kind: "alternativeBriefing", briefingId,
      activityName: briefing.activityName};
    text = arg(request, "text", 1000);
  } else {
    const video = requireVideoSubject(subject);
    const [videoSnap, versionSnap] = await Promise.all([
      db.doc(paths(organizationId).video(video.videoId)).get(),
      db.doc(paths(organizationId).version(video.videoId, video.versionId))
        .get(),
    ]);
    if (!videoSnap.exists || !versionSnap.exists) {
      throw new HttpsError("not-found", "That video does not exist.");
    }
    siteId = videoSnap.data()?.siteId;
    subjectRecord = {kind: "video", videoId: video.videoId,
      versionId: video.versionId, language: video.language,
      title: videoSnap.data()?.title ?? ""};
    if (kind === "languageUnavailable") {
      requestedLanguage = requireLanguage(data.requestedLanguage);
      if (versionSnap.data()?.languages?.[requestedLanguage]) {
        throw new HttpsError("invalid-argument",
          `This video is already available in ${
            LANGUAGE_NAMES[requestedLanguage as "en" | "sw"]}.`);
      }
      text = optionalText(data.text, "text", 1000) ??
        `I need this video in ${
          LANGUAGE_NAMES[requestedLanguage as "en" | "sw"]}.`;
    } else {
      text = arg(request, "text", 1000);
    }
  }
  if (!isCrewAt(caller, siteId)) throw denied();
  const ref = db.collection(paths(organizationId).concerns).doc();
  await ref.create({organizationId, siteId, raisedBy: caller.uid,
    enteredBy: caller.uid, kind, requestedLanguage, subject: subjectRecord,
    text, status: "open", createdAt: FieldValue.serverTimestamp()});
  return {concernId: ref.id};
});

/**
 * Learning questions and concerns — operational records about workers.
 * Safety Officers and Site Managers see all; a Foreman sees those at their
 * sites. The system-only Admin has NO access (it reads no worker learning
 * evidence or operational concern).
 */
export const listLearningConcerns = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const caller = await loadCaller(request, organizationId);
  if (caller.isAdmin) throw denied();
  const foremanSites: string[] =
    isActiveMembership(caller.membership) &&
    caller.membership?.role === "foreman" ?
      caller.membership?.siteIds ?? [] : [];
  const all = isOfficer(caller) || isManager(caller);
  if (!all && foremanSites.length === 0) throw denied();
  const snapshot = await getFirestore()
    .collection(paths(organizationId).concerns).get();
  const concerns = snapshot.docs
    .filter((d) => all || foremanSites.includes(d.data().siteId))
    .map((d) => concernView(d.id, d.data()))
    .sort((a, b) => (b.createdAt ?? "").localeCompare(a.createdAt ?? ""));
  return {
    canRespond: isOfficer(caller),
    names: await namesOf(concerns.flatMap((c) =>
      [c.raisedBy, c.respondedBy ?? ""])),
    concerns,
  };
});

/**
 * A Safety Officer reviews, answers and closes a concern. Nobody else —
 * not the Admin, who has no access to worker concerns.
 */
export const respondToLearningConcern = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const concernId = arg(request, "concernId", 128);
  const response = arg(request, "response", 1000);
  const caller = await loadCaller(request, organizationId);
  if (caller.isAdmin || !isOfficer(caller)) throw denied();
  const db = getFirestore();
  const ref = db.doc(`${paths(organizationId).concerns}/${concernId}`);
  await db.runTransaction(async (tx) => {
    const concern = (await tx.get(ref)).data();
    if (!concern) {
      throw new HttpsError("not-found", "That concern does not exist.");
    }
    if (concern.status !== "open") throw precondition("It is already closed.");
    tx.update(ref, {status: "answered", response, respondedBy: caller.uid,
      respondedAt: FieldValue.serverTimestamp()});
    tx.set(db.collection("audit_logs").doc(), {
      organizationId, actorUid: caller.uid,
      action: "learning.concernAnswered",
      targetCollection: "learning_concerns", targetDocId: concernId,
      metadata: {}, createdAt: FieldValue.serverTimestamp()});
  });
  return {concernId, status: "answered"};
});
