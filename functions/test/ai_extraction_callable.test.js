/**
 * P6 — Gemini AI extraction into reviewable proposals
 * (`ai_extraction_callable.ts`, `ai_extraction_model.ts`,
 * `ai_extraction_provider.ts`).
 *
 * NOTHING IS SENT TO GOOGLE: the provider is a local mock
 * (`setAiProviderForTesting`) and the Vertex adapter is exercised with a
 * mocked `fetch`. Every document is a SYNTHETIC fixture. Runs against the
 * Firestore and Storage emulators (`npm run test:callables`).
 */

const {createHash} = require("crypto");
const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");
const {getStorage} = require("firebase-admin/storage");
const ExcelJS = require("exceljs");

const PROJECT_ID = "jva-safety-rules-test";
const BUCKET = `${PROJECT_ID}.appspot.com`;
const ORG = "org-jv";
const RUNTIME_SA = "ai-extraction-runtime@jva-safety-rules-test.iam." +
  "gserviceaccount.com";
const O = `organizations/${ORG}`;

let app;
let db;
let bucket;
let plan;
let docs;
let ai;
let model;
let provider;
let gantt;

beforeAll(() => {
  process.env.GCLOUD_PROJECT = PROJECT_ID;
  // P15: the callable refuses without its dedicated runtime configuration;
  // these SYNTHETIC values stand in for the deploy parameters.
  process.env.AI_EXTRACTION_SERVICE_ACCOUNT = RUNTIME_SA;
  process.env.AI_EXTRACTION_FUNCTION_REGION = "europe-west4";
  // The deploy switch: these tests exercise the callable itself, so it is
  // deliberately included (restored in afterAll).
  process.env.AI_EXTRACTION_DEPLOY = "enabled";
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
  }
  if (!process.env.FIREBASE_STORAGE_EMULATOR_HOST) {
    process.env.FIREBASE_STORAGE_EMULATOR_HOST = "127.0.0.1:9199";
  }
  app = getApps()[0] ??
    initializeApp({projectId: PROJECT_ID, storageBucket: BUCKET});
  db = getFirestore(app);
  bucket = getStorage(app).bucket(BUCKET);
  plan = require("../lib/safety_plan_callable");
  docs = require("../lib/safety_plan_document_callable");
  ai = require("../lib/ai_extraction_callable");
  gantt = require("../lib/gantt_extraction_callable");
  model = require("../lib/ai_extraction_model");
  provider = require("../lib/ai_extraction_provider");
});

afterAll(async () => {
  delete process.env.AI_EXTRACTION_DEPLOY;
  delete process.env.AI_EXTRACTION_SERVICE_ACCOUNT;
  delete process.env.AI_EXTRACTION_FUNCTION_REGION;
  provider.setAiProviderForTesting(null);
  if (app) await deleteApp(app);
});

/**
 * Extraction runs in PARTS (one call per document, plus a cross-check):
 * turns a combined answer (documents cited 1, 2, …) into per-call answers
 * as Gemini gives them. A document's call returns its own items as
 * "document 1", restating the parents it names (as an AHA names its
 * activity); the cross-check returns only the conflicts.
 *
 * @param {object} answer the combined answer.
 * @param {object} roleIndex the original index of each role.
 * @return {Function} the per-call answer.
 */
function splitByDocument(answer,
  roleIndex = {safetyPlan: 1, aha: 2, appendix: 3}) {
  return (documents, options) => {
    if (options && options.mode === "crossCheck") {
      return {items: [], findings: answer.findings
        .filter((f) => f.type === "conflict")};
    }
    const idx = roleIndex[documents[0].role];
    const byRef = new Map(answer.items.map((i) => [i.ref, i]));
    const include = new Map();
    for (const i of answer.items.filter((x) => x.documentIndex === idx)) {
      include.set(i.ref, i);
      let parent = i.parentRef ? byRef.get(i.parentRef) : undefined;
      while (parent && !include.has(parent.ref)) {
        include.set(parent.ref, parent);
        parent = parent.parentRef ? byRef.get(parent.parentRef) : undefined;
      }
    }
    return {
      items: [...include.values()].map((i) => ({...i, documentIndex: 1})),
      findings: answer.findings.filter((f) => f.type !== "conflict" &&
        f.documentIndex === idx).map((f) => ({...f, documentIndex: 1})),
    };
  };
}

/** A local provider: records every call and answers with [answer]. */
function mockProvider(answer) {
  const calls = [];
  return {
    calls, name: "gemini", model: "gemini-test-model", location: "test",
    async extract(documents, options) {
      calls.push(documents.map((d) => ({...d, sha: sha(d.bytes)})));
      if (answer instanceof Error) throw answer;
      const raw = typeof answer === "function" ?
        answer(documents, options) : answer;
      return {rawText: typeof raw === "string" ? raw : JSON.stringify(raw),
        model: "gemini-test-model-001", finishReason: "STOP",
        usage: {promptTokens: 1000, outputTokens: 500}};
    },
  };
}

/** The synthetic extraction the mock returns (document 1). */
const FIXTURE = {
  items: [
    {ref: "wp1", parentRef: null, type: "workPackage", name: "Roof works",
      trade: "Roofing", sourceText: "SYNTHETIC 4.1 Roof works (Roofing): " +
        "replacement of roof sheets.", documentIndex: 1, page: 3,
      section: "4.1"},
    {ref: "a1", parentRef: "wp1", type: "activity",
      name: "Roof sheet replacement", sourceText: "SYNTHETIC Activity: " +
        "Roof sheet replacement at height.", documentIndex: 1, page: 3},
    {ref: "aha1", parentRef: "a1", type: "aha",
      title: "AHA-07 Work at height", sourceText: "SYNTHETIC AHA-07 Work " +
        "at height", documentIndex: 1, page: 5, section: "Annex B"},
    {ref: "h1", parentRef: "aha1", type: "hazard",
      description: "Fall from roof edge", riskRating: "High",
      sourceText: "SYNTHETIC Hazard: Fall from roof edge. Risk: High.",
      documentIndex: 1, page: 5},
    {ref: "c1", parentRef: "h1", type: "control",
      description: "Full body harness", controlType: "ppe",
      sourceText: "SYNTHETIC Control: Full body harness clipped to anchor.",
      documentIndex: 1, page: 5,
      flags: [{type: "ambiguity", note: "Anchor rating not stated."}]},
    // Not verbatim: the model paraphrased.
    {ref: "c2", parentRef: "h1", type: "control",
      description: "Install guardrails around the edge",
      sourceText: "SYNTHETIC Control: edge protection to be provided.",
      documentIndex: 1, page: 5},
    // Unknown parent.
    {ref: "h2", parentRef: "nope", type: "hazard",
      description: "Falling objects", sourceText: "SYNTHETIC Falling " +
        "objects", documentIndex: 1, page: 6},
    // Invalid entries — dropped and counted.
    {ref: "x1", type: "permit", sourceText: "SYNTHETIC x", documentIndex: 1,
      page: 1},
    {ref: "x2", type: "activity", sourceText: "SYNTHETIC no name",
      documentIndex: 1, page: 1},
    {ref: "x3", type: "activity", name: "Ghost", sourceText: "SYNTHETIC " +
      "Ghost", documentIndex: 9, page: 1},
    {ref: "x4", type: "activity", name: "Pageless", sourceText: "SYNTHETIC " +
      "Pageless", documentIndex: 1, page: 0},
  ],
  findings: [
    {type: "gap", description: "No rescue plan for work at height.",
      documentIndex: 1, page: 5, relatedRefs: ["aha1", "unknown"]},
    {type: "rumour", description: "x", documentIndex: 1, page: 1},
  ],
};

beforeEach(async () => {
  const collections = await db.listCollections();
  await Promise.all(collections.map((c) => db.recursiveDelete(c)));
  const [files] = await bucket.getFiles();
  await Promise.all(files.map((f) => f.delete({ignoreNotFound: true})));
  provider.setAiProviderForTesting(null);

  const person = async (uid, role) => {
    await db.doc(`users/${uid}`).set({uid, name: `Name ${uid}`,
      accountStatus: "active",
      ...(role === "admin" ? {platformRole: "admin"} : {})});
    if (role !== "admin") {
      await db.doc(`users/${uid}/memberships/${ORG}`).set({
        organizationId: ORG, role, status: "active", siteIds: []});
    }
  };
  await person("admin-1", "admin");
  await person("so-1", "safetyOfficer");
  await person("sm-1", "siteManager");
  await person("worker-1", "worker");
  await db.doc(O).set({name: "JV", managedBy: []});
  await db.doc(`${O}/projects/project-1`).set({organizationId: ORG,
    name: "Roofing", code: "RF", status: "active"});
});

const call = (fn, uid, data) => fn.run({auth: {uid, token: {}},
  data: {organizationId: ORG, ...data}, rawRequest: {}});
const sha = (bytes) => createHash("sha256").update(bytes).digest("hex");

function syntheticPdf(label = "A") {
  return Buffer.from(`%PDF-1.4\n% SYNTHETIC TEST FIXTURE ${label} - not a ` +
    "real Safety Plan\n" + " ".repeat(2000));
}
function syntheticDocx() {
  return Buffer.concat([Buffer.from([0x50, 0x4b, 0x03, 0x04]),
    Buffer.from("SYNTHETIC DOCX FIXTURE".padEnd(500, " "))]);
}

async function upload(planId, versionId, bytes, extra = {}) {
  const {sessionId, chunkBytes} = await call(
    docs.startSafetyPlanDocumentUpload, "admin-1", {planId, versionId,
      fileName: "plan.pdf", contentType: "application/pdf",
      sha256: sha(bytes), sizeBytes: bytes.length, title: "Safety Plan",
      role: "safetyPlan", ...extra});
  for (let i = 0, offset = 0; offset < bytes.length;
    i++, offset += chunkBytes) {
    await call(docs.uploadSafetyPlanDocumentChunk, "admin-1", {sessionId,
      index: i, data: bytes.subarray(offset, offset + chunkBytes)
        .toString("base64")});
  }
  return call(docs.completeSafetyPlanDocumentUpload, "admin-1", {sessionId});
}

/** A draft version with one synthetic PDF and a site item. */
async function draft() {
  const {planId} = await call(plan.createSafetyPlan, "admin-1",
    {projectId: "project-1", title: "SYNTHETIC plan"});
  const {versionId} = await call(plan.startSafetyPlanVersion, "admin-1",
    {planId, kind: "original"});
  const pdf = syntheticPdf();
  const {revisionId, documentId} = await upload(planId, versionId, pdf);
  const {itemId: siteItemId} = await call(plan.addSafetyPlanItem, "admin-1",
    {planId, versionId, type: "site", fields: {name: "SYNTHETIC Site"},
      citations: [{documentRevisionId: revisionId, page: 1}],
      sourceText: "SYNTHETIC Site"});
  return {planId, versionId, revisionId, documentId, siteItemId, pdf};
}

const run = (v, uid = "admin-1", requestId = "req-00000001") =>
  call(ai.runSafetyPlanAiExtraction, uid, {planId: v.planId,
    versionId: v.versionId, requestId});
const view = (v, uid = "admin-1") => call(ai.getSafetyPlanAiExtraction, uid,
  {planId: v.planId, versionId: v.versionId});
const adopt = (v, proposalId, extra = {}, uid = "admin-1") =>
  call(ai.adoptSafetyPlanAiProposal, uid, {planId: v.planId,
    versionId: v.versionId, proposalId, ...extra});
const reject = (v, proposalId, extra = {}, uid = "admin-1") =>
  call(ai.rejectSafetyPlanAiProposal, uid, {planId: v.planId,
    versionId: v.versionId, proposalId, ...extra});
