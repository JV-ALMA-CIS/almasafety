/**
 * R2 Safety Plan lifecycle — `safety_plan_callable.ts` and
 * `safety_plan_document_callable.ts`.
 *
 * FIXTURES ARE SYNTHETIC. No Rosslyn source document is in the repository,
 * so the files and transcribed text below are clearly-marked test
 * placeholders — not real Safety Plan content.
 *
 * Requires `npm run test:callables` (Firestore + Storage emulators).
 */

const {createHash} = require("crypto");
const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");
const {getStorage} = require("firebase-admin/storage");

const PROJECT_ID = "jva-safety-rules-test";
const BUCKET = `${PROJECT_ID}.appspot.com`;
const ORG = "org-jv";
const O = `organizations/${ORG}`;

let app;
let db;
let bucket;
let plan;
let docs;
let org;

beforeAll(() => {
  process.env.GCLOUD_PROJECT = PROJECT_ID;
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
  require("./diagnostics/storage_retry_trace")
    .traceStorageRetries(bucket.storage, "safety_plan_callable");
  plan = require("../lib/safety_plan_callable");
  docs = require("../lib/safety_plan_document_callable");
  org = require("../lib/organization_callable");
});

afterAll(async () => {
  if (app) await deleteApp(app);
});

beforeEach(async () => {
  const collections = await db.listCollections();
  await Promise.all(collections.map((c) => db.recursiveDelete(c)));
  const [files] = await bucket.getFiles();
  await Promise.all(files.map((f) => f.delete({ignoreNotFound: true})));

  const person = async (uid, role, extra = {}) => {
    await db.doc(`users/${uid}`).set({uid, name: `Name ${uid}`,
      accountStatus: "active", ...(role === "admin" ?
        {platformRole: "admin"} : {}), ...extra});
    if (role !== "admin") {
      await db.doc(`users/${uid}/memberships/${ORG}`).set({
        organizationId: ORG, role, status: "active",
        siteIds: role === "foreman" || role === "worker" ? ["site-old"] : [],
      });
    }
  };
  await person("admin-1", "admin");
  await person("admin-2", "admin");
  await person("so-1", "safetyOfficer");
  await person("sm-1", "siteManager");
  await person("foreman-1", "foreman");
  await person("worker-1", "worker");
  await db.doc(O).set({name: "JV", managedBy: []});
  await db.doc(`${O}/projects/project-1`).set({organizationId: ORG,
    name: "Roofing", code: "RF", status: "active"});
  await db.doc(`${O}/sites/site-old`).set({organizationId: ORG,
    projectId: "project-1", name: "Existing site", code: "EX",
    status: "active"});
});

const call = (fn, uid, data) => fn.run({auth: {uid, token: {}},
  data: {organizationId: ORG, ...data}, rawRequest: {}});

/** A synthetic PDF of [size] bytes. */
function syntheticPdf(size = 4096, label = "A") {
  const head = Buffer.from(
    `%PDF-1.4\n% SYNTHETIC TEST FIXTURE ${label} - not a real Safety Plan\n`);
  const body = Buffer.alloc(Math.max(0, size - head.length), 0x20);
  return Buffer.concat([head, body]).subarray(0, size);
}
const sha = (bytes) => createHash("sha256").update(bytes).digest("hex");

/** Uploads [bytes] via the chunked callables; returns the result. */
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
  return call(docs.completeSafetyPlanDocumentUpload, "admin-1",
    {sessionId});
}

async function newPlan(extra = {}) {
  const {planId} = await call(plan.createSafetyPlan, "admin-1",
    {projectId: "project-1", title: "Synthetic plan", ...extra});
  const {versionId} = await call(plan.startSafetyPlanVersion, "admin-1",
    {planId, kind: "original"});
  return {planId, versionId};
}

const cite = (revisionId, page = 1) => [{documentRevisionId: revisionId,
  page, section: "SYNTHETIC §1"}];

/** Transcribes a minimal valid hierarchy; returns the item ids. */
async function transcribe(planId, versionId, revisionId, siteFields = {}) {
  const add = (type, fields, parentItemId) => call(plan.addSafetyPlanItem,
    "admin-1", {planId, versionId, type, fields, parentItemId,
      citations: cite(revisionId), sourceText: `SYNTHETIC ${type} text`});
  const site = (await add("site", {name: "Synthetic Site", ...siteFields}))
    .itemId;
  const wp = (await add("workPackage", {name: "Synthetic WP"}, site)).itemId;
  const act = (await add("activity", {name: "Synthetic activity"}, wp))
    .itemId;
  const aha = (await add("aha", {title: "Synthetic AHA"}, act)).itemId;
  const hazard = (await add("hazard", {description: "Synthetic hazard"},
    aha)).itemId;
  const control = (await add("control", {description: "Synthetic control",
    controlType: "ppe"}, hazard)).itemId;
  return {site, wp, act, aha, hazard, control};
}

async function submit(planId, versionId) {
  return call(plan.submitSafetyPlanForReview, "admin-1", {planId, versionId});
}

async function verifyAll(planId, versionId) {
  const items = await db.collection(
    `${O}/safety_plans/${planId}/versions/${versionId}/items`)
    .where("status", "==", "active").get();
  for (const item of items.docs) {
    if (item.data().verificationStatus !== "verified") {
      await call(plan.verifySafetyPlanItem, "so-1", {planId, versionId,
        itemId: item.id, decision: "verified"});
    }
  }
}


/** An original version transcribed, verified and reviewed. */
async function reviewedOriginal(extra = {}, siteFields = {}) {
  const {planId, versionId} = await newPlan(extra);
  const {revisionId} = await upload(planId, versionId, syntheticPdf());
  const ids = await transcribe(planId, versionId, revisionId, siteFields);
  await submit(planId, versionId);
  await verifyAll(planId, versionId);
  await call(plan.completeSafetyPlanReview, "so-1", {planId, versionId});
  return {planId, versionId, revisionId, ids};
}

async function publishedOriginal(extra = {}) {
  const ctx = await reviewedOriginal(extra);
  const result = await call(plan.publishSafetyPlanVersion, "sm-1",
    {planId: ctx.planId, versionId: ctx.versionId});
  return {...ctx, siteId: result.siteId};
}

const version = async (planId, versionId) => (await db.doc(
  `${O}/safety_plans/${planId}/versions/${versionId}`).get()).data();
const item = async (planId, versionId, itemId) => (await db.doc(
  `${O}/safety_plans/${planId}/versions/${versionId}/items/${itemId}`)
  .get()).data();
const audit = async (action) => (await db.collection("audit_logs")
  .where("action", "==", action).get()).docs.map((d) => d.data());

