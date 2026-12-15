/**
 * R4 — pure rules for safety learning videos (no Firestore, no Storage).
 * See `video_callable.ts` for the workflow and `briefing_satisfaction.ts`
 * for how evidence settles R3 briefing requirements.
 */

import {createHash} from "crypto";
import {HttpsError} from "firebase-functions/v2/https";
import {BaselineItem} from "./schedule_model";
import {activityWorkTypeKeys, sharesWorkType} from "./activity_work_types";

/** The languages a video version may carry: English and Kiswahili. */
export const VIDEO_LANGUAGES = ["en", "sw"] as const;
export type VideoLanguage = (typeof VIDEO_LANGUAGES)[number];
export const LANGUAGE_NAMES: Record<VideoLanguage, string> = {
  en: "English",
  sw: "Kiswahili",
};

/** Accepted video files. */
export const VIDEO_CONTENT_TYPES: Record<string, {extension: string}> = {
  "video/mp4": {extension: "mp4"},
  "video/webm": {extension: "webm"},
};

/** The largest chunk per upload/read call (raw bytes, before base64). */
export const VIDEO_CHUNK_BYTES = 2 * 1024 * 1024;
/** The largest video file accepted — lessons are short. */
export const MAX_VIDEO_BYTES = 100 * 1024 * 1024;
/** Declared playing time, in seconds: 10 s to 30 min. */
export const MIN_DURATION_SECONDS = 10;
export const MAX_DURATION_SECONDS = 30 * 60;

/**
 * UPGRADE PHASE 3 (G5, P3-8): a video counts as watched only when at most
 * this many seconds of it were left unplayed — the same rule in the app
 * and on the server. It is checked only when someone acknowledges, so an
 * acknowledgement already recorded under the earlier 90 % rule stays valid.
 */
export const MAX_UNPLAYED_SECONDS = 2;

/**
 * A video version's lifecycle. `draft → inReview → approved → published
 * → superseded`; `inReview → rejected`; `published → withdrawn`.
 */
export const VIDEO_STATUSES = [
  "draft",
  "inReview",
  "approved",
  "rejected",
  "published",
  "superseded",
  "withdrawn",
] as const;
export type VideoStatus = (typeof VIDEO_STATUSES)[number];

/** Statuses whose acknowledgements still count as evidence. */
export const EVIDENCE_STATUSES: readonly string[] = ["published", "superseded"];

/**
 * The four statements a person confirms when acknowledging a video or an
 * alternative briefing. ALL must be confirmed; someone who cannot confirm
 * them raises a concern instead, and the requirement stays outstanding.
 */
export const ACK_STATEMENT_VERSION = "R4-2026-11";
export const ACK_STATEMENTS = {
  received: "I watched this video myself.",
  understoodHazards: "I understand the hazards of this work.",
  understoodControls:
    "I understand the controls and PPE I must use for this work.",
  hadChanceToAsk: "I had the chance to ask questions.",
} as const;
export type AckStatement = keyof typeof ACK_STATEMENTS;

/**
 * The statements for an IN-PERSON alternative briefing — a separate record
 * from any video: nothing here says a video was watched.
 */
export const BRIEFING_ACK_STATEMENT_VERSION = "R4-briefing-2026-11";
export const BRIEFING_ACK_STATEMENTS = {
  receivedInPerson:
    "I was briefed in person on this activity's hazards and controls myself.",
  understoodHazards: "I understand the hazards of this work.",
  understoodControls:
    "I understand the controls and PPE I must use for this work.",
  hadChanceToAsk: "I had the chance to ask questions.",
} as const;

/** How a person's own acknowledgement reached the platform. */
export const ACK_METHODS = ["ownDevice", "sharedDevice", "assisted"] as const;
export type AckMethod = (typeof ACK_METHODS)[number];

/** How long a worker's credential confirmation stays usable. */
export const ASSISTED_CONFIRMATION_MAX_AGE_SECONDS = 10 * 60;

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
 * Whether [bytes] look like a file of [contentType] (container magic).
 *
 * @param {string} contentType the declared type.
 * @param {Buffer} bytes the start of the file.
 * @return {boolean} true when they match.
 */