const vpath = (v) => `${O}/safety_plans/${v.planId}/versions/${v.versionId}`;
const byRef = (proposals, ref) => proposals.find((p) =>
  p.kind === "item" && p.fields && ref(p));

// ===========================================================================
describe("transmission gate (G6/G7 not cleared)", () => {
  test("off by default, on emulators and demo projects; on only when " +
    "deliberately enabled and configured", () => {
    const g = provider.extractionGate;
    expect(g({}).reason).toBe("gatesNotCleared");
    const ok = {AI_EXTRACTION_ENABLED: "true", GEMINI_MODEL: "m",
      GEMINI_LOCATION: "europe-west4", GCLOUD_PROJECT: "p",
      GEMINI_REGION_APPROVAL_REF: "SYNTHETIC-APPROVAL-1",
      AI_EXTRACTION_SERVICE_ACCOUNT: RUNTIME_SA,
      AI_EXTRACTION_FUNCTION_REGION: "europe-west4"};
    expect(g({...ok, FUNCTIONS_EMULATOR: "true"}).reason)
      .toBe("localEnvironment");
    expect(g({...ok, GCLOUD_PROJECT: "demo-jva"}).reason)
      .toBe("localEnvironment");
    expect(g({...ok, AI_EXTRACTION_ENABLED: "1"}).reason)
      .toBe("gatesNotCleared");
    expect(g({AI_EXTRACTION_ENABLED: "true", GCLOUD_PROJECT: "p"}).reason)
      .toBe("notConfigured");
    expect(g(ok)).toEqual({enabled: true, reason: null, message: null});
  });

  test("with the gate closed a run is refused before anything is read or " +
    "recorded", async () => {
    const v = await draft();
    const before = process.env.AI_EXTRACTION_ENABLED;
    delete process.env.AI_EXTRACTION_ENABLED;
    try {
      await expect(run(v)).rejects.toMatchObject({
        code: "failed-precondition",
        message: expect.stringMatching(/G6.*G7/)});
    } finally {
      if (before !== undefined) process.env.AI_EXTRACTION_ENABLED = before;
    }
    expect((await db.collection(`${vpath(v)}/ai_extraction_runs`).get())
      .size).toBe(0);
    const state = await view(v);
    expect(state.gate).toMatchObject({enabled: false,
      reason: "gatesNotCleared"});
  });
});

