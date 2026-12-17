/**
 * R2 — the Safety Plan content model: pure validation used by the
 * Safety Plan callables. Nothing here reads or writes Firestore.
 *
 * SOURCE-GROUNDED CONTENT. Every extracted item is a TRANSCRIPTION of the
 * approved source documents: it must cite at least one page of a document
 * revision attached to its plan version, and carries the VERBATIM source
 * text it was transcribed from. The verbatim text never changes after the
 * item is created; corrections change only the structured fields, are
 * recorded with before/after values and a reason, and require the Safety
 * Officer to verify the item again. AI never creates items: it may only
 * raise issues and flag potential amendment impacts.
 *
 * HIERARCHY: site → work package → activity → AHA → hazard → control;
 * plus at most one `emergencyInfo` under the site, from which the site's
 * emergency contacts are DERIVED at publication (nobody edits them by
 * hand).
 */

import {HttpsError} from "firebase-functions/v2/https";

/** The kinds of extracted item, in hierarchy order. */
export const PLAN_ITEM_TYPES = [
  "site",
  "emergencyInfo",
  "workPackage",
  "activity",
  "aha",
  "hazard",
  "control",
] as const;
export type PlanItemType = (typeof PLAN_ITEM_TYPES)[number];

/** The valid parent types for each item (empty: top-level site). */
export const PARENT_TYPES: Readonly<
  Record<PlanItemType, readonly PlanItemType[]>
> = {
  site: [],
  emergencyInfo: ["site"],
  workPackage: ["site"],
  activity: ["workPackage"],
  aha: ["activity", "site"],
  hazard: ["aha"],
  control: ["hazard"],
};

/** The structured fields each item type may carry, and their limits. */
const FIELDS: Readonly<
  Record<PlanItemType, {required: string[]; optional: string[]}>
> = {
  // The project identity comes from the documents too (2026-12-02): the
  // project is established on publication from projectName/projectCode.
  site: {required: ["name"], optional: ["code", "location", "description",
    "projectName", "projectCode", "client", "scopeOfWork"]},
  // Multi-value fields (phones, first aiders, other numbers) are one entry
  // per line; other numbers as "Label: number".
  emergencyInfo: {
    required: [],
    optional: [
      "clinicName",
      "clinicAddress",
      "clinicPhones",
      "ambulancePhone",
      "otherNumbers",
      "assemblyPoint",
      "firstAidKitLocation",
      "firstAiders",
      "notes",
    ],
  },
  workPackage: {required: ["name"], optional: [
    "trade", "workTypes", "description"]},
  // Sequence, dependencies and equipment only as the documents state them.
  activity: {required: ["name"], optional: ["description", "sequence",
    "dependencies", "equipment", "workTypes"]},
  aha: {required: ["title"], optional: ["description"]},
  // A risk rating is recorded ONLY when the source states one.
  hazard: {required: ["description"], optional: ["riskRating"]},
  control: {required: ["description"], optional: ["controlType"]},
};

/** Control types, recorded only as classified in the source. */
export const CONTROL_TYPES = [
  "ppe",
  "procedure",
  "training",
  "inspection",
  "permit",
  "engineering",
  "other",
] as const;

/** Document roles a plan version's source files may play. */
export const DOCUMENT_ROLES = [
  "safetyPlan",
  "appendix",
  "aha",
  "gantt",
  "drawing",
  "approvalEvidence",
  "other",
] as const;
export type DocumentRole = (typeof DOCUMENT_ROLES)[number];

/** Issue types the review identifies. */
export const ISSUE_TYPES = ["gap", "ambiguity", "conflict"] as const;
export type IssueType = (typeof ISSUE_TYPES)[number];