export function videoContentMatches(
  contentType: string,
  bytes: Buffer
): boolean {
  if (contentType === "video/mp4") {
    return bytes.length >= 12 && bytes.toString("latin1", 4, 8) === "ftyp";
  }
  if (contentType === "video/webm") {
    return bytes.length >= 4 && bytes[0] === 0x1a && bytes[1] === 0x45 &&
      bytes[2] === 0xdf && bytes[3] === 0xa3;
  }
  return false;
}

/**
 * Validates a language code.
 *
 * @param {unknown} raw the untrusted value.
 * @return {VideoLanguage} the language.
 */
export function requireLanguage(raw: unknown): VideoLanguage {
  if (!(VIDEO_LANGUAGES as readonly unknown[]).includes(raw)) {
    throw invalid("language must be one of: " + VIDEO_LANGUAGES.join(", "));
  }
  return raw as VideoLanguage;
}

/**
 * Validates acknowledgement answers: every statement of [statements]
 * must be explicitly confirmed (`true`).
 *
 * @param {unknown} raw the untrusted answers.
 * @param {Record<string, string>} statements the statement set.
 * @return {Record<string, true>} the answers.
 */
export function requireConfirmedStatements(
  raw: unknown,
  statements: Readonly<Record<string, string>> = ACK_STATEMENTS
): Record<string, true> {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    throw invalid("answers are required.");
  }
  const answers = raw as Record<string, unknown>;
  const keys = Object.keys(statements);
  for (const key of keys) {
    if (answers[key] !== true) {
      throw invalid(
        "Every statement must be confirmed. If you cannot confirm them, " +
          "raise a concern instead — the briefing stays outstanding."
      );
    }
  }
  return Object.fromEntries(keys.map((k) => [k, true]));
}

/**
 * Validates and merges watched segments `[[start, end], ...]` (seconds)
 * of a video [durationSeconds] long.
 *
 * @param {unknown} raw the untrusted segments.
 * @param {number} durationSeconds the video's length.
 * @return {Array<Array<number>>} sorted, non-overlapping segments.
 */
export function mergeSegments(
  raw: unknown,
  durationSeconds: number
): number[][] {
  if (!Array.isArray(raw) || raw.length > 500) {
    throw invalid("segments must be a list of at most 500 [start, end].");
  }
  const limit = durationSeconds + 2;
  const pairs = raw.map((pair) => {
    if (!Array.isArray(pair) || pair.length !== 2 ||
      typeof pair[0] !== "number" || typeof pair[1] !== "number" ||
      !Number.isFinite(pair[0]) || !Number.isFinite(pair[1]) ||
      pair[0] < 0 || pair[1] <= pair[0] || pair[1] > limit) {
      throw invalid("Each segment must be [start, end] within the video.");
    }
    return [pair[0], Math.min(pair[1], durationSeconds)];
  }).sort((a, b) => a[0] - b[0]);
  const merged: number[][] = [];
  for (const [start, end] of pairs) {
    const last = merged[merged.length - 1];
    if (last && start <= last[1] + 1) {
      last[1] = Math.max(last[1], end);
    } else {
      merged.push([start, end]);
    }
  }
  return merged;
}

/**
 * The share (0–1) of a [durationSeconds]-long video the merged
 * [segments] cover.
 *
 * @param {Array<Array<number>>} segments merged segments.
 * @param {number} durationSeconds the video's length.
 * @return {number} the coverage.
 */
export function coverageOf(
  segments: readonly number[][],
  durationSeconds: number
): number {
  if (durationSeconds <= 0) return 0;
  const covered = segments.reduce((sum, [s, e]) => sum + (e - s), 0);
  return Math.min(1, Math.round((covered / durationSeconds) * 1000) / 1000);
}

/**
 * UPGRADE PHASE 3 (G5): the seconds of a [durationSeconds]-long video the
 * merged [segments] leave unplayed (never negative).
 *
 * @param {Array<Array<number>>} segments merged, non-overlapping segments.
 * @param {number} durationSeconds the video's length.
 * @return {number} the unplayed seconds.
 */
