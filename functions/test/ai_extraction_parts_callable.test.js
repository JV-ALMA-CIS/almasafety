/**
 * P6 extraction in PARTS (`ai_extraction_parts.ts`): one call per
 * document (long documents per page range), concurrently, plus a
 * cross-check; validated per part and merged. Pure — a local provider
 * stands in for Gemini; nothing is sent. SYNTHETIC content only.
 */

let parts;
let providerLib;

beforeAll(() => {
  parts = require("../lib/ai_extraction_parts");
  providerLib = require("../lib/ai_extraction_provider");
});

const doc = (index, role) => ({index, title: `SYNTHETIC ${role}`, role,
  fileName: `${role}.pdf`, contentType: "application/pdf",
  bytes: Buffer.from(`%PDF-1.4 SYNTHETIC ${role}`)});
const sent = [
  {index: 1, documentId: "dp", documentRevisionId: "rp", title: "Plan"},
  {index: 2, documentId: "da", documentRevisionId: "ra", title: "AHA"},
];

/** A provider answering by document role / mode; records calls. */
function provider(byRole) {
  const calls = [];
  return {calls, name: "gemini", model: "m", location: "test",
    async extract(documents, options) {
      const key = options && options.mode === "crossCheck" ?
        "crossCheck" : documents[0].role;
      calls.push({key, indexes: documents.map((d) => d.index),
        pages: options && options.pages,
        submittedDocuments: options && options.submittedDocuments});
      const a = byRole[key];
      if (a instanceof Error) throw a;
      return {rawText: JSON.stringify(a ?? {items: [], findings: []}),
        model: "m-1", finishReason: "STOP",
        usage: {promptTokens: 10, outputTokens: 5}};
    }};
}

const PLAN = {items: [
  {ref: "s", type: "site", fields: [{key: "name", value: "SYNTHETIC Site"}],
    sourceText: "SYNTHETIC Site", documentIndex: 1, page: 1},
  {ref: "w", parentRef: "s", type: "workPackage",
    fields: [{key: "name", value: "SYNTHETIC Roofing"}],
    sourceText: "SYNTHETIC Roofing", documentIndex: 1, page: 2},
  {ref: "a", parentRef: "w", type: "activity",
    fields: [{key: "name", value: "Activity 1: SYNTHETIC strip sheets"}],
    sourceText: "Activity 1: SYNTHETIC strip sheets", documentIndex: 1,
    page: 2},
], findings: []};
const AHA = {items: [
  {ref: "a", type: "activity",
    fields: [{key: "name", value: "SYNTHETIC strip sheets"}],
    sourceText: "SYNTHETIC strip sheets", documentIndex: 1, page: 1},
  {ref: "h", parentRef: "a", type: "aha",
    fields: [{key: "title", value: "SYNTHETIC AHA-1"}],
    sourceText: "SYNTHETIC AHA-1", documentIndex: 1, page: 1},
  {ref: "z", parentRef: "h", type: "hazard",
    fields: [{key: "description", value: "SYNTHETIC fall"}],
    sourceText: "SYNTHETIC fall", documentIndex: 1, page: 2},
], findings: [{type: "gap", description: "SYNTHETIC no rescue plan",
  documentIndex: 1, page: 2}]};
const CROSS = {items: [], findings: [{type: "conflict",
  description: "SYNTHETIC two anchors vs one", documentIndex: 2, page: 2}]};

describe("planning the parts", () => {
  test("short documents are one call; long ones are split into page " +
    "ranges, at most 10 per document", () => {
    expect(parts.pageRanges(null)).toEqual([undefined]);
    expect(parts.pageRanges(4)).toEqual([undefined]);
    expect(parts.pageRanges(5)).toEqual([{from: 1, to: 3}, {from: 4, to: 5}]);
    expect(parts.pageRanges(14)).toEqual([{from: 1, to: 3},
      {from: 4, to: 6}, {from: 7, to: 9}, {from: 10, to: 12},
      {from: 13, to: 14}]);
    const long = parts.pageRanges(100);
    expect(long).toHaveLength(10);
    expect(long[9]).toEqual({from: 91, to: 100});
  });

  test("each document is its own call; two or more add a cross-check", () => {
    expect(parts.planParts([doc(1, "safetyPlan")]).map((p) => p.mode))
      .toEqual(["full"]);
    expect(parts.planParts([doc(1, "aha")]).map((p) => p.role))
      .toEqual(["aha"]);
    expect(parts.planParts([doc(1, "safetyPlan"), doc(2, "aha")], [3, 9])
      .map((p) => p.label)).toEqual(["Safety Plan (document 1)",
      "AHA (document 2, pages 1-3)", "AHA (document 2, pages 4-6)",
      "AHA (document 2, pages 7-9)", "Cross-check"]);
  });

  test("names match exactly or when one contains the other", () => {
    expect(parts.sameName("synthetic strip sheets",
      "activity 1: synthetic strip sheets")).toBe(true);
    expect(parts.sameName("roof", "roofing works")).toBe(false);
  });

  test("single-document prompts know which companion files were submitted",
    () => {
      const planPrompt = providerLib.userPrompt([doc(1, "safetyPlan")],
        "full", undefined, [{title: "Plan", role: "safetyPlan",
          fileName: "plan.pdf"}, {title: "AHA", role: "aha",
          fileName: "aha.pdf"}]);
      expect(planPrompt).toMatch(/role: aha/);
      expect(planPrompt).toMatch(
        /Do not report a companion AHA as not provided/);
      const crossPrompt = providerLib.userPrompt([
        doc(1, "safetyPlan"), doc(2, "aha"),
      ], "crossCheck");
      expect(crossPrompt).toMatch(/a listed role=aha document is provided/i);
      expect(providerLib.SYSTEM_PROMPT)
        .toMatch(/Never report missing risk ratings/);
    });
});

