/**
 * P6 — extraction IN PARTS (2026-12-02). One Gemini call per document,
 * all at the same time, plus — with two or more documents — a small
 * cross-check call that reads them together for conflicts and gaps
 * BETWEEN them only. Each answer is validated on its own
 * (`normalizeExtraction`), then merged:
 *
 *  - every document is extracted on its own, so a Safety Plan alone, an
 *    AHA alone, or both are each fully extracted, and the run takes as
 *    long as the slowest call rather than one call for everything (one
 *    long answer also hit the output limit on a real plan);
 *  - what a later part repeats from the Safety Plan part (the same site,
 *    work package or activity, by name) is merged into the Safety Plan's
 *    proposal: its children are attached there and the copy is dropped —
 *    so an AHA's hazards hang under the plan's activity;
 *  - a part that fails does not lose the others: the run completes with
 *    what succeeded and says which part failed. Only when every part
 *    fails does the run fail.
 *
 * Pure apart from the provider calls; no Firestore.
 */

import {createHash} from "crypto";
import {PDFDocument} from "pdf-lib";
import {
  AiExtractionProvider,
  ExtractionDocument,
  ExtractionMode,
  ExtractionResult,
  PROVIDER_ERROR_CODES,
  PageRange,
  ProviderError,
} from "./ai_extraction_provider";
import {
  FindingProposalDraft,
  ItemProposalDraft,
  NormalizedExtraction,
  SentDocument,
  comparable,
  normalizeExtraction,
} from "./ai_extraction_model";
import {PARENT_TYPES, PlanItemType} from "./safety_plan_model";

/** One call of a run. */
interface Part {
  key: string;
  label: string;
  role: string;
  mode: ExtractionMode;
  documents: ExtractionDocument[];
  pages?: PageRange;
}

/** Pages per call for a long document, and the most calls per document. */
export const PAGES_PER_PART = 3;
export const MAX_PARTS_PER_DOCUMENT = 10;

/**
 * The page ranges a document of [pageCount] pages is extracted in: one
 * call up to 4 pages; otherwise ranges of PAGES_PER_PART pages (more per
 * range for very long documents, at most MAX_PARTS_PER_DOCUMENT ranges).
 *
 * @param {number | null} pageCount the pages (null: unknown).
 * @return {Array<PageRange | undefined>} the ranges (undefined: whole).
 */
export function pageRanges(pageCount: number | null):
  Array<PageRange | undefined> {
  if (!pageCount || pageCount <= 4) return [undefined];
  const size = Math.max(PAGES_PER_PART,
    Math.ceil(pageCount / MAX_PARTS_PER_DOCUMENT));
  const out: PageRange[] = [];
  for (let from = 1; from <= pageCount; from += size) {
    out.push({from, to: Math.min(pageCount, from + size - 1)});
  }
  return out;
}

/**
 * The page count of a PDF, or null when it cannot be read (then the
 * document is sent whole and Gemini reports what it can).
 *
 * @param {ExtractionDocument} d the document.
 * @return {Promise<number | null>} the pages.
 */
export async function pageCountOf(d: ExtractionDocument):
  Promise<number | null> {
  if (d.contentType !== "application/pdf") return null;
  try {
    const pdf = await PDFDocument.load(d.bytes, {ignoreEncryption: true,
      updateMetadata: false});
    return pdf.getPageCount();
  } catch {
    return null;
  }
}

/** The merged outcome of a run's parts. */
export interface PartsOutcome {
  normalized: NormalizedExtraction;
  model: string | null;
  usage: {promptTokens: number; outputTokens: number};
  /** `partFailed:{label}:{code}` for each part that failed. */
  warnings: string[];
  /** SHA-256 of every part's answer, in part order (the audit trail). */
  responseSha256: string;
  /** Set when EVERY part failed: the first failure. */
  failure: {code: string; message: string} | null;
  parts: Array<{label: string; status: "completed" | "failed";
    code?: string; items?: number; findings?: number;
    withheldFindings?: number}>;
}