export function unplayedSeconds(
  segments: readonly number[][],
  durationSeconds: number
): number {
  if (!(durationSeconds > 0)) return 0;
  const covered = segments.reduce((sum, [s, e]) =>
    sum + Math.max(0, Math.min(e, durationSeconds) - Math.max(0, s)), 0);
  return Math.max(0, durationSeconds - covered);
}

/**
 * UPGRADE PHASE 3 (G5, P3-8): whether [segments] cover the whole video but
 * at most [MAX_UNPLAYED_SECONDS].
 *
 * @param {Array<Array<number>>} segments merged, non-overlapping segments.
 * @param {number} durationSeconds the video's length.
 * @return {boolean} true when fully watched.
 */
export function isFullyWatched(
  segments: readonly number[][],
  durationSeconds: number
): boolean {
  if (!(durationSeconds > 0)) return false;
  return unplayedSeconds(segments, durationSeconds) <=
    MAX_UNPLAYED_SECONDS + 1e-9;
}

/** One source citation on a baseline item. */
export interface BriefCitation {
  itemId: string;
  documentRevisionId: string;
  page: number;
  section: string | null;
}

/** A baseline item with the citation data the brief needs. */
export interface CitedItem extends BaselineItem {
  citations: Array<{documentRevisionId: string; page: number;
    section: string | null}>;
}

/** One activity's source-grounded brief. */
export interface ActivityBrief {
  activityItemId: string;
  name: string;
  description: string | null;
  workPackageName: string | null;
  trade: string | null;
  workTypeKeys: string[];
  ahas: Array<{
    id: string;
    title: string;
    description: string | null;
    hazards: Array<{
      id: string;
      description: string;
      riskRating: string | null;
      controls: Array<{id: string; description: string;
        controlType: string | null}>;
    }>;
  }>;
  ppe: string[];
  citations: BriefCitation[];
}

/**
 * The active site-wide and activity-specific AHAs that apply to an activity.
 * This mirrors `activityRequirements` in schedule_model.ts.
 *
 * @param {BaselineItem[]} active the baseline's active items.
 * @param {string} activityId the activity item.
 * @return {BaselineItem[]} its applicable AHAs.
 */
function ahasForActivity<T extends BaselineItem>(
  active: readonly T[],
  activityId: string
): T[] {
  const byId = new Map(active.map((item) => [item.id, item]));
  const children = (id: string, type: string) => active.filter((item) =>
    item.parentItemId === id && item.type === type);
  const activity = byId.get(activityId);
  const workPackage = activity?.parentItemId ?
    byId.get(activity.parentItemId) : undefined;
  const site = workPackage?.parentItemId ?
    byId.get(workPackage.parentItemId) : undefined;
  return [
    ...(site?.type === "site" ? children(site.id, "aha") : []),
    ...children(activityId, "aha"),
  ];
}

/**
 * Builds the source-grounded brief for [activityId] from the baseline's
 * ACTIVE items: the activity, its work package, site-wide and
 * activity-specific AHAs, hazards and controls, their PPE, and every source
 * citation they carry. Nothing is added that the approved plan does not
 * contain.
 *
 * @param {CitedItem[]} items the baseline version's items.
 * @param {string} activityId the activity item.
 * @return {ActivityBrief} the brief.
 */
export function buildActivityBrief(
  items: readonly CitedItem[],
  activityId: string
): ActivityBrief {
  const active = items.filter((i) => i.status === "active");
  const byId = new Map(active.map((i) => [i.id, i]));
  const children = (id: string, type: string) =>
    active.filter((i) => i.parentItemId === id && i.type === type);
  const activity = byId.get(activityId);
  const workPackage = activity?.parentItemId ?
    byId.get(activity.parentItemId) :
    undefined;
  const cited: CitedItem[] = [];
  if (activity) cited.push(activity);
  if (workPackage) cited.push(workPackage);
  const ahas = ahasForActivity(active, activityId).map((aha) => {
    cited.push(aha);
    return {
      id: aha.id,
      title: aha.fields.title ?? "",
      description: aha.fields.description ?? null,
      hazards: children(aha.id, "hazard").map((hazard) => {
        cited.push(hazard);
        return {
          id: hazard.id,
          description: hazard.fields.description ?? "",
          riskRating: hazard.fields.riskRating ?? null,
          controls: children(hazard.id, "control").map((control) => {
            cited.push(control);
            return {
              id: control.id,
              description: control.fields.description ?? "",
              controlType: control.fields.controlType ?? null,
            };
          }),
        };
      }),
    };
  });
  const ppe = Array.from(new Set(ahas.flatMap((a) => a.hazards)
    .flatMap((h) => h.controls)
    .filter((c) => c.controlType === "ppe")
    .map((c) => c.description)));
  return {
    activityItemId: activityId,
    name: activity?.fields.name ?? "",
    description: activity?.fields.description ?? null,
    workPackageName: workPackage?.fields.name ?? null,
    trade: workPackage?.fields.trade ?? null,
    workTypeKeys: activityWorkTypeKeys(activity?.fields, workPackage?.fields),
    ahas,
    ppe,
    citations: cited.flatMap((item) => (item.citations ?? []).map((c) => ({
      itemId: item.id,
      documentRevisionId: c.documentRevisionId,
      page: c.page,
      section: c.section ?? null,
    }))),
  };
}

