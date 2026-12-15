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

  test("merge repair: an orphan activity attaches to the same-named " +
    "work package; duplicate emergency info keeps the fuller one; " +
    "dangling and wrong-type parents are unlinked and flagged", () => {
    const unres = [{type: "parentUnresolved", origin: "validator",
      note: "SYNTHETIC"}];
    const plan = {items: [
      {kind: "item", ref: "p1:s", parentRef: null, type: "site",
        fields: {name: "SYNTHETIC Site"}, sourceText: "x", flags: [],
        citation: {}},
      {kind: "item", ref: "p1:w", parentRef: "p1:s", type: "workPackage",
        fields: {name: "SYNTHETIC Demolition"}, sourceText: "x", flags: [],
        citation: {}},
      {kind: "item", ref: "p1:e", parentRef: "p1:s", type: "emergencyInfo",
        fields: {clinicName: "SYNTHETIC Clinic",
          clinicAddress: "SYNTHETIC Address",
          firstAiders: "SYNTHETIC Person"},
        sourceText: "x", flags: [], citation: {}},
    ], findings: [{kind: "finding", category: "sourceInconsistency",
      issueType: "conflict", description: "SYNTHETIC", citation: {},
      relatedRefs: ["p2:e"]}], dropped: [], truncated: false};
    const aha = {items: [
      {kind: "item", ref: "p2:a", parentRef: null, type: "activity",
        fields: {name: "SYNTHETIC Demolition"}, sourceText: "x",
        flags: unres, citation: {}},
      {kind: "item", ref: "p2:h", parentRef: "p2:a", type: "aha",
        fields: {title: "SYNTHETIC Demolition AHA"}, sourceText: "x",
        flags: [], citation: {}},
      {kind: "item", ref: "p2:e", parentRef: "p1:s", type: "emergencyInfo",
        fields: {firstAiders: "SYNTHETIC Person"}, sourceText: "x",
        flags: [], citation: {}},
      {kind: "item", ref: "p2:z", parentRef: "p2:ghost", type: "hazard",
        fields: {description: "SYNTHETIC fall"}, sourceText: "x",
        flags: unres, citation: {}},
      {kind: "item", ref: "p2:c", parentRef: "p2:a", type: "control",
        fields: {description: "SYNTHETIC do"}, sourceText: "x",
        flags: [], citation: {}},
    ], findings: [], dropped: [], truncated: false};
    const m = parts.mergeParts([{key: "p1", role: "safetyPlan", n: plan},
      {key: "p2", role: "aha", n: aha}]);
    const act = m.items.find((i) => i.ref === "p2:a");
    expect(act.parentRef).toBe("p1:w");
    expect(act.flags.map((f) => f.type)).not.toContain("parentUnresolved");
    expect(m.items.filter((i) => i.type === "emergencyInfo")
      .map((i) => i.ref)).toEqual(["p1:e"]);
    expect(m.findings[0].relatedRefs).toEqual(["p1:e"]);
    const hz = m.items.find((i) => i.ref === "p2:z");
    // Its dangling ref never resolved, but its part holds exactly one
    // AHA, so the single-candidate repair attaches it there.
    expect(hz.parentRef).toBe("p2:h");
    expect(hz.flags.map((f) => f.type)).not.toContain("parentUnresolved");
    const ctl = m.items.find((i) => i.ref === "p2:c");
    expect(ctl.parentRef).toBeNull();
    expect(ctl.flags.map((f) => f.type)).toContain("parentUnresolved");
  });

  test("an AHA activity the model left parentless attaches to the " +
    "same-named plan work package through the full pipeline; a " +
    "parentless control stays flagged for a person", async () => {
    const plan2 = {items: [
      {ref: "s", type: "site",
        fields: [{key: "name", value: "SYNTHETIC Site"}],
        sourceText: "SYNTHETIC Site", documentIndex: 1, page: 1},
      {ref: "w", parentRef: "s", type: "workPackage",
        fields: [{key: "name", value: "SYNTHETIC Demolition"}],
        sourceText: "SYNTHETIC Demolition", documentIndex: 1, page: 2},
    ], findings: []};
    const aha2 = {items: [
      {ref: "a", type: "activity",
        fields: [{key: "name", value: "SYNTHETIC Demolition"}],
        sourceText: "SYNTHETIC Demolition", documentIndex: 1, page: 1},
      {ref: "h", parentRef: "a", type: "aha",
        fields: [{key: "title", value: "SYNTHETIC Demolition AHA"}],
        sourceText: "SYNTHETIC Demolition AHA", documentIndex: 1, page: 1},
      {ref: "c", type: "control",
        fields: [{key: "description",
          value: "SYNTHETIC generic inspection requirement"}],
        sourceText: "SYNTHETIC generic inspection requirement",
        documentIndex: 1, page: 2},
    ], findings: []};
    const o = await parts.extractInParts(
      provider({safetyPlan: plan2, aha: aha2}),
      [doc(1, "safetyPlan"), doc(2, "aha")], sent);
    expect(o.failure).toBeNull();
    const wp = o.normalized.items.find((i) => i.type === "workPackage");
    const act = o.normalized.items.find((i) => i.type === "activity");
    expect(act.parentRef).toBe(wp.ref);
    expect(act.flags.map((f) => f.type)).not.toContain("parentUnresolved");
    const ctl = o.normalized.items.find((i) => i.type === "control");
    expect(ctl.parentRef).toBeNull();
    expect(ctl.flags.map((f) => f.type)).toContain("parentUnresolved");
  });

  test("merge repair: step activities attach to the unique work " +
    "package sharing a distinctive name token; ambiguous tokens " +
    "stay flagged", () => {
    const unres = [{type: "parentUnresolved", origin: "validator",
      note: "SYNTHETIC"}];
    const item = (ref, parentRef, type, fields, flags = []) => ({
      kind: "item", ref, parentRef, type, fields, sourceText: "x",
      flags, citation: {},
    });
    const plan = {items: [
      item("p1:s", null, "site", {name: "SYNTHETIC Site"}),
      item("p1:w1", "p1:s", "workPackage",
        {name: "Scaffolding / Fall Protection"}),
      item("p1:w2", "p1:s", "workPackage",
        {name: "GENERIC AHA - Excavation / Trenching"}),
      item("p1:w3", "p1:s", "workPackage", {name: "Electrical"}),
      item("p1:w4", "p1:s", "workPackage",
        {name: "GENERIC AHA - Electrical"}),
    ], findings: [], dropped: [], truncated: false};
    const acts = {items: [
      item("p2:a1", null, "activity", {name: "Use of Scaffolding"}, unres),
      item("p2:a2", null, "activity",
        {name: "Prepare the excavation / trench work area."}, unres),
      item("p2:a3", null, "activity", {name: "Electrical work"}, unres),
    ], findings: [], dropped: [], truncated: false};
    const m = parts.mergeParts([{key: "p1", role: "safetyPlan", n: plan},
      {key: "p2", role: "aha", n: acts}]);
    const byRef = (r) => m.items.find((i) => i.ref === r);
    expect(byRef("p2:a1").parentRef).toBe("p1:w1");
    expect(byRef("p2:a1").flags.map((f) => f.type))
      .not.toContain("parentUnresolved");
    expect(byRef("p2:a2").parentRef).toBe("p1:w2");
    expect(byRef("p2:a3").parentRef).toBeNull();
    expect(byRef("p2:a3").flags.map((f) => f.type))
      .toContain("parentUnresolved");
  });

  test("merge: duplicate sites collapse to the earliest-page one, " +
    "missing fields filled, children and findings remapped, conflict " +
    "flag carried over", () => {
    const conflict = [{type: "conflict", origin: "model",
      note: "SYNTHETIC differs on page 2"}];
    const item = (ref, parentRef, type, fields, page, flags = []) => ({
      kind: "item", ref, parentRef, type, fields, sourceText: "x",
      flags, citation: {page},
    });
    const part1 = {items: [
      item("p1:s1", null, "site", {name: "SYNTHETIC Site",
        location: "SYNTHETIC Town", projectName: "SYNTHETIC Project",
        client: "SYNTHETIC Client"}, 1, conflict),
      item("p1:s2", null, "site", {name: "SYNTHETIC Cover Site",
        location: "SYNTHETIC Town", projectName: "SYNTHETIC Project"}, 1),
      item("p1:w1", "p1:s1", "workPackage", {name: "SYNTHETIC one"}, 3),
      item("p1:w2", "p1:s2", "workPackage", {name: "SYNTHETIC two"}, 3),
    ], findings: [{kind: "finding", category: "sourceInconsistency",
      issueType: "conflict", description: "SYNTHETIC site names",
      citation: {}, relatedRefs: ["p1:s2", "p2:s3"]}],
    dropped: [], truncated: false};
    const part2 = {items: [
      item("p2:s3", null, "site", {name: "SYNTHETIC Other Site",
        location: "SYNTHETIC Elsewhere",
        scopeOfWork: "SYNTHETIC scope from page 2"}, 2, conflict),
      item("p2:w3", "p2:s3", "workPackage", {name: "SYNTHETIC three"}, 4),
    ], findings: [], dropped: [], truncated: false};
    const m = parts.mergeParts([{key: "p1", role: "safetyPlan", n: part1},
      {key: "p2", role: "aha", n: part2}]);
    const sites = m.items.filter((i) => i.type === "site");
    expect(sites).toHaveLength(1);
    expect(sites[0].ref).toBe("p1:s1");
    expect(sites[0].fields.scopeOfWork).toBe("SYNTHETIC scope from page 2");
    expect(sites[0].flags.map((f) => f.type)).toContain("conflict");
    expect(m.items.filter((i) => i.type === "workPackage")
      .map((i) => i.parentRef)).toEqual(["p1:s1", "p1:s1", "p1:s1"]);
    expect(m.findings[0].relatedRefs).toEqual(["p1:s1"]);
  });

  test("absence-only gap findings are withheld in every part; a " +
    "source-quoted blank stays", async () => {
    const plan3 = {items: PLAN.items, findings: [
      {type: "gap", description: "Task SYNTHETIC strip sheets has no " +
      "Activity Hazard Analysis provided on pages 3 to 4.",
      documentIndex: 1, page: 3},
      {type: "gap", description: "Emergency numbers are not specified " +
        "on pages 1 to 3.", documentIndex: 1, page: 1},
      {type: "gap", description: "SYNTHETIC contract number is left " +
        "blank ('Contract No.:').", documentIndex: 1, page: 1},
    ]};
    const o = await parts.extractInParts(
      provider({safetyPlan: plan3, aha: AHA, crossCheck: CROSS}),
      [doc(1, "safetyPlan"), doc(2, "aha")], sent);
    expect(o.failure).toBeNull();
    expect(o.normalized.findings.map((f) => f.description)).toEqual([
      "SYNTHETIC contract number is left blank ('Contract No.:').",
      "SYNTHETIC no rescue plan",
      "SYNTHETIC two anchors vs one",
    ]);
    expect(o.warnings.join(" ")).toMatch(/absence-only/);
    expect(o.parts.find((x) => x.label.startsWith("Safety Plan")))
      .toMatchObject({withheldFindings: 2});
  });

  test("merge repair: a heading-grouped orphan activity (identical " +
    "title to its only aha child) is dropped and the aha reparents " +
    "to the site; a differently-titled orphan activity stays", () => {
    const unresolved = [{type: "parentUnresolved", origin: "validator",
      note: "SYNTHETIC"}];
    const item = (ref, parentRef, type, fields, flags = []) => ({
      kind: "item", ref, parentRef, type, fields, sourceText: "x",
      flags, citation: {},
    });
    const part = {items: [
      item("p1:site", null, "site", {name: "SYNTHETIC Site"}),
      item("p1:act", null, "activity",
        {name: "4. RESPONSIBILITIES AND LINES OF AUTHORITY"}, unresolved),
      item("p1:aha", "p1:act", "aha",
        {title: "4. RESPONSIBILITIES AND LINES OF AUTHORITY"}),
      item("p1:haz", "p1:aha", "hazard", {description: "SYNTHETIC duty"}),
      item("p1:ctl", "p1:haz", "control", {description: "SYNTHETIC do it"}),
      item("p1:act2", null, "activity", {name: "Real orphan task"},
        unresolved),
      item("p1:aha2", "p1:act2", "aha", {title: "Different title"}),
    ], findings: [], dropped: [], truncated: false};
    const m = parts.mergeParts([{key: "p1", role: "safetyPlan", n: part}]);
    expect(m.items.map((i) => i.ref)).not.toContain("p1:act");
    const aha = m.items.find((i) => i.ref === "p1:aha");
    expect(aha.parentRef).toBe("p1:site");
    expect(m.items.map((i) => i.ref)).toContain("p1:act2");
    const ctl = m.items.find((i) => i.ref === "p1:ctl");
    expect(ctl.flags.map((f) => f.type)).not.toContain("parentUnresolved");
  });

  test("merge repair: parentless controls attach when their part " +
    "holds exactly one hazard; two hazards leave them flagged", () => {
    const unres = [{type: "parentUnresolved", origin: "validator",
      note: "SYNTHETIC"}];
    const item = (ref, parentRef, type, fields, flags = []) => ({
      kind: "item", ref, parentRef, type, fields, sourceText: "x",
      flags, citation: {},
    });
    const part2 = {items: [
      item("p2:hz", null, "hazard", {description: "SYNTHETIC fall"}, unres),
      item("p2:c1", null, "control",
        {description: "SYNTHETIC guard the edge"}, unres),
      item("p2:c2", null, "control",
        {description: "SYNTHETIC inspect the ladder"}, unres),
    ], findings: [], dropped: [], truncated: false};
    const part3 = {items: [
      item("p3:aha", null, "aha", {title: "SYNTHETIC AHA"}),
      item("p3:h1", "p3:aha", "hazard", {description: "SYNTHETIC one"}),
      item("p3:h2", "p3:aha", "hazard", {description: "SYNTHETIC two"}),
      item("p3:c3", null, "control",
        {description: "SYNTHETIC ambiguous control"}, unres),
    ], findings: [], dropped: [], truncated: false};
    const m = parts.mergeParts([{key: "p2", role: "safetyPlan", n: part2},
      {key: "p3", role: "aha", n: part3}]);
    const byRef = (r) => m.items.find((i) => i.ref === r);
    expect(byRef("p2:c1").parentRef).toBe("p2:hz");
    expect(byRef("p2:c2").parentRef).toBe("p2:hz");
    expect(byRef("p2:c1").flags.map((f) => f.type))
      .not.toContain("parentUnresolved");
    expect(byRef("p2:hz").parentRef).toBeNull();
    expect(byRef("p2:hz").flags.map((f) => f.type))
      .toContain("parentUnresolved");
    expect(byRef("p3:c3").parentRef).toBeNull();
    expect(byRef("p3:c3").flags.map((f) => f.type))
      .toContain("parentUnresolved");
  });
});
