/**
 * P6 — turns the model's UNTRUSTED JSON into reviewable PROPOSALS.
 *
 * Pure and deterministic (no Firestore). Every value is validated against
 * the same rules as a hand-transcribed item (`validateItemFields`), every
 * proposal must cite a document that was sent and a page, and nothing is
 * repaired or invented:
 *  - an entry that cannot be a valid item is DROPPED and counted with its
 *    reason (reported on the run, never silently);
 *  - a value that is not word-for-word in the quoted source text is KEPT
 *    but flagged `notVerbatim`, so the Admin checks it against the page;
 *  - a control type is a classification made by the model, flagged
 *    `aiClassification` for the Admin to confirm;
 *  - a missing or wrong parent is flagged `parentUnresolved` (the Admin
 *    chooses the parent when adopting);
 *  - the model's own ambiguity / missing / conflict flags are kept.
 * Findings become ADVISORY proposals, each in one category — extraction
 * uncertainty, source inconsistency, or something the source itself states
 * is incomplete. The AI never judges the documents against best practice.
 * A finding never blocks anything: only a person choosing to raise one
 * creates a (blocking) review issue.
 */

import {
  FINDING_CATEGORIES,
  FindingCategory,
  ISSUE_TYPE_OF_CATEGORY,
  PARENT_TYPES,
  PlanItemType,
  validateItemFields,
} from "./safety_plan_model";

/**
 * Item types extraction proposes — the whole operational structure,
 * including the site (with the project identity) and its emergency
 * arrangements (2026-12-02: the documents establish project and site).
 */
export const EXTRACTED_TYPES = [
  "site",
  "emergencyInfo",
  "workPackage",
  "activity",
  "aha",
  "hazard",
  "control",
] as const;
export type ExtractedType = (typeof EXTRACTED_TYPES)[number];

/** The fields each extracted type may take from the model. */
const FIELD_KEYS: Record<ExtractedType, string[]> = {
  site: ["name", "code", "location", "description", "projectName",
    "projectCode", "client", "scopeOfWork"],
  emergencyInfo: ["clinicName", "clinicAddress", "clinicPhones",
    "ambulancePhone", "otherNumbers", "assemblyPoint",
    "firstAidKitLocation", "firstAiders", "notes"],
  workPackage: ["name", "trade", "workTypes", "description"],
  activity: ["name", "description", "sequence", "dependencies",
    "equipment", "workTypes"],
  aha: ["title", "description"],
  hazard: ["description", "riskRating"],
  control: ["description", "controlType"],
};

/** Every field key the model may use, for the response schema. */
export const ALL_FIELD_KEYS: readonly string[] = Array.from(new Set(
  Object.values(FIELD_KEYS).flat()));

/** Fields that are classifications, not quoted text. */
const CLASSIFICATIONS = new Set(["controlType", "workTypes"]);

export const MAX_ITEM_PROPOSALS = 400;
export const MAX_FINDING_PROPOSALS = 100;
const MAX_FLAGS = 10;
const MODEL_FLAG_TYPES = ["ambiguity", "missing", "conflict"];

/** A document that was sent, by its 1-based index. */
export interface SentDocument {
  index: number;
  documentId: string;
  documentRevisionId: string;
  title: string;
}

/** A flag on a proposal. */
export interface ProposalFlag {
  type: string;
  note: string;
  /** "model" — raised by Gemini; "validator" — raised by this server. */
  origin: "model" | "validator";
}

/** A citation as stored on a proposal. */
export interface ProposalCitation {
  documentRevisionId: string;
  documentId: string;
  documentTitle: string;
  page: number;
  section: string | null;
}

/** An item proposal, before it gets a Firestore id. */
export interface ItemProposalDraft {
  kind: "item";
  ref: string;
  parentRef: string | null;
  type: ExtractedType;
  fields: Record<string, string>;
  sourceText: string;
  citation: ProposalCitation;
  flags: ProposalFlag[];
}

/** A finding proposal. */
export interface FindingProposalDraft {
  kind: "finding";
  /** What the finding is about (see FINDING_CATEGORIES). */
  category: FindingCategory;
  /** The review-issue type it becomes if a person raises it. */
  issueType: string;
  description: string;
  citation: ProposalCitation;
  relatedRefs: string[];
}