/** Document-level absence claims are false when a companion AHA was sent. */
const COMPANION_AHA_ABSENT = new RegExp([
  String.raw`\b(?:companion|corresponding|separate)\b.{0,180}` +
    String.raw`\b(?:activity hazard analysis|AHA)\b.{0,220}` +
    String.raw`\b(?:not provided|not included|missing|absent)\b`,
  String.raw`\b(?:activity hazard analysis|AHA)\b.{0,180}` +
    String.raw`\b(?:referenced|referred to)\b.{0,100}` +
    String.raw`\b(?:not provided|not included|missing|absent)\b`,
].join("|"), "i");

/**
 * Absence-only gap findings: the documents simply do not state the item.
 * The extraction rules never report absence ("Never report missing
 * ..."), so a model gap finding that only says nothing is provided /
 * detailed / specified is withheld server-side instead of becoming an
 * advisory a person must sort out. Findings that quote the source
 * itself (blank, pending, TBC, to be confirmed) do not match and stay.
 */
const ABSENCE_GAP = new RegExp([
  String.raw`\bhas no\b.{0,140}` +
    String.raw`\b(?:provided|detailed|included|corresponding)\b`,
  String.raw`\bno\b.{0,100}\b(?:provided|detailed|included)\b`,
  String.raw`\bnot specified\b`,
  String.raw`\bno (?:enclosure|addendum)\b`,
  String.raw`\bwithout (?:direct|an? corresponding)\b`,
].join("|"), "i");

/** What each part is called in warnings and on the run. */
const LABELS: Record<string, string> = {
  safetyPlan: "Safety Plan",
  aha: "AHA",
  appendix: "Appendix",
};

/**
 * The calls for [documents]: one per document, plus the cross-check when
 * there are two or more.
 *
 * @param {ExtractionDocument[]} documents the documents.
 * @param {Array<number | null>} [pageCounts] each document's pages.
 * @return {Part[]} the parts.
 */
export function planParts(documents: ExtractionDocument[],
  pageCounts: Array<number | null> = []): Part[] {
  const parts: Part[] = documents.flatMap((d, i) =>
    pageRanges(pageCounts[i] ?? null).map((pages) => ({
      key: pages ? `d${d.index}p${pages.from}` : `d${d.index}`,
      label: `${LABELS[d.role] ?? d.role} (document ${d.index}` +
        (pages ? `, pages ${pages.from}-${pages.to}` : "") + ")",
      role: d.role, mode: "full" as ExtractionMode, documents: [d],
      pages})));
  if (documents.length > 1) {
    parts.push({key: "x", label: "Cross-check", role: "crossCheck",
      mode: "crossCheck", documents});
  }
  return parts;
}

/**
 * Prefixes every local reference of a raw answer with [key], so parts
 * never collide.
 *
 * @param {unknown} raw the parsed answer.
 * @param {string} key the part key.
 * @return {unknown} the same answer with prefixed references.
 */
function prefixRefs(raw: unknown, key: string): unknown {
  const body = (raw ?? {}) as Record<string, unknown>;
  const pre = (v: unknown) => typeof v === "string" && v ? `${key}:${v}` : v;
  const items = Array.isArray(body.items) ? body.items.map((e) => {
    const it = {...(e as Record<string, unknown>)};
    it.ref = pre(it.ref);
    it.parentRef = pre(it.parentRef);
    return it;
  }) : body.items;
  const findings = Array.isArray(body.findings) ? body.findings.map((e) => {
    const f = {...(e as Record<string, unknown>)};
    if (Array.isArray(f.relatedRefs)) f.relatedRefs = f.relatedRefs.map(pre);
    return f;
  }) : body.findings;
  return {...body, items, findings};
}

/**
 * The comparable name of a mergeable item (site, package, activity).
 *
 * @param {ItemProposalDraft} item the item.
 * @return {string | null} the name, or null when not mergeable.
 */