/**
 * A fingerprint of the SAFETY CONTENT a video teaches for [activityId]
 * under a baseline: the activity, its work package and trade, and every
 * active AHA, hazard (with risk rating) and control (with type) beneath
 * it — as text, independent of item ids and order. Two baselines with
 * the same fingerprint teach the same thing, so a video made for one is
 * still accurate for the other; any change to that content changes it.
 *
 * @param {BaselineItem[]} items a baseline version's items.
 * @param {string} activityId the activity item.
 * @return {string | null} the SHA-256, or null when the activity is not
 * an active item of that baseline.
 */
export function activityContentHash(
  items: readonly BaselineItem[],
  activityId: string
): string | null {
  const active = items.filter((i) => i.status === "active");
  const activity = active.find((i) => i.id === activityId &&
    i.type === "activity");
  if (!activity) return null;
  const children = (id: string, type: string) =>
    active.filter((i) => i.parentItemId === id && i.type === type);
  const byText = <T>(list: T[]) =>
    list.map((x) => JSON.stringify(x)).sort();
  const workPackage = active.find((i) => i.id === activity.parentItemId);
  const canonical = {
    name: activity.fields.name ?? "",
    description: activity.fields.description ?? "",
    workPackage: workPackage?.fields.name ?? "",
    trade: workPackage?.fields.trade ?? "",
    ahas: byText(ahasForActivity(active, activity.id).map((aha) => ({
      title: aha.fields.title ?? "",
      description: aha.fields.description ?? "",
      hazards: byText(children(aha.id, "hazard").map((h) => ({
        description: h.fields.description ?? "",
        riskRating: h.fields.riskRating ?? "",
        controls: byText(children(h.id, "control").map((c) => ({
          description: c.fields.description ?? "",
          controlType: c.fields.controlType ?? "",
        }))),
      }))),
    }))),
  };
  return createHash("sha256").update(JSON.stringify(canonical)).digest("hex");
}

/** The parts of a video version the evidence rules look at. */
export interface VersionEvidenceView {
  status: string;
  activityItemIds: readonly string[];
  coveredBaselineVersionIds: readonly string[];
  sharedWorkTypeKeys?: readonly string[];
  sharedWorkTypeApprovedBy?: string | null;
}

/**
 * Whether an acknowledgement of [version] is evidence for a briefing on
 * [activityId] under baseline [baselineVersionId]: the version was
 * published (it may since have been superseded, never withdrawn), it
 * covers the activity, and its content is accurate for that baseline.
 *
 * @param {VersionEvidenceView | undefined} version the video version.
 * @param {string} baselineVersionId the requirement's baseline.
 * @param {string} activityId the requirement's activity.
 * @param {string[]} [workTypeKeys] the requirement's normalized work types.
 * @return {boolean} true when it counts.
 */
export function versionCovers(
  version: VersionEvidenceView | undefined,
  baselineVersionId: string,
  activityId: string,
  workTypeKeys: readonly string[] = []
): boolean {
  if (!version || !EVIDENCE_STATUSES.includes(version.status)) return false;
  if (version.activityItemIds.includes(activityId) &&
    version.coveredBaselineVersionIds.includes(baselineVersionId)) {
    return true;
  }
  return typeof version.sharedWorkTypeApprovedBy === "string" &&
    sharesWorkType(version.sharedWorkTypeKeys ?? [], workTypeKeys);
}