/**
 * What an AI FINDING is about. The uploaded documents are authoritative:
 * the AI never judges them against best practice, so it has no "gap"
 * category of its own. A safety decision (is this a real gap? must the plan
 * change?) is made only by a person.
 *  - `extractionUncertainty` — the AI could not read or place something
 *    reliably (illegible, ambiguous structure, unclear parent);
 *  - `sourceInconsistency` — two passages of the submitted documents state
 *    different things about the same subject;
 *  - `sourceStatedIncomplete` — the document ITSELF says something is
 *    pending, to be confirmed or incomplete.
 */
export const FINDING_CATEGORIES = [
  "extractionUncertainty",
  "sourceInconsistency",
  "sourceStatedIncomplete",
] as const;
export type FindingCategory = (typeof FINDING_CATEGORIES)[number];

/** The review-issue type a finding category becomes when a person raises it. */
export const ISSUE_TYPE_OF_CATEGORY: Readonly<
  Record<FindingCategory, IssueType>
> = {
  extractionUncertainty: "ambiguity",
  sourceInconsistency: "conflict",
  sourceStatedIncomplete: "gap",
};

/**
 * How an issue may be resolved. None of them adds safety content that is
 * not in the source:
 *  - `correctedFromSource` — fixed by a correction citing the source;
 *  - `clarifiedFromSource` — the source, read correctly, settles it;
 *  - `deferredToAmendment` — (gaps) needs an externally approved
 *    amendment; carried into the baseline as an OUTSTANDING gap;
 *  - `notApplicable` — not a real issue for this site, with reasons;
 *  - `decided` — the Safety Officer's decision in their own words (what the
 *    app records since 2026-12-17; the others stay readable).
 */
export const ISSUE_RESOLUTIONS = [
  "correctedFromSource",
  "clarifiedFromSource",
  "deferredToAmendment",
  "notApplicable",
  "decided",
] as const;
export type IssueResolution = (typeof ISSUE_RESOLUTIONS)[number];

/** A page/section citation into a document revision. */
export interface Citation {
  documentRevisionId: string;
  page: number;
  section: string | null;
}

/**
 * Returns an `invalid-argument` error.
 *
 * @param {string} message the message.
 * @return {HttpsError} the error.
 */
function invalid(message: string): HttpsError {
  return new HttpsError("invalid-argument", message);
}

/**
 * A required trimmed string of at most [max] characters.
 *
 * @param {unknown} raw the value.
 * @param {string} field the field name, for messages.
 * @param {number} max the longest accepted value.
 * @return {string} the trimmed value.
 */
export function requiredString(
  raw: unknown,
  field: string,
  max: number
): string {
  if (typeof raw !== "string" || !raw.trim()) {
    throw invalid(`${field} is required.`);
  }
  if (raw.trim().length > max) {
    throw invalid(`${field} must be at most ${max} characters.`);
  }
  return raw.trim();
}

/**
 * Whether [value] is one of [allowed].
 *
 * @param {string[]} allowed the allowed values.
 * @param {unknown} value the candidate.
 * @return {boolean} true when allowed.
 */
export function isOneOf<T extends string>(
  allowed: readonly T[],
  value: unknown
): value is T {
  return typeof value === "string" &&
    (allowed as readonly string[]).includes(value);
}

/**
 * Validates an item's structured fields for its [type]: required fields
 * present, no unknown fields, every value a bounded string.
 *
 * @param {PlanItemType} type the item type.
 * @param {unknown} raw the untrusted fields.
 * @return {Record<string, string>} the validated fields.
 */
