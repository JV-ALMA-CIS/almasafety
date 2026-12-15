/**
 * UPGRADE PHASE 3a — pure rules for PROJECT INDUCTION (no Firestore).
 * See `induction_callable.ts` for the workflow and the approved decisions
 * (docs/ALMASAFETY_UPGRADE_PLAN.md, P3-1 to P3-10 and B1–B3).
 *
 * Project induction is its OWN record. It is never satisfied by an
 * activity briefing, a video, an alert acknowledgement or meeting
 * attendance, and it satisfies none of them.
 */

import {createHash} from "crypto";
import {HttpsError} from "firebase-functions/v2/https";

/** Both languages are required in every published version (B3). */
export const INDUCTION_LANGUAGES = ["en", "sw"] as const;
export type InductionLanguage = (typeof INDUCTION_LANGUAGES)[number];

/**
 * A content version's lifecycle (P3-4):
 *  draft → adopted (Admin) → verified (Safety Officer) → published (Site
 *  Manager) → superseded. The Safety Officer may return an adopted version
 *  to draft. Nothing is deleted.
 */
export const INDUCTION_VERSION_STATUSES = [
  "draft", "adopted", "verified", "published", "superseded",
] as const;
export type InductionVersionStatus =
  (typeof INDUCTION_VERSION_STATUSES)[number];

/**
 * What a person's STORED induction record says (`induction_records`):
 *  - grandfathered — signed off individually by the Site Manager (P3-9);
 *  - inducted      — acknowledged a version themselves;
 *  - expired       — a refresher fell due (P3-6; no interval is enabled).
 */
export const INDUCTION_RECORD_STATUSES = [
  "grandfathered", "inducted", "expired",
] as const;
export type InductionRecordStatus =
  (typeof INDUCTION_RECORD_STATUSES)[number];

/**
 * A person's EFFECTIVE status on one project, worked out from the
 * programme and their record:
 *  - notApplicable        — the project's induction has not started (no
 *                           version published yet);
 *  - notInducted          — no record, and not in the B1 snapshot;
 *  - awaitingSignOff      — on the project when its induction first applied
 *                           (B1); never refused a GO automatically, and
 *                           distinct from inducted;
 *  - grandfathered / inducted — on the CURRENT version;
 *  - reAcknowledgementDue — their record is for an OLDER version (B2);
 *  - expired              — a refresher is past due (P3-6).
 */
export type EffectiveInductionStatus = "notApplicable" | "notInducted" |
  "awaitingSignOff" | "grandfathered" | "inducted" |
  "reAcknowledgementDue" | "expired";

/** Why a person is not cleared, or null when they are. */
export type InductionBlock = "notInducted" | "reAcknowledgementDue" |
  "expired";

/**
 * The statements a person confirms, FOR THEMSELVES, when acknowledging an
 * induction. All must be confirmed.
 */
export const INDUCTION_ACK_STATEMENT_VERSION = "P3-2026-12";
export const INDUCTION_ACK_STATEMENTS = {
  receivedMyself: "I received this project induction myself.",
  understood: "I understand the site rules, hazards and emergency " +
    "arrangements explained to me.",
  hadChanceToAsk: "I had the chance to ask questions.",
} as const;

/** How the person's own acknowledgement reached the platform (P3-2). */
export const INDUCTION_ACK_METHODS = [
  "ownDevice", "sharedDevice", "assisted",
] as const;
export type InductionAckMethod = (typeof INDUCTION_ACK_METHODS)[number];

/** A fresh sign-in on a shared or assisting device must be this recent. */
export const FRESH_SIGN_IN_MAX_AGE_SECONDS = 10 * 60;

/**
 * P3-6: refresher intervals. None is enabled: a project's
 * `refresherIntervalDays` is null and no callable sets it.
 */
export const DEFAULT_REFRESHER_INTERVAL_DAYS: number | null = null;

/**
 * P3-7: the returning-worker time-gap trigger. DISABLED (null) until an
 * interval is approved.
 */
export const RETURNING_WORKER_GAP_DAYS: number | null = null;