/** What a briefing requirement's evidence amounts to. */
export interface RequirementOutcome {
  status: "required" | "satisfied";
  satisfiedBy: null | {
    kind: "video";
    acknowledgementId: string;
    videoId: string;
    versionId: string;
  } | {
    kind: "alternativeBriefing";
    acknowledgementId: string;
    briefingId: string;
  } | {
    kind: "dailyTextBriefing";
    acknowledgementId: string;
    briefingId: string;
  };
  videoWatched: boolean;
  /**
   * For a requirement met by an alternative briefing: whether an approved
   * video now exists to watch later (`videoAvailable`) or not yet
   * (`awaitingVideo`). Never blocks work.
   */
  videoFollowUp: null | "awaitingVideo" | "videoAvailable";
}

/**
 * Decides a briefing requirement from its evidence. A video
 * acknowledgement wins; otherwise an acknowledged alternative briefing
 * satisfies it WITHOUT marking any video watched; otherwise it stays
 * `required` (and keeps blocking the work).
 *
 * @param {object} evidence what was found.
 * @param {object | null} evidence.video an acknowledgement of a covering
 * video version.
 * @param {object | null} evidence.briefing an acknowledgement of an
 * alternative briefing for the same baseline and activity.
 * @param {boolean} evidence.videoAvailable whether a covering video is
 * published now.
 * @return {RequirementOutcome} the outcome.
 */
export function requirementOutcome(evidence: {
  video: {acknowledgementId: string; videoId: string; versionId: string} |
    null;
  briefing: {acknowledgementId: string; briefingId: string} | null;
  dailyBriefing?: {acknowledgementId: string; briefingId: string} | null;
  videoAvailable: boolean;
}): RequirementOutcome {
  if (evidence.video) {
    return {
      status: "satisfied",
      satisfiedBy: {kind: "video", ...evidence.video},
      videoWatched: true,
      videoFollowUp: null,
    };
  }
  if (evidence.dailyBriefing) {
    return {
      status: "satisfied",
      satisfiedBy: {kind: "dailyTextBriefing", ...evidence.dailyBriefing},
      videoWatched: false,
      videoFollowUp: null,
    };
  }
  if (evidence.briefing) {
    return {
      status: "satisfied",
      satisfiedBy: {kind: "alternativeBriefing", ...evidence.briefing},
      videoWatched: false,
      videoFollowUp: evidence.videoAvailable ?
        "videoAvailable" :
        "awaitingVideo",
    };
  }
  return {
    status: "required",
    satisfiedBy: null,
    videoWatched: false,
    videoFollowUp: null,
  };
}

/**
 * A YouTube video reference (Shorts, watch or youtu.be link), normalized
 * to its 11-character id and canonical Shorts URL — or null when [raw] is
 * not a plain https YouTube video link. Nothing is fetched.
 *
 * @param {unknown} raw the untrusted URL.
 * @return {{youtubeId: string, url: string} | null} the reference.
 */
export function parseYouTubeLink(raw: unknown):
  {youtubeId: string; url: string} | null {
  if (typeof raw !== "string" || raw.length > 300) return null;
  let u: URL;
  try {
    u = new URL(raw.trim());
  } catch {
    return null;
  }
  if (u.protocol !== "https:" || u.username || u.password || u.port) {
    return null;
  }
  const host = u.hostname.toLowerCase();
  const ID = /^[A-Za-z0-9_-]{11}$/;
  let id: string | null = null;
  if (host === "youtu.be") {
    id = u.pathname.slice(1);
  } else if (["youtube.com", "www.youtube.com", "m.youtube.com"]
    .includes(host)) {
    const shorts = /^\/shorts\/([^/]+)\/?$/.exec(u.pathname);
    if (shorts) id = shorts[1];
    else if (u.pathname === "/watch") id = u.searchParams.get("v");
  }
  if (!id || !ID.test(id)) return null;
  return {youtubeId: id, url: `https://www.youtube.com/shorts/${id}`};
}