export function validateItemFields(
  type: PlanItemType,
  raw: unknown
): Record<string, string> {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    throw invalid("fields must be an object.");
  }
  const input = raw as Record<string, unknown>;
  const spec = FIELDS[type];
  const allowed = [...spec.required, ...spec.optional];
  const unknown = Object.keys(input).filter((k) => !allowed.includes(k));
  if (unknown.length > 0) {
    throw invalid(
      `A ${type} has no field ${unknown.join(", ")}. Allowed: ` +
        allowed.join(", ")
    );
  }
  const out: Record<string, string> = {};
  for (const key of allowed) {
    const value = input[key];
    const isRequired = spec.required.includes(key);
    if (value === undefined || value === null ||
      (typeof value === "string" && !value.trim())) {
      if (isRequired) throw invalid(`fields.${key} is required.`);
      continue;
    }
    const max = key === "description" ? 4000 :
      key === "workTypes" ? 1000 : 200;
    out[key] = requiredString(value, `fields.${key}`, max);
  }
  if (type === "emergencyInfo" && Object.keys(out).length === 0) {
    throw invalid("Transcribe at least one emergency detail.");
  }
  if (out.controlType !== undefined &&
    !isOneOf(CONTROL_TYPES, out.controlType)) {
    throw invalid(
      "fields.controlType must be one of: " + CONTROL_TYPES.join(", ")
    );
  }
  return out;
}

/**
 * Validates citations: 1–10, each naming a document revision attached to
 * the plan version, a page number and an optional section.
 *
 * @param {unknown} raw the untrusted citations.
 * @param {string[]} revisionIds the version's document revisions.
 * @param {boolean} [required] whether at least one is required.
 * @return {Citation[]} the validated citations.
 */
export function validateCitations(
  raw: unknown,
  revisionIds: readonly string[],
  required = true
): Citation[] {
  if (raw === undefined || raw === null) {
    if (required) throw invalid("At least one source citation is required.");
    return [];
  }
  if (!Array.isArray(raw)) throw invalid("citations must be a list.");
  if (required && raw.length === 0) {
    throw invalid("At least one source citation is required.");
  }
  if (raw.length > 10) throw invalid("At most 10 citations.");
  return raw.map((entry, index) => {
    const c = (entry ?? {}) as Record<string, unknown>;
    const label = `citations[${index}]`;
    const documentRevisionId = requiredString(
      c.documentRevisionId, `${label}.documentRevisionId`, 128
    );
    if (!revisionIds.includes(documentRevisionId)) {
      throw invalid(
        `${label} cites a document that is not part of this plan version.`
      );
    }
    const page = c.page;
    if (typeof page !== "number" || !Number.isInteger(page) || page < 1 ||
      page > 5000) {
      throw invalid(`${label}.page must be a page number.`);
    }
    const section = c.section === undefined || c.section === null ||
      (typeof c.section === "string" && !c.section.trim()) ?
      null :
      requiredString(c.section, `${label}.section`, 120);
    return {documentRevisionId, page, section};
  });
}

/** The minimal view of an item the readiness checks need. */
export interface ItemSummary {
  id: string;
  type: PlanItemType;
  parentItemId: string | null;
  status: "active" | "withdrawn";
  verificationStatus: "unverified" | "verified" | "disputed";
}

/** The minimal view of an issue the readiness checks need. */
export interface IssueSummary {
  id: string;
  type: IssueType;
  status: "open" | "resolved";
  resolution: IssueResolution | null;
  description?: string;
  /**
   * False for an ADVISORY issue recorded by the AI without a person
   * deciding it matters; it never blocks the review. Absent (legacy) or
   * true: a person raised it, so it blocks until resolved.
   */
  blocking?: boolean;
}

/**
 * Everything that stops the Safety Officer completing the independent
 * review: no source document, an unverified or disputed active item, a
 * broken hierarchy, not exactly one site, or an open issue that a person
 * raised (an AI advisory note, `blocking: false`, never blocks).
 *
 * @param {object} params the version's documents, items and issues.
 * @param {number} params.documentCount source documents attached.
 * @param {ItemSummary[]} params.items every item of the version.
 * @param {IssueSummary[]} params.issues every issue of the version.
 * @return {string[]} the blockers; empty when the review may complete.
 */