/** Content limits. */
export const MAX_TITLE = 200;
export const MAX_HEADING = 200;
export const MAX_BODY = 4000;
export const MAX_SECTIONS = 30;
export const MAX_LANGUAGE_FINDINGS = 50;
export const MAX_FINDING_TEXT = 1000;
/** The most people one call signs off or invites. */
export const MAX_PEOPLE_PER_CALL = 50;

/** One section of induction content. */
export interface InductionSection {
  heading: string;
  body: string;
}

/** One language of induction content. */
export interface InductionLanguageContent {
  title: string;
  sections: InductionSection[];
}

/** Both languages. */
export type InductionContent = Record<InductionLanguage,
  InductionLanguageContent>;

/**
 * What the AI language-quality check covers (B3, C2): spelling, grammar,
 * clarity, natural phrasing, consistency, and alignment with the English.
 */
export const LANGUAGE_CHECK_AREAS = [
  "spelling", "grammar", "clarity", "naturalPhrasing", "consistency",
  "englishAlignment",
] as const;
export type LanguageCheckArea = (typeof LANGUAGE_CHECK_AREAS)[number];

/** The outcome of an AI language-quality check. Neither outcome approves. */
export const LANGUAGE_CHECK_RESULTS = ["noIssuesFound", "issuesFlagged"] as
  const;
export type LanguageCheckResult = (typeof LANGUAGE_CHECK_RESULTS)[number];

/**
 * Shown wherever the check is. The check is interim language QA: it
 * approves, adopts, verifies and publishes nothing, and it is not a
 * substitute for review by a qualified native Kiswahili speaker.
 */
export const LANGUAGE_CHECK_NOTICE = "AI language-quality check only " +
  "(interim). It approves nothing, does not verify safety meaning and is " +
  "not a substitute for review by a qualified native Kiswahili speaker.";

/** One thing the AI check flagged. */
export interface LanguageCheckFinding {
  area: LanguageCheckArea;
  concern: string;
  suggestion: string | null;
  /** The check is unsure; a person must decide. */
  uncertain: boolean;
}

/**
 * The recorded AI language-quality check of one exact content version
 * (B3, C2). There is no reviewer name: the AI is not a person and is never
 * described as a native speaker.
 */