function mergeName(item: ItemProposalDraft): string | null {
  if (!["site", "workPackage", "activity"].includes(item.type)) return null;
  const name = item.fields.name;
  return name ? comparable(name) : null;
}

/**
 * Whether two comparable names are the same thing: equal, or one
 * containing the other when the shorter is at least 12 characters
 * ("activity 1: removal of roof sheets" ~ "removal of roof sheets").
 *
 * @param {string} a a name.
 * @param {string} b another name.
 * @return {boolean} true when they match.
 */
export function sameName(a: string, b: string): boolean {
  if (a === b) return true;
  const [short, long] = a.length <= b.length ? [a, b] : [b, a];
  return short.length >= 12 && long.includes(short);
}

/**
 * Merges the parts' validated answers: the Safety Plan part (or the first
 * part) is primary; a later part's site, work package or activity with
 * the same name as a primary one is dropped and its children re-attached
 * to the primary item.
 *
 * @param {Array<{key: string, role: string, n: NormalizedExtraction}>} done
 *     the completed parts, in document order.
 * @return {NormalizedExtraction} the merged result.
 */
export function mergeParts(done: Array<{key: string; role: string;
  n: NormalizedExtraction}>): NormalizedExtraction {
  const ordered = done.map((d, i) => ({d, i})).sort((a, b) =>
    ((a.d.role === "safetyPlan" ? 0 : 1) - (b.d.role === "safetyPlan" ? 0 :
      1)) || a.i - b.i).map((x) => x.d);
  const items: ItemProposalDraft[] = [];
  const findings: FindingProposalDraft[] = [];
  const dropped: NormalizedExtraction["dropped"] = [];
  // Mergeable items already kept: type, comparable name and ref.
  const known: Array<{type: string; name: string; ref: string;
    part: string}> = [];
  let truncated = false;
  for (const part of ordered) {
    const replaced = new Map<string, string>(); // dropped ref → kept ref
    for (const item of part.n.items) {
      const name = mergeName(item);
      // Only items of EARLIER parts are merged into (never within a part).
      let kept = name ? known.find((k) => k.part !== part.key &&
        k.type === item.type && sameName(k.name, name)) : undefined;
      // An AHA repeated as a parent by a later page range: same title,
      // under the same (already merged) activity.
      if (!kept && item.type === "aha" && item.fields.title) {
        const parent = item.parentRef ?
          replaced.get(item.parentRef) ?? item.parentRef : null;
        const title = comparable(item.fields.title);
        const twin = items.find((k) => k.type === "aha" &&
          !k.ref.startsWith(`${part.key}:`) && k.parentRef === parent &&
          comparable(k.fields.title ?? "") === title);
        if (twin) {
          kept = {type: "aha", name: title, ref: twin.ref,
            part: ""};
        }
      }
      if (kept) {
        replaced.set(item.ref, kept.ref);
        continue;
      }
      if (name) {
        known.push({type: item.type, name, ref: item.ref, part: part.key});
      }
      items.push(item);
    }
    for (const item of items) {
      if (item.parentRef && replaced.has(item.parentRef)) {
        item.parentRef = replaced.get(item.parentRef) ?? null;
        item.flags = item.flags.filter((f) => f.type !== "parentUnresolved");
      }
    }
    for (const f of part.n.findings) {
      findings.push({...f, relatedRefs: f.relatedRefs
        .map((r) => replaced.get(r) ?? r)});
    }
    dropped.push(...part.n.dropped);
    truncated = truncated || part.n.truncated;
  }
  // Exactly ONE site survives: a version has one site, so duplicate
  // site proposals (the cover and page 2 read as two projects) would
  // block every descendant behind a site choice. The earliest cited
  // page is primary — the Safety Plan's opening identity — then the
  // fullest fields; fields the keeper lacks are filled from the
  // duplicates (never overwriting), genuine flags are carried over so
  // nothing is hidden, and children/findings are remapped to it.
  const sites = items.filter((i) => i.type === "site");
  if (sites.length > 1) {
    const filled = (i: ItemProposalDraft): number =>
      Object.values(i.fields).filter((v) => typeof v === "string" &&
        v.trim()).length;
    const kept = [...sites].sort((a, b) => {
      const pa = a.citation?.page ?? Number.MAX_SAFE_INTEGER;
      const pb = b.citation?.page ?? Number.MAX_SAFE_INTEGER;
      if (pa !== pb) return pa - pb;
      if (filled(a) !== filled(b)) return filled(b) - filled(a);
      return items.indexOf(a) - items.indexOf(b);
    })[0];
    for (const dup of sites) {
      if (dup === kept) continue;
      for (const [k, v] of Object.entries(dup.fields)) {
        if (typeof v === "string" && v.trim() && !kept.fields[k]?.trim()) {
          kept.fields[k] = v;
        }
      }
      for (const f of dup.flags) {
        if (!kept.flags.some((k) => k.type === f.type &&
          k.note === f.note)) kept.flags.push(f);
      }
      for (const child of items) {
        if (child.parentRef === dup.ref) child.parentRef = kept.ref;
      }
      for (const f of findings) {
        f.relatedRefs = Array.from(new Set(
          f.relatedRefs.map((r) => r === dup.ref ? kept.ref : r)));
      }
      items.splice(items.indexOf(dup), 1);
    }
  }
  const emergencies = items.filter((i) => i.type === "emergencyInfo");
  if (emergencies.length > 1) {
    const score = (i: ItemProposalDraft): [number, number] => {
      const values = Object.values(i.fields).filter(
        (v) => typeof v === "string" && v.trim());
      return [values.length, values.reduce((n, v) => n + v.length, 0)];
    };
    let kept = emergencies[0];
    for (const e of emergencies.slice(1)) {
      const [kn, kc] = score(kept);
      const [en, ec] = score(e);
      if (en > kn || (en === kn && ec > kc)) kept = e;
    }
    for (const e of emergencies) {
      if (e === kept) continue;
      for (const child of items) {
        if (child.parentRef === e.ref) child.parentRef = kept.ref;
      }
      for (const f of findings) {
        f.relatedRefs = Array.from(new Set(
          f.relatedRefs.map((r) => r === e.ref ? kept.ref : r)));
      }
      items.splice(items.indexOf(e), 1);
    }
  }
  for (const item of items) {
    if (item.type !== "activity") continue;
    if (!item.flags.some((f) => f.type === "parentUnresolved")) continue;
    const name = item.fields.name ? comparable(item.fields.name) : "";
    if (!name) continue;
    let candidates = items.filter((i) => i.type === "workPackage" &&
      i.fields.name && sameName(comparable(i.fields.name), name));
    if (candidates.length !== 1) {
      const stop = new Set(["generic", "construction", "project", "works",
        "work", "using", "prepare", "open", "close", "the", "and", "for",
        "with", "activity", "process"]);
      const toks = new Set(name.split(/[^a-z0-9]+/)
        .filter((t) => t.length >= 6 && !stop.has(t)));
      if (toks.size) {
        candidates = items.filter((i) => i.type === "workPackage" &&
          i.fields.name &&
          comparable(i.fields.name).split(/[^a-z0-9]+/)
            .some((t) => toks.has(t)));
      }
    }
    if (candidates.length === 1) {
      item.parentRef = candidates[0].ref;
      item.flags = item.flags.filter((f) => f.type !== "parentUnresolved");
    }
  }
  // Heading-grouped general-requirement chains: Safety Plan sections
  // (responsibilities, inspections, training...) were grouped under a
  // synthetic activity + an aha with the IDENTICAL heading title, but
  // the activity names no work package, stranding its whole subtree.
  // The heading is already carried by the aha, so drop the synthetic
  // activity and parent the aha directly to the site (a valid chain:
  // site -> aha -> hazard -> control). Nothing stated is lost.
  const siteRef = items.find((i) => i.type === "site")?.ref;
  if (siteRef) {
    for (const act of [...items]) {
      if (act.type !== "activity") continue;
      if (!act.flags.some((f) => f.type === "parentUnresolved")) continue;
      const kids = items.filter((i) => i.type === "aha" &&
        i.parentRef === act.ref);
      if (kids.length !== 1) continue;
      const aha = kids[0];
      if (!act.fields.name || !aha.fields.title ||
        comparable(aha.fields.title) !== comparable(act.fields.name)) {
        continue;
      }
      aha.parentRef = siteRef;
      for (const f of findings) {
        f.relatedRefs = Array.from(new Set(
          f.relatedRefs.map((r) => r === act.ref ? aha.ref : r)));
      }
      items.splice(items.indexOf(act), 1);
    }
  }
  for (const item of items) {
    if (item.type !== "hazard" && item.type !== "control") continue;
    if (!item.flags.some((f) => f.type === "parentUnresolved")) continue;
    const sep = item.ref.indexOf(":");
    if (sep <= 0) continue;
    const wanted = PARENT_TYPES[item.type as PlanItemType] ?? [];
    const candidates = items.filter((i) => wanted.includes(i.type) &&
      i.ref.startsWith(`${item.ref.slice(0, sep)}:`));
    if (candidates.length === 1) {
      item.parentRef = candidates[0].ref;
      item.flags = item.flags.filter((f) => f.type !== "parentUnresolved");
    }
  }
  const finalByRef = new Map(items.map((i) => [i.ref, i]));
  for (const item of items) {
    const wanted = PARENT_TYPES[item.type as PlanItemType] ?? [];
    if (wanted.length === 0) {
      item.parentRef = null;
      continue;
    }
    const target = item.parentRef ? finalByRef.get(item.parentRef) : undefined;
    if (target && wanted.includes(target.type)) {
      item.flags = item.flags.filter((f) => f.type !== "parentUnresolved");
      continue;
    }
    item.parentRef = null;
    const siteOnly = wanted.includes("site") && wanted.length === 1;
    if (!siteOnly && !item.flags.some((f) => f.type === "parentUnresolved")) {
      item.flags.push({type: "parentUnresolved", origin: "validator",
        note: `No ${wanted.join(" or ")} was identified for this ` +
          `${item.type}. Choose its parent when adopting.`});
    }
  }
  return {items, findings, dropped, truncated};
}