/** The validated outcome of one response. */
export interface NormalizedExtraction {
  items: ItemProposalDraft[];
  findings: FindingProposalDraft[];
  dropped: Array<{index: number; kind: "item" | "finding"; reason: string}>;
  truncated: boolean;
}

/**
 * Lower-case, unify quotes/dashes and collapse whitespace — so a verbatim
 * copy matches regardless of line breaks or typographic punctuation.
 *
 * @param {string} text the text.
 * @return {string} the comparable form.
 */
export function comparable(text: string): string {
  return text
    .normalize("NFKC")
    .toLowerCase()
    .replace(/[‘’‚‛′]/g, "'")
    .replace(/[“”„‟″]/g, "\"")
    .replace(/[‐-―−]/g, "-")
    .replace(/\s+/g, " ")
    .trim()
    .replace(/^[\s.,;:!?"'()[\]-]+|[\s.,;:!?"'()[\]-]+$/g, "");
}

/**
 * Whether [value] appears word for word in [source].
 *
 * @param {string} value the value.
 * @param {string} source the quoted source.
 * @return {boolean} true if verbatim.
 */
export function isVerbatim(value: string, source: string): boolean {
  const v = comparable(value);
  return v.length > 0 && comparable(source).includes(v);
}

/**
 * A trimmed string of at most [max] characters, or null.
 *
 * @param {unknown} raw the value.
 * @param {number} max the limit.
 * @return {string | null} the string.
 */
function text(raw: unknown, max: number): string | null {
  if (typeof raw !== "string") return null;
  const t = raw.trim();
  return t && t.length <= max ? t : null;
}

/**
 * Resolves a citation against the documents sent.
 *
 * @param {Record<string, unknown>} raw the entry.
 * @param {SentDocument[]} documents the documents sent.
 * @return {ProposalCitation | string} the citation, or why it is invalid.
 */
function citationOf(
  raw: Record<string, unknown>, documents: SentDocument[]
): ProposalCitation | string {
  const doc = documents.find((d) => d.index === raw.documentIndex);
  if (!doc) return "cites a document that was not sent";
  const page = raw.page;
  if (typeof page !== "number" || !Number.isInteger(page) || page < 1 ||
    page > 5000) {
    return "has no valid page number";
  }
  const section = raw.section === undefined || raw.section === null ?
    null : text(raw.section, 120);
  return {documentRevisionId: doc.documentRevisionId,
    documentId: doc.documentId, documentTitle: doc.title, page, section};
}

/** Older response types, read as the category they correspond to. */
const LEGACY_FINDING_TYPES: Readonly<Record<string, FindingCategory>> = {
  ambiguity: "extractionUncertainty",
  conflict: "sourceInconsistency",
  gap: "sourceStatedIncomplete",
};

/**
 * The category of a model finding type (current or legacy), or null.
 *
 * @param {unknown} type the model's type.
 * @return {FindingCategory | null} the category.
 */
export function findingCategoryOf(type: unknown): FindingCategory | null {
  if (typeof type !== "string") return null;
  if ((FINDING_CATEGORIES as readonly string[]).includes(type)) {
    return type as FindingCategory;
  }
  return LEGACY_FINDING_TYPES[type] ?? null;
}

/**
 * Validates a parsed model response into proposals.
 *
 * @param {unknown} raw the parsed JSON.
 * @param {SentDocument[]} documents the documents that were sent.
 * @return {NormalizedExtraction} the proposals and what was dropped.
 */
export function normalizeExtraction(
  raw: unknown, documents: SentDocument[]
): NormalizedExtraction {
  const body = (raw ?? {}) as Record<string, unknown>;
  const rawItems = Array.isArray(body.items) ? body.items : null;
  const rawFindings = Array.isArray(body.findings) ? body.findings : null;
  if (!rawItems || !rawFindings) {
    throw new Error("The response has no items/findings lists.");
  }
  const out: NormalizedExtraction = {items: [], findings: [], dropped: [],
    truncated: rawItems.length > MAX_ITEM_PROPOSALS ||
      rawFindings.length > MAX_FINDING_PROPOSALS};
  const seenRefs = new Set<string>();

  rawItems.slice(0, MAX_ITEM_PROPOSALS).forEach((entry, index) => {
    const e = (entry ?? {}) as Record<string, unknown>;
    const drop = (reason: string): void => {
      out.dropped.push({index, kind: "item", reason});
    };
    const ref = text(e.ref, 64);
    if (!ref) return drop("has no reference");
    if (seenRefs.has(ref)) return drop(`repeats the reference "${ref}"`);
    const type = e.type;
    if (!(EXTRACTED_TYPES as readonly unknown[]).includes(type)) {
      return drop("has an unknown type");
    }
    const t = type as ExtractedType;
    const sourceText = text(e.sourceText, 4000);
    if (!sourceText) return drop("has no source text");
    const citation = citationOf(e, documents);
    if (typeof citation === "string") return drop(citation);

    // Values come as a list of {key, value} (the response schema since
    // 2026-12-02) or, for older answers, as top-level properties.
    const listed: Record<string, unknown> = {};
    if (Array.isArray(e.fields)) {
      for (const f of e.fields as unknown[]) {
        const kv = (f ?? {}) as Record<string, unknown>;
        if (typeof kv.key === "string" && !(kv.key in listed)) {
          listed[kv.key] = kv.value;
        }
      }
    }
    const candidate: Record<string, unknown> = {};
    for (const key of FIELD_KEYS[t]) {
      const value = listed[key] ?? e[key];
      if (typeof value === "string" && value.trim()) {
        candidate[key] = value.trim();
      }
    }
    let fields: Record<string, string>;
    try {
      fields = validateItemFields(t as PlanItemType, candidate);
    } catch (err) {
      return drop((err as Error).message);
    }

    const flags: ProposalFlag[] = [];
    if (Array.isArray(e.flags)) {
      for (const f of e.flags.slice(0, MAX_FLAGS)) {
        const flag = (f ?? {}) as Record<string, unknown>;
        const note = text(flag.note, 500);
        if (MODEL_FLAG_TYPES.includes(flag.type as string) && note) {
          flags.push({type: flag.type as string, note, origin: "model"});
        }
      }
    }
    for (const [key, value] of Object.entries(fields)) {
      if (CLASSIFICATIONS.has(key)) {
        flags.push({type: "aiClassification", origin: "validator",
          note: `"${key}: ${value}" is the model's classification, not ` +
            "source wording. Confirm it."});
      } else if (!isVerbatim(value, sourceText)) {
        flags.push({type: "notVerbatim", origin: "validator",
          note: `"${key}" is not word-for-word in the quoted source text. ` +
            "Check it against the page before adopting."});
      }
    }
    seenRefs.add(ref);
    out.items.push({kind: "item", ref,
      parentRef: text(e.parentRef, 64), type: t, fields, sourceText,
      citation, flags});
  });

  // Parents: must be another proposal of the right type.
  const byRef = new Map(out.items.map((i) => [i.ref, i]));
  for (const item of out.items) {
    const wanted = PARENT_TYPES[item.type as PlanItemType];
    if (wanted.length === 0) {
      item.parentRef = null;
      continue;
    }
    const parent = item.parentRef ? byRef.get(item.parentRef) : undefined;
    if (parent && wanted.includes(parent.type)) continue;
    if (wanted.includes("site") && wanted.length === 1) {
      item.parentRef = null;
      continue;
    }
    if (!parent || !wanted.includes(parent.type)) {
      if (parent) item.parentRef = null;
      item.flags.push({type: "parentUnresolved", origin: "validator",
        note: `No ${wanted.join(" or ")} was identified for this ` +
          `${item.type}. Choose its parent when adopting.`});
    }
  }

  rawFindings.slice(0, MAX_FINDING_PROPOSALS).forEach((entry, index) => {
    const e = (entry ?? {}) as Record<string, unknown>;
    const drop = (reason: string): void => {
      out.dropped.push({index, kind: "finding", reason});
    };
    const category = findingCategoryOf(e.type);
    if (!category) return drop("has an unknown finding type");
    const description = text(e.description, 2000);
    if (!description) return drop("has no description");
    const citation = citationOf(e, documents);
    if (typeof citation === "string") return drop(citation);
    const relatedRefs = Array.isArray(e.relatedRefs) ?
      Array.from(new Set(e.relatedRefs.filter((r): r is string =>
        typeof r === "string" && byRef.has(r)))).slice(0, 50) :
      [];
    out.findings.push({kind: "finding", category,
      issueType: ISSUE_TYPE_OF_CATEGORY[category], description, citation,
      relatedRefs});
  });
  return out;
}