export function reviewBlockers(params: {
  documentCount: number;
  items: readonly ItemSummary[];
  issues: readonly IssueSummary[];
}): string[] {
  const blockers: string[] = [];
  if (params.documentCount === 0) {
    blockers.push("No source document has been uploaded.");
  }
  const active = params.items.filter((i) => i.status === "active");
  const byId = new Map(active.map((i) => [i.id, i]));
  const sites = active.filter((i) => i.type === "site");
  if (sites.length !== 1) {
    blockers.push(
      `Exactly one site must be transcribed (found ${sites.length}).`
    );
  }
  if (active.filter((i) => i.type === "emergencyInfo").length > 1) {
    blockers.push("At most one emergency-information item per site.");
  }
  for (const item of active) {
    if (item.verificationStatus !== "verified") {
      blockers.push(`Item ${item.id} is ${item.verificationStatus}.`);
    }
    const parentTypes = PARENT_TYPES[item.type];
    if (parentTypes.length > 0) {
      const parent = item.parentItemId ? byId.get(item.parentItemId) : null;
      if (!parent || !parentTypes.includes(parent.type as PlanItemType)) {
        blockers.push(
          `Item ${item.id} (${item.type}) has no active ` +
            `${parentTypes.join(" or ")} parent.`
        );
      }
    }
  }
  for (const issue of params.issues) {
    // AI advisory notes never block: only a person's decision does.
    if (issue.status === "open" && issue.blocking !== false) {
      const description = issue.description?.trim();
      const detail = description ? description.slice(0, 240) :
        "Review and resolve this finding.";
      blockers.push(`Open ${issue.type} finding: ${detail}`);
    }
  }
  return blockers;
}

/** Magic-number checks for the accepted source document types. */
export const DOCUMENT_CONTENT_TYPES: Readonly<
  Record<string, {extension: string; magic: number[]}>
> = {
  "application/pdf": {extension: "pdf", magic: [0x25, 0x50, 0x44, 0x46]},
  "application/vnd.openxmlformats-officedocument.wordprocessingml.document":
    {extension: "docx", magic: [0x50, 0x4b, 0x03, 0x04]},
  "image/jpeg": {extension: "jpg", magic: [0xff, 0xd8, 0xff]},
  "image/png": {extension: "png", magic: [0x89, 0x50, 0x4e, 0x47]},
  "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet":
    {extension: "xlsx", magic: [0x50, 0x4b, 0x03, 0x04]},
};

/**
 * Whether [bytes] start with the magic number of [contentType].
 *
 * @param {string} contentType the declared type.
 * @param {Uint8Array} bytes the file's bytes.
 * @return {boolean} true when the content matches the declared type.
 */
export function contentMatchesType(
  contentType: string,
  bytes: Uint8Array
): boolean {
  const spec = DOCUMENT_CONTENT_TYPES[contentType];
  if (!spec || bytes.length < spec.magic.length) return false;
  return spec.magic.every((b, i) => bytes[i] === b);
}

/**
 * One entry per line; blank lines dropped.
 *
 * @param {string | undefined} value the multi-line text.
 * @return {string[]} the entries.
 */
function lines(value: string | undefined): string[] {
  return (value ?? "").split(/\r?\n/).map((l) => l.trim())
    .filter((l) => l.length > 0);
}

/**
 * The site's emergency information DERIVED from a verified
 * `emergencyInfo` item, in the shape the app reads from
 * `sites/{siteId}.emergency`.
 *
 * @param {Record<string, string>} fields the item's fields.
 * @return {Record<string, unknown>} the derived emergency map.
 */
export function deriveSiteEmergency(
  fields: Record<string, string>
): Record<string, unknown> {
  return {
    clinicName: fields.clinicName ?? null,
    clinicAddress: fields.clinicAddress ?? null,
    clinicPhones: lines(fields.clinicPhones),
    ambulancePhone: fields.ambulancePhone ?? null,
    otherNumbers: lines(fields.otherNumbers).map((line) => {
      const split = line.lastIndexOf(":");
      return split > 0 ?
        {label: line.slice(0, split).trim(),
          number: line.slice(split + 1).trim()} :
        {label: "Emergency", number: line};
    }),
    assemblyPoint: fields.assemblyPoint ?? null,
    firstAidKitLocation: fields.firstAidKitLocation ?? null,
    firstAiders: lines(fields.firstAiders),
    notes: fields.notes ?? null,
  };
}