/**
 * Runs every part concurrently and merges what succeeded.
 *
 * @param {AiExtractionProvider} provider the provider.
 * @param {ExtractionDocument[]} documents the documents (already checked).
 * @param {SentDocument[]} sent the documents as citations know them.
 * @return {Promise<PartsOutcome>} the outcome.
 */
export async function extractInParts(provider: AiExtractionProvider,
  documents: ExtractionDocument[], sent: SentDocument[]):
  Promise<PartsOutcome> {
  const parts = planParts(documents,
    await Promise.all(documents.map(pageCountOf)));
  const submittedDocuments = documents.map(({title, role, fileName}) =>
    ({title, role, fileName}));
  const packageHasAha = documents.some((d) => d.role === "aha");
  // A document sent ALONE is "document 1" in its call (the model numbers
  // what it sees); its citations are mapped back to the real document.
  const callDocs = (p: Part) => p.documents.length === 1 ?
    [{...p.documents[0], index: 1}] : p.documents;
  const citable = (p: Part): SentDocument[] => p.documents.length === 1 ?
    sent.filter((d) => d.index === p.documents[0].index)
      .map((d) => ({...d, index: 1})) :
    sent;
  const settled = await Promise.allSettled(parts.map((p) =>
    provider.extract(callDocs(p), {mode: p.mode, pages: p.pages,
      submittedDocuments})));
  const done: Array<{key: string; role: string; n: NormalizedExtraction}> =
    [];
  const warnings: string[] = [];
  const report: PartsOutcome["parts"] = [];
  let model: string | null = null;
  let failure: {code: string; message: string} | null = null;
  const usage = {promptTokens: 0, outputTokens: 0};
  const hash = createHash("sha256");
  let withheldCompanionFindings = 0;
  let withheldAbsenceFindings = 0;
  settled.forEach((s, i) => {
    const part = parts[i];
    const fail = (code: string, message: string) => {
      warnings.push(`partFailed:${part.label}:${code}`);
      report.push({label: part.label, status: "failed", code});
      failure = failure ?? {code, message};
    };
    if (s.status === "rejected") {
      const e = s.reason;
      if (e instanceof ProviderError) fail(e.code, e.message);
      else fail("unavailable", PROVIDER_ERROR_CODES.unavailable);
      return;
    }
    const result: ExtractionResult = s.value;
    hash.update(`${part.key}
${result.rawText}
`);
    model = model ?? result.model;
    usage.promptTokens += result.usage?.promptTokens ?? 0;
    usage.outputTokens += result.usage?.outputTokens ?? 0;
    let parsed: unknown;
    try {
      parsed = JSON.parse(result.rawText);
    } catch {
      fail("invalidResponse", PROVIDER_ERROR_CODES.invalidResponse);
      return;
    }
    let n: NormalizedExtraction;
    try {
      n = normalizeExtraction(prefixRefs(parsed, part.key), citable(part));
    } catch {
      fail("invalidResponse", PROVIDER_ERROR_CODES.invalidResponse);
      return;
    }
    // A one-document Safety Plan call cannot establish that its companion
    // file is absent when this extraction package includes an AHA. Keep
    // activity-level gaps from the AHA and the cross-check untouched.
    // In EVERY part, an absence-only gap finding (the documents simply
    // do not state the item) is likewise withheld: the extraction rules
    // forbid reporting missing content, and such advisories only burden
    // the reviewer without telling them anything to decide.
    let withheldFindings = 0;
    {
      const findings = n.findings.filter((finding) => {
        const companionFalse = part.role === "safetyPlan" &&
          packageHasAha && finding.issueType === "gap" &&
          COMPANION_AHA_ABSENT.test(finding.description);
        const absenceOnly = finding.issueType === "gap" &&
          ABSENCE_GAP.test(finding.description);
        if (companionFalse) withheldCompanionFindings++;
        if (absenceOnly) withheldAbsenceFindings++;
        if (companionFalse || absenceOnly) withheldFindings++;
        return !companionFalse && !absenceOnly;
      });
      n = {...n, findings};
    }
    // A cross-check answers with findings only.
    if (part.mode === "crossCheck") n = {...n, items: []};
    done.push({key: part.key, role: part.role, n});
    report.push({label: part.label, status: "completed",
      items: n.items.length, findings: n.findings.length,
      ...(withheldFindings > 0 ? {withheldFindings} : {})});
  });
  if (withheldCompanionFindings > 0) {
    warnings.push("Withheld " + withheldCompanionFindings +
      " document-level companion AHA not provided finding(s): an AHA was " +
      "attached and sent. Activity-specific cross-check omissions remain.");
  }
  if (withheldAbsenceFindings > 0) {
    warnings.push("Withheld " + withheldAbsenceFindings +
      " absence-only advisory finding(s): the documents simply do not " +
      "state those items, and extraction never reports missing content.");
  }
  // Every part failed: the run fails with the first failure.
  if (done.length === 0 || done.every((d) => d.role === "crossCheck")) {
    return {normalized: {items: [], findings: [], dropped: [],
      truncated: false}, model, usage, warnings,
    failure: failure ?? {code: "unavailable",
      message: PROVIDER_ERROR_CODES.unavailable}, parts: report,
    responseSha256: hash.digest("hex")};
  }
  return {normalized: mergeParts(done), model, usage, warnings,
    failure: null, parts: report, responseSha256: hash.digest("hex")};
}