describe("immutable, server-mediated source documents (D2)", () => {
  test("a multi-chunk upload is assembled, hashed, stored create-only and " +
    "recorded; staging is cleared", async () => {
    const {planId, versionId} = await newPlan();
    const bytes = syntheticPdf(docs.CHUNK_BYTES + 12345);
    const result = await upload(planId, versionId, bytes);
    expect(result.sha256).toBe(sha(bytes));
    const revision = (await db.doc(`${O}/safety_plans/${planId}/documents/` +
      `${result.documentId}/revisions/${result.revisionId}`).get()).data();
    expect(revision.sha256).toBe(sha(bytes));
    expect(revision.storagePath).toBe(`${O}/safety_plans/${planId}/` +
      `documents/${result.documentId}/${result.revisionId}/${sha(bytes)}.pdf`);
    const [stored] = await bucket.file(revision.storagePath).download();
    expect(sha(stored)).toBe(sha(bytes));
    const [meta] = await bucket.file(revision.storagePath).getMetadata();
    expect(meta.cacheControl).toBe("private, no-store, max-age=0");
    expect((await version(planId, versionId)).documentRevisionIds)
      .toEqual([result.revisionId]);
    const [staging] = await bucket.getFiles({
      prefix: `${O}/safety_plan_upload_staging/`});
    expect(staging).toHaveLength(0);
    expect(await audit("safetyPlan.documentUploaded")).toHaveLength(1);
    expect(JSON.stringify(revision)).not.toMatch(/token|https?:\/\//);
  });

  test("refuses a SHA-256, size or content-type mismatch", async () => {
    const {planId, versionId} = await newPlan();
    const bytes = syntheticPdf();
    const start = (overrides) => call(docs.startSafetyPlanDocumentUpload,
      "admin-1", {planId, versionId, fileName: "plan.pdf",
        contentType: "application/pdf", sha256: sha(bytes),
        sizeBytes: bytes.length, title: "Plan", role: "safetyPlan",
        ...overrides});
    const send = async (sessionId, data) => {
      await call(docs.uploadSafetyPlanDocumentChunk, "admin-1", {sessionId,
        index: 0, data: data.toString("base64")});
      return call(docs.completeSafetyPlanDocumentUpload, "admin-1",
        {sessionId});
    };
    const wrongHash = await start({sha256: "0".repeat(64)});
    await expect(send(wrongHash.sessionId, bytes)).rejects.toThrow(/SHA-256/);
    const png = Buffer.concat([Buffer.from([0x89, 0x50, 0x4e, 0x47]),
      Buffer.alloc(100)]);
    const wrongType = await start({sha256: sha(png), sizeBytes: png.length});
    await expect(send(wrongType.sessionId, png))
      .rejects.toThrow(/does not match its declared type/);
    const short = await start({sizeBytes: bytes.length + 10});
    await call(docs.uploadSafetyPlanDocumentChunk, "admin-1",
      {sessionId: short.sessionId, index: 0, data: bytes.toString("base64")});
    await expect(call(docs.completeSafetyPlanDocumentUpload, "admin-1",
      {sessionId: short.sessionId})).rejects.toThrow(/Not all/);
    await expect(start({contentType: "text/html"})).rejects.toThrow(/PDF/);
    expect((await version(planId, versionId)).documentRevisionIds)
      .toEqual([]);
  });

  test("chunks arrive in order; a retried chunk is not stored twice",
    async () => {
      const {planId, versionId} = await newPlan();
      const bytes = syntheticPdf(docs.CHUNK_BYTES + 10);
      const {sessionId} = await call(docs.startSafetyPlanDocumentUpload,
        "admin-1", {planId, versionId, fileName: "p.pdf",
          contentType: "application/pdf", sha256: sha(bytes),
          sizeBytes: bytes.length, title: "Plan", role: "safetyPlan"});
      const chunk = (i) => bytes.subarray(i * docs.CHUNK_BYTES,
        (i + 1) * docs.CHUNK_BYTES).toString("base64");
      await expect(call(docs.uploadSafetyPlanDocumentChunk, "admin-1",
        {sessionId, index: 1, data: chunk(1)})).rejects.toThrow(/Expected/);
      await call(docs.uploadSafetyPlanDocumentChunk, "admin-1",
        {sessionId, index: 0, data: chunk(0)});
      const retry = await call(docs.uploadSafetyPlanDocumentChunk, "admin-1",
        {sessionId, index: 0, data: chunk(0)});
      expect(retry.duplicate).toBe(true);
      await call(docs.uploadSafetyPlanDocumentChunk, "admin-1",
        {sessionId, index: 1, data: chunk(1)});
      const done = await call(docs.completeSafetyPlanDocumentUpload,
        "admin-1", {sessionId});
      expect(done.sha256).toBe(sha(bytes));
    });

  test("only an Admin uploads, only to a draft, only their own session",
    async () => {
      const {planId, versionId} = await newPlan();
      const bytes = syntheticPdf();
      const data = {planId, versionId, fileName: "p.pdf",
        contentType: "application/pdf", sha256: sha(bytes),
        sizeBytes: bytes.length, title: "Plan", role: "safetyPlan"};
      for (const uid of ["so-1", "sm-1", "foreman-1", "worker-1"]) {
        await expect(call(docs.startSafetyPlanDocumentUpload, uid, data))
          .rejects.toThrow(/permission/);
      }
      const {sessionId} = await call(docs.startSafetyPlanDocumentUpload,
        "admin-1", data);
      await expect(call(docs.uploadSafetyPlanDocumentChunk, "admin-2",
        {sessionId, index: 0, data: bytes.toString("base64")}))
        .rejects.toThrow(/does not exist/);
    });

  test("reading re-checks access: Admin and Safety Officer always, Site " +
    "Manager only once published, Foreman and Worker never", async () => {
    const ctx = await reviewedOriginal();
    const docId = (await db.collection(
      `${O}/safety_plans/${ctx.planId}/documents`).get()).docs[0].id;
    const read = (uid) => call(docs.readSafetyPlanDocumentChunk, uid,
      {planId: ctx.planId, documentId: docId, revisionId: ctx.revisionId});
    const first = await read("admin-1");
    expect(Buffer.from(first.data, "base64").subarray(0, 5).toString())
      .toBe("%PDF-");
    await read("so-1");
    for (const uid of ["foreman-1", "worker-1"]) {
      await expect(read(uid)).rejects.toThrow(/permission/);
    }
    await read("sm-1");
    await call(plan.publishSafetyPlanVersion, "sm-1",
      {planId: ctx.planId, versionId: ctx.versionId});
    await read("sm-1");
    for (const uid of ["foreman-1", "worker-1"]) {
      await expect(read(uid)).rejects.toThrow(/permission/);
    }
  });
});

describe("independent active-site Gantt revisions", () => {
  test("Admin can replace the Gantt without changing the published baseline",
    async () => {
      const {planId, versionId, siteId} = await publishedOriginal();
      const baselineBefore = (await db.doc(`${O}/sites/${siteId}`).get())
        .data().activeBaseline;
      const pinnedDocs = (await version(planId, versionId)).documentRevisionIds;
      const uploadGantt = async (bytes, label) => {
        const {sessionId} = await call(docs.startSiteGanttRevisionUpload,
          "admin-1", {siteId, fileName: `${label}.pdf`,
            contentType: "application/pdf", sha256: sha(bytes),
            sizeBytes: bytes.length});
        await call(docs.uploadSafetyPlanDocumentChunk, "admin-1",
          {sessionId, index: 0, data: bytes.toString("base64")});
        return call(docs.completeSafetyPlanDocumentUpload, "admin-1",
          {sessionId});
      };
      await expect(call(docs.startSiteGanttRevisionUpload, "sm-1", {
        siteId, fileName: "forbidden.pdf", contentType: "application/pdf",
        sha256: sha(syntheticPdf()), sizeBytes: 4096,
      })).rejects.toThrow(/permission/);
      const first = await uploadGantt(syntheticPdf(4096, "GANTT A"),
        "programme");
      const second = await uploadGantt(syntheticPdf(4096, "GANTT B"),
        "programme");
      const site = (await db.doc(`${O}/sites/${siteId}`).get()).data();
      expect(site.activeBaseline).toEqual(baselineBefore);
      expect(site.activeGantt).toMatchObject({
        documentId: first.documentId,
        revisionId: second.revisionId,
        replacesRevisionId: first.revisionId,
      });
      expect((await version(planId, versionId)).documentRevisionIds)
        .toEqual(pinnedDocs);
      expect((await db.doc(`${O}/safety_plans/${planId}/documents/` +
        `${first.documentId}/revisions/${first.revisionId}`).get()).exists)
        .toBe(true);
      expect(await audit("schedule.ganttRevisionUploaded")).toHaveLength(2);
    });
});

describe("source-grounded transcription and corrections", () => {
  test("every item needs fields, a citation into this version, and the " +
    "verbatim source text; the hierarchy is enforced", async () => {
    const {planId, versionId} = await newPlan();
    const {revisionId} = await upload(planId, versionId, syntheticPdf());
    const add = (data) => call(plan.addSafetyPlanItem, "admin-1",
      {planId, versionId, type: "site", fields: {name: "S"},
        citations: cite(revisionId), sourceText: "SYNTHETIC", ...data});
    await expect(add({citations: []})).rejects.toThrow(/citation/);
    await expect(add({citations: cite("other-revision")}))
      .rejects.toThrow(/not part of this plan version/);
    await expect(add({sourceText: " "})).rejects.toThrow(/sourceText/);
    await expect(add({fields: {}})).rejects.toThrow(/name is required/);
    await expect(add({fields: {name: "S", budget: "1"}}))
      .rejects.toThrow(/no field budget/);
    const {itemId: site} = await add({});
    await expect(add({type: "activity", fields: {name: "A"},
      parentItemId: site})).rejects.toThrow(/under an active workPackage/);
    await expect(add({type: "hazard", fields: {description: "H"}}))
      .rejects.toThrow(/must be under a aha/);
  });

  test("a site-wide AHA and its hazards pass independent review", async () => {
    const {planId, versionId} = await newPlan();
    const {revisionId} = await upload(planId, versionId, syntheticPdf());
    const add = (type, fields, parentItemId) => call(
      plan.addSafetyPlanItem,
      "admin-1",
      {planId, versionId, type, fields, parentItemId,
        citations: cite(revisionId), sourceText: `SYNTHETIC ${type}`}
    );
    const site = (await add("site", {name: "Synthetic Site"})).itemId;
    const workPackage = (await add("workPackage",
      {name: "Synthetic work"}, site)).itemId;
    await add("activity", {name: "Synthetic activity"}, workPackage);
    const aha = (await add("aha", {title: "Synthetic site-wide AHA"},
      site)).itemId;
    const hazard = (await add("hazard", {description: "Synthetic hazard"},
      aha)).itemId;
    await add("control", {description: "Synthetic control"}, hazard);

    await submit(planId, versionId);
    await verifyAll(planId, versionId);
    await call(plan.completeSafetyPlanReview, "so-1", {planId, versionId});
    expect((await version(planId, versionId)).status).toBe("reviewed");
  });

  test("an item may cite up to ten source pages", async () => {
    const {planId, versionId} = await newPlan();
    const {revisionId} = await upload(planId, versionId, syntheticPdf());
    const pages = (n) => Array.from({length: n}, (_, i) =>
      ({documentRevisionId: revisionId, page: i + 1}));
    const add = (citations) => call(plan.addSafetyPlanItem, "admin-1",
      {planId, versionId, type: "site", fields: {name: "S"}, citations,
        sourceText: "SYNTHETIC"});
    const {itemId} = await add(pages(10));
    expect((await item(planId, versionId, itemId)).citations).toHaveLength(10);
    await expect(add(pages(11))).rejects.toThrow(/At most 10/);
  });

  test("only an Admin transcribes", async () => {
    const {planId, versionId} = await newPlan();
    const {revisionId} = await upload(planId, versionId, syntheticPdf());
    for (const uid of ["so-1", "sm-1", "foreman-1"]) {
      await expect(call(plan.addSafetyPlanItem, uid, {planId, versionId,
        type: "site", fields: {name: "S"}, citations: cite(revisionId),
        sourceText: "SYNTHETIC"})).rejects.toThrow(/permission/);
    }
  });

  test("a correction keeps the verbatim text, records before/after and " +
    "needs re-verification", async () => {
    const {planId, versionId} = await newPlan();
    const {revisionId} = await upload(planId, versionId, syntheticPdf());
    const {site} = await transcribe(planId, versionId, revisionId);
    await submit(planId, versionId);
    await verifyAll(planId, versionId);
    await call(plan.returnSafetyPlanToAdmin, "so-1", {planId, versionId,
      reason: "Site heading misread"});
    await expect(call(plan.correctSafetyPlanItem, "admin-1", {planId,
      versionId, itemId: site, reason: "x", sourceText: "changed"}))
      .rejects.toThrow(/verbatim source text cannot be changed/);
    await expect(call(plan.correctSafetyPlanItem, "admin-1", {planId,
      versionId, itemId: site, fields: {name: "Synthetic Site"}}))
      .rejects.toThrow(/reason/);
    await call(plan.correctSafetyPlanItem, "admin-1", {planId, versionId,
      itemId: site, fields: {name: "Synthetic Site B"},
      reason: "Misread the heading"});
    const after = await item(planId, versionId, site);
    expect(after.sourceText).toBe("SYNTHETIC site text");
    expect(after.fields.name).toBe("Synthetic Site B");
    expect(after.verificationStatus).toBe("unverified");
    expect(after.correctionCount).toBe(1);
    const corrections = await db.collection(`${O}/safety_plans/${planId}/` +
      `versions/${versionId}/items/${site}/corrections`).get();
    expect(corrections.docs[0].data().before.fields.name)
      .toBe("Synthetic Site");
    expect(corrections.docs[0].data().reason).toBe("Misread the heading");
  });

  test("only the Safety Officer verifies; a dispute needs a note",
    async () => {
      const {planId, versionId} = await newPlan();
      const {revisionId} = await upload(planId, versionId, syntheticPdf());
      const {site} = await transcribe(planId, versionId, revisionId);
      await expect(call(plan.verifySafetyPlanItem, "so-1", {planId,
        versionId, itemId: site, decision: "verified"}))
        .rejects.toThrow(/draft/);
      await submit(planId, versionId);
      const verify = (uid, extra) => call(plan.verifySafetyPlanItem, uid,
        {planId, versionId, itemId: site, decision: "verified", ...extra});
      for (const uid of ["admin-1", "sm-1", "foreman-1"]) {
        await expect(verify(uid)).rejects.toThrow(/permission/);
      }
      await expect(verify("so-1", {decision: "disputed"}))
        .rejects.toThrow(/Say what is wrong/);
      await verify("so-1", {decision: "disputed", note: "Wrong page"});
      expect((await item(planId, versionId, site)).verificationStatus)
        .toBe("disputed");
      await verify("so-1");
      expect((await item(planId, versionId, site)).verifiedBy).toBe("so-1");
    });

  test("a new document revision replaces the old one and sends citing " +
    "items back for correction", async () => {
    const {planId, versionId} = await newPlan();
    const first = await upload(planId, versionId, syntheticPdf(4096, "A"));
    const {site} = await transcribe(planId, versionId, first.revisionId);
    await submit(planId, versionId);
    await verifyAll(planId, versionId);
    await call(plan.returnSafetyPlanToAdmin, "so-1", {planId, versionId,
      reason: "New revision of the plan issued"});
    const second = await upload(planId, versionId, syntheticPdf(4096, "B"),
      {documentId: first.documentId});
    expect(second.revisionNumber).toBe(2);
    expect(second.outdatedItemCount).toBe(6);
    expect((await version(planId, versionId)).documentRevisionIds)
      .toEqual([second.revisionId]);
    const outdated = await item(planId, versionId, site);
    expect(outdated.citationOutdated).toBe(true);
    expect(outdated.verificationStatus).toBe("unverified");
    await submit(planId, versionId);
    await expect(call(plan.verifySafetyPlanItem, "so-1", {planId, versionId,
      itemId: site, decision: "verified"})).rejects.toThrow(/replaced/);
    // The first revision stays stored and recorded.
    const revisions = await db.collection(`${O}/safety_plans/${planId}/` +
      `documents/${first.documentId}/revisions`).get();
    expect(revisions.size).toBe(2);
  });
});

describe("project established from the documents", () => {
  const IDENTITY = {projectName: "SYNTHETIC Lonetree Compound",
    projectCode: "SLC-1", client: "SYNTHETIC client",
    scopeOfWork: "SYNTHETIC roof replacement"};

  async function reviewedWithoutProject(siteFields = IDENTITY) {
    return reviewedOriginal({projectId: undefined}, siteFields);
  }
  const publish = (ctx, projectDecision) => call(
    plan.publishSafetyPlanVersion, "sm-1", {planId: ctx.planId,
      versionId: ctx.versionId, projectDecision});

  test("a plan needs no project to start; the Site Manager confirms the " +
    "documents' project, which is created on publication", async () => {
    const ctx = await reviewedWithoutProject();
    expect((await db.doc(`${O}/safety_plans/${ctx.planId}`).get()).data()
      .projectId).toBeNull();
    const identity = await call(plan.getPlanProjectIdentity, "sm-1",
      {planId: ctx.planId, versionId: ctx.versionId});
    expect(identity).toMatchObject({needsDecision: true,
      identity: {name: "SYNTHETIC Lonetree Compound", code: "SLC-1",
        client: "SYNTHETIC client"}, duplicates: []});
    await expect(publish(ctx)).rejects.toThrow(/Confirm the project/);
    const {siteId} = await publish(ctx, {kind: "create"});
    const planDoc = (await db.doc(`${O}/safety_plans/${ctx.planId}`).get())
      .data();
    const project = (await db.doc(`${O}/projects/${planDoc.projectId}`)
      .get()).data();
    expect(project).toMatchObject({organizationId: ORG,
      name: "SYNTHETIC Lonetree Compound", code: "SLC-1",
      client: "SYNTHETIC client", status: "active", createdBy: "sm-1",
      derivedFrom: {planId: ctx.planId, versionId: ctx.versionId,
        siteItemId: ctx.ids.site}});
    expect((await db.doc(`${O}/sites/${siteId}`).get()).data().projectId)
      .toBe(planDoc.projectId);
    expect(await audit("safetyPlan.projectEstablished")).toHaveLength(1);
  });

  test("a duplicate name or code is refused; linking the existing " +
    "project works", async () => {
    await db.doc(`${O}/projects/dup-1`).set({organizationId: ORG,
      name: "synthetic lonetree compound", code: "OTHER", status: "active"});
    const ctx = await reviewedWithoutProject();
    const identity = await call(plan.getPlanProjectIdentity, "sm-1",
      {planId: ctx.planId, versionId: ctx.versionId});
    expect(identity.duplicates.map((d) => d.id)).toEqual(["dup-1"]);
    await expect(publish(ctx, {kind: "create"}))
      .rejects.toThrow(/already exists/);
    await publish(ctx, {kind: "link", projectId: "dup-1"});
    expect((await db.doc(`${O}/safety_plans/${ctx.planId}`).get()).data()
      .projectId).toBe("dup-1");
    expect(await audit("safetyPlan.projectLinked")).toHaveLength(1);
  });

  test("without a project name in the documents, publication is refused",
    async () => {
      const ctx = await reviewedWithoutProject({});
      await expect(publish(ctx, {kind: "create"}))
        .rejects.toThrow(/project name is not recorded/);
    });

  test("the Site Manager reads reviewed identity; bad decisions are refused",
    async () => {
      const ctx = await reviewedWithoutProject();
      for (const uid of ["so-1"]) {
        await expect(call(plan.getPlanProjectIdentity, uid,
          {planId: ctx.planId, versionId: ctx.versionId})).rejects.toThrow();
      }
      await expect(publish(ctx, {kind: "merge"}))
        .rejects.toThrow(/projectDecision/);
    });
});

describe("Safety Plan and AHA documents", () => {
  test("a Safety Plan PDF and its AHA PDF are separate documents of the " +
    "same version, each with its own retained revision history and " +
    "uploader", async () => {
    const {planId, versionId} = await newPlan();
    const planDoc = await upload(planId, versionId, syntheticPdf(4096, "P"));
    const aha1 = await upload(planId, versionId, syntheticPdf(4096, "H"),
      {title: "AHA roofing", role: "aha"});
    const aha2 = await upload(planId, versionId, syntheticPdf(4096, "I"),
      {documentId: aha1.documentId});
    const base = `${O}/safety_plans/${planId}/documents`;
    const ahaDoc = (await db.doc(`${base}/${aha1.documentId}`).get()).data();
    expect(ahaDoc).toMatchObject({title: "AHA roofing", role: "aha",
      revisionCount: 2, latestRevisionId: aha2.revisionId});
    expect((await db.doc(`${base}/${planDoc.documentId}`).get()).data().role)
      .toBe("safetyPlan");
    const revisions = (await db.collection(`${base}/${aha1.documentId}/` +
      "revisions").orderBy("revisionNumber").get()).docs.map((d) => d.data());
    expect(revisions.map((r) => r.revisionNumber)).toEqual([1, 2]);
    expect(revisions[1].replacesRevisionId).toBe(aha1.revisionId);
    const admin = (await db.doc("users/admin-1").get()).data();
    for (const r of revisions) {
      expect(r.uploadedBy).toBe("admin-1");
      expect(r.uploadedByName).toBe(admin.name ?? null);
      expect(r.planVersionId).toBe(versionId);
    }
    // The version cites the plan and the LATEST AHA revision only; the
    // first AHA revision stays stored.
    expect((await version(planId, versionId)).documentRevisionIds.sort())
      .toEqual([planDoc.revisionId, aha2.revisionId].sort());
  });
});

describe("gaps, ambiguities and conflicts", () => {
  test("Admin or Safety Officer raise; only the Safety Officer resolves",
    async () => {
      const {planId, versionId} = await newPlan();
      const {revisionId} = await upload(planId, versionId, syntheticPdf());
      const raise = (uid, type) => call(plan.raiseSafetyPlanIssue, uid,
        {planId, versionId, type, description: "SYNTHETIC issue",
          citations: cite(revisionId)});
      await call(plan.addSafetyPlanItem, "admin-1", {planId, versionId,
        type: "site", fields: {name: "S"}, citations: cite(revisionId),
        sourceText: "SYNTHETIC"});
      const {issueId} = await raise("admin-1", "ambiguity");
      await raise("so-1", "gap");
      await expect(raise("sm-1", "gap")).rejects.toThrow(/permission/);
      await submit(planId, versionId);
      const resolve = (uid, extra) => call(plan.resolveSafetyPlanIssue, uid,
        {planId, versionId, issueId, resolution: "clarifiedFromSource",
          note: "Read §2", citations: cite(revisionId, 2), ...extra});
      await expect(resolve("admin-1")).rejects.toThrow(/permission/);
      await expect(resolve("so-1", {citations: []}))
        .rejects.toThrow(/citation/);
      await expect(resolve("so-1", {resolution: "deferredToAmendment"}))
        .rejects.toThrow(/Only a gap/);
      await resolve("so-1");
      await expect(resolve("so-1")).rejects.toThrow(/already resolved/);
      // In the officer's own words, with no source document (2026-12-17).
      const {issueId: second} = await raise("so-1", "conflict");
      await call(plan.resolveSafetyPlanIssue, "so-1", {planId, versionId,
        issueId: second, resolution: "decided", note: "SYNTHETIC decision"});
      expect((await db.doc(`${O}/safety_plans/${planId}/versions/` +
        `${versionId}/issues/${second}`).get()).data()).toMatchObject({
        status: "resolved", resolution: "decided",
        resolutionNote: "SYNTHETIC decision", resolvedBy: "so-1"});
    });

  test("AI may only raise cited issues and flag impacts — never items or " +
    "decisions", async () => {
    const {planId, versionId} = await newPlan();
    const {revisionId} = await upload(planId, versionId, syntheticPdf());
    await expect(plan.recordAiSafetyPlanFindings({organizationId: ORG,
      planId, versionId, issues: [{type: "gap",
        description: "No AHA for an activity", citations: []}]}))
      .rejects.toThrow(/citation/);
    const [issueId] = await plan.recordAiSafetyPlanFindings({
      organizationId: ORG, planId, versionId, issues: [{type: "gap",
        description: "SYNTHETIC: no AHA found", citations: cite(revisionId)}]});
    const issue = (await db.doc(`${O}/safety_plans/${planId}/versions/` +
      `${versionId}/issues/${issueId}`).get()).data();
    expect(issue.origin).toBe("ai");
    expect(issue.raisedBy).toBeNull();
    expect(issue.status).toBe("open");
    // No person raised it: advisory, for the Safety Officer to decide.
    expect(issue.blocking).toBe(false);
    const summary = await call(plan.getSafetyPlanVersionSummary, "admin-1",
      {planId, versionId});
    expect(summary.advisoryIssues).toBe(1);
    expect(summary.advisoryNotes).toBe(1);
    expect(summary.openIssues).toBe(0);
    expect(summary.reviewBlockers.join(" ")).not.toMatch(/finding/);
    await expect(plan.recordAiSafetyPlanFindings({organizationId: ORG,
      planId, versionId, impactAreas: ["hazards"]}))
      .rejects.toThrow(/amendments only/);
    const items = await db.collection(`${O}/safety_plans/${planId}/` +
      `versions/${versionId}/items`).get();
    expect(items.size).toBe(0);
    expect(Object.keys(plan)).not.toContain("recordAiSafetyPlanItems");
  });
});

describe("Safety Officer independent review", () => {
  test("the review is blocked until every item is verified and every " +
    "issue resolved; then edits stop until reopened", async () => {
    const {planId, versionId} = await newPlan();
    const {revisionId} = await upload(planId, versionId, syntheticPdf());
    const {site, act} = await transcribe(planId, versionId, revisionId);
    const complete = () => call(plan.completeSafetyPlanReview, "so-1",
      {planId, versionId});
    await expect(complete()).rejects.toThrow(/draft/);
    await submit(planId, versionId);
    await expect(complete()).rejects.toThrow(/unverified/);
    await verifyAll(planId, versionId);
    const {issueId} = await call(plan.raiseSafetyPlanIssue, "so-1",
      {planId, versionId, type: "gap", description: "SYNTHETIC gap",
        itemIds: [act]});
    await expect(complete()).rejects.toThrow(/SYNTHETIC gap/);
    await call(plan.resolveSafetyPlanIssue, "so-1", {planId, versionId,
      issueId, resolution: "deferredToAmendment",
      note: "Needs an approved amendment"});
    await expect(call(plan.completeSafetyPlanReview, "admin-1",
      {planId, versionId})).rejects.toThrow(/permission/);
    await complete();
    expect((await version(planId, versionId)).status).toBe("reviewed");
    await expect(call(plan.correctSafetyPlanItem, "admin-1", {planId,
      versionId, itemId: site, fields: {name: "X"}, reason: "x"}))
      .rejects.toThrow(/Reopen it first/);
    await call(plan.reopenSafetyPlanVersion, "admin-1", {planId, versionId,
      reason: "Late correction"});
    const reopened = await version(planId, versionId);
    expect(reopened.status).toBe("draft");
    expect(reopened.review).toBeNull();
  });
});

describe("original publication — Safety Officer review, one baseline",
  () => {
    test("Site Manager publishes only after Safety Officer review",
      async () => {
        const {planId, versionId} = await reviewedOriginal();
        const publish = (uid) => call(plan.publishSafetyPlanVersion, uid,
          {planId, versionId});
        expect((await version(planId, versionId)).approvalEvidence)
          .toBeNull();
        for (const uid of ["admin-1", "so-1", "foreman-1"]) {
          await expect(publish(uid)).rejects.toThrow(/permission/);
        }
        await publish("sm-1");
        expect(await version(planId, versionId)).toEqual(
          expect.objectContaining({
            status: "published", approvalEvidence: null,
          }));
      });

    test("publishing derives the site, records outstanding gaps and the " +
      "active baseline", async () => {
      const {planId, versionId, siteId} = await publishedOriginal();
      const published = await version(planId, versionId);
      expect(published.status).toBe("published");
      const site = (await db.doc(`${O}/sites/${siteId}`).get()).data();
      expect(site).toEqual(expect.objectContaining({name: "Synthetic Site",
        projectId: "project-1", code: "", status: "active"}));
      expect(site.activeBaseline).toEqual(expect.objectContaining({planId,
        versionId, versionNumber: 1, outstandingGapCount: 0}));
      const record = (await db.doc(`${O}/safety_plans/${planId}`).get())
        .data();
      expect(record).toEqual(expect.objectContaining({siteId,
        currentVersionId: versionId, openVersionId: null}));
      expect(await audit("safetyPlan.published")).toHaveLength(1);
    });

    test("linking an existing site keeps its id; one plan per site",
      async () => {
        const {siteId} = await publishedOriginal({siteId: "site-old"});
        expect(siteId).toBe("site-old");
        const site = (await db.doc(`${O}/sites/site-old`).get()).data();
        expect(site.name).toBe("Synthetic Site");
        expect(site.code).toBe("EX");
        await expect(call(plan.createSafetyPlan, "admin-1", {
          projectId: "project-1", title: "Second", siteId: "site-old"}))
          .rejects.toThrow(/already has a Safety Plan/);
      });
  });

describe("amendments — Safety Officer materiality, activation rules", () => {
  async function amendment() {
    const base = await publishedOriginal();
    const {versionId} = await call(plan.startSafetyPlanVersion, "admin-1",
      {planId: base.planId, kind: "amendment"});
    return {...base, baseVersionId: base.versionId, versionId};
  }

  test("an amendment carries the baseline forward", async () => {
    const ctx = await amendment();
    const amended = await version(ctx.planId, ctx.versionId);
    expect(amended).toEqual(expect.objectContaining({kind: "amendment",
      versionNumber: 2, previousVersionId: ctx.baseVersionId,
      documentRevisionIds: [ctx.revisionId]}));
    const carried = await item(ctx.planId, ctx.versionId, ctx.ids.control);
    expect(carried.verificationStatus).toBe("verified");
    expect(carried.carriedFromVersionId).toBe(ctx.baseVersionId);
    await expect(call(plan.startSafetyPlanVersion, "admin-1",
      {planId: ctx.planId, kind: "amendment"}))
      .rejects.toThrow(/already has a version in progress/);
  });

  test("an unassessed amendment cannot be activated — AI flags do not " +
    "count", async () => {
    const ctx = await amendment();
    await plan.recordAiSafetyPlanFindings({organizationId: ORG,
      planId: ctx.planId, versionId: ctx.versionId,
      impactAreas: ["hazards", "controls"]});
    await submit(ctx.planId, ctx.versionId);
    await call(plan.completeSafetyPlanReview, "so-1",
      {planId: ctx.planId, versionId: ctx.versionId});
    await expect(call(plan.publishSafetyPlanVersion, "sm-1",
      {planId: ctx.planId, versionId: ctx.versionId}))
      .rejects.toThrow(/Safety Officer must first determine/);
  });

  test("only the Safety Officer determines materiality", async () => {
    const ctx = await amendment();
    await submit(ctx.planId, ctx.versionId);
    for (const uid of ["admin-1", "sm-1", "foreman-1"]) {
      await expect(call(plan.determineSafetyPlanAmendmentImpact, uid,
        {planId: ctx.planId, versionId: ctx.versionId,
          materiallyAffectsSafety: false})).rejects.toThrow(/permission/);
    }
    await expect(call(plan.determineSafetyPlanAmendmentImpact, "so-1",
      {planId: ctx.planId, versionId: ctx.baseVersionId,
        materiallyAffectsSafety: false})).rejects.toThrow(/Only an amendment/);
  });

  test("a MATERIAL amendment publishes after Safety Officer approval; " +
    "publication supersedes the old baseline", async () => {
    const ctx = await amendment();
    await submit(ctx.planId, ctx.versionId);
    await call(plan.determineSafetyPlanAmendmentImpact, "so-1",
      {planId: ctx.planId, versionId: ctx.versionId,
        materiallyAffectsSafety: true, affectedAreas: ["hazards"]});
    await call(plan.completeSafetyPlanReview, "so-1",
      {planId: ctx.planId, versionId: ctx.versionId});
    await call(plan.publishSafetyPlanVersion, "sm-1",
      {planId: ctx.planId, versionId: ctx.versionId});
    expect((await version(ctx.planId, ctx.baseVersionId)).status)
      .toBe("superseded");
    expect((await version(ctx.planId, ctx.baseVersionId))
      .supersededByVersionId).toBe(ctx.versionId);
    const versions = await db.collection(
      `${O}/safety_plans/${ctx.planId}/versions`)
      .where("status", "==", "published").get();
    expect(versions.docs.map((d) => d.id)).toEqual([ctx.versionId]);
    const site = (await db.doc(`${O}/sites/${ctx.siteId}`).get()).data();
    expect(site.activeBaseline.versionNumber).toBe(2);
  });

  test("a NON-material amendment needs no additional approval", async () => {
    const ctx = await amendment();
    await submit(ctx.planId, ctx.versionId);
    await call(plan.determineSafetyPlanAmendmentImpact, "so-1",
      {planId: ctx.planId, versionId: ctx.versionId,
        materiallyAffectsSafety: false});
    await call(plan.completeSafetyPlanReview, "so-1",
      {planId: ctx.planId, versionId: ctx.versionId});
    await call(plan.publishSafetyPlanVersion, "sm-1",
      {planId: ctx.planId, versionId: ctx.versionId});
    expect((await version(ctx.planId, ctx.versionId)).status)
      .toBe("published");
  });

  test("deferred gaps stay outstanding and re-open in the next amendment",
    async () => {
      const {planId, versionId} = await newPlan();
      const {revisionId} = await upload(planId, versionId, syntheticPdf());
      const ids = await transcribe(planId, versionId, revisionId);
      await submit(planId, versionId);
      await verifyAll(planId, versionId);
      const {issueId} = await call(plan.raiseSafetyPlanIssue, "so-1",
        {planId, versionId, type: "gap", description: "SYNTHETIC gap",
          itemIds: [ids.hazard]});
      await call(plan.resolveSafetyPlanIssue, "so-1", {planId, versionId,
        issueId, resolution: "deferredToAmendment", note: "Needs amendment"});
      await call(plan.completeSafetyPlanReview, "so-1", {planId, versionId});
      const {siteId} = await call(plan.publishSafetyPlanVersion, "sm-1",
        {planId, versionId});
      expect((await version(planId, versionId)).outstandingGaps)
        .toEqual([expect.objectContaining({issueId})]);
      const site = (await db.doc(`${O}/sites/${siteId}`).get()).data();
      expect(site.activeBaseline.outstandingGapCount).toBe(1);
      expect(site.activeBaseline.blockedActivityItemIds).toEqual([ids.act]);
      const next = await call(plan.startSafetyPlanVersion, "admin-1",
        {planId, kind: "amendment"});
      const reopened = (await db.doc(`${O}/safety_plans/${planId}/versions/` +
        `${next.versionId}/issues/${issueId}`).get()).data();
      expect(reopened.status).toBe("open");
    });
});

describe("withdrawal and history", () => {
  test("a draft is withdrawn with a reason and kept", async () => {
    const {planId, versionId} = await newPlan();
    await expect(call(plan.withdrawSafetyPlanVersion, "sm-1", {planId,
      versionId, reason: "x"})).rejects.toThrow(/permission/);
    await call(plan.withdrawSafetyPlanVersion, "admin-1", {planId,
      versionId, reason: "Wrong file set"});
    expect((await version(planId, versionId)).status).toBe("withdrawn");
    const record = (await db.doc(`${O}/safety_plans/${planId}`).get()).data();
    expect(record.openVersionId).toBeNull();
    await expect(call(plan.publishSafetyPlanVersion, "sm-1",
      {planId, versionId})).rejects.toThrow(/withdrawn/);
  });
});

describe("Site Managers no longer configure sites or activities", () => {
  test("nobody creates an empty site; only the Admin edits one", async () => {
    const site = {projectId: "project-1", name: "N", code: "C"};
    for (const uid of ["sm-1", "admin-1", "so-1"]) {
      await expect(call(org.createSite, uid, site))
        .rejects.toThrow(/permission|publishing an approved Safety Plan/);
    }
    await expect(call(org.updateSite, "sm-1", {id: "site-old", name: "X"}))
      .rejects.toThrow(/permission/);
  });

  test("site identity comes only from the published plan — the Admin " +
    "cannot edit a site's name, code, location or description", async () => {
    for (const field of ["name", "code", "location", "description"]) {
      await expect(call(org.updateSite, "admin-1", {id: "site-old",
        [field]: "Edited"})).rejects.toThrow(/published Safety Plan/);
    }
    const site = (await db.doc(`${O}/sites/site-old`).get()).data();
    expect(site.name).toBe("Existing site");
    expect(site.code).toBe("EX");
    // Structure only: the Admin may still change the active status.
    await call(org.updateSite, "admin-1", {id: "site-old",
      status: "inactive"});
    expect((await db.doc(`${O}/sites/site-old`).get()).data().status)
      .toBe("inactive");
    await expect(call(org.updateSite, "admin-1", {id: "site-old"}))
      .rejects.toThrow(/status or timeZone is required/);
  });

  test("an Admin links an existing site, and publication alone sets its " +
    "identity", async () => {
    const {siteId} = await publishedOriginal({siteId: "site-old"});
    const site = (await db.doc(`${O}/sites/${siteId}`).get()).data();
    expect(siteId).toBe("site-old");
    expect(site.name).toBe("Synthetic Site");
  });

  test("nobody creates or edits activities by hand: the manual-activity " +
    "and standalone learning callables no longer exist", () => {
    // Read the deployed export list from source (requiring the index
    // would initialise a second Firebase app in this test process).
    const fs = require("fs");
    const path = require("path");
    const index = fs.readFileSync(path.join(__dirname, "../src/index.ts"),
      "utf8");
    const exported = (name) => new RegExp(
      `(^|[\\s{,])${name}(,|\\s*}|\\s*$)`, "m").test(
      index.replace(/^\s*\/\/.*$/gm, ""));
    const fns = new Proxy({}, {get: (_, name) =>
      exported(String(name)) ? true : undefined});
    for (const name of ["createActivity", "updateActivity",
      "getSiteActivities", "assignWorkerToActivity",
      "removeWorkerFromActivity", "createSafetyLearning",
      "createSafetyRequirement", "getMyRequiredLearning",
      "completeLearning", "getMyTodaysSafetyReadiness",
      "createDailySafetyMeeting", "getSiteCrewReadiness",
      "getMyMeetingLearningGate", "getMeetingPointSuggestions"]) {
      expect(fns[name]).toBeUndefined();
    }
    // The activity-based replacements remain.
    for (const name of ["startScheduledMeeting", "scheduleActivity",
      "getMyBriefings", "createVideo"]) {
      expect(fns[name]).toBeDefined();
    }
  });
});

describe("R2 governance completion", () => {
  test("submission puts a version in the Safety Officer's queue; content " +
    "is locked until it comes back", async () => {
    const {planId, versionId} = await newPlan();
    await expect(submit(planId, versionId)).rejects.toThrow(/documents/);
    const {revisionId} = await upload(planId, versionId, syntheticPdf());
    await expect(submit(planId, versionId)).rejects.toThrow(/Transcribe/);
    const {site} = await transcribe(planId, versionId, revisionId);
    await expect(call(plan.submitSafetyPlanForReview, "so-1",
      {planId, versionId})).rejects.toThrow(/permission/);
    await submit(planId, versionId);
    expect((await version(planId, versionId)).status).toBe("inReview");

    const queue = await call(plan.getSafetyPlanReviewQueue, "so-1", {});
    expect(queue.entries).toHaveLength(1);
    expect(queue.entries[0]).toEqual(expect.objectContaining({planId,
      versionId, status: "inReview",
      items: expect.objectContaining({active: 6, unverified: 6})}));
    await expect(call(plan.getSafetyPlanReviewQueue, "sm-1", {}))
      .rejects.toThrow(/permission/);
    await expect(call(plan.correctSafetyPlanItem, "admin-1", {planId,
      versionId, itemId: site, fields: {name: "X"}, reason: "x"}))
      .rejects.toThrow(/with the Safety Officer/);

    await expect(call(plan.returnSafetyPlanToAdmin, "admin-1", {planId,
      versionId, reason: "x"})).rejects.toThrow(/permission/);
    await call(plan.returnSafetyPlanToAdmin, "so-1", {planId, versionId,
      reason: "Site name differs from the cover page"});
    const returned = await version(planId, versionId);
    expect(returned.status).toBe("draft");
    expect(returned.returnedReason).toMatch(/cover page/);
    expect((await call(plan.getSafetyPlanReviewQueue, "so-1", {})).entries)
      .toHaveLength(0);
  });

  test("the server summary reports counts and blockers for the app",
    async () => {
      const ctx = await reviewedOriginal();
      const publishQueue = await call(plan.getSafetyPlanPublicationQueue,
        "sm-1", {});
      expect(publishQueue.entries).toEqual([expect.objectContaining({
        planId: ctx.planId, versionId: ctx.versionId, status: "reviewed",
      })]);
      await expect(call(plan.getSafetyPlanPublicationQueue, "so-1", {}))
        .rejects.toThrow(/permission/);
      const summary = await call(plan.getSafetyPlanVersionSummary, "admin-1",
        {planId: ctx.planId, versionId: ctx.versionId});
      expect(summary).toEqual(expect.objectContaining({status: "reviewed",
        documents: 1, openIssues: 0, reviewBlockers: [],
        approvalEvidenceRecorded: false}));
      expect(summary.publishBlockers).toEqual([]);
      for (const uid of ["foreman-1"]) {
        await expect(call(plan.getSafetyPlanVersionSummary, uid,
          {planId: ctx.planId, versionId: ctx.versionId}))
          .rejects.toThrow(/permission/);
      }
    });

  test("correcting an item re-verifies it AND everything beneath it",
    async () => {
      const {planId, versionId} = await newPlan();
      const {revisionId} = await upload(planId, versionId, syntheticPdf());
      const ids = await transcribe(planId, versionId, revisionId);
      await submit(planId, versionId);
      await verifyAll(planId, versionId);
      await call(plan.returnSafetyPlanToAdmin, "so-1", {planId, versionId,
        reason: "Activity name wrong"});
      await call(plan.correctSafetyPlanItem, "admin-1", {planId, versionId,
        itemId: ids.act, fields: {name: "Synthetic activity B"},
        reason: "Misread"});
      for (const id of [ids.act, ids.aha, ids.hazard, ids.control]) {
        expect((await item(planId, versionId, id)).verificationStatus)
          .toBe("unverified");
      }
      expect((await item(planId, versionId, ids.aha)).reverificationReason)
        .toBe("dependsOnChangedItem");
      for (const id of [ids.site, ids.wp]) {
        expect((await item(planId, versionId, id)).verificationStatus)
          .toBe("verified");
      }
    });

  test("replacing a document re-verifies citing items and their " +
    "dependents; an amendment keeps unaffected items verified", async () => {
    const base = await publishedOriginal();
    const {versionId} = await call(plan.startSafetyPlanVersion, "admin-1",
      {planId: base.planId, kind: "amendment"});
    const docId = (await db.collection(
      `${O}/safety_plans/${base.planId}/documents`).get()).docs[0].id;
    // A second, unaffected document cites nothing.
    await upload(base.planId, versionId, syntheticPdf(4096, "X"),
      {title: "Appendix", role: "appendix"});
    for (const id of Object.values(base.ids)) {
      expect((await item(base.planId, versionId, id)).verificationStatus)
        .toBe("verified");
    }
    const replaced = await upload(base.planId, versionId,
      syntheticPdf(4096, "B"), {documentId: docId});
    expect(replaced.outdatedItemCount).toBe(6);
    expect(replaced.dependentItemCount).toBe(0);
    expect((await item(base.planId, versionId, base.ids.control))
      .reverificationReason).toBe("sourceReplaced");
  });

  test("a gap can only be deferred when it names what it affects", async () => {
    const {planId, versionId} = await newPlan();
    const {revisionId} = await upload(planId, versionId, syntheticPdf());
    await transcribe(planId, versionId, revisionId);
    const {issueId} = await call(plan.raiseSafetyPlanIssue, "admin-1",
      {planId, versionId, type: "gap", description: "SYNTHETIC gap"});
    await submit(planId, versionId);
    await expect(call(plan.resolveSafetyPlanIssue, "so-1", {planId,
      versionId, issueId, resolution: "deferredToAmendment",
      note: "Needs amendment"})).rejects.toThrow(/name the items/);
  });

  test("emergency contacts are derived from the plan at publication — " +
    "nobody edits them by hand; the previous details are kept", async () => {
    await db.doc(`${O}/sites/site-old`).update({emergency:
      {clinicName: "Old manual clinic"}});
    const {planId, versionId} = await newPlan({siteId: "site-old"});
    const {revisionId} = await upload(planId, versionId, syntheticPdf());
    const ids = await transcribe(planId, versionId, revisionId);
    await call(plan.addSafetyPlanItem, "admin-1", {planId, versionId,
      type: "emergencyInfo", parentItemId: ids.site,
      citations: cite(revisionId, 9), sourceText: "SYNTHETIC emergency",
      fields: {clinicName: "Synthetic Clinic",
        clinicPhones: "0700 000 001\n0700 000 002",
        otherNumbers: "Fire: 999", firstAiders: "Synthetic Aider"}});
    await expect(call(plan.addSafetyPlanItem, "admin-1", {planId, versionId,
      type: "emergencyInfo", parentItemId: ids.site, fields: {},
      citations: cite(revisionId), sourceText: "x"}))
      .rejects.toThrow(/at least one emergency detail/);
    await submit(planId, versionId);
    await verifyAll(planId, versionId);
    await call(plan.completeSafetyPlanReview, "so-1", {planId, versionId});
    await call(plan.publishSafetyPlanVersion, "sm-1", {planId, versionId});
    const site = (await db.doc(`${O}/sites/site-old`).get()).data();
    expect(site.emergency).toEqual(expect.objectContaining({
      clinicName: "Synthetic Clinic",
      clinicPhones: ["0700 000 001", "0700 000 002"],
      otherNumbers: [{label: "Fire", number: "999"}],
      firstAiders: ["Synthetic Aider"]}));
    expect(site.emergency.derivedFrom).toEqual(expect.objectContaining({
      planId, versionId}));
    expect((await version(planId, versionId)).previousSiteEmergency)
      .toEqual({clinicName: "Old manual clinic"});

    const emergency = require("../lib/site_emergency_callable");
    for (const uid of ["sm-1", "admin-1"]) {
      await expect(call(emergency.updateSiteEmergencyInfo, uid,
        {siteId: "site-old", emergency: {clinicName: "Manual"}}))
        .rejects.toThrow(/approved Safety Plan|permission/);
    }
  });
});