/** The minimal tree view of an item for dependency walks. */
export interface TreeItem {
  id: string;
  type: PlanItemType;
  parentItemId: string | null;
  status: "active" | "withdrawn";
}

/**
 * [roots] and every active item below them — the items whose
 * verification depends on a changed, corrected or replaced item.
 *
 * @param {TreeItem[]} items every item of the version.
 * @param {string[]} roots the changed items.
 * @return {Set<string>} the roots and all their active descendants.
 */
export function withDescendants(
  items: readonly TreeItem[],
  roots: readonly string[]
): Set<string> {
  const children = new Map<string, string[]>();
  for (const item of items) {
    if (item.status !== "active" || !item.parentItemId) continue;
    const list = children.get(item.parentItemId) ?? [];
    list.push(item.id);
    children.set(item.parentItemId, list);
  }
  const out = new Set<string>();
  const queue = [...roots];
  while (queue.length > 0) {
    const id = queue.pop() as string;
    if (out.has(id)) continue;
    out.add(id);
    queue.push(...(children.get(id) ?? []));
  }
  return out;
}

/**
 * The ACTIVITY items affected by outstanding (deferred) gaps. A gap on a
 * site, work package or the emergency information affects every activity
 * beneath that scope; a gap on an activity affects it; a gap on an AHA,
 * hazard or control affects the activity above it.
 *
 * @param {TreeItem[]} items every item of the version.
 * @param {string[]} gapItemIds the items the deferred gaps name.
 * @return {string[]} the blocked activity item ids, sorted.
 */
export function blockedActivityIds(
  items: readonly TreeItem[],
  gapItemIds: readonly string[]
): string[] {
  const byId = new Map(items.map((i) => [i.id, i]));
  const blocked = new Set<string>();
  for (const id of gapItemIds) {
    let item = byId.get(id);
    if (!item) continue;
    if (item.type === "emergencyInfo") {
      item = item.parentItemId ? byId.get(item.parentItemId) : undefined;
      if (!item) continue;
    }
    if (item.type === "site" || item.type === "workPackage") {
      for (const below of withDescendants(items, [item.id])) {
        if (byId.get(below)?.type === "activity") blocked.add(below);
      }
      continue;
    }
    // activity, aha, hazard, control: walk up to the activity or site.
    let cursor: TreeItem | undefined = item;
    while (cursor && cursor.type !== "activity" && cursor.type !== "site") {
      cursor = cursor.parentItemId ? byId.get(cursor.parentItemId) : undefined;
    }
    if (cursor?.type === "activity") {
      blocked.add(cursor.id);
    } else if (cursor?.type === "site") {
      for (const below of withDescendants(items, [cursor.id])) {
        if (byId.get(below)?.type === "activity") blocked.add(below);
      }
    }
  }
  return Array.from(blocked).sort();
}

/**
 * Whether a baseline ACTIVITY may be normally scheduled or executed: not
 * while an outstanding gap blocks it. Used by R3 scheduling.
 *
 * @param {object | null | undefined} activeBaseline the site's
 * `activeBaseline` map.
 * @param {string} activityItemId the baseline activity item.
 * @return {boolean} true when nothing blocks it.
 */
export function isBaselineActivitySchedulable(
  activeBaseline: {blockedActivityItemIds?: unknown} | null | undefined,
  activityItemId: string
): boolean {
  if (!activeBaseline) return false;
  const blocked = activeBaseline.blockedActivityItemIds;
  return !(Array.isArray(blocked) && blocked.includes(activityItemId));
}