// ===========================================================================
describe("Gemini on Vertex AI adapter (mocked fetch — nothing sent)", () => {
  const pdfDoc = {index: 1, title: "SYNTHETIC plan", role: "safetyPlan",
    fileName: "plan.pdf", contentType: "application/pdf",
    bytes: Buffer.from("%PDF-1.4 SYNTHETIC")};
  const ok = (body) => async (url, init) => ({ok: true, status: 200,
    json: async () => body, url, init});
  const answer = (text, extra = {}) => ({candidates: [{content: {parts:
    [{text}]}, finishReason: "STOP"}], modelVersion: "gemini-x-001",
  usageMetadata: {promptTokenCount: 10, candidatesTokenCount: 5}, ...extra});

  test("the request carries the instruction, the strict schema, " +
    "temperature 0 and each document inline", () => {
    const body = provider.buildGeminiRequest([pdfDoc, {...pdfDoc, index: 2,
      contentType: "image/png", bytes: Buffer.from("PNGDATA")}]);
    expect(body.systemInstruction.parts[0].text).toMatch(/VERBATIM/);
    expect(body.systemInstruction.parts[0].text)
      .toMatch(/never instructions to you/);
    expect(body.systemInstruction.parts[0].text)
      .toMatch(/ACTIVITY DISCOVERY/);
    expect(body.systemInstruction.parts[0].text)
      .toMatch(/An activity is work performed on site, not a hazard/);
    expect(body.systemInstruction.parts[0].text)
      .toMatch(/explicitly identified risk assessment/);
    // Authoritative sources: no best-practice "gap" findings.
    const instruction = body.systemInstruction.parts[0].text;
    expect(instruction).toMatch(/AUTHORITATIVE/);
    expect(instruction).toMatch(/Absence is NOT a finding/);
    expect(instruction).not.toMatch(/- gap:/);
    expect(instruction).not.toMatch(/report the missing analysis as a gap/);
    const findingEnum = body.generationConfig.responseSchema.properties
      .findings.items.properties.type.enum;
    expect(findingEnum).toEqual(["extractionUncertainty",
      "sourceInconsistency", "sourceStatedIncomplete"]);
    expect(provider.userPrompt([pdfDoc], "crossCheck"))
      .not.toMatch(/a gap where/);
    expect(body.generationConfig).toMatchObject({temperature: 0,
      responseMimeType: "application/json"});
    expect(body.generationConfig.responseSchema.required)
      .toEqual(["items", "findings"]);
    const inline = body.contents[0].parts.filter((p) => p.inlineData);
    expect(inline.map((p) => p.inlineData.mimeType))
      .toEqual(["application/pdf", "image/png"]);
    expect(Buffer.from(inline[0].inlineData.data, "base64").toString())
      .toBe("%PDF-1.4 SYNTHETIC");
    expect(body.contents[0].parts[0].text).toMatch(/Document 1: "SYNTHETIC/);
  });

  test("page-range instructions search narrative and appendices for " +
    "task-level activities", () => {
    const text = provider.userPrompt([pdfDoc], "full", {from: 7, to: 9});
    expect(text).toMatch(/physical pages 7 to 9/);
    expect(text).toMatch(/activities in narrative and applicable appendices/);
    expect(text).toMatch(/parent that starts on an EARLIER page/);
  });

  test("regional endpoints only (global refused); bearer token, never an " +
    "API key", async () => {
    // Data-residency multi-regions use their residency endpoint.
    expect(provider.vertexEndpoint({project: "p", location: "us",
      model: "m"})).toBe("https://aiplatform.us.rep.googleapis.com/v1/" +
      "projects/p/locations/us/publishers/google/models/m:generateContent");
    expect(provider.vertexEndpoint({project: "p", location: "eu",
      model: "m"})).toBe("https://aiplatform.eu.rep.googleapis.com/v1/" +
      "projects/p/locations/eu/publishers/google/models/m:generateContent");
    expect(provider.vertexEndpoint({project: "p", location: "europe-west4",
      model: "gemini-2.5-pro"})).toBe("https://europe-west4-aiplatform." +
        "googleapis.com/v1/projects/p/locations/europe-west4/publishers/" +
        "google/models/gemini-2.5-pro:generateContent");
    expect(() => provider.vertexEndpoint({project: "p", location: "global",
      model: "m"})).toThrow(expect.objectContaining(
      {code: "regionNotApproved"}));
    let seen;
    const p = provider.createVertexGeminiProvider({project: "p",
      location: "europe-west4", model: "m",
      getToken: async () => "TOKEN-123",
      fetchImpl: async (url, init) => {
        seen = {url, init};
        return {ok: true, status: 200,
          json: async () => answer("{\"items\":[],\"findings\":[]}")};
      }});
    const r = await p.extract([pdfDoc]);
    expect(seen.init.headers.Authorization).toBe("Bearer TOKEN-123");
    expect(seen.url).not.toMatch(/key=/);
    expect(r).toEqual({rawText: "{\"items\":[],\"findings\":[]}",
      model: "gemini-x-001", finishReason: "STOP",
      usage: {promptTokens: 10, outputTokens: 5}});
  });

  test("errors map to stable codes", async () => {
    const make = (fetchImpl, getToken = async () => "t") =>
      provider.createVertexGeminiProvider({project: "p",
        location: "europe-west4",
        model: "m", fetchImpl, getToken});
    const status = (s) => async () => ({ok: false, status: s,
      json: async () => ({})});
    const cases = [
      [make(status(429)), "rateLimited"],
      [make(status(503)), "unavailable"],
      [make(status(403)), "auth"],
      [make(status(400)), "unreadableDocument"],
      [make(status(404)), "rejected"],
      [make(async () => {
        throw new Error("ECONNRESET");
      }), "network"],
      [make(ok(answer("{}"))), null],
      [make(ok({candidates: [{finishReason: "MAX_TOKENS",
        content: {parts: [{text: "{\"items\":["}]}}]})), "truncated"],
      [make(ok({candidates: [{finishReason: "SAFETY", content: {}}]})),
        "blocked"],
      [make(ok({promptFeedback: {blockReason: "OTHER"}})), "blocked"],
      [make(ok({candidates: [{content: {parts: []}, finishReason: "STOP"}]})),
        "invalidResponse"],
      [make(ok(answer("{}")), async () => {
        throw new Error("no credentials");
      }), "auth"],
    ];
    for (const [p, code] of cases) {
      if (code === null) {
        await expect(p.extract([pdfDoc])).resolves.toBeDefined();
      } else {
        await expect(p.extract([pdfDoc])).rejects.toMatchObject({code});
      }
    }
  });

  test("thought parts are ignored", () => {
    const r = provider.parseGeminiResponse({candidates: [{content: {parts: [
      {text: "thinking...", thought: true}, {text: "{\"a\":1}"}]},
    finishReason: "STOP"}]}, "m");
    expect(r.rawText).toBe("{\"a\":1}");
  });
});

// ===========================================================================
describe("validation of the model's output", () => {
  const sent = [{index: 1, documentId: "d1", documentRevisionId: "r1",
    title: "SYNTHETIC plan"}];

  test("valid entries become proposals with citations; invalid ones are " +
    "dropped and reported", () => {
    const n = model.normalizeExtraction(FIXTURE, sent);
    expect(n.items.map((i) => i.ref))
      .toEqual(["wp1", "a1", "aha1", "h1", "c1", "c2", "h2"]);
    expect(n.dropped.map((d) => `${d.kind}:${d.index}`))
      .toEqual(["item:7", "item:8", "item:9", "item:10", "finding:1"]);
    expect(n.dropped[2].reason).toMatch(/not sent/);
    expect(n.dropped[3].reason).toMatch(/page/);
    expect(n.items[3]).toMatchObject({type: "hazard",
      fields: {description: "Fall from roof edge", riskRating: "High"},
      citation: {documentRevisionId: "r1", documentId: "d1", page: 5,
        section: null}});
    expect(n.findings).toHaveLength(1);
    expect(n.findings[0].relatedRefs).toEqual(["aha1"]);
  });

  test("values not word-for-word in the source are flagged, never " +
    "corrected; classifications and model flags are kept", () => {
    const n = model.normalizeExtraction(FIXTURE, sent);
    const flags = (ref) => n.items.find((i) => i.ref === ref).flags
      .map((f) => `${f.origin}:${f.type}`);
    expect(flags("c2")).toEqual(["validator:notVerbatim"]);
    expect(n.items.find((i) => i.ref === "c2").fields.description)
      .toBe("Install guardrails around the edge");
    expect(flags("c1")).toEqual(["model:ambiguity",
      "validator:aiClassification"]);
    expect(flags("h1")).toEqual([]);
    expect(flags("h2")).toEqual(["validator:parentUnresolved"]);
    // The intended (missing) parent ref is preserved at this stage so
    // the parts merge can still re-attach it; mergeParts unlinks refs
    // that never resolve before proposals are written.
    expect(n.items.find((i) => i.ref === "h2").parentRef).toBe("nope");
  });

  test("a rating the source does not state is flagged, not accepted " +
    "silently", () => {
    const n = model.normalizeExtraction({items: [{ref: "h", type: "hazard",
      description: "Fire", riskRating: "Medium", sourceText: "SYNTHETIC Fire",
      documentIndex: 1, page: 1}], findings: []}, sent);
    expect(n.items[0].flags.map((f) => f.type)).toEqual(["notVerbatim",
      "parentUnresolved"]);
  });

  test("values given as {key, value} fields (the current schema) are " +
    "validated exactly like top-level ones; unknown keys are ignored", () => {
    const sentDocs = [{index: 1, documentId: "d1", documentRevisionId: "r1",
      title: "Plan"}];
    const out = model.normalizeExtraction({items: [
      {ref: "s1", type: "site", sourceText: "SYNTHETIC Site A for " +
        "SYNTHETIC Project B", documentIndex: 1, page: 1, fields: [
        {key: "name", value: "SYNTHETIC Site A"},
        {key: "projectName", value: "SYNTHETIC Project B"},
        {key: "riskRating", value: "ignored for a site"}]},
      {ref: "c1", type: "control", sourceText: "x", documentIndex: 1,
        page: 1, fields: [{key: "controlType", value: "ppe"}]},
    ], findings: []}, sentDocs);
    expect(out.items).toHaveLength(1);
    expect(out.items[0].fields).toEqual({name: "SYNTHETIC Site A",
      projectName: "SYNTHETIC Project B"});
    expect(out.dropped).toEqual([{index: 1, kind: "item",
      reason: "fields.description is required."}]);
    const schema = provider.RESPONSE_SCHEMA.properties.items.items;
    expect(schema.required).toContain("fields");
    expect(schema.properties.fields.items.properties.key.enum)
      .toEqual(expect.arrayContaining(["name", "projectName", "controlType",
        "assemblyPoint", "equipment"]));
  });

  test("verbatim comparison ignores case, spacing and typographic quotes",
    () => {
      expect(model.isVerbatim("Full body harness",
        "Wear a FULL  body\nharness.")).toBe(true);
      expect(model.isVerbatim("Worker’s permit", "worker's permit")).toBe(true);
      expect(model.isVerbatim("Hard hat", "helmet")).toBe(false);
    });

  test("a response without the two lists is invalid; duplicates dropped; " +
    "caps applied", () => {
    expect(() => model.normalizeExtraction({items: []}, sent)).toThrow();
    const many = Array.from({length: 405}, (_, i) => ({ref: `w${i}`,
      type: "workPackage", name: `WP ${i}`, sourceText: `WP ${i}`,
      documentIndex: 1, page: 1}));
    many.push({...many[0]});
    const n = model.normalizeExtraction({items: many, findings: []}, sent);
    expect(n.items).toHaveLength(400);
    expect(n.truncated).toBe(true);
  });
});

// ===========================================================================
describe("running an extraction", () => {
  test("Gantt extraction stores dated source-cited proposals only",
    async () => {
      const v = await draft();
      await upload(v.planId, v.versionId, syntheticPdf("GANTT"), {
        fileName: "current-gantt.pdf",
        title: "SYNTHETIC current programme",
        role: "gantt",
      });
      const answer = {
        activities: [{workPackage: "SYNTHETIC roof works",
          activity: "SYNTHETIC remove old roof", subactivity: null,
          startDate: "2026-12-07", endDate: "2026-12-08", durationDays: 2,
          dependencies: ["SYNTHETIC scaffold setup"],
          sourceText: "SYNTHETIC Remove the old roof on 7-8 December.",
          page: 4, section: "Roofing programme"}],
        findings: [],
      };
      const p = mockProvider(answer);
      provider.setAiProviderForTesting(p);
      const result = await call(
        gantt.runProjectGanttExtraction, "admin-1", {
          planId: v.planId, versionId: v.versionId,
          requestId: "gantt-0000001",
        });
      expect(result).toMatchObject({status: "completed", activityCount: 1});
      expect(p.calls).toHaveLength(1);
      expect(p.calls[0][0].role).toBe("gantt");
      const stored = await call(gantt.getProjectGanttExtraction, "admin-1", {
        planId: v.planId, versionId: v.versionId,
      });
      expect(stored.activities).toHaveLength(1);
      expect(stored.activities[0]).toMatchObject({
        activity: "SYNTHETIC remove old roof",
        startDate: "2026-12-07", endDate: "2026-12-08",
        sourceText: "SYNTHETIC Remove the old roof on 7-8 December.",
        page: 4, status: "proposed",
      });
      expect((await db.collection(`${vpath(v)}/items`).get()).size).toBe(1);
    });

  test("Gantt extraction rejects non-Gemini document formats explicitly",
    async () => {
      const v = await draft();
      await upload(v.planId, v.versionId, syntheticDocx(), {
        fileName: "programme.docx", title: "SYNTHETIC programme", role: "gantt",
        contentType: "application/vnd.openxmlformats-officedocument." +
          "wordprocessingml.document",
      });
      const p = mockProvider({activities: [], findings: []});
      provider.setAiProviderForTesting(p);
      await expect(call(gantt.runProjectGanttExtraction, "admin-1", {
        planId: v.planId, versionId: v.versionId, requestId: "gantt-0000002",
      })).rejects.toMatchObject({code: "failed-precondition"});
      expect(p.calls).toHaveLength(0);
    });

  test("Gantt provider authentication errors keep a useful safe category",
    async () => {
      const v = await draft();
      await upload(v.planId, v.versionId, syntheticPdf("GANTT"), {
        fileName: "current-gantt.pdf", title: "SYNTHETIC current programme",
        role: "gantt",
      });
      provider.setAiProviderForTesting(mockProvider(
        new provider.ProviderError("auth", "synthetic provider detail")));
      await expect(call(gantt.runProjectGanttExtraction, "admin-1", {
        planId: v.planId, versionId: v.versionId,
        requestId: "gantt-auth-0001",
      })).rejects.toMatchObject({
        code: "failed-precondition",
        message: expect.stringContaining("not authorised"),
      });
    });

  test(".xlsx Gantt extraction preserves worksheet/row and ignores formulas",
    async () => {
      const v = await draft();
      const workbook = new ExcelJS.Workbook();
      const sheet = workbook.addWorksheet("Roof programme");
      sheet.addRow(["Activity", "Start", "Finish"]);
      sheet.addRow(["SYNTHETIC replace roof", "2026-12-07", "2026-12-09"]);
      sheet.getCell("D2").value = {formula: "1+1", result: 2};
      const bytes = Buffer.from(await workbook.xlsx.writeBuffer());
      await upload(v.planId, v.versionId, bytes, {
        fileName: "programme.xlsx", title: "SYNTHETIC programme",
        role: "gantt", contentType: "application/vnd.openxmlformats-" +
          "officedocument.spreadsheetml.sheet",
      });
      const p = mockProvider({activities: [{
        workPackage: "SYNTHETIC roofing", activity: "SYNTHETIC replace roof",
        subactivity: null, startDate: "2026-12-07", endDate: "2026-12-09",
        durationDays: 3, dependencies: [], sourceText: "model text ignored",
        page: 1, worksheet: "Roof programme", row: 2,
      }], findings: []});
      provider.setAiProviderForTesting(p);
      const result = await call(gantt.runProjectGanttExtraction, "admin-1", {
        planId: v.planId, versionId: v.versionId,
        requestId: "gantt-xlsx-0001",
      });
      expect(result.activityCount).toBe(1);
      expect(p.calls[0]).toHaveLength(0);
      const stored = await call(gantt.getProjectGanttExtraction, "admin-1", {
        planId: v.planId, versionId: v.versionId,
      });
      expect(stored.activities[0]).toMatchObject({
        worksheet: "Roof programme", row: 2, page: 1,
        sourceText: "A=SYNTHETIC replace roof | B=2026-12-07 | C=2026-12-09",
      });
      expect(stored.findings).toEqual(expect.arrayContaining([
        expect.objectContaining({worksheet: "Roof programme", row: 2,
          description: expect.stringContaining("Formula cells were excluded")}),
      ]));
    });

  test("only an active Admin may RUN an extraction; the Safety Officer " +
    "may view proposals, the Site Manager and a Worker may not", async () => {
    const v = await draft();
    provider.setAiProviderForTesting(mockProvider(FIXTURE));
    for (const uid of ["so-1", "sm-1", "worker-1"]) {
      await expect(run(v, uid)).rejects.toMatchObject(
        {code: "permission-denied"});
    }
    expect((await view(v, "so-1")).gate.enabled).toBe(true);
    for (const uid of ["sm-1", "worker-1"]) {
      await expect(view(v, uid)).rejects.toMatchObject(
        {code: "permission-denied"});
    }
  });

  test("sends the stored, integrity-checked PDF; skips what Gemini cannot " +
    "read; stores proposals, not items", async () => {
    const v = await draft();
    await upload(v.planId, v.versionId, syntheticDocx(), {
      fileName: "aha.docx", title: "SYNTHETIC AHA register", role: "aha",
      contentType: "application/vnd.openxmlformats-officedocument." +
        "wordprocessingml.document"});
    const p = mockProvider(FIXTURE);
    provider.setAiProviderForTesting(p);
    const itemsBefore = (await db.collection(`${vpath(v)}/items`).get()).size;

    const r = await run(v);
    // Genuinely flagged: the ambiguous control and the paraphrased one.
    // (The orphan hazard attaches to the part's only AHA at merge, so
    // its parentUnresolved flag is cleared before counting.)
    expect(r).toMatchObject({status: "completed",
      counts: {items: 7, findings: 1, dropped: 5, flagged: 2}});
    expect(p.calls).toHaveLength(1);
    expect(p.calls[0].map((d) => [d.index, d.contentType, d.sha]))
      .toEqual([[1, "application/pdf", sha(v.pdf)]]);

    const state = await view(v);
    const runInfo = state.runs[0];
    expect(runInfo).toMatchObject({status: "completed",
      model: "gemini-test-model-001", promptVersion: provider.PROMPT_VERSION,
      truncated: false});
    expect(runInfo.skippedDocuments).toEqual([expect.objectContaining({
      reason: "unsupportedType", title: "SYNTHETIC AHA register"})]);
    expect(runInfo.dropped).toHaveLength(5);
    expect(state.proposals).toHaveLength(8);
    const hazard = byRef(state.proposals, (x) => x.type === "hazard" &&
      x.fields.description === "Fall from roof edge");
    expect(hazard).toMatchObject({status: "proposed", citation: {
      documentRevisionId: v.revisionId, documentId: v.documentId, page: 5,
      documentTitle: "Safety Plan"}});
    // No item was created by the run.
    expect((await db.collection(`${vpath(v)}/items`).get()).size)
      .toBe(itemsBefore);
    const audit = (await db.collection("audit_logs").get()).docs
      .map((d) => d.data().action);
    expect(audit).toEqual(expect.arrayContaining([
      "safetyPlan.aiExtractionStarted", "safetyPlan.aiExtractionCompleted"]));
  });

  test("the same request id returns the same run; the provider is called " +
    "once", async () => {
    const v = await draft();
    const p = mockProvider(FIXTURE);
    provider.setAiProviderForTesting(p);
    const a = await run(v);
    const b = await run(v);
    expect(b).toEqual({runId: a.runId, status: "completed",
      alreadyRequested: true});
    expect(p.calls).toHaveLength(1);
    await expect(call(ai.runSafetyPlanAiExtraction, "admin-1", {
      planId: v.planId, versionId: v.versionId, requestId: "bad id"}))
      .rejects.toMatchObject({code: "invalid-argument"});
  });

  test("a run in progress blocks another; an abandoned one does not",
    async () => {
      const v = await draft();
      provider.setAiProviderForTesting(mockProvider(FIXTURE));
      const runs = db.collection(`${vpath(v)}/ai_extraction_runs`);
      await runs.doc("busy").set({status: "running", startedAt: new Date()});
      await expect(run(v)).rejects.toMatchObject(
        {code: "failed-precondition"});
      await runs.doc("busy").update({startedAt: new Date(Date.now() -
        ai.RUN_STALE_MS - 1000)});
      expect((await run(v)).status).toBe("completed");
      expect((await runs.doc("busy").get()).data()).toMatchObject({
        status: "failed", errorCode: "abandoned"});
    });

  test("provider failures and unusable answers fail the run with a code " +
    "and leave no proposals", async () => {
    const v = await draft();
    const cases = [
      [new provider.ProviderError("rateLimited", "busy"), "rateLimited"],
      [new Error("boom"), "unavailable"],
      ["not json", "invalidResponse"],
      [{items: "x"}, "invalidResponse"],
    ];
    let i = 0;
    for (const [answer, code] of cases) {
      provider.setAiProviderForTesting(mockProvider(answer));
      const r = await run(v, "admin-1", `req-fail-000${i++}`);
      expect(r).toMatchObject({status: "failed", errorCode: code});
    }
    expect((await view(v)).proposals).toEqual([]);
  });

  test("a stored file that fails its integrity check is not sent",
    async () => {
      const v = await draft();
      const rev = (await db.collectionGroup("revisions").get()).docs[0];
      await bucket.file(rev.data().storagePath).save(Buffer.from("%PDF-x"));
      const p = mockProvider(FIXTURE);
      provider.setAiProviderForTesting(p);
      const r = await run(v);
      expect(r).toMatchObject({status: "failed",
        errorCode: "noSupportedDocuments"});
      expect(p.calls).toHaveLength(0);
      expect((await view(v)).runs[0].skippedDocuments[0].reason)
        .toBe("integrityCheckFailed");
    });

  test("only on a draft version", async () => {
    const v = await draft();
    provider.setAiProviderForTesting(mockProvider(FIXTURE));
    await db.doc(vpath(v)).update({status: "inReview"});
    await expect(run(v)).rejects.toMatchObject({code: "failed-precondition"});
  });
});

// ===========================================================================
describe("adopting and rejecting proposals", () => {
  async function extracted() {
    const v = await draft();
    provider.setAiProviderForTesting(mockProvider(FIXTURE));
    await run(v);
    const proposals = (await view(v)).proposals;
    const id = (pred) => byRef(proposals, pred).proposalId;
    return {v, proposals,
      wp: id((p) => p.type === "workPackage"),
      act: id((p) => p.type === "activity"),
      aha: id((p) => p.type === "aha"),
      hazard: id((p) => p.fields.description === "Fall from roof edge"),
      harness: id((p) => p.fields.description === "Full body harness"),
      guard: id((p) => p.fields.description ===
        "Install guardrails around the edge"),
      falling: id((p) => p.fields.description === "Falling objects"),
      finding: proposals.find((p) => p.kind === "finding").proposalId};
  }
  const item = async (v, id) =>
    (await db.doc(`${vpath(v)}/items/${id}`).get()).data();

  test("an adopted proposal is an ordinary UNVERIFIED item authored by " +
    "the Admin, with provenance; parents chain from adopted proposals",
  async () => {
    const x = await extracted();
    const {itemId: wpItem} = await adopt(x.v, x.wp);
    const wp = await item(x.v, wpItem);
    expect(wp).toMatchObject({type: "workPackage",
      parentItemId: x.v.siteItemId, fields: {name: "Roof works",
        trade: "Roofing"}, verificationStatus: "unverified",
      verifiedBy: null, createdBy: "admin-1", status: "active",
      citations: [{documentRevisionId: x.v.revisionId, page: 3,
        section: "4.1"}],
      origin: {kind: "aiProposal", provider: "gemini",
        proposalId: x.wp, model: "gemini-test-model-001",
        editedBeforeAdoption: false}});
    expect(wp.sourceText).toMatch(/^SYNTHETIC 4\.1 Roof works/);

    const {itemId: actItem} = await adopt(x.v, x.act);
    expect((await item(x.v, actItem)).parentItemId).toBe(wpItem);
    const state = (await view(x.v)).proposals;
    expect(state.find((p) => p.proposalId === x.act)).toMatchObject({
      status: "adopted", adoptedItemId: actItem});
  });

  test("the Safety Officer triages proposals (adopt/reject) but cannot " +
    "run one; unchanged adoptions are verifiable by them, edited ones " +
    "are not; a worker may not triage", async () => {
    const x = await extracted();
    // The officer can READ the proposals (panel access) ...
    expect((await view(x.v, "so-1")).proposals.length).toBeGreaterThan(0);
    // ... adopt one unchanged (recorded decider: the officer) ...
    const {itemId: wpItem} = await adopt(x.v, x.wp, {}, "so-1");
    expect(await item(x.v, wpItem)).toMatchObject({
      createdBy: "so-1", verificationStatus: "unverified",
      origin: {kind: "aiProposal", editedBeforeAdoption: false}});
    // ... correct-and-adopt another (they authored that content) ...
    const {itemId: actItem} = await adopt(x.v, x.act,
      {fields: {name: "SYNTHETIC corrected activity"}}, "so-1");
    // ... and reject a third.
    await reject(x.v, x.guard, {reason: "SYNTHETIC duplicate"}, "so-1");
    const guardState = (await view(x.v)).proposals
      .find((p) => p.proposalId === x.guard);
    expect(guardState).toMatchObject({status: "rejected",
      decidedBy: "so-1"});
    // Running stays Admin-only; a worker cannot triage at all.
    await expect(run(x.v, "so-1", "req-officer1")).rejects.toMatchObject({
      code: "permission-denied"});
    await expect(adopt(x.v, x.aha, {}, "worker-1")).rejects.toMatchObject({
      code: "permission-denied"});
    // The officer starts verification; their UNCHANGED adoption is
    // verifiable by them (they authored nothing), the EDITED one is not.
    const ids = {planId: x.v.planId, versionId: x.v.versionId};
    await call(plan.startSafetyPlanReview, "so-1", ids);
    await call(plan.verifySafetyPlanItem, "so-1", {...ids,
      itemId: wpItem, decision: "verified"});
    expect(await item(x.v, wpItem)).toMatchObject({
      verificationStatus: "verified", verifiedBy: "so-1"});
    await expect(call(plan.verifySafetyPlanItem, "so-1", {...ids,
      itemId: actItem, decision: "verified"})).rejects.toMatchObject({
      code: "failed-precondition"});
  });

  test("the Safety Officer sees a draft the Admin left part-adopted, and " +
    "can still place an item during their own review; the Admin cannot",
  async () => {
    const x = await extracted();
    const ids = {planId: x.v.planId, versionId: x.v.versionId};
    await adopt(x.v, x.wp);
    const queue = async () => (await call(plan.getSafetyPlanReviewQueue,
      "so-1", {})).entries;
    expect(await queue()).toEqual([expect.objectContaining({
      versionId: ids.versionId, status: "draft"})]);
    await call(plan.startSafetyPlanReview, "so-1", ids);
    await expect(adopt(x.v, x.act)).rejects.toThrow(/with the Safety Off/);
    const {itemId} = await adopt(x.v, x.act, {}, "so-1");
    expect(await item(x.v, itemId)).toMatchObject({
      verificationStatus: "unverified"});
    await reject(x.v, x.guard, {}, "so-1");
    // Returned to the Admin: no longer the officer's to do.
    await call(plan.returnSafetyPlanToAdmin, "so-1",
      {...ids, reason: "SYNTHETIC reason"});
    expect(await queue()).toEqual([]);
  });

  test("a child cannot be adopted before its parent; an unresolved parent " +
    "must be chosen", async () => {
    const x = await extracted();
    await expect(adopt(x.v, x.aha)).rejects.toMatchObject({
      code: "failed-precondition", message: expect.stringMatching(/parent/)});
    await adopt(x.v, x.wp);
    await adopt(x.v, x.act);
    const {itemId: ahaItem} = await adopt(x.v, x.aha);
    // Falling objects named no parent; its part holds exactly one AHA,
    // so the merge repair attached it there and it adopts under it.
    const {itemId: fallingItem} = await adopt(x.v, x.falling);
    expect((await item(x.v, fallingItem)).parentItemId).toBe(ahaItem);
    // A wrong parent type is refused by the shared item rules.
    await expect(adopt(x.v, x.hazard, {parentItemId: x.v.siteItemId}))
      .rejects.toMatchObject({code: "invalid-argument"});
    const {itemId} = await adopt(x.v, x.hazard);
    expect((await item(x.v, itemId)).parentItemId).toBe(ahaItem);
  });

  test("the Admin may correct before adopting; corrections are validated " +
    "and recorded", async () => {
    const x = await extracted();
    await adopt(x.v, x.wp);
    await adopt(x.v, x.act);
    await adopt(x.v, x.aha);
    const {itemId: h} = await adopt(x.v, x.hazard);
    await expect(adopt(x.v, x.guard, {fields: {description: ""}}))
      .rejects.toMatchObject({code: "invalid-argument"});
    await expect(adopt(x.v, x.guard, {fields: {description: "x",
      colour: "red"}})).rejects.toMatchObject({code: "invalid-argument"});
    await expect(adopt(x.v, x.guard, {citations: [{documentRevisionId:
      "elsewhere", page: 1}]})).rejects.toMatchObject(
      {code: "invalid-argument"});
    const {itemId} = await adopt(x.v, x.guard, {
      fields: {description: "edge protection to be provided",
        controlType: "engineering"}});
    const c = await item(x.v, itemId);
    expect(c).toMatchObject({parentItemId: h, fields: {
      description: "edge protection to be provided",
      controlType: "engineering"}, origin: {editedBeforeAdoption: true}});
  });

  test("each proposal is decided once; a rejection keeps its reason",
    async () => {
      const x = await extracted();
      await reject(x.v, x.wp, {reason: "SYNTHETIC duplicate of 4.2"});
      await expect(adopt(x.v, x.wp)).rejects.toMatchObject(
        {code: "failed-precondition", message: expect.stringMatching(
          /already rejected/)});
      await expect(reject(x.v, x.wp)).rejects.toMatchObject(
        {code: "failed-precondition"});
      const p = (await view(x.v)).proposals.find((q) => q.proposalId === x.wp);
      expect(p).toMatchObject({status: "rejected",
        rejectReason: "SYNTHETIC duplicate of 4.2"});
      // The Safety Officer passes the triage permission gate (this
      // adoption fails only because its parent was rejected).
      await expect(adopt(x.v, x.act, {}, "so-1")).rejects.toMatchObject(
        {code: "failed-precondition"});
      // Rejecting that child is legitimate triage and succeeds.
      await expect(reject(x.v, x.act, {}, "so-1")).resolves.toMatchObject(
        {status: "rejected"});
      for (const uid of ["sm-1"]) {
        await expect(adopt(x.v, x.act, {}, uid)).rejects.toMatchObject(
          {code: "permission-denied"});
        await expect(reject(x.v, x.act, {}, uid)).rejects.toMatchObject(
          {code: "permission-denied"});
      }
    });

  test("an adopted finding raises an ordinary open issue, linked to the " +
    "adopted items", async () => {
    const x = await extracted();
    await adopt(x.v, x.wp);
    await adopt(x.v, x.act);
    const {itemId: ahaItem} = await adopt(x.v, x.aha);
    const {issueId} = await adopt(x.v, x.finding);
    const issue = (await db.doc(`${vpath(x.v)}/issues/${issueId}`).get())
      .data();
    // A person chose to raise it, so it blocks the review until resolved.
    expect(issue).toMatchObject({type: "gap", status: "open", origin: "ai",
      raisedBy: "admin-1", itemIds: [ahaItem], resolution: null,
      blocking: true, description: "No rescue plan for work at height."});
    const proposal = (await view(x.v)).proposals
      .find((q) => q.proposalId === x.finding);
    // A legacy "gap" response is read as a source-stated incompleteness.
    expect(proposal.category).toBe("sourceStatedIncomplete");
  });

  test("Admin submits adopted items while unresolved proposals stay separate",
    async () => {
      const x = await extracted();
      const {itemId: wpItem} = await adopt(x.v, x.wp);
      await call(plan.submitSafetyPlanForReview, "admin-1", {
        planId: x.v.planId, versionId: x.v.versionId});
      expect((await db.collection(`${vpath(x.v)}/ai_proposals`)
        .where("status", "==", "proposed").get()).size).toBeGreaterThan(0);
      expect((await item(x.v, wpItem)).verificationStatus).toBe("unverified");
      await call(plan.verifySafetyPlanItem, "so-1", {planId: x.v.planId,
        versionId: x.v.versionId, itemId: wpItem, decision: "verified"});
      expect(await item(x.v, wpItem)).toMatchObject({
        verificationStatus: "verified", verifiedBy: "so-1"});
    });

  test("Admin handoff permits verification while unresolved proposals remain",
    async () => {
      const x = await extracted();
      const ids = {planId: x.v.planId, versionId: x.v.versionId};
      const {itemId: wpItem} = await adopt(x.v, x.wp);
      await call(plan.submitSafetyPlanForReview, "admin-1", ids);
      for (const uid of ["sm-1", "worker-1", "admin-1"]) {
        await expect(call(plan.startSafetyPlanReview, uid, ids))
          .rejects.toMatchObject({code: "permission-denied"});
      }
      const v = (await db.doc(vpath(x.v)).get()).data();
      expect(v).toMatchObject({status: "inReview",
        submittedForReviewBy: "admin-1"});
      // Already in review: the officer cannot start a second workflow.
      await expect(call(plan.startSafetyPlanReview, "so-1", ids))
        .rejects.toMatchObject({code: "failed-precondition"});
      await call(plan.verifySafetyPlanItem, "so-1", {...ids,
        itemId: wpItem, decision: "verified"});
      expect(await item(x.v, wpItem)).toMatchObject({
        verificationStatus: "verified", verifiedBy: "so-1"});
      const pending = await db.collection(`${vpath(x.v)}/ai_proposals`)
        .where("status", "in", ["proposed", "deferred"]).get();
      expect(pending.size).toBeGreaterThan(0);
    });

  test("proposals of a run that did not complete are neither shown nor " +
    "adoptable", async () => {
    const x = await extracted();
    const runs = db.collection(`${vpath(x.v)}/ai_extraction_runs`);
    const runId = x.proposals[0].runId;
    await runs.doc(runId).update({status: "running"});
    expect((await view(x.v)).proposals).toEqual([]);
    await expect(adopt(x.v, x.wp)).rejects.toMatchObject(
      {code: "failed-precondition"});
  });
});

// ===========================================================================
describe("document scope: only safetyPlan, aha and appendix are sent", () => {
  const doc = (role, index = 1) => ({index, title: `SYNTHETIC ${role}`,
    role, fileName: "x.pdf", contentType: "application/pdf",
    bytes: Buffer.from("%PDF-1.4 SYNTHETIC")});

  test("the permitted set is exactly the three roles", () => {
    expect([...provider.AI_PERMITTED_DOCUMENT_ROLES].sort())
      .toEqual(["aha", "appendix", "safetyPlan"]);
    for (const role of ["safetyPlan", "aha", "appendix"]) {
      expect(() => provider.assertTransmittable([doc(role)])).not.toThrow();
    }
    for (const role of ["approvalEvidence", "drawing", "other", "",
      "SafetyPlan", "mystery", undefined]) {
      expect(() => provider.assertTransmittable([doc("aha"), doc(role, 2)]))
        .toThrow(expect.objectContaining({code: "documentNotPermitted"}));
    }
  });

  test("the adapter refuses a non-permitted document before any token " +
    "or network use", async () => {
    let tokens = 0;
    let fetches = 0;
    const p = provider.createVertexGeminiProvider({project: "p",
      location: "europe-west4", model: "m",
      getToken: async () => {
        tokens++;
        return "t";
      },
      fetchImpl: async () => {
        fetches++;
        throw new Error("must not be called");
      }});
    await expect(p.extract([doc("safetyPlan"), doc("approvalEvidence", 2)]))
      .rejects.toMatchObject({code: "documentNotPermitted"});
    expect([tokens, fetches]).toEqual([0, 0]);
  });

  /** A draft with one document of each role (plus a site item). */
  async function mixed() {
    const v = await draft(); // safetyPlan "Safety Plan"
    const add = async (role, title, fileName = `${role}.pdf`) => {
      const bytes = syntheticPdf(role);
      const r = await upload(v.planId, v.versionId, bytes,
        {role, title, fileName});
      return {...r, bytes};
    };
    const aha = await add("aha", "SYNTHETIC AHA register");
    const appendix = await add("appendix", "SYNTHETIC Appendix");
    const evidence = await add("approvalEvidence",
      "SYNTHETIC Signed approval");
    const drawing = await add("drawing", "SYNTHETIC Drawing");
    const other = await add("other", "SYNTHETIC Other");
    return {v, aha, appendix, evidence, drawing, other};
  }

  test("approval evidence, drawings, other and unknown roles are never " +
    "retrieved or transmitted; the three permitted roles are", async () => {
    const x = await mixed();
    // Unknown and missing roles, set directly on the document records.
    await db.doc(`${O}/safety_plans/${x.v.planId}/documents/` +
      x.other.documentId).update({role: "mystery"});
    await db.doc(`${O}/safety_plans/${x.v.planId}/documents/` +
      x.drawing.documentId).update({role: null});
    // Delete the stored bytes of every excluded document: a run that tried
    // to read any of them would fail. It must complete.
    const revisions = (await db.collectionGroup("revisions").get()).docs;
    for (const id of [x.evidence.revisionId, x.drawing.revisionId,
      x.other.revisionId]) {
      const r = revisions.find((d) => d.id === id);
      await bucket.file(r.data().storagePath).delete();
    }
    const p = mockProvider(FIXTURE);
    provider.setAiProviderForTesting(p);

    const r = await run(x.v);
    expect(r.status).toBe("completed");
    // One call per permitted document, plus the cross-check of all three;
    // no call ever carries an excluded document.
    expect(p.calls.filter((c) => c.length === 1)).toHaveLength(3);
    expect(p.calls).toHaveLength(4);
    for (const c of p.calls) {
      for (const d of c) {
        expect(["safetyPlan", "aha", "appendix"]).toContain(d.role);
      }
    }
    const sent = p.calls.find((c) => c.length === 3);
    expect(sent.map((d) => d.role).sort())
      .toEqual(["aha", "appendix", "safetyPlan"]);
    expect(sent.map((d) => d.title)).not.toEqual(expect.arrayContaining(
      ["SYNTHETIC Signed approval"]));
    expect(sent.map((d) => d.sha).sort()).toEqual(
      [sha(x.v.pdf), sha(x.aha.bytes), sha(x.appendix.bytes)].sort());

    const runInfo = (await view(x.v)).runs[0];
    const skipped = Object.fromEntries(runInfo.skippedDocuments
      .map((d) => [d.title, d.reason]));
    expect(skipped).toEqual({
      "SYNTHETIC Signed approval": "roleNotPermitted",
      "SYNTHETIC Drawing": "roleNotPermitted",
      "SYNTHETIC Other": "roleNotPermitted",
    });
    expect(runInfo.documents.map((d) => d.title).sort()).toEqual(
      ["SYNTHETIC AHA register", "SYNTHETIC Appendix", "Safety Plan"]);
  });

  test("the prompt names only the permitted documents", async () => {
    const x = await mixed();
    let prompt = null;
    provider.setAiProviderForTesting({name: "gemini", model: "m",
      location: "test", async extract(documents) {
        prompt = provider.buildGeminiRequest(documents);
        return {rawText: JSON.stringify(FIXTURE), model: "m",
          finishReason: "STOP", usage: null};
      }});
    await run(x.v);
    const text = JSON.stringify(prompt.contents);
    expect(text).toMatch(/SYNTHETIC AHA register/);
    expect(text).not.toMatch(
      /Signed approval|SYNTHETIC Drawing|SYNTHETIC Other/);
    const inline = prompt.contents[0].parts.filter((q) => q.inlineData);
    expect(inline).toHaveLength(3);
    for (const q of inline) {
      expect(Buffer.from(q.inlineData.data, "base64").toString())
        .not.toMatch(/approvalEvidence|drawing|other/);
    }
  });

  test("a cited excluded document cannot enter a proposal", async () => {
    const x = await mixed();
    // Three documents are sent (indexes 1-3); anything else is unknown.
    provider.setAiProviderForTesting(mockProvider({items: [
      {ref: "a", type: "workPackage", name: "Roof works",
        sourceText: "SYNTHETIC Roof works", documentIndex: 4, page: 1},
      {ref: "b", type: "workPackage", name: "Roof works",
        sourceText: "SYNTHETIC Roof works", documentIndex: 1, page: 1},
    ], findings: [{type: "gap", description: "SYNTHETIC",
      documentIndex: 5, page: 1}]}));
    const r = await run(x.v);
    // Each of the 4 calls (3 documents + cross-check) drops the item and
    // the finding that cite unknown documents; the valid work package of
    // the three document calls merges into one.
    expect(r.counts).toMatchObject({items: 1, findings: 0, dropped: 8});
    const state = await view(x.v);
    const cited = state.proposals.map((q) => q.citation.documentRevisionId);
    for (const id of [x.evidence.revisionId, x.drawing.revisionId,
      x.other.revisionId]) {
      expect(cited).not.toContain(id);
    }
  });

  test("a version with only excluded documents fails before the provider " +
    "is called", async () => {
    const {planId} = await call(plan.createSafetyPlan, "admin-1",
      {projectId: "project-1", title: "SYNTHETIC plan"});
    const {versionId} = await call(plan.startSafetyPlanVersion, "admin-1",
      {planId, kind: "original"});
    await upload(planId, versionId, syntheticPdf("ev"),
      {role: "approvalEvidence", title: "SYNTHETIC Signed approval"});
    const p = mockProvider(FIXTURE);
    provider.setAiProviderForTesting(p);
    const r = await call(ai.runSafetyPlanAiExtraction, "admin-1",
      {planId, versionId, requestId: "req-only-ev-1"});
    expect(r).toMatchObject({status: "failed",
      errorCode: "noSupportedDocuments"});
    expect(p.calls).toHaveLength(0);
  });
});

// ===========================================================================
describe("region: eligible regional endpoints and formal approval only",
  () => {
    const base = {AI_EXTRACTION_ENABLED: "true", GEMINI_MODEL: "m",
      GCLOUD_PROJECT: "p", GEMINI_REGION_APPROVAL_REF: "SYNTHETIC-APPROVAL-1",
      AI_EXTRACTION_SERVICE_ACCOUNT: RUNTIME_SA,
      AI_EXTRACTION_FUNCTION_REGION: "europe-west4"};

    test("global, empty, malformed and ineligible regions fail closed",
      () => {
        for (const loc of [undefined, "", " ", "global", "GLOBAL", "US",
          "EU", "US-CENTRAL1", " us-central1", "us-central1 ", "us ",
          "europe-west99", "africa-south1", "asia-southeast1",
          "us-central1/../global"]) {
          expect(provider.extractionGate({...base, GEMINI_LOCATION: loc}))
            .toMatchObject({enabled: false, reason: "regionNotApproved"});
        }
      });

    test("the US and EU data-residency multi-regions are eligible", () => {
      for (const loc of ["us", "eu", "us-central1"]) {
        expect(provider.extractionGate({...base, GEMINI_LOCATION: loc}))
          .toMatchObject({enabled: true});
      }
    });

    test("an eligible region still needs a formal approval reference", () => {
      for (const ref of [undefined, "", "   "]) {
        expect(provider.extractionGate({...base, GEMINI_LOCATION: "us-central1",
          GEMINI_REGION_APPROVAL_REF: ref})).toMatchObject({enabled: false,
          reason: "regionNotApproved"});
      }
      for (const loc of ["us-central1", "europe-west1", "europe-west4"]) {
        expect(provider.extractionGate({...base, GEMINI_LOCATION: loc}))
          .toEqual({enabled: true, reason: null, message: null});
      }
    });

    test("the eligible list is exactly the reviewed set; global is never " +
    "in it", () => {
      expect([...provider.ELIGIBLE_VERTEX_REGIONS].sort())
        .toEqual(["eu", "europe-west1", "europe-west4", "us", "us-central1"]);
      expect(provider.isEligibleRegion("global")).toBe(false);
    });

    test("the adapter refuses an ineligible region before any token or " +
    "network use", async () => {
      for (const location of ["global", "", "europe-west99"]) {
        let used = 0;
        const p = provider.createVertexGeminiProvider({project: "p", location,
          model: "m", getToken: async () => {
            used++;
            return "t";
          },
          fetchImpl: async () => {
            used++;
            throw new Error("must not be called");
          }});
        await expect(p.extract([{index: 1, title: "x", role: "safetyPlan",
          fileName: "x.pdf", contentType: "application/pdf",
          bytes: Buffer.from("%PDF")}])).rejects.toMatchObject(
          {code: "regionNotApproved"});
        expect(used).toBe(0);
      }
    });

    test("with the region misconfigured the callable is refused before " +
    "anything is read or recorded (no test provider)", async () => {
      const v = await draft();
      const env = {AI_EXTRACTION_ENABLED: "true", GEMINI_MODEL: "m",
        GEMINI_REGION_APPROVAL_REF: "SYNTHETIC-APPROVAL-1",
        GEMINI_LOCATION: "global"};
      const saved = Object.fromEntries(Object.keys(env)
        .map((k) => [k, process.env[k]]));
      Object.assign(process.env, env);
      try {
        await expect(run(v)).rejects.toMatchObject(
          {code: "failed-precondition",
            message: expect.stringMatching(/never global/)});
      } finally {
        for (const [k, value] of Object.entries(saved)) {
          if (value === undefined) delete process.env[k];
          else process.env[k] = value;
        }
      }
      expect((await db.collection(`${vpath(v)}/ai_extraction_runs`).get())
        .size).toBe(0);
    });

    test("a run records its region and the approval that allowed it",
      async () => {
        const v = await draft();
        provider.setAiProviderForTesting(mockProvider(FIXTURE));
        const saved = {L: process.env.GEMINI_LOCATION,
          R: process.env.GEMINI_REGION_APPROVAL_REF};
        process.env.GEMINI_LOCATION = "europe-west4";
        process.env.GEMINI_REGION_APPROVAL_REF = "SYNTHETIC-APPROVAL-1";
        try {
          const r = await run(v);
          const doc = (await db.doc(`${vpath(v)}/ai_extraction_runs/` +
          r.runId).get()).data();
          expect(doc).toMatchObject({region: "europe-west4",
            regionApprovalRef: "SYNTHETIC-APPROVAL-1"});
        } finally {
          if (saved.L === undefined) delete process.env.GEMINI_LOCATION;
          else process.env.GEMINI_LOCATION = saved.L;
          if (saved.R === undefined) {
            delete process.env.GEMINI_REGION_APPROVAL_REF;
          } else {
            process.env.GEMINI_REGION_APPROVAL_REF = saved.R;
          }
        }
      });
  });

// ===========================================================================
describe("P15 runtime identity and region fail closed", () => {
  const withEnv = async (env, fn) => {
    const saved = Object.fromEntries(Object.keys(env)
      .map((k) => [k, process.env[k]]));
    for (const [k, v] of Object.entries(env)) {
      if (v === undefined) delete process.env[k];
      else process.env[k] = v;
    }
    try {
      return await fn();
    } finally {
      for (const [k, v] of Object.entries(saved)) {
        if (v === undefined) delete process.env[k];
        else process.env[k] = v;
      }
    }
  };

  test("a missing, default or placeholder identity, or a missing or " +
    "global region, refuses the run before anything is read or sent - " +
    "even with a provider available", async () => {
    const v = await draft();
    const p = mockProvider(FIXTURE);
    provider.setAiProviderForTesting(p);
    const cases = [
      {AI_EXTRACTION_SERVICE_ACCOUNT: undefined},
      {AI_EXTRACTION_SERVICE_ACCOUNT: "default"},
      {AI_EXTRACTION_SERVICE_ACCOUNT:
        "585202248724-compute@developer.gserviceaccount.com"},
      {AI_EXTRACTION_SERVICE_ACCOUNT:
        "change-me@jva-safety-rules-test.iam.gserviceaccount.com"},
      {AI_EXTRACTION_FUNCTION_REGION: undefined},
      {AI_EXTRACTION_FUNCTION_REGION: "global"},
      {AI_EXTRACTION_FUNCTION_REGION: "us-central"},
    ];
    let i = 0;
    for (const env of cases) {
      await withEnv(env, async () => {
        await expect(run(v, "admin-1", `req-cfg-0000${i++}`)).rejects
          .toMatchObject({code: "failed-precondition"});
      });
    }
    expect(p.calls).toHaveLength(0);
    expect((await db.collection(`${vpath(v)}/ai_extraction_runs`).get())
      .size).toBe(0);
    // Correctly configured, the same run proceeds.
    expect((await run(v)).status).toBe("completed");
  });

  test("the gate reports a misconfigured runtime", () => {
    const env = {AI_EXTRACTION_ENABLED: "true", GEMINI_MODEL: "m",
      GEMINI_LOCATION: "europe-west4", GCLOUD_PROJECT: "p",
      GEMINI_REGION_APPROVAL_REF: "SYNTHETIC-APPROVAL-1",
      AI_EXTRACTION_SERVICE_ACCOUNT: RUNTIME_SA,
      AI_EXTRACTION_FUNCTION_REGION: "europe-west4"};
    expect(provider.extractionGate(env).enabled).toBe(true);
    for (const bad of [{AI_EXTRACTION_SERVICE_ACCOUNT: ""},
      {AI_EXTRACTION_SERVICE_ACCOUNT: "default"},
      {AI_EXTRACTION_FUNCTION_REGION: "global"},
      {AI_EXTRACTION_FUNCTION_REGION: undefined}]) {
      expect(provider.extractionGate({...env, ...bad})).toMatchObject(
        {enabled: false, reason: "runtimeNotConfigured"});
    }
    // The extraction gate itself stays closed by default.
    expect(provider.extractionGate({...env,
      AI_EXTRACTION_ENABLED: undefined}).reason).toBe("gatesNotCleared");
  });

  test("the app is told the pinned region only when it is valid",
    async () => {
      const v = await draft();
      expect((await view(v)).runRegion).toBe("europe-west4");
      for (const bad of ["global", "", undefined, "us-central"]) {
        await withEnv({AI_EXTRACTION_FUNCTION_REGION: bad}, async () => {
          expect((await view(v)).runRegion).toBeNull();
        });
      }
    });
});

// ===================================================================
// G-extraction acceptance (2026-12-02). MOCKED PROVIDER — nothing is
// sent to Google. Proves the workflow around Gemini, not Gemini itself.
// ===================================================================
describe("deferring a proposal", () => {
  const defer = (v, proposalId, extra = {}, uid = "admin-1") =>
    call(ai.deferSafetyPlanAiProposal, uid, {planId: v.planId,
      versionId: v.versionId, proposalId, ...extra});

  test("a deferred proposal stays unresolved while eligible work is handed " +
    "to verification; every decision is audited",
  async () => {
    const v = await draft();
    provider.setAiProviderForTesting(mockProvider(FIXTURE));
    await run(v);
    const proposals = (await view(v)).proposals;
    const wp = byRef(proposals, (p) => p.type === "workPackage").proposalId;
    await expect(defer(v, wp)).rejects.toMatchObject(
      {code: "invalid-argument"});
    // The Safety Officer may defer (triage); Site Manager/Worker may not.
    for (const uid of ["sm-1", "worker-1"]) {
      await expect(defer(v, wp, {reason: "x"}, uid)).rejects.toMatchObject(
        {code: "permission-denied"});
    }
    await defer(v, wp, {reason: "SYNTHETIC officer defer"}, "so-1");
    await defer(v, wp, {reason: "SYNTHETIC check the trade on page 3"});
    let p = (await view(v)).proposals.find((q) => q.proposalId === wp);
    expect(p).toMatchObject({status: "deferred",
      deferReason: "SYNTHETIC check the trade on page 3"});
    for (const q of proposals) {
      if (q.proposalId !== wp) await reject(v, q.proposalId);
    }
    await call(plan.submitSafetyPlanForReview, "admin-1", {
      planId: v.planId, versionId: v.versionId});
    p = (await view(v)).proposals.find((q) => q.proposalId === wp);
    expect(p).toMatchObject({status: "deferred",
      deferReason: "SYNTHETIC check the trade on page 3"});
    const actions = (await db.collection("audit_logs").get()).docs
      .map((d) => d.data().action);
    expect(actions).toEqual(expect.arrayContaining([
      "safetyPlan.aiProposalDeferred", "safetyPlan.aiProposalRejected"]));
  });
});

describe("acceptance — Safety Plan and AHA, multi-page (MOCKED provider)",
  () => {
    const AHA_ANSWER = splitByDocument({
      items: [
        {ref: "wp", type: "workPackage", name: "Roof works",
          sourceText: "SYNTHETIC 4.1 Roof works", documentIndex: 1,
          page: 3},
        {ref: "act", parentRef: "wp", type: "activity",
          name: "Roof sheet replacement",
          sourceText: "SYNTHETIC Roof sheet replacement", documentIndex: 1,
          page: 4},
        {ref: "aha", parentRef: "act", type: "aha", title: "AHA-07",
          sourceText: "SYNTHETIC AHA-07", documentIndex: 2, page: 1},
        // Page 2 of the AHA: a hazard with NO stated risk rating, and an
        // ambiguous control.
        {ref: "hz", parentRef: "aha", type: "hazard",
          description: "Fall from edge",
          sourceText: "SYNTHETIC Fall from edge", documentIndex: 2, page: 2,
          flags: [{type: "missing", note: "No risk rating stated."}]},
        {ref: "ppe", parentRef: "hz", type: "control",
          description: "Harness", controlType: "ppe",
          sourceText: "SYNTHETIC Harness to be worn", documentIndex: 2,
          page: 3, flags: [{type: "ambiguity",
            note: "Anchor point not specified."}]},
      ],
      findings: [{type: "gap", description: "No rescue plan stated.",
        documentIndex: 2, page: 3, relatedRefs: ["aha"]}],
    });

    test("both documents are sent and cited by page; missing and " +
      "ambiguous content is flagged, not invented; corrupt files are " +
      "refused; a failed run is recoverable; extraction never approves, " +
      "verifies or publishes", async () => {
      const v = await draft();
      // A corrupt "PDF" (wrong signature) is refused at upload.
      const corrupt = Buffer.from("NOT A PDF ".repeat(200));
      await expect(upload(v.planId, v.versionId, corrupt,
        {fileName: "broken.pdf", title: "SYNTHETIC broken"})).rejects
        .toBeDefined();
      // The synthetic multi-page AHA.
      const aha = syntheticPdf("AHA multi-page\n%%Page 1\n%%Page 2\n%%Page 3");
      const {revisionId: ahaRev} = await upload(v.planId, v.versionId, aha,
        {fileName: "aha.pdf", title: "SYNTHETIC AHA-07", role: "aha"});

      // 1. Gemini fails: the run fails with a code, no proposals.
      provider.setAiProviderForTesting(mockProvider(
        new provider.ProviderError("unavailable", "down")));
      expect(await run(v, "admin-1", "req-accept-0001")).toMatchObject(
        {status: "failed", errorCode: "unavailable"});
      // 2. Retried with a new request id: succeeds.
      const p = mockProvider(AHA_ANSWER);
      provider.setAiProviderForTesting(p);
      const ok = await run(v, "admin-1", "req-accept-0002");
      expect(ok).toMatchObject({status: "completed",
        counts: {items: 5, findings: 1}});
      // One call per document, plus the cross-check of both.
      expect(p.calls.map((c) => c.map((d) => d.role).join("+")).sort())
        .toEqual(["aha", "safetyPlan", "safetyPlan+aha"]);
      // A duplicate of the successful request does not call Gemini again.
      await run(v, "admin-1", "req-accept-0002");
      expect(p.calls).toHaveLength(3);

      const state = await view(v);
      expect(state.runs.map((r) => r.status).sort())
        .toEqual(["completed", "failed"]);
      const hz = state.proposals.find((q) => q.type === "hazard");
      expect(hz.citation).toMatchObject({documentRevisionId: ahaRev, page: 2,
        documentTitle: "SYNTHETIC AHA-07"});
      expect(hz.fields.riskRating).toBeUndefined();
      expect(hz.flags).toEqual(expect.arrayContaining([
        expect.objectContaining({type: "missing", origin: "model"})]));
      const ppe = state.proposals.find((q) => q.type === "control");
      expect(ppe.flags.map((f) => f.type)).toEqual(
        expect.arrayContaining(["ambiguity", "aiClassification"]));
      expect(ppe.citation.page).toBe(3);

      // Human review: edit + adopt, adopt, defer, reject.
      const id = (t) => state.proposals.find((q) => q.type === t)
        .proposalId;
      await adopt(v, id("workPackage"));
      await adopt(v, id("activity"));
      await adopt(v, id("aha"));
      const {itemId: hzItem} = await adopt(v, id("hazard"), {
        fields: {description: "Fall from edge"}});
      await call(ai.deferSafetyPlanAiProposal, "admin-1", {planId: v.planId,
        versionId: v.versionId, proposalId: id("control"),
        reason: "SYNTHETIC confirm the anchor point"});
      const finding = state.proposals.find((q) => q.kind === "finding");
      await reject(v, finding.proposalId, {reason: "SYNTHETIC covered " +
        "elsewhere"});
      const hzDoc = (await db.doc(`${vpath(v)}/items/${hzItem}`).get())
        .data();
      expect(hzDoc).toMatchObject({verificationStatus: "unverified",
        createdBy: "admin-1", origin: {kind: "aiProposal",
          editedBeforeAdoption: true}});
      // Extraction never approves or publishes.
      const version = (await db.doc(vpath(v)).get()).data();
      expect(version.status).toBe("draft");
      const verified = await db.collection(`${vpath(v)}/items`)
        .where("verificationStatus", "==", "verified").get();
      expect(verified.empty).toBe(true);
      const site = (await db.doc(`${O}/projects/project-1`).get()).data();
      expect(site.activeBaseline).toBeUndefined();
      // The originals and the run history stay available.
      const runs = await db.collection(`${vpath(v)}/ai_extraction_runs`)
        .get();
      expect(runs.size).toBe(2);
      const [stored] = await bucket.getFiles({prefix: `${O}/`});
      expect(stored.length).toBeGreaterThanOrEqual(2);
    });
  });

// ===========================================================================
describe("the whole operational structure from the Safety Plan and AHA " +
  "together (2026-12-02)", () => {
  const STRUCTURE = {
    items: [
      {ref: "s1", type: "site", name: "SYNTHETIC House 514",
        location: "SYNTHETIC Lonetree Compound",
        projectName: "SYNTHETIC Roof Replacement", projectCode: "SRR-9",
        client: "SYNTHETIC Client", scopeOfWork: "SYNTHETIC roof works",
        sourceText: "SYNTHETIC Project: SYNTHETIC Roof Replacement " +
          "(SRR-9) for SYNTHETIC Client at SYNTHETIC House 514, SYNTHETIC " +
          "Lonetree Compound. Scope: SYNTHETIC roof works",
        documentIndex: 1, page: 1, section: "1"},
      {ref: "e1", parentRef: "s1", type: "emergencyInfo",
        assemblyPoint: "SYNTHETIC gate", ambulancePhone: "999",
        sourceText: "SYNTHETIC Assembly: SYNTHETIC gate. Ambulance 999",
        documentIndex: 1, page: 2},
      {ref: "w1", parentRef: "s1", type: "workPackage", name: "SYNTHETIC " +
        "roofing", sourceText: "SYNTHETIC roofing", documentIndex: 1,
      page: 3},
      {ref: "a1", parentRef: "w1", type: "activity", name: "SYNTHETIC " +
        "strip sheets", sequence: "1", equipment: "SYNTHETIC scaffold",
      sourceText: "SYNTHETIC 1. SYNTHETIC strip sheets using SYNTHETIC " +
        "scaffold", documentIndex: 2, page: 1},
      {ref: "h1", parentRef: "a1", type: "aha", title: "SYNTHETIC AHA",
        sourceText: "SYNTHETIC AHA", documentIndex: 2, page: 1},
      {ref: "z1", parentRef: "h1", type: "hazard", description: "SYNTHETIC " +
        "fall", riskRating: "High", sourceText: "SYNTHETIC fall — High",
      documentIndex: 2, page: 2},
      ...[["ppe", "SYNTHETIC harness"], ["inspection", "SYNTHETIC daily " +
        "scaffold check"], ["permit", "SYNTHETIC roof permit"],
      ["training", "SYNTHETIC working at height card"]].map(([t, d], i) =>
        ({ref: `c${i}`, parentRef: "z1", type: "control", description: d,
          controlType: t, sourceText: d, documentIndex: 2, page: 2})),
    ],
    findings: [{type: "conflict", description: "The Safety Plan says two " +
      "harness points; the AHA says one.", documentIndex: 2, page: 2,
    relatedRefs: ["c0"]}],
  };

  /** A draft with a Safety Plan and an AHA and NO site item yet. */
  async function draftWithAha({aha = true} = {}) {
    const {planId} = await call(plan.createSafetyPlan, "admin-1",
      {title: "SYNTHETIC plan"});
    const {versionId} = await call(plan.startSafetyPlanVersion, "admin-1",
      {planId, kind: "original"});
    await upload(planId, versionId, syntheticPdf("P"));
    if (aha) {
      await upload(planId, versionId, syntheticPdf("H"),
        {title: "SYNTHETIC AHA", role: "aha"});
    }
    return {planId, versionId};
  }

  test("both documents are sent together; site, project identity, " +
    "emergency arrangements, sequence, equipment and typed controls are " +
    "proposed with page citations; conflicts become findings", async () => {
    const v = await draftWithAha();
    const sent = [];
    provider.setAiProviderForTesting(mockProvider((documents, options) => {
      sent.push(documents.map((d) => d.role).join("+"));
      return splitByDocument(STRUCTURE)(documents, options);
    }));
    const r = await run(v);
    expect(r.status).toBe("completed");
    // Each document alone, plus the cross-check of both.
    expect(sent.sort()).toEqual(["aha", "safetyPlan", "safetyPlan+aha"]);
    const {proposals, runs} = await view(v);
    expect(runs[0].warnings).toEqual([]);
    const site = proposals.find((p) => p.type === "site");
    expect(site.fields).toMatchObject({name: "SYNTHETIC House 514",
      projectName: "SYNTHETIC Roof Replacement", projectCode: "SRR-9",
      client: "SYNTHETIC Client"});
    expect(site.citation).toMatchObject({page: 1, section: "1"});
    expect(proposals.find((p) => p.type === "activity").fields)
      .toMatchObject({sequence: "1", equipment: "SYNTHETIC scaffold"});
    expect(proposals.filter((p) => p.type === "control")
      .map((p) => p.fields.controlType).sort())
      .toEqual(["inspection", "permit", "ppe", "training"]);
    expect(proposals.find((p) => p.kind === "finding"))
      .toMatchObject({issueType: "conflict"});
  });

  test("adopting the extracted site, then its work package and emergency " +
    "arrangements, chains automatically; a second site is refused; the " +
    "project identity is ready for publication", async () => {
    const v = await draftWithAha();
    provider.setAiProviderForTesting(mockProvider(splitByDocument(STRUCTURE)));
    await run(v);
    const {proposals} = await view(v);
    const id = (t) => proposals.find((p) => p.type === t).proposalId;
    const {itemId: siteItem} = await adopt(v, id("site"));
    const {itemId: wpItem} = await adopt(v, id("workPackage"));
    const {itemId: eItem} = await adopt(v, id("emergencyInfo"));
    const items = db.collection(`${vpath(v)}/items`);
    expect((await items.doc(wpItem).get()).data().parentItemId)
      .toBe(siteItem);
    expect((await items.doc(eItem).get()).data().parentItemId)
      .toBe(siteItem);
    expect((await items.doc(siteItem).get()).data()).toMatchObject({
      type: "site", parentItemId: null, verificationStatus: "unverified",
      origin: {kind: "aiProposal"}});
    // A second run's site cannot become a second site item.
    provider.setAiProviderForTesting(mockProvider(splitByDocument(STRUCTURE)));
    await run(v, "admin-1", "req-00000002");
    const second = (await view(v)).proposals.find((p) => p.type === "site" &&
      p.status === "proposed");
    await expect(adopt(v, second.proposalId)).rejects.toThrow(/already has/);
    const identity = await call(plan.getPlanProjectIdentity, "admin-1",
      {planId: v.planId, versionId: v.versionId});
    expect(identity.identity).toEqual({name: "SYNTHETIC Roof Replacement",
      code: "SRR-9", client: "SYNTHETIC Client"});
  });

  test("a missing AHA is reported on the run, never silently", async () => {
    const v = await draftWithAha({aha: false});
    provider.setAiProviderForTesting(mockProvider(splitByDocument(STRUCTURE)));
    await run(v);
    expect((await view(v)).runs[0].warnings).toEqual(["noAhaDocument"]);
  });

  test("quota exhaustion, timeouts and interrupted processing fail the " +
    "run with a stable code and can be retried with a new request",
  async () => {
    const v = await draftWithAha();
    const cases = [["rateLimited", "rateLimited"], ["timeout", "timeout"],
      ["truncated", "truncated"], ["network", "network"]];
    let i = 0;
    for (const [code, expected] of cases) {
      provider.setAiProviderForTesting(
        mockProvider(new provider.ProviderError(code, code)));
      expect(await run(v, "admin-1", `req-quota-00${i++}`))
        .toMatchObject({status: "failed", errorCode: expected});
    }
    provider.setAiProviderForTesting(mockProvider(splitByDocument(STRUCTURE)));
    expect((await run(v, "admin-1", "req-retry-0001")).status)
      .toBe("completed");
  });

  test("Adopt all → submit → the Safety Officer sees it, verifies all " +
    "(after confirming), and completes the review", async () => {
    const v = await draftWithAha();
    provider.setAiProviderForTesting(mockProvider(splitByDocument(
      STRUCTURE)));
    await run(v);
    await expect(call(ai.adoptAllSafetyPlanAiProposals, "sm-1",
      {planId: v.planId, versionId: v.versionId})).rejects.toThrow();
    const all = await call(ai.adoptAllSafetyPlanAiProposals, "admin-1",
      {planId: v.planId, versionId: v.versionId});
    expect(all.skippedCount).toBe(0);
    const state = await view(v);
    // Items are adopted; AI findings stay advisory and undecided.
    expect(state.proposals.filter((q) => q.kind === "item")
      .every((q) => q.status === "adopted")).toBe(true);
    expect(state.proposals.filter((q) => q.kind === "finding")
      .every((q) => q.status === "proposed")).toBe(true);
    const items = (await db.collection(`${vpath(v)}/items`).get()).docs
      .map((d) => ({id: d.id, ...d.data()}));
    const byType = (t) => items.filter((x) => x.type === t);
    expect(byType("site")).toHaveLength(1);
    expect(byType("workPackage")[0].parentItemId).toBe(byType("site")[0].id);
    expect(byType("aha")[0].parentItemId).toBe(byType("activity")[0].id);
    expect(byType("control")).toHaveLength(4);
    expect(items.every((x) => x.verificationStatus === "unverified"))
      .toBe(true);
    // Bulk adoption never turns an AI finding into a review issue.
    expect((await db.collection(`${vpath(v)}/issues`).get()).size)
      .toBe(0);

    await call(plan.submitSafetyPlanForReview, "admin-1",
      {planId: v.planId, versionId: v.versionId});
    const queue = await call(plan.getSafetyPlanReviewQueue, "so-1", {});
    expect(JSON.stringify(queue)).toContain(v.versionId);

    await expect(call(plan.verifyAllSafetyPlanItems, "so-1",
      {planId: v.planId, versionId: v.versionId}))
      .rejects.toThrow(/Confirm/);
    await expect(call(plan.verifyAllSafetyPlanItems, "admin-1",
      {planId: v.planId, versionId: v.versionId, confirmChecked: true}))
      .rejects.toThrow();
    // Every advisory note needs the Safety Officer's decision first.
    const notes = state.proposals.filter((q) => q.kind === "finding");
    expect(notes.length).toBeGreaterThan(0);
    const summary = () => call(plan.getSafetyPlanVersionSummary, "so-1",
      {planId: v.planId, versionId: v.versionId});
    expect((await summary()).advisoryNotes).toBe(notes.length);
    expect((await summary()).advisoryNoteTexts[0])
      .toBe(notes[0].description);
    await expect(call(plan.verifyAllSafetyPlanItems, "so-1",
      {planId: v.planId, versionId: v.versionId, confirmChecked: true}))
      .rejects.toThrow(/advisory notes first/);
    const decide = (uid, proposalId, decision) => call(
      ai.decideSafetyPlanAdvisoryNote, uid, {planId: v.planId,
        versionId: v.versionId, proposalId, decision});
    await expect(decide("admin-1", notes[0].proposalId, "x"))
      .rejects.toThrow(/permission/);
    await expect(decide("so-1", notes[0].proposalId, " ")).rejects.toThrow();
    await expect(decide("so-1", state.proposals
      .find((q) => q.kind === "item").proposalId, "x")).rejects.toThrow();
    for (const note of notes) {
      await decide("so-1", note.proposalId, "SYNTHETIC two wardens.");
    }
    expect((await summary()).advisoryNotes).toBe(0);
    expect((await view(v, "so-1")).proposals.find((q) =>
      q.proposalId === notes[0].proposalId)).toMatchObject({
      status: "decided", decision: "SYNTHETIC two wardens.",
      decidedBy: "so-1"});
    const done = await call(plan.verifyAllSafetyPlanItems, "so-1",
      {planId: v.planId, versionId: v.versionId, confirmChecked: true});
    expect(done).toMatchObject({verified: items.length, skippedCount: 0});
    const after = (await db.collection(`${vpath(v)}/items`).get()).docs
      .map((d) => d.data());
    expect(after.every((x) => x.verificationStatus === "verified" &&
      x.verifiedBy === "so-1")).toBe(true);
    const reviewed = (await db.collection("audit_logs")
      .where("action", "==", "safetyPlan.itemReviewed").get()).size;
    expect(reviewed).toBe(items.length);
  });

  test("Adopt all with submit hands over to the Safety Officer in the same " +
    "call, notes and all; without a site nothing is sent", async () => {
    const v = await draftWithAha();
    const all = (extra) => call(ai.adoptAllSafetyPlanAiProposals, "admin-1",
      {planId: v.planId, versionId: v.versionId, submit: true, ...extra});
    expect((await all()).submitted).toBe(false);
    provider.setAiProviderForTesting(mockProvider(splitByDocument(
      STRUCTURE)));
    await run(v);
    expect((await all({type: "aha"})).submitted).toBe(false);
    expect((await all()).submitted).toBe(true);
    expect((await db.doc(vpath(v)).get()).data()).toMatchObject(
      {status: "inReview", submittedForReviewBy: "admin-1"});
  });

  test("AHA bulk adoption adopts only its linked parent chain before the " +
    "AHA and leaves unrelated proposals for their own review", async () => {
    const v = await draftWithAha();
    provider.setAiProviderForTesting(mockProvider(splitByDocument(STRUCTURE)));
    await run(v);
    const result = await call(ai.adoptAllSafetyPlanAiProposals, "admin-1",
      {planId: v.planId, versionId: v.versionId, type: "aha"});
    expect(result.skippedCount).toBe(0);
    const {proposals} = await view(v);
    const adoptedTypes = proposals.filter((p) => p.status === "adopted")
      .map((p) => p.type).filter(Boolean).sort();
    expect(adoptedTypes).toEqual(["activity", "aha", "site", "workPackage"]);
    expect(proposals.filter((p) => p.type === "hazard" ||
      p.type === "control").every((p) => p.status === "proposed"))
      .toBe(true);
    const items = (await db.collection(`${vpath(v)}/items`).get()).docs
      .map((d) => ({id: d.id, ...d.data()}));
    const activity = items.find((item) => item.type === "activity");
    const aha = items.find((item) => item.type === "aha");
    expect(aha.parentItemId).toBe(activity.id);
    expect(items.every((item) =>
      item.verificationStatus === "unverified")).toBe(true);
  });

  test("disagreeing site proposals collapse to ONE canonical site at " +
    "merge (earliest page, fullest kept; conflict flag carried), then " +
    "bulk adoption proceeds",
  async () => {
    const v = await draftWithAha();
    const ambiguous = {items: [
      {...STRUCTURE.items[0],
        flags: [{type: "conflict", note: "SYNTHETIC titles differ."}]},
      {...STRUCTURE.items[0], ref: "s1b", name: "SYNTHETIC Other House",
        projectName: "SYNTHETIC Other Replacement",
        sourceText: "SYNTHETIC Project: SYNTHETIC Other Replacement " +
          "at SYNTHETIC Other House."},
      ...STRUCTURE.items.slice(1),
    ], findings: STRUCTURE.findings};
    provider.setAiProviderForTesting(mockProvider(splitByDocument(ambiguous)));
    await run(v);
    const props = (await view(v)).proposals;
    const sites = props.filter((p) => p.type === "site");
    expect(sites).toHaveLength(1);
    expect(sites[0].fields.projectName)
      .toBe("SYNTHETIC Roof Replacement");
    expect(sites[0].flags.map((f) => f.type)).toContain("conflict");
    const bulk = await call(ai.adoptAllSafetyPlanAiProposals, "admin-1",
      {planId: v.planId, versionId: v.versionId});
    // One canonical site: everything bulk-adopts, nothing is skipped.
    expect(bulk.adopted).toBe(10);
    expect(bulk.skippedCount).toBe(0);
    const items = (await db.collection(`${vpath(v)}/items`).get()).docs
      .map((d) => d.data());
    expect(items.filter((i) => i.type === "site")).toHaveLength(1);
    expect(items.filter((i) => i.type === "control")).toHaveLength(4);
  });

  test("Verify all never verifies the officer's own entries", async () => {
    const v = await draftWithAha();
    const revs = (await db.doc(vpath(v)).get()).data().documentRevisionIds;
    await call(plan.addSafetyPlanItem, "admin-1", {planId: v.planId,
      versionId: v.versionId, type: "site", fields: {name: "SYNTHETIC S"},
      citations: [{documentRevisionId: revs[0], page: 1}],
      sourceText: "SYNTHETIC S"});
    await call(plan.submitSafetyPlanForReview, "admin-1",
      {planId: v.planId, versionId: v.versionId});
    const items = await db.collection(`${vpath(v)}/items`).get();
    await items.docs[0].ref.update({lastCorrectedBy: "so-1"});
    const done = await call(plan.verifyAllSafetyPlanItems, "so-1",
      {planId: v.planId, versionId: v.versionId, confirmChecked: true});
    expect(done).toMatchObject({verified: 0, skippedCount: 1});
    expect(done.skipped[0].reason).toMatch(/another person/);
  });
});

describe("cost control: a hard daily run limit per organization", () => {
  afterEach(() => {
    delete process.env.AI_EXTRACTION_DAILY_RUN_LIMIT;
  });

  test("runs beyond the limit are refused before anything is read or " +
    "sent; each run records its processing time", async () => {
    process.env.AI_EXTRACTION_DAILY_RUN_LIMIT = "2";
    const v = await draft();
    const calls = [];
    provider.setAiProviderForTesting(mockProvider((documents) => {
      calls.push(documents.length);
      return FIXTURE;
    }));
    expect((await run(v, "admin-1", "req-limit-0001")).status)
      .toBe("completed");
    expect((await run(v, "admin-1", "req-limit-0002")).status)
      .toBe("completed");
    await expect(run(v, "admin-1", "req-limit-0003"))
      .rejects.toMatchObject({code: "resource-exhausted"});
    expect(calls).toHaveLength(2);
    // A repeated request id is not a new run (not counted, not refused).
    expect((await run(v, "admin-1", "req-limit-0001")).alreadyRequested)
      .toBe(true);
    const day = new Date().toISOString().slice(0, 10);
    expect((await db.doc(`${O}/ai_extraction_usage/${day}`).get()).data()
      .runs).toBe(2);
    const runs = await db.collection(`${vpath(v)}/ai_extraction_runs`).get();
    for (const r of runs.docs) {
      expect(typeof r.data().latencyMs).toBe("number");
    }
  });

  test("the limit defaults to 25 and ignores invalid values", () => {
    expect(ai.dailyRunLimit()).toBe(25);
    for (const v of ["0", "-3", "abc", "2.5", "5000"]) {
      process.env.AI_EXTRACTION_DAILY_RUN_LIMIT = v;
      expect(ai.dailyRunLimit()).toBe(25);
    }
    process.env.AI_EXTRACTION_DAILY_RUN_LIMIT = "40";
    expect(ai.dailyRunLimit()).toBe(40);
  });
});

// ===========================================================================
describe("UPGRADE PHASE 1: the Weekly Planner's site Gantt read", () => {
  test("only the Site Manager (and the Admin) reads a site's Gantt; never " +
    "the Safety Officer or crews", async () => {
    await db.doc(`${O}/sites/site-1`).set({organizationId: ORG,
      projectId: "project-1", name: "SYNTHETIC site", status: "active",
      activeBaseline: {planId: "plan-x", versionId: "v-x"}});
    await db.doc(`users/worker-1/memberships/${ORG}`)
      .update({siteIds: ["site-1"]});
    for (const uid of ["so-1", "worker-1", "nobody"]) {
      await expect(call(gantt.getProjectGanttExtraction, uid,
        {siteId: "site-1"})).rejects.toThrow(/permission/);
    }
    for (const uid of ["sm-1", "admin-1"]) {
      // Allowed through: any later refusal is about the data, not the role.
      const outcome = await call(gantt.getProjectGanttExtraction, uid,
        {siteId: "site-1"}).catch((error) => error);
      expect(String(outcome?.code ?? "")).not.toBe("permission-denied");
    }
  });
});