export interface LanguageCheck {
  kind: "aiLanguageQualityCheck";
  result: LanguageCheckResult;
  areasChecked: LanguageCheckArea[];
  findings: LanguageCheckFinding[];
  checkedOn: string;
  /** The exact content the check covered. */
  contentHash: string;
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
 * A trimmed string of at most [max] characters ("" when absent).
 *
 * @param {unknown} raw the untrusted value.
 * @param {string} field the field, for the message.
 * @param {number} max the limit.
 * @return {string} the text.
 */
function text(raw: unknown, field: string, max: number): string {
  if (raw === undefined || raw === null) return "";
  if (typeof raw !== "string") throw invalid(`${field} must be text.`);
  const value = raw.trim();
  if (value.length > max) {
    throw invalid(`${field} must be at most ${max} characters.`);
  }
  return value;
}

/**
 * Validates draft content. A draft may be incomplete; see
 * [contentCompleteness] for what publication needs.
 *
 * @param {unknown} raw the untrusted content.
 * @return {InductionContent} the content.
 */
export function validateContent(raw: unknown): InductionContent {
  if (typeof raw !== "object" || raw === null || Array.isArray(raw)) {
    throw invalid("content is required.");
  }
  const data = raw as Record<string, unknown>;
  const out = {} as InductionContent;
  for (const lang of INDUCTION_LANGUAGES) {
    const part = data[lang] ?? {};
    if (typeof part !== "object" || part === null || Array.isArray(part)) {
      throw invalid(`content.${lang} must be an object.`);
    }
    const p = part as Record<string, unknown>;
    const sectionsRaw = p.sections ?? [];
    if (!Array.isArray(sectionsRaw)) {
      throw invalid(`content.${lang}.sections must be a list.`);
    }
    if (sectionsRaw.length > MAX_SECTIONS) {
      throw invalid(`At most ${MAX_SECTIONS} sections.`);
    }
    out[lang] = {
      title: text(p.title, `content.${lang}.title`, MAX_TITLE),
      sections: sectionsRaw.map((s, i) => {
        if (typeof s !== "object" || s === null) {
          throw invalid(`content.${lang}.sections[${i}] must be an object.`);
        }
        const sec = s as Record<string, unknown>;
        return {
          heading: text(sec.heading, `content.${lang}.sections[${i}].heading`,
            MAX_HEADING),
          body: text(sec.body, `content.${lang}.sections[${i}].body`,
            MAX_BODY),
        };
      }),
    };
  }
  for (const key of Object.keys(data)) {
    if (!(INDUCTION_LANGUAGES as readonly string[]).includes(key)) {
      throw invalid(`Unknown content language: ${key}.`);
    }
  }
  return out;
}

/**
 * What still stops [content] from being complete in BOTH languages (B3):
 * a title and at least one section in each, every section with a heading
 * and body, and the same number of sections in each language (one version,
 * two parallel texts). Empty when complete.
 *
 * @param {InductionContent} content the content.
 * @return {string[]} the problems.
 */
export function contentCompleteness(content: InductionContent): string[] {
  const problems: string[] = [];
  for (const lang of INDUCTION_LANGUAGES) {
    const name = lang === "en" ? "English" : "Kiswahili";
    const part = content[lang];
    if (!part?.title) problems.push(`The ${name} title is missing.`);
    if (!part?.sections?.length) {
      problems.push(`The ${name} version has no sections.`);
    } else if (part.sections.some((s) => !s.heading || !s.body)) {
      problems.push(`A ${name} section is missing its heading or text.`);
    }
  }
  if ((content.en?.sections?.length ?? 0) !==
    (content.sw?.sections?.length ?? 0)) {
    problems.push("English and Kiswahili must have the same sections.");
  }
  return problems;
}

/**
 * A stable fingerprint of [content], so a review covers exactly the text
 * it reviewed.
 *
 * @param {InductionContent} content the content.
 * @return {string} a sha256 hex digest.
 */
export function contentHash(content: InductionContent): string {
  const canonical = INDUCTION_LANGUAGES.map((lang) => [lang,
    content[lang].title,
    content[lang].sections.map((s) => [s.heading, s.body])]);
  return createHash("sha256").update(JSON.stringify(canonical))
    .digest("hex");
}

/**
 * Validates the record of an AI language-quality check (B3, C2). The
 * caller names the exact content it covered ([LanguageCheck.contentHash]);
 * the server compares that with the version's current text. Every area
 * must have been checked. "noIssuesFound" has no findings and
 * "issuesFlagged" has at least one. The record carries no approval.
 *
 * @param {unknown} raw the untrusted check.
 * @param {string} today today, `yyyy-MM-dd`.
 * @return {LanguageCheck} the check.
 */
export function validateLanguageCheck(raw: unknown, today: string):
  LanguageCheck {
  if (typeof raw !== "object" || raw === null) {
    throw invalid("check is required.");
  }
  const r = raw as Record<string, unknown>;
  if (!LANGUAGE_CHECK_RESULTS.includes(r.result as LanguageCheckResult)) {
    throw invalid("result must be noIssuesFound or issuesFlagged.");
  }
  const result = r.result as LanguageCheckResult;
  const areas = Array.isArray(r.areasChecked) ? r.areasChecked : [];
  if (areas.length !== LANGUAGE_CHECK_AREAS.length ||
    !LANGUAGE_CHECK_AREAS.every((a) => areas.includes(a))) {
    throw invalid("The check must cover spelling, grammar, clarity, " +
      "natural phrasing, consistency and alignment with the English.");
  }
  const checkedOn = typeof r.checkedOn === "string" ? r.checkedOn : "";
  if (!/^\d{4}-\d{2}-\d{2}$/.test(checkedOn) ||
    Number.isNaN(Date.parse(`${checkedOn}T00:00:00Z`))) {
    throw invalid("checkedOn must be a date (yyyy-MM-dd).");
  }
  if (checkedOn > today) {
    throw invalid("The check date can't be in the future.");
  }
  const hash = typeof r.contentHash === "string" ? r.contentHash : "";
  if (!/^[0-9a-f]{64}$/.test(hash)) {
    throw invalid("contentHash must name the exact content checked.");
  }
  const rawFindings = r.findings ?? [];
  if (!Array.isArray(rawFindings) ||
    rawFindings.length > MAX_LANGUAGE_FINDINGS) {
    throw invalid("findings must be a list of at most " +
      `${MAX_LANGUAGE_FINDINGS}.`);
  }
  const findings = rawFindings.map((f, i): LanguageCheckFinding => {
    if (typeof f !== "object" || f === null) {
      throw invalid(`findings[${i}] must be an object.`);
    }
    const x = f as Record<string, unknown>;
    if (!LANGUAGE_CHECK_AREAS.includes(x.area as LanguageCheckArea)) {
      throw invalid(`findings[${i}].area is not a checked area.`);
    }
    const concern = text(x.concern, `findings[${i}].concern`,
      MAX_FINDING_TEXT);
    if (!concern) throw invalid(`findings[${i}].concern is required.`);
    const suggestion = text(x.suggestion, `findings[${i}].suggestion`,
      MAX_FINDING_TEXT);
    if (x.uncertain !== undefined && typeof x.uncertain !== "boolean") {
      throw invalid(`findings[${i}].uncertain must be true or false.`);
    }
    return {area: x.area as LanguageCheckArea, concern,
      suggestion: suggestion || null, uncertain: x.uncertain === true};
  });
  if (result === "noIssuesFound" && findings.length) {
    throw invalid("A check with findings is issuesFlagged.");
  }
  if (result === "issuesFlagged" && !findings.length) {
    throw invalid("List what the check flagged.");
  }
  return {kind: "aiLanguageQualityCheck", result,
    areasChecked: [...LANGUAGE_CHECK_AREAS], findings, checkedOn,
    contentHash: hash};
}

/**
 * Validates acknowledgement answers: every statement confirmed (`true`).
 *
 * @param {unknown} raw the untrusted answers.
 * @return {Record<string, boolean>} the answers.
 */
export function validateInductionAnswers(raw: unknown):
  Record<string, boolean> {
  if (typeof raw !== "object" || raw === null) {
    throw invalid("answers is required.");
  }
  const answers = raw as Record<string, unknown>;
  const out: Record<string, boolean> = {};
  for (const key of Object.keys(INDUCTION_ACK_STATEMENTS)) {
    if (answers[key] !== true) {
      throw new HttpsError("failed-precondition",
        "Every statement must be confirmed. If you can't confirm one, " +
          "ask the person running the induction.");
    }
    out[key] = true;
  }
  return out;
}

/** The parts of a project's induction programme the rules need. */
export interface ProgrammeState {
  /** When the first version was published (B1); null before. */
  enforcementStartedAt?: unknown | null;
  currentVersionId?: string | null;
  /** B1: who was on the project when its induction first applied. */
  awaitingSignOffUids?: string[];
  /**
   * C1: when each person last left the project (membership suspended,
   * ended, or removed from every project site). See
   * `induction_membership.ts`.
   */
  membershipBreaks?: Record<string, unknown>;
}

/** The parts of a person's record the rules need. */
export interface RecordState {
  status: string;
  versionId?: string | null;
  validUntil?: Date | null;
  /** When the record's current clearance was given (C1). */
  clearedAt?: Date | null;
}

/**
 * A Firestore Timestamp, Date or millis as a Date, or null.
 *
 * @param {unknown} value the value.
 * @return {Date | null} the date.
 */
export function asDate(value: unknown): Date | null {
  if (value instanceof Date) return value;
  if (typeof value === "number") return new Date(value);
  if (value && typeof (value as {toDate?: unknown}).toDate === "function") {
    return (value as {toDate: () => Date}).toDate();
  }
  return null;
}

/**
 * A person's effective status — see [EffectiveInductionStatus].
 *
 * @param {ProgrammeState | null} programme the project's programme.
 * @param {RecordState | null} record the person's record, if any.
 * @param {string} uid the person.
 * @param {Date} now the time.
 * @return {EffectiveInductionStatus} the status.
 */
export function effectiveInductionStatus(
  programme: ProgrammeState | null | undefined,
  record: RecordState | null | undefined,
  uid: string,
  now: Date
): EffectiveInductionStatus {
  if (!programme?.enforcementStartedAt || !programme.currentVersionId) {
    return "notApplicable";
  }
  // C1 (D-1, D-2): a break in project membership ends any clearance given
  // at or before it, and the B1 exemption once enforcement has started.
  // The record and the snapshot are kept; they just no longer count.
  const breakAt = asDate(programme.membershipBreaks?.[uid]);
  if (record && breakAt && (!record.clearedAt ||
    record.clearedAt.getTime() <= breakAt.getTime())) {
    record = null;
  }
  if (record && (record.status === "inducted" ||
    record.status === "grandfathered" || record.status === "expired")) {
    if (record.status === "expired") return "expired";
    if (record.versionId !== programme.currentVersionId) {
      return "reAcknowledgementDue";
    }
    if (record.validUntil && record.validUntil.getTime() <= now.getTime()) {
      return "expired";
    }
    return record.status;
  }
  const startedAt = asDate(programme.enforcementStartedAt);
  const exemptionEnded = breakAt !== null &&
    (!startedAt || breakAt.getTime() >= startedAt.getTime());
  return !exemptionEnded &&
    (programme.awaitingSignOffUids ?? []).includes(uid) ?
    "awaitingSignOff" : "notInducted";
}

/**
 * Whether a person's [status] stops them being cleared for work and from
 * a Pre-Start GO (P3-1, B1, B2, P3-6), or null when it does not. Awaiting
 * sign-off is NEVER a block (B1).
 *
 * @param {EffectiveInductionStatus} status the effective status.
 * @return {InductionBlock | null} the block, or null.
 */
export function inductionBlock(
  status: EffectiveInductionStatus
): InductionBlock | null {
  switch (status) {
  case "notInducted":
  case "reAcknowledgementDue":
  case "expired":
    return status;
  default:
    return null;
  }
}

/**
 * P3-6: when a refresher falls due after [from], or null when no interval
 * is set (the approved default: none).
 *
 * @param {Date} from when the induction was completed.
 * @param {number | null} intervalDays the interval, or null.
 * @return {Date | null} the due time.
 */
export function refresherDueAt(
  from: Date,
  intervalDays: number | null
): Date | null {
  if (intervalDays === null || !(intervalDays > 0)) return null;
  return new Date(from.getTime() + intervalDays * 24 * 60 * 60 * 1000);
}

/**
 * P3-7: whether a gap since [lastWorkedOn] means induction must be repeated.
 * DISABLED: with [gapDays] null (the approved setting) it is always false.
 *
 * @param {Date | null} lastWorkedOn when they last worked on the project.
 * @param {Date} now the time.
 * @param {number | null} gapDays the gap, or null.
 * @return {boolean} true when induction must be repeated.
 */
export function returningWorkerNeedsInduction(
  lastWorkedOn: Date | null,
  now: Date,
  gapDays: number | null = RETURNING_WORKER_GAP_DAYS
): boolean {
  if (gapDays === null || !(gapDays > 0) || !lastWorkedOn) return false;
  return now.getTime() - lastWorkedOn.getTime() >
    gapDays * 24 * 60 * 60 * 1000;
}

/** Plain-language reasons for each block. */
export const INDUCTION_BLOCK_MESSAGES: Record<InductionBlock, string> = {
  notInducted: "You have not completed this project's induction yet.",
  reAcknowledgementDue: "This project's induction has been updated. " +
    "Acknowledge the new version first.",
  expired: "Your project induction refresher is due.",
};