describe("extracting in parts", () => {
  test("Safety Plan and AHA are extracted concurrently and merged: the " +
    "AHA's activity is the plan's, its hazards attach there; a document " +
    "alone is document 1 and its citations map back", async () => {
    const p = provider({safetyPlan: PLAN, aha: AHA, crossCheck: CROSS});
    const o = await parts.extractInParts(p,
      [doc(1, "safetyPlan"), doc(2, "aha")], sent);
    expect(o.failure).toBeNull();
    expect(p.calls.map((c) => `${c.key}:${c.indexes.join(",")}`).sort())
      .toEqual(["aha:1", "crossCheck:1,2", "safetyPlan:1"]);
    const items = o.normalized.items;
    expect(items.filter((i) => i.type === "activity")).toHaveLength(1);
    const act = items.find((i) => i.type === "activity");
    const aha = items.find((i) => i.type === "aha");
    expect(aha.parentRef).toBe(act.ref);
    expect(aha.flags.map((f) => f.type)).not.toContain("parentUnresolved");
    // The AHA part cited "document 1": it is the AHA, never the plan.
    expect(aha.citation.documentRevisionId).toBe("ra");
    expect(act.citation.documentRevisionId).toBe("rp");
    expect(o.normalized.findings.map((f) => f.issueType).sort())
      .toEqual(["conflict", "gap"]);
    expect(o.usage).toEqual({promptTokens: 30, outputTokens: 15});
    expect(o.responseSha256).toMatch(/^[0-9a-f]{64}$/);
  });

  test("an AHA alone is fully extracted", async () => {
    const o = await parts.extractInParts(provider({aha: AHA}),
      [doc(1, "aha")], [{index: 1, documentId: "da",
        documentRevisionId: "ra", title: "AHA"}]);
    expect(o.failure).toBeNull();
    expect(o.normalized.items.map((i) => i.type))
      .toEqual(["activity", "aha", "hazard"]);
  });

  test("a plan-only false claim that the companion AHA is not provided " +
    "is withheld when an AHA file was sent; activity findings remain",
  async () => {
    const falsePlanFinding = {items: PLAN.items, findings: [{type: "gap",
      description: "Companion Activity Hazard Analysis document DEMO-AHA-001 " +
        "is referenced but not provided.", documentIndex: 1, page: 2}]};
    const p = provider({safetyPlan: falsePlanFinding, aha: AHA,
      crossCheck: CROSS});
    const o = await parts.extractInParts(p,
      [doc(1, "safetyPlan"), doc(2, "aha")], sent);
    expect(o.normalized.findings.map((f) => f.description)).toEqual([
      "SYNTHETIC no rescue plan", "SYNTHETIC two anchors vs one",
    ]);
    expect(o.warnings.join(" ")).toMatch(/AHA was attached and sent/);
    expect(o.parts.find((x) => x.label.startsWith("Safety Plan")))
      .toMatchObject({withheldFindings: 1, findings: 0});
    expect(p.calls[0].submittedDocuments).toEqual([
      {title: "SYNTHETIC safetyPlan", role: "safetyPlan",
        fileName: "safetyPlan.pdf"},
      {title: "SYNTHETIC aha", role: "aha", fileName: "aha.pdf"},
    ]);
  });

  test("a failed part does not lose the others; all failing fails the " +
    "run", async () => {
    const o = await parts.extractInParts(provider({safetyPlan: PLAN,
      aha: new providerLib.ProviderError("truncated", "cut off"),
      crossCheck: CROSS}), [doc(1, "safetyPlan"), doc(2, "aha")], sent);
    expect(o.failure).toBeNull();
    expect(o.warnings).toEqual(["partFailed:AHA (document 2):truncated"]);
    expect(o.normalized.items).toHaveLength(3);
    const all = await parts.extractInParts(provider({
      safetyPlan: new providerLib.ProviderError("rateLimited", "busy")}),
    [doc(1, "safetyPlan")], sent);
    expect(all.failure).toMatchObject({code: "rateLimited"});
  });

  test("an AHA repeated by a later page range merges into the first",
    () => {
      const first = {items: [
        {kind: "item", ref: "p1:a", parentRef: null, type: "activity",
          fields: {name: "SYNTHETIC task"}, sourceText: "x", flags: [],
          citation: {}},
        {kind: "item", ref: "p1:h", parentRef: "p1:a", type: "aha",
          fields: {title: "SYNTHETIC AHA"}, sourceText: "x", flags: [],
          citation: {}},
      ], findings: [], dropped: [], truncated: false};
      const later = {items: [
        {kind: "item", ref: "p2:a", parentRef: null, type: "activity",
          fields: {name: "SYNTHETIC task"}, sourceText: "x", flags: [],
          citation: {}},
        {kind: "item", ref: "p2:h", parentRef: "p2:a", type: "aha",
          fields: {title: "SYNTHETIC AHA"}, sourceText: "x", flags: [],
          citation: {}},
        {kind: "item", ref: "p2:z", parentRef: "p2:h", type: "hazard",
          fields: {description: "SYNTHETIC later hazard"}, sourceText: "x",
          flags: [], citation: {}},
      ], findings: [], dropped: [], truncated: false};
      const m = parts.mergeParts([{key: "p1", role: "aha", n: first},
        {key: "p2", role: "aha", n: later}]);
      expect(m.items.map((i) => i.ref)).toEqual(["p1:a", "p1:h", "p2:z"]);
      expect(m.items[2].parentRef).toBe("p1:h");
    });
});
