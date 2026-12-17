/**
 * UPGRADE PHASE 3a — project induction (`induction_callable.ts`), its
 * Pre-Start GO enforcement and schedule clearance. Decisions under test:
 * docs/ALMASAFETY_UPGRADE_PLAN.md (P3-1 to P3-10, B1–B3, corrections C1
 * and C2).
 *
 * FIXTURES ARE SYNTHETIC. Requires `npm run test:callables` (emulators).
 */

const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {getAuth} = require("firebase-admin/auth");
const {getFirestore, Timestamp} = require("firebase-admin/firestore");

const PROJECT_ID = "jva-safety-rules-test";
const ORG = "org-jv";
const O = `organizations/${ORG}`;

let app;
let db;
let ind;
let mem;
let appr;
let sites;
let model;
let pre;
let sch;
let TODAY;
let MONDAY;

beforeAll(() => {
  process.env.GCLOUD_PROJECT = PROJECT_ID;
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
  }
  if (!process.env.FIREBASE_AUTH_EMULATOR_HOST) {
    process.env.FIREBASE_AUTH_EMULATOR_HOST = "127.0.0.1:9099";
  }
  app = getApps()[0] ?? initializeApp({projectId: PROJECT_ID,
    storageBucket: `${PROJECT_ID}.appspot.com`});
  db = getFirestore(app);
  ind = require("../lib/induction_callable");
  mem = require("../lib/induction_membership");
  appr = require("../lib/approval_callable");
  sites = require("../lib/site_assignment_callable");
  model = require("../lib/induction_model");
  pre = require("../lib/pre_start_check_callable");
  sch = require("../lib/schedule_callable");
  TODAY = require("../lib/field_day_context").todaysMeetingDate();
  MONDAY = require("../lib/schedule_model").mondayOf(TODAY);
});

afterAll(async () => {
  if (app) await deleteApp(app);
});

const call = (fn, uid, data, token = {}) => fn.run({auth: {uid, token},
  data: {organizationId: ORG, ...data}, rawRequest: {}});

const CONTENT = {
  en: {title: "SYNTHETIC Project induction", sections: [
    {heading: "Site rules", body: "SYNTHETIC: sign in at the gate."},
    {heading: "Emergency", body: "SYNTHETIC: assemble at the gate."}]},
  sw: {title: "SYNTHETIC Utangulizi wa mradi", sections: [
    {heading: "Kanuni za eneo", body: "SYNTHETIC: jisajili langoni."},
    {heading: "Dharura", body: "SYNTHETIC: kusanyikeni langoni."}]},
};
/** An AI language-quality check record of the content with [hash] (C2). */
const checkOf = (hash) => ({result: "noIssuesFound",
  areasChecked: ["spelling", "grammar", "clarity", "naturalPhrasing",
    "consistency", "englishAlignment"],
  findings: [], checkedOn: "2026-01-05", contentHash: hash});
const FINDING = {area: "naturalPhrasing",
  concern: "SYNTHETIC: this phrase may sound unnatural.",
  suggestion: "SYNTHETIC: alternative wording", uncertain: true};
const ANSWERS = {receivedMyself: true, understood: true,
  hadChanceToAsk: true};

const person = async (uid, role, siteIds = [], extra = {}, profile = {}) => {
  await db.doc(`users/${uid}`).set({uid, name: `Name ${uid}`,
    phone: `+2547000${uid.length}`, accountStatus: "active",
    ...(role === "admin" ? {platformRole: "admin"} : {}), ...profile});
  if (role !== "admin") {
    await db.doc(`users/${uid}/memberships/${ORG}`).set({
      organizationId: ORG, role, siteIds, status: "active", ...extra});
  }
};

beforeEach(async () => {
  const collections = await db.listCollections();
  await Promise.all(collections.map((c) => db.recursiveDelete(c)));
  await person("admin-1", "admin");
  await person("sm-1", "siteManager");
  await person("so-1", "safetyOfficer");
  await person("foreman-1", "foreman", ["site-1"]);
  await person("foreman-other", "foreman", ["site-3"]);
  await person("worker-1", "worker", ["site-1"]);
  await person("worker-2", "worker", ["site-2"]);
  await person("worker-other", "worker", ["site-3"]);
  await person("worker-suspended", "worker", ["site-1"],
    {status: "suspended"});
  await db.doc(O).set({name: "JV"});
  await db.doc(`${O}/projects/p-1`).set({organizationId: ORG,
    name: "SYNTHETIC project", status: "active"});
  await db.doc(`${O}/projects/p-2`).set({organizationId: ORG,
    name: "SYNTHETIC other project", status: "active"});
  await db.doc(`${O}/sites/site-1`).set({organizationId: ORG,
    projectId: "p-1", name: "SYNTHETIC site 1", status: "active"});
  await db.doc(`${O}/sites/site-2`).set({organizationId: ORG,
    projectId: "p-1", name: "SYNTHETIC site 2", status: "active"});
  await db.doc(`${O}/sites/site-3`).set({organizationId: ORG,
    projectId: "p-2", name: "SYNTHETIC site 3", status: "active"});
});

/** Records the AI language check of [versionId]'s current text. */
async function languageCheck(projectId, versionId, uid = "admin-1") {
  const stored = (await db.doc(`${O}/induction_programmes/${projectId}/` +
    `versions/${versionId}`).get()).data();
  return call(ind.recordInductionLanguageCheck, uid,
    {projectId, versionId, check: checkOf(stored.contentHash)});
}

/** A Safety Officer's verification of the safety meaning. */
const verify = (uid, projectId, versionId) =>
  call(ind.verifyInductionVersion, uid,
    {projectId, versionId, safetyMeaningVerified: true});

/** Drafts, checks, adopts, verifies and publishes a version on p-1. */
async function publish(content = CONTENT, projectId = "p-1") {
  const {versionId} = await call(ind.saveInductionDraft, "admin-1",
    {projectId, content});
  await languageCheck(projectId, versionId);
  await call(ind.adoptInductionVersion, "admin-1", {projectId, versionId});
  await verify("so-1", projectId, versionId);
  const published = await call(ind.publishInductionVersion, "sm-1",
    {projectId, versionId});
  return {versionId, published};
}

/** A version with one more section (both languages). */
const revised = () => ({
  en: {...CONTENT.en, sections: [...CONTENT.en.sections,
    {heading: "New hoist", body: "SYNTHETIC: keep clear of the hoist."}]},
  sw: {...CONTENT.sw, sections: [...CONTENT.sw.sections,
    {heading: "Kipandisho kipya", body: "SYNTHETIC: kaa mbali."}]},
});

/** worker-1 (and foreman-1) on today's scheduled entry at site-1. */
async function seedToday(crew = ["worker-1"]) {
  const week = db.doc(`${O}/work_schedules/site-1_${MONDAY}`);
  await week.set({organizationId: ORG, siteId: "site-1", status: "issued",
    weekStart: MONDAY});
  await week.collection("entries").doc("e-1").set({
    activityItemId: "act-1", activityName: "SYNTHETIC Roof sheets",
    kind: "normal", days: [TODAY], sequence: 1, foremanUid: "foreman-1",
    crewUids: crew, baselineVersionId: "v-1", status: "scheduled",
    requirements: {ahas: [], hazards: [], controls: [], ppe: []}});
}

/** Today's Pre-Start Check for [uid], all "yes" (GO) or one STOP. */
async function preStart(uid, stop = false) {
  const view = await call(pre.getMyPreStartCheck, uid, {});
  const answers = view.questions.map((q, i) => ({questionId: q.id,
    answer: stop && i === 0 ? "cannotFix" : "yes",
    note: stop && i === 0 ? "SYNTHETIC: ladder broken" : null}));
  return call(pre.submitPreStartCheck, uid, {answers});
}

/**
 * A fresh ID token from the Auth emulator for [uid], signed in just now
 * through a custom token (no password, so other suites' accounts in the
 * shared emulator are untouched).
 */
async function signInToken(uid) {
  const customToken = await getAuth(app).createCustomToken(uid);
  const response = await fetch(
    `http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}` +
    "/identitytoolkit.googleapis.com/v1/accounts:signInWithCustomToken" +
    "?key=x", {
      method: "POST", headers: {"Content-Type": "application/json"},
      body: JSON.stringify({token: customToken, returnSecureToken: true})});
  const body = await response.json();
  if (!body.idToken) throw new Error(`No ID token for ${uid}.`);
  return body.idToken;
}

const record = async (uid, projectId = "p-1") =>
  (await db.doc(`${O}/induction_records/${projectId}__${uid}`).get()).data();
const statusOf = async (uid) => {
  const register = await call(ind.getInductionRegister, "sm-1",
    {projectId: "p-1"});
  return register.people.find((p) => p.uid === uid)?.status;
};
const audits = async (action) => (await db.collection("audit_logs")
  .where("action", "==", action).get()).docs.map((d) => d.data());

// ------------------------------------------------------------------ model

describe("model", () => {
  test("G5: at most 2 seconds of a video may be left unplayed", () => {
    const video = require("../lib/video_model");
    expect(video.MAX_UNPLAYED_SECONDS).toBe(2);
    expect(video.isFullyWatched([[0, 98]], 100)).toBe(true);
    expect(video.isFullyWatched([[1, 50], [50, 99]], 100)).toBe(true);
    expect(video.isFullyWatched([[0, 97.9]], 100)).toBe(false);
    expect(video.isFullyWatched([[0, 95]], 100)).toBe(false);
    expect(video.isFullyWatched([[0, 10]], 0)).toBe(false);
    expect(video.unplayedSeconds([[0, 40], [60, 100]], 100)).toBe(20);
  });

  test("effective statuses; awaiting sign-off is never a block", () => {
    const now = new Date();
    const p = {enforcementStartedAt: 1, currentVersionId: "v2",
      awaitingSignOffUids: ["a"]};
    const s = (record, uid = "x", programme = p) =>
      model.effectiveInductionStatus(programme, record, uid, now);
    expect(s(null, "x", {enforcementStartedAt: null})).toBe("notApplicable");
    expect(s(null)).toBe("notInducted");
    expect(s(null, "a")).toBe("awaitingSignOff");
    expect(s({status: "inducted", versionId: "v2"})).toBe("inducted");
    expect(s({status: "grandfathered", versionId: "v2"}))
      .toBe("grandfathered");
    expect(s({status: "inducted", versionId: "v1"}))
      .toBe("reAcknowledgementDue");
    expect(s({status: "grandfathered", versionId: "v1"}, "a"))
      .toBe("reAcknowledgementDue");
    expect(s({status: "inducted", versionId: "v2",
      validUntil: new Date(now.getTime() - 1000)})).toBe("expired");
    expect(model.inductionBlock("awaitingSignOff")).toBeNull();
    expect(model.inductionBlock("notApplicable")).toBeNull();
    for (const b of ["notInducted", "reAcknowledgementDue", "expired"]) {
      expect(model.inductionBlock(b)).toBe(b);
    }
  });

  test("P3-6 and P3-7: refreshers and the time-gap trigger are off", () => {
    expect(model.DEFAULT_REFRESHER_INTERVAL_DAYS).toBeNull();
    expect(model.refresherDueAt(new Date(), null)).toBeNull();
    expect(model.RETURNING_WORKER_GAP_DAYS).toBeNull();
    expect(model.returningWorkerNeedsInduction(new Date(2000, 0, 1),
      new Date())).toBe(false);
    // The mechanism works when an interval is supplied.
    expect(model.returningWorkerNeedsInduction(new Date(2000, 0, 1),
      new Date(), 30)).toBe(true);
  });
});

// ----------------------------------------------------------------- content

describe("content: Admin adopts → Safety Officer verifies → Site Manager " +
  "publishes", () => {
  test("only an active Admin drafts and adopts; the Safety Officer " +
    "may draft but not adopt",
  async () => {
    for (const uid of ["sm-1", "foreman-1", "worker-1"]) {
      await expect(call(ind.saveInductionDraft, uid,
        {projectId: "p-1", content: CONTENT})).rejects.toThrow(/permission/);
    }
    await expect(ind.saveInductionDraft.run({data: {organizationId: ORG,
      projectId: "p-1", content: CONTENT}, rawRequest: {}}))
      .rejects.toThrow(/permission/);
    await expect(call(ind.saveInductionDraft, "admin-1",
      {organizationId: "no-such-org", projectId: "p-1", content: CONTENT}))
      .rejects.toThrow(/permission/);
    const {versionId} = await call(ind.saveInductionDraft, "admin-1",
      {projectId: "p-1", content: CONTENT});
    for (const uid of ["sm-1", "so-1", "foreman-1"]) {
      await expect(call(ind.adoptInductionVersion, uid,
        {projectId: "p-1", versionId})).rejects.toThrow(/permission/);
    }
  });

  test("B3/C2: both languages complete and an AI language check of " +
    "exactly this text", async () => {
    const englishOnly = {en: CONTENT.en, sw: {title: "", sections: []}};
    const {versionId} = await call(ind.saveInductionDraft, "admin-1",
      {projectId: "p-1", content: englishOnly});
    await expect(call(ind.adoptInductionVersion, "admin-1",
      {projectId: "p-1", versionId})).rejects.toThrow(/Kiswahili/);
    await expect(call(ind.recordInductionLanguageCheck, "admin-1",
      {projectId: "p-1", versionId,
        check: checkOf(model.contentHash(englishOnly))}))
      .rejects.toThrow(/Kiswahili title is missing/);
    // Unequal sections are not one version in two languages.
    await call(ind.saveInductionDraft, "admin-1", {projectId: "p-1",
      versionId, content: {en: CONTENT.en, sw: {...CONTENT.sw,
        sections: CONTENT.sw.sections.slice(0, 1)}}});
    await expect(call(ind.adoptInductionVersion, "admin-1",
      {projectId: "p-1", versionId})).rejects.toThrow(/same sections/);

    await call(ind.saveInductionDraft, "admin-1",
      {projectId: "p-1", versionId, content: CONTENT});
    // Complete, but not checked.
    await expect(call(ind.adoptInductionVersion, "admin-1",
      {projectId: "p-1", versionId}))
      .rejects.toThrow(/AI language-quality check/);
    // The check covers every area, is dated, not in the future, and its
    // outcome matches its findings.
    const hash = model.contentHash(CONTENT);
    const good = checkOf(hash);
    for (const bad of [{...good, areasChecked: ["spelling"]},
      {...good, checkedOn: "2999-01-01"}, {...good, checkedOn: "today"},
      {...good, result: "approved"}, {...good, contentHash: "abc"},
      {...good, findings: [FINDING]},
      {...good, result: "issuesFlagged"},
      {...good, result: "issuesFlagged", findings: [{...FINDING,
        area: "safety"}]}]) {
      await expect(call(ind.recordInductionLanguageCheck, "admin-1",
        {projectId: "p-1", versionId, check: bad}))
        .rejects.toThrow(
          /cover|date|future|result|contentHash|issuesFlagged|flagged|area/);
    }
    // A check of different text is refused.
    await expect(call(ind.recordInductionLanguageCheck, "admin-1",
      {projectId: "p-1", versionId, check: checkOf(
        model.contentHash(revised()))})).rejects.toThrow(/different text/);
    await call(ind.recordInductionLanguageCheck, "admin-1",
      {projectId: "p-1", versionId, check: good});
    // Changing the text clears the check.
    await call(ind.saveInductionDraft, "admin-1", {projectId: "p-1",
      versionId, content: revised()});
    await expect(call(ind.adoptInductionVersion, "admin-1",
      {projectId: "p-1", versionId}))
      .rejects.toThrow(/AI language-quality check/);
    const changed = await audits("induction.draftChanged");
    expect(changed.some((a) => a.metadata.languageCheckCleared)).toBe(true);
    await languageCheck("p-1", versionId);
    await call(ind.adoptInductionVersion, "admin-1",
      {projectId: "p-1", versionId});
    // Adopted content can no longer be edited by the Admin.
    await expect(call(ind.saveInductionDraft, "admin-1", {projectId: "p-1",
      versionId, content: CONTENT})).rejects.toThrow(/Only a draft/);
  });

  test("C2: the AI check records flags and uncertainty, names no " +
    "reviewer, and approves nothing", async () => {
    const {versionId} = await call(ind.saveInductionDraft, "admin-1",
      {projectId: "p-1", content: CONTENT});
    const hash = model.contentHash(CONTENT);
    for (const uid of ["sm-1", "foreman-1", "worker-1"]) {
      await expect(call(ind.recordInductionLanguageCheck, uid,
        {projectId: "p-1", versionId, check: checkOf(hash)}))
        .rejects.toThrow(/permission/);
    }
    const flagged = {...checkOf(hash), result: "issuesFlagged",
      findings: [FINDING, {area: "englishAlignment",
        concern: "SYNTHETIC: meaning may differ from the English.",
        uncertain: false}],
      reviewerName: "SYNTHETIC should not be stored",
      nativeSpeaker: true, approved: true};
    const result = await call(ind.recordInductionLanguageCheck, "so-1",
      {projectId: "p-1", versionId, check: flagged});
    expect(result.notice).toMatch(/qualified native Kiswahili speaker/);
    expect(result.notice).toMatch(/approves nothing/);
    const stored = (await db.doc(`${O}/induction_programmes/p-1/versions/` +
      versionId).get()).data();
    // Status unchanged; nothing approved, adopted or verified.
    expect(stored.status).toBe("draft");
    expect(stored.adoptedBy).toBeUndefined();
    expect(stored.verifiedBy).toBeUndefined();
    expect(stored.languageCheck).toMatchObject({
      kind: "aiLanguageQualityCheck", result: "issuesFlagged",
      checkedOn: checkOf(hash).checkedOn, contentHash: hash, versionNumber: 1,
      recordedBy: "so-1"});
    expect(stored.languageCheck.areasChecked.sort())
      .toEqual([...model.LANGUAGE_CHECK_AREAS].sort());
    expect(stored.languageCheck.findings).toEqual([
      {...FINDING},
      {area: "englishAlignment",
        concern: "SYNTHETIC: meaning may differ from the English.",
        suggestion: null, uncertain: false}]);
    for (const field of ["reviewerName", "nativeSpeaker", "approved"]) {
      expect(stored.languageCheck[field]).toBeUndefined();
    }
    const programme = await call(ind.getInductionProgramme, "admin-1",
      {projectId: "p-1"});
    expect(programme.versions[0]).toMatchObject({languageChecked: true,
      contentHash: hash});
    expect(programme.versions[0].languageCheck.notice)
      .toMatch(/qualified native Kiswahili speaker/);
    expect(JSON.stringify(programme)).not.toMatch(/reviewerName/);
    const [entry] = await audits("induction.languageCheckRecorded");
    expect(entry.metadata).toMatchObject({result: "issuesFlagged",
      findings: 2, uncertain: 1, contentHash: hash});
  });

  test("only the Safety Officer verifies or returns; only the Site " +
    "Manager publishes; nothing skips a step", async () => {
    const {versionId} = await call(ind.saveInductionDraft, "admin-1",
      {projectId: "p-1", content: CONTENT});
    await languageCheck("p-1", versionId);
    // Not yet adopted.
    await expect(verify("so-1", "p-1", versionId))
      .rejects.toThrow(/adopted/);
    await call(ind.adoptInductionVersion, "admin-1",
      {projectId: "p-1", versionId});
    await expect(call(ind.publishInductionVersion, "sm-1",
      {projectId: "p-1", versionId})).rejects.toThrow(/verified/);
    for (const uid of ["admin-1", "sm-1", "foreman-1", "worker-1"]) {
      await expect(verify(uid, "p-1", versionId))
        .rejects.toThrow(/permission/);
      await expect(call(ind.returnInductionVersion, uid,
        {projectId: "p-1", versionId, reason: "Fix it"}))
        .rejects.toThrow(/permission/);
    }
    // Returned to the Admin with a reason.
    await call(ind.returnInductionVersion, "so-1",
      {projectId: "p-1", versionId, reason: "SYNTHETIC: add the hoist"});
    const programme = await call(ind.getInductionProgramme, "admin-1",
      {projectId: "p-1"});
    expect(programme.versions[0]).toMatchObject({status: "draft",
      returnReason: "SYNTHETIC: add the hoist"});
    await call(ind.adoptInductionVersion, "admin-1",
      {projectId: "p-1", versionId});
    // The Safety Officer must confirm the safety meaning.
    await expect(call(ind.verifyInductionVersion, "so-1",
      {projectId: "p-1", versionId})).rejects.toThrow(/safety meaning/);
    await verify("so-1", "p-1", versionId);
    for (const uid of ["admin-1", "so-1", "foreman-1", "worker-1"]) {
      await expect(call(ind.publishInductionVersion, uid,
        {projectId: "p-1", versionId})).rejects.toThrow(/permission/);
    }
    const published = await call(ind.publishInductionVersion, "sm-1",
      {projectId: "p-1", versionId});
    expect(published).toMatchObject({status: "published",
      firstPublication: true, versionNumber: 1});
    for (const action of ["induction.draftCreated",
      "induction.languageCheckRecorded", "induction.adopted",
      "induction.returned", "induction.verified", "induction.published"]) {
      expect((await audits(action)).length).toBeGreaterThan(0);
    }
  });

  test("C2: a Safety Officer edits the Kiswahili; it returns to the Admin " +
    "for adoption and another Safety Officer verifies", async () => {
    await person("so-2", "safetyOfficer");
    const {versionId} = await call(ind.saveInductionDraft, "admin-1",
      {projectId: "p-1", content: CONTENT});
    await languageCheck("p-1", versionId);
    await call(ind.adoptInductionVersion, "admin-1",
      {projectId: "p-1", versionId});
    const sw = {...CONTENT.sw, sections: [CONTENT.sw.sections[0],
      {heading: "Dharura", body: "SYNTHETIC: kusanyikeni kwenye lango."}]};
    // Only a Safety Officer edits the Kiswahili here.
    for (const uid of ["admin-1", "sm-1", "foreman-1", "worker-1"]) {
      await expect(call(ind.editInductionKiswahili, uid,
        {projectId: "p-1", versionId, sw})).rejects.toThrow(/permission/);
    }
    // The same text is not an edit.
    await expect(call(ind.editInductionKiswahili, "so-1",
      {projectId: "p-1", versionId, sw: CONTENT.sw}))
      .rejects.toThrow(/same Kiswahili/);
    // English sent with the edit is ignored: the English is the Admin's.
    const edited = await call(ind.editInductionKiswahili, "so-1",
      {projectId: "p-1", versionId, sw, en: {title: "SYNTHETIC changed",
        sections: []}});
    expect(edited.status).toBe("draft");
    const ref = db.doc(`${O}/induction_programmes/p-1/versions/${versionId}`);
    let stored = (await ref.get()).data();
    // Back to draft for the Admin; the English is untouched; the check is
    // cleared; the editor is recorded.
    expect(stored).toMatchObject({status: "draft", adoptedBy: null,
      languageCheck: null, kiswahiliEditedBy: ["so-1"]});
    expect(stored.content.en).toEqual(CONTENT.en);
    expect(stored.content.sw).toEqual(sw);
    expect((await audits("induction.kiswahiliEdited"))[0].metadata)
      .toMatchObject({returnedToDraft: true, languageCheckCleared: true});
    // Nothing goes further until the Admin adopts the edited text again,
    // after a new AI check of exactly that text.
    await expect(verify("so-2", "p-1", versionId)).rejects.toThrow(/adopted/);
    await expect(call(ind.adoptInductionVersion, "admin-1",
      {projectId: "p-1", versionId}))
      .rejects.toThrow(/AI language-quality check/);
    await languageCheck("p-1", versionId, "so-1");
    await call(ind.adoptInductionVersion, "admin-1",
      {projectId: "p-1", versionId});
    // The editing Safety Officer cannot verify their own version …
    await expect(verify("so-1", "p-1", versionId))
      .rejects.toThrow(/can't verify work you carried out/);
    // … even after it is returned and adopted again.
    await call(ind.returnInductionVersion, "so-1",
      {projectId: "p-1", versionId, reason: "SYNTHETIC: recheck"});
    await call(ind.adoptInductionVersion, "admin-1",
      {projectId: "p-1", versionId});
    await expect(verify("so-1", "p-1", versionId))
      .rejects.toThrow(/can't verify work you carried out/);
    stored = (await ref.get()).data();
    expect(stored.status).toBe("adopted");
    // Another authorised Safety Officer can.
    await verify("so-2", "p-1", versionId);
    stored = (await ref.get()).data();
    expect(stored).toMatchObject({status: "verified", verifiedBy: "so-2",
      safetyMeaningVerified: true});
    // A verified version can no longer be edited.
    await expect(call(ind.editInductionKiswahili, "so-1",
      {projectId: "p-1", versionId, sw: CONTENT.sw}))
      .rejects.toThrow(/Only a draft or adopted/);
    const published = await call(ind.publishInductionVersion, "sm-1",
      {projectId: "p-1", versionId});
    expect(published.status).toBe("published");
  });

  test("C2: a Safety Officer may edit a draft's Kiswahili; nobody else's " +
    "verification is affected", async () => {
    await person("so-2", "safetyOfficer");
    const {versionId} = await call(ind.saveInductionDraft, "admin-1",
      {projectId: "p-1", content: CONTENT});
    const sw = {...CONTENT.sw, title: "SYNTHETIC Utangulizi wa mradi huu"};
    const edited = await call(ind.editInductionKiswahili, "so-2",
      {projectId: "p-1", versionId, sw});
    expect(edited.status).toBe("draft");
    expect((await audits("induction.kiswahiliEdited"))[0].metadata)
      .toMatchObject({returnedToDraft: false});
    await languageCheck("p-1", versionId);
    await call(ind.adoptInductionVersion, "admin-1",
      {projectId: "p-1", versionId});
    await expect(verify("so-2", "p-1", versionId))
      .rejects.toThrow(/can't verify work you carried out/);
    await verify("so-1", "p-1", versionId);
  });

  test("one version in progress at a time; a version is never edited " +
    "once published", async () => {
    const {versionId} = await publish();
    await call(ind.saveInductionDraft, "admin-1",
      {projectId: "p-1", content: revised()});
    await expect(call(ind.saveInductionDraft, "admin-1",
      {projectId: "p-1", content: revised()})).rejects.toThrow(/in progress/);
    await expect(call(ind.saveInductionDraft, "admin-1",
      {projectId: "p-1", versionId, content: revised()}))
      .rejects.toThrow(/Only a draft/);
  });
});

// ------------------------------------------------------------ B1 snapshot

describe("B1: enforcement starts at the first publication", () => {
  test("before then, nobody is blocked and the register says so",
    async () => {
      await seedToday();
      const register = await call(ind.getInductionRegister, "sm-1",
        {projectId: "p-1"});
      expect(register.applies).toBe(false);
      expect(register.people.every((p) => p.status === "notApplicable"))
        .toBe(true);
      const view = await call(pre.getMyPreStartCheck, "worker-1", {});
      expect(view.induction).toEqual({status: "notApplicable",
        goAllowed: true, reason: null});
      expect((await preStart("worker-1")).outcome).toBe("go");
    });

  test("the project's current Foremen and Workers are snapshotted as " +
    "awaiting sign-off — never refused a GO, and not inducted", async () => {
    await seedToday();
    const {published} = await publish();
    expect(published.awaitingSignOff).toBe(3);
    const programme = (await db.doc(`${O}/induction_programmes/p-1`).get())
      .data();
    expect(programme.awaitingSignOffUids)
      .toEqual(["foreman-1", "worker-1", "worker-2"]);
    expect(programme.enforcementStartedAt).toBeDefined();
    // Other projects, suspended people, managers and officers are not in it.
    for (const uid of ["worker-other", "foreman-other", "worker-suspended",
      "sm-1", "so-1"]) {
      expect(programme.awaitingSignOffUids).not.toContain(uid);
    }
    const register = await call(ind.getInductionRegister, "sm-1",
      {projectId: "p-1"});
    expect(register.applies).toBe(true);
    expect(register.counts).toEqual({awaitingSignOff: 3});
    expect(await statusOf("worker-1")).toBe("awaitingSignOff");
    expect(await record("worker-1")).toBeUndefined();
    const view = await call(pre.getMyPreStartCheck, "worker-1", {});
    expect(view.induction.goAllowed).toBe(true);
    expect((await preStart("worker-1")).outcome).toBe("go");
  });

  test("someone added after it must be inducted before a GO; STOP is " +
    "always accepted", async () => {
    await publish();
    await person("worker-new", "worker", ["site-1"]);
    await seedToday(["worker-new"]);
    expect(await statusOf("worker-new")).toBe("notInducted");
    const view = await call(pre.getMyPreStartCheck, "worker-new", {});
    expect(view.induction).toMatchObject({status: "notInducted",
      goAllowed: false});
    await expect(preStart("worker-new")).rejects.toThrow(/STOP/);
    expect((await db.doc(`${O}/pre_start_checks/worker-new_${TODAY}`).get())
      .exists).toBe(false);
    const stop = await preStart("worker-new", true);
    expect(stop.outcome).toBe("stop");
    const saved = (await db.doc(`${O}/pre_start_checks/worker-new_${TODAY}`)
      .get()).data();
    expect(saved.inductionStatus).toBe("notInducted");
  });

  test("P3-9: the Site Manager signs off named people, each audited; only " +
    "people awaiting sign-off", async () => {
    await publish();
    for (const uid of ["so-1", "admin-1", "foreman-1", "worker-1"]) {
      await expect(call(ind.signOffAwaitingWorkers, uid, {projectId: "p-1",
        workerUids: ["worker-1"]})).rejects.toThrow(/permission/);
    }
    await expect(call(ind.signOffAwaitingWorkers, "sm-1",
      {projectId: "p-1", workerUids: []})).rejects.toThrow(/at least one/);
    await expect(call(ind.signOffAwaitingWorkers, "sm-1",
      {projectId: "p-1", workerUids: ["worker-1", "worker-1"]}))
      .rejects.toThrow(/once/);
    await person("worker-new", "worker", ["site-1"]);
    await expect(call(ind.signOffAwaitingWorkers, "sm-1",
      {projectId: "p-1", workerUids: ["worker-1", "worker-new"]}))
      .rejects.toThrow(/not awaiting sign-off/);
    expect(await record("worker-1")).toBeUndefined();

    await call(ind.signOffAwaitingWorkers, "sm-1",
      {projectId: "p-1", workerUids: ["worker-1", "worker-2"]});
    const r = await record("worker-1");
    expect(r).toMatchObject({status: "grandfathered", signedOffBy: "sm-1",
      nameAtInduction: "Name worker-1"});
    expect(await statusOf("worker-1")).toBe("grandfathered");
    expect(await statusOf("foreman-1")).toBe("awaitingSignOff");
    const signedOff = await audits("induction.signedOff");
    expect(signedOff.map((a) => a.metadata.workerUid).sort())
      .toEqual(["worker-1", "worker-2"]);
    const history = await db.collection(`${O}/induction_records/` +
      "p-1__worker-1/history").get();
    expect(history.docs.map((d) => d.data().action)).toEqual(["signedOff"]);
    // Signed off once is enough.
    await expect(call(ind.signOffAwaitingWorkers, "sm-1",
      {projectId: "p-1", workerUids: ["worker-1"]}))
      .rejects.toThrow(/not awaiting sign-off/);
  });
});

// -------------------------------------------------------------- inducting

describe("inducting: each person acknowledges for themselves", () => {
  test("P3-5: only the Safety Officer or Site Manager starts and closes " +
    "sessions, for people on the project", async () => {
    await publish();
    for (const uid of ["admin-1", "foreman-1", "worker-1"]) {
      await expect(call(ind.startInductionSession, uid,
        {projectId: "p-1", workerUids: ["worker-2"]}))
        .rejects.toThrow(/permission/);
    }
    await expect(call(ind.startInductionSession, "so-1",
      {projectId: "p-1", workerUids: ["worker-other"]}))
      .rejects.toThrow(/this project's sites/);
    await expect(call(ind.startInductionSession, "so-1",
      {projectId: "p-1", workerUids: ["worker-suspended"]}))
      .rejects.toThrow(/this project's sites/);
    await expect(call(ind.startInductionSession, "so-1",
      {projectId: "p-1", workerUids: ["worker-1"],
        assistingForemanUid: "foreman-other"})).rejects.toThrow(/Foreman/);
    const {sessionId} = await call(ind.startInductionSession, "so-1",
      {projectId: "p-1", workerUids: ["worker-1", "foreman-1"],
        assistingForemanUid: "foreman-1"});
    for (const uid of ["foreman-1", "worker-1", "admin-1"]) {
      await expect(call(ind.closeInductionSession, uid, {sessionId}))
        .rejects.toThrow(/permission/);
    }
    // Invitees are told (category D).
    const invites = await db.collection(`${O}/notifications`)
      .where("relatedEntityId", "==", sessionId).get();
    expect(invites.docs.map((d) => d.data().recipientUid).sort())
      .toEqual(["foreman-1", "worker-1"]);
    expect(invites.docs[0].data().alert).toMatchObject({category: "D",
      kind: "inductionInvited"});
  });

  test("a person's own acknowledgement inducts them, with a full record, " +
    "and their GO is accepted", async () => {
    const {versionId} = await publish();
    // Added after the induction applied (B1): must be inducted.
    await person("worker-new", "worker", ["site-1"]);
    await seedToday(["worker-new"]);
    const {sessionId} = await call(ind.startInductionSession, "sm-1",
      {projectId: "p-1", workerUids: ["worker-new"]});
    await expect(call(ind.acknowledgeInduction, "worker-1",
      {sessionId, method: "ownDevice", answers: ANSWERS}))
      .rejects.toThrow(/not on this induction session/);
    await expect(call(ind.acknowledgeInduction, "worker-new",
      {sessionId, method: "ownDevice",
        answers: {...ANSWERS, understood: false}}))
      .rejects.toThrow(/Every statement/);
    await expect(call(ind.acknowledgeInduction, "worker-new",
      {sessionId, method: "assisted", answers: ANSWERS}))
      .rejects.toThrow(/method/);

    const mine = await call(ind.getMyInduction, "worker-new", {});
    expect(mine.projects).toHaveLength(1);
    expect(mine.projects[0]).toMatchObject({projectId: "p-1",
      status: "notInducted", cleared: false, openSessions: [sessionId]});
    expect(mine.projects[0].content.sw.title).toBe(CONTENT.sw.title);

    const first = await call(ind.acknowledgeInduction, "worker-new",
      {sessionId, method: "ownDevice", answers: ANSWERS});
    expect(first.alreadyRecorded).toBe(false);
    const again = await call(ind.acknowledgeInduction, "worker-new",
      {sessionId, method: "ownDevice", answers: ANSWERS});
    expect(again.alreadyRecorded).toBe(true);

    const ack = (await db.doc(`${O}/induction_acknowledgements/` +
      first.acknowledgementId).get()).data();
    expect(ack).toMatchObject({workerUid: "worker-new",
      declaredBy: "worker-new", enteredBy: "worker-new", method: "ownDevice",
      versionId, projectId: "p-1", sessionId,
      statementVersion: "P3-2026-12", nameAtInduction: "Name worker-new"});
    expect(ack.phoneAtInduction).toBeDefined();
    expect(ack.receivedAt).toBeDefined();
    expect(await record("worker-new")).toMatchObject({status: "inducted",
      versionId, validUntil: null, acknowledgementId: first.acknowledgementId});
    expect(await statusOf("worker-new")).toBe("inducted");
    expect((await call(ind.getMyInduction, "worker-new", {}))
      .projects[0].openSessions).toEqual([]);
    expect((await preStart("worker-new")).outcome).toBe("go");
    expect((await audits("induction.acknowledged"))[0].metadata)
      .toMatchObject({workerUid: "worker-new", method: "ownDevice"});
  });

  test("a shared device needs the person's own sign-in, just now",
    async () => {
      await publish();
      const {sessionId} = await call(ind.startInductionSession, "so-1",
        {projectId: "p-1", workerUids: ["worker-1"]});
      const now = Math.floor(Date.now() / 1000);
      await expect(call(ind.acknowledgeInduction, "worker-1",
        {sessionId, method: "sharedDevice", answers: ANSWERS}))
        .rejects.toThrow(/sign in yourself/);
      await expect(call(ind.acknowledgeInduction, "worker-1",
        {sessionId, method: "sharedDevice", answers: ANSWERS},
        {auth_time: now - 3600})).rejects.toThrow(/sign in yourself/);
      await call(ind.acknowledgeInduction, "worker-1",
        {sessionId, method: "sharedDevice", answers: ANSWERS},
        {auth_time: now - 30});
      const ack = (await db.doc(`${O}/induction_acknowledgements/` +
        `${sessionId}__worker-1`).get()).data();
      expect(ack.method).toBe("sharedDevice");
      expect(ack.credentialConfirmedAt).toBeDefined();
    });

  test("assisted: a Foreman may hold the device, but only the worker's " +
    "own fresh sign-in acknowledges, never the Foreman", async () => {
    await publish();
    await person("foreman-2", "foreman", ["site-1"]);
    const {sessionId} = await call(ind.startInductionSession, "so-1",
      {projectId: "p-1", workerUids: ["worker-1", "worker-2"],
        assistingForemanUid: "foreman-1"});
    const base = {sessionId, workerUid: "worker-1", answers: ANSWERS};
    await expect(call(ind.recordAssistedInductionAcknowledgement,
      "foreman-1", {...base, workerIdToken: "not-a-token"}))
      .rejects.toThrow(/could not be confirmed/);
    // The Foreman's own sign-in, or another worker's, is not the worker's.
    await expect(call(ind.recordAssistedInductionAcknowledgement,
      "foreman-1", {...base, workerIdToken: await signInToken("foreman-1")}))
      .rejects.toThrow(/sign in themselves/);
    await expect(call(ind.recordAssistedInductionAcknowledgement,
      "foreman-1", {...base, workerIdToken: await signInToken("worker-2")}))
      .rejects.toThrow(/sign in themselves/);
    // A Foreman not assisting this session holds no device for it.
    await expect(call(ind.recordAssistedInductionAcknowledgement,
      "foreman-2", {...base, workerIdToken: await signInToken("worker-1")}))
      .rejects.toThrow(/permission/);
    // Nobody acknowledges their own induction through the assisted path.
    await expect(call(ind.recordAssistedInductionAcknowledgement,
      "foreman-1", {sessionId, workerUid: "foreman-1", answers: ANSWERS,
        workerIdToken: await signInToken("foreman-1")}))
      .rejects.toThrow(/own account/);

    await call(ind.recordAssistedInductionAcknowledgement, "foreman-1",
      {...base, workerIdToken: await signInToken("worker-1")});
    const ack = (await db.doc(`${O}/induction_acknowledgements/` +
      `${sessionId}__worker-1`).get()).data();
    expect(ack).toMatchObject({workerUid: "worker-1", declaredBy: "worker-1",
      enteredBy: "foreman-1", method: "assisted"});
    expect(await statusOf("worker-1")).toBe("inducted");
    // One acknowledgement is one person: worker-2 is untouched.
    expect(await statusOf("worker-2")).toBe("awaitingSignOff");
  });

  test("assisted with the person's own PIN, only for someone on the session",
    async () => {
      await publish();
      const {sessionId} = await call(ind.startInductionSession, "so-1",
        {projectId: "p-1", workerUids: ["worker-1"],
          assistingForemanUid: "foreman-1"});
      const acknowledge = (uid, workerUid, workerPin) =>
        call(ind.recordAssistedInductionAcknowledgement, uid,
          {sessionId, workerUid, workerPin, answers: ANSWERS});
      const setPin = (uid, pin) => require("../lib/login_pin_callable")
        .setLoginPin.run({auth: {uid, token: {
          auth_time: Math.floor(Date.now() / 1000),
          firebase: {sign_in_provider: "password"}}}, data: {pin},
        rawRequest: {}});
      await expect(acknowledge("foreman-1", "worker-1", "1987"))
        .rejects.toMatchObject({details: {reason: "no-pin"}});
      await setPin("worker-1", "1987");
      await setPin("worker-2", "1990");
      await expect(acknowledge("so-1", "worker-1", "1988"))
        .rejects.toMatchObject({details: {reason: "wrong-pin"}});
      // Nobody can try the PIN of someone who is not on the session, and
      // no other device may ask for one.
      await expect(acknowledge("foreman-1", "worker-2", "1988"))
        .rejects.toThrow(/permission/);
      await expect(acknowledge("worker-2", "worker-1", "1987"))
        .rejects.toThrow(/permission/);
      const tries = async (uid) => (await db.doc(`login_pins/${uid}`).get())
        .data().crewFailedAttempts ?? 0;
      expect(await tries("worker-2")).toBe(0);
      expect(await tries("worker-1")).toBe(1);

      await acknowledge("foreman-1", "worker-1", "1987");
      expect((await db.doc(`${O}/induction_acknowledgements/` +
        `${sessionId}__worker-1`).get()).data()).toMatchObject({
        declaredBy: "worker-1", enteredBy: "foreman-1", method: "assisted",
        confirmedWith: "pin"});
      expect(await statusOf("worker-1")).toBe("inducted");
    });

  test("a closed session never changes", async () => {
    await publish();
    const {sessionId} = await call(ind.startInductionSession, "so-1",
      {projectId: "p-1", workerUids: ["worker-1"]});
    await call(ind.closeInductionSession, "sm-1", {sessionId});
    await expect(call(ind.closeInductionSession, "so-1", {sessionId}))
      .rejects.toThrow(/Already closed/);
    await expect(call(ind.acknowledgeInduction, "worker-1",
      {sessionId, method: "ownDevice", answers: ANSWERS}))
      .rejects.toThrow(/closed/);
  });

  test("nobody inducts themselves or someone already inducted", async () => {
    await publish();
    const {sessionId} = await call(ind.startInductionSession, "so-1",
      {projectId: "p-1", workerUids: ["worker-1"]});
    await call(ind.acknowledgeInduction, "worker-1",
      {sessionId, method: "ownDevice", answers: ANSWERS});
    await expect(call(ind.startInductionSession, "so-1",
      {projectId: "p-1", workerUids: ["worker-1"]}))
      .rejects.toThrow(/already inducted/);
  });
});

// ---------------------------------------------------------------- B2

describe("B2: a new version needs everyone to acknowledge again", () => {
  test("inducted and signed-off people become re-acknowledgement due — " +
    "GO refused, STOP accepted, no grace — and are told", async () => {
    await seedToday(["worker-1"]);
    const first = await publish();
    const s1 = await call(ind.startInductionSession, "so-1",
      {projectId: "p-1", workerUids: ["worker-1", "foreman-1"]});
    await call(ind.acknowledgeInduction, "worker-1",
      {sessionId: s1.sessionId, method: "ownDevice", answers: ANSWERS});
    await call(ind.signOffAwaitingWorkers, "sm-1",
      {projectId: "p-1", workerUids: ["worker-2"]});

    const second = await publish(revised());
    expect(second.published).toMatchObject({firstPublication: false,
      versionNumber: 2, reAcknowledgementDue: 2});
    const old = (await db.doc(`${O}/induction_programmes/p-1/versions/` +
      first.versionId).get()).data();
    expect(old.status).toBe("superseded");
    // The B1 snapshot is not taken again.
    expect((await db.doc(`${O}/induction_programmes/p-1`).get()).data()
      .awaitingSignOffUids).toEqual(["foreman-1", "worker-1", "worker-2"]);

    const register = await call(ind.getInductionRegister, "so-1",
      {projectId: "p-1"});
    expect(register.counts).toEqual({reAcknowledgementDue: 2,
      awaitingSignOff: 1});
    expect(register.people.find((p) => p.uid === "foreman-1").status)
      .toBe("awaitingSignOff");

    const view = await call(pre.getMyPreStartCheck, "worker-1", {});
    expect(view.induction).toMatchObject({status: "reAcknowledgementDue",
      goAllowed: false});
    await expect(preStart("worker-1")).rejects.toThrow(/updated/);
    expect((await preStart("worker-1", true)).outcome).toBe("stop");

    const told = await db.collection(`${O}/notifications`)
      .where("relatedEntityType", "==", "inductionProgramme").get();
    expect(told.docs.map((d) => d.data().recipientUid).sort())
      .toEqual(["worker-1", "worker-2"]);
    expect(told.docs[0].data().alert).toMatchObject({category: "D",
      kind: "inductionReacknowledgementDue"});

    // The old session's version no longer counts: nobody can acknowledge
    // it now, and resending an old acknowledgement only returns that old
    // record — it inducts nobody on the new version.
    await expect(call(ind.acknowledgeInduction, "foreman-1",
      {sessionId: s1.sessionId, method: "ownDevice", answers: ANSWERS}))
      .rejects.toThrow(/updated/);
    const resent = await call(ind.acknowledgeInduction, "worker-1",
      {sessionId: s1.sessionId, method: "ownDevice", answers: ANSWERS});
    expect(resent.alreadyRecorded).toBe(true);
    expect(await statusOf("worker-1")).toBe("reAcknowledgementDue");
    const s2 = await call(ind.startInductionSession, "so-1",
      {projectId: "p-1", workerUids: ["worker-1"]});
    await call(ind.acknowledgeInduction, "worker-1",
      {sessionId: s2.sessionId, method: "ownDevice", answers: ANSWERS});
    expect(await statusOf("worker-1")).toBe("inducted");
    // The first acknowledgement is kept as it was.
    const firstAck = (await db.doc(`${O}/induction_acknowledgements/` +
      `${s1.sessionId}__worker-1`).get()).data();
    expect(firstAck.versionId).toBe(first.versionId);
    const history = await db.collection(`${O}/induction_records/` +
      "p-1__worker-1/history").orderBy("at").get();
    expect(history.docs.map((d) => d.data().versionId))
      .toEqual([first.versionId, second.versionId]);
  });
});

// ------------------------------------------------------ clearance / scope

describe("clearance, register and separate records", () => {
  test("P3-1: the entry shows Not inducted – Not cleared; awaiting " +
    "sign-off is listed but never blocks", async () => {
    await publish();
    await person("worker-new", "worker", ["site-1"]);
    await seedToday(["worker-1", "worker-new"]);
    const status = await call(sch.getScheduledActivityStatus, "sm-1",
      {scheduleId: `site-1_${MONDAY}`, entryId: "e-1"});
    expect(status.notInducted).toEqual([{uid: "worker-new",
      status: "notInducted"}]);
    expect(status.awaitingInductionSignOff.sort())
      .toEqual(["foreman-1", "worker-1"]);
    expect(status.executable).toBe(false);
    expect(status.reasons.join(" "))
      .toMatch(/1 assigned person is not inducted.*Not cleared/);
  });

  test("the register is pre-filled from the project's people and crews; " +
    "phones for the Site Manager and Safety Officer; no IDs", async () => {
    await db.doc(`${O}/primary_crews/p-1__worker-1`).set({
      organizationId: ORG, projectId: "p-1", workerUid: "worker-1",
      foremanUid: "foreman-1"});
    await publish();
    for (const uid of ["admin-1", "foreman-1", "worker-1"]) {
      await expect(call(ind.getInductionRegister, uid, {projectId: "p-1"}))
        .rejects.toThrow(/permission/);
    }
    const sm = await call(ind.getInductionRegister, "sm-1",
      {projectId: "p-1"});
    expect(sm.people.map((p) => p.uid).sort())
      .toEqual(["foreman-1", "worker-1", "worker-2"]);
    const w1 = sm.people.find((p) => p.uid === "worker-1");
    expect(w1).toMatchObject({name: "Name worker-1", role: "worker",
      siteIds: ["site-1"], primaryForemanUid: "foreman-1"});
    expect(w1.phone).toBeTruthy();
    const so = await call(ind.getInductionRegister, "so-1",
      {projectId: "p-1"});
    expect(so.people.find((p) => p.uid === "worker-1").phone)
      .toBe(w1.phone);
    const text = JSON.stringify(sm);
    expect(text).not.toMatch(/nationalId|passport|idNumber/i);
  });

  test("only Foremen and Workers read their own induction", async () => {
    await publish();
    for (const uid of ["sm-1", "so-1", "admin-1"]) {
      await expect(call(ind.getMyInduction, uid, {}))
        .rejects.toThrow(/permission/);
    }
    const mine = await call(ind.getMyInduction, "worker-other", {});
    expect(mine.projects.map((p) => p.projectId)).toEqual(["p-2"]);
    expect(mine.projects[0].status).toBe("notApplicable");
  });

  test("induction, briefings, videos and alerts stay separate records",
    async () => {
      await seedToday(["worker-1"]);
      // A satisfied briefing, a video acknowledgement and an acknowledged
      // alert do not induct anyone.
      await db.doc(`${O}/briefing_requirements/v-1_act-1_worker-new`).set({
        workerUid: "worker-new", status: "satisfied", baselineVersionId: "v-1",
        activityItemId: "act-1"});
      await db.doc(`${O}/learning_acknowledgements/ack-x`).set({
        workerUid: "worker-new", subject: {kind: "video"}});
      await publish();
      await person("worker-new", "worker", ["site-1"]);
      expect(await statusOf("worker-new")).toBe("notInducted");
      const {sessionId} = await call(ind.startInductionSession, "so-1",
        {projectId: "p-1", workerUids: ["worker-new"]});
      const invite = (await db.collection(`${O}/notifications`)
        .where("recipientUid", "==", "worker-new").get()).docs[0];
      const alertEngine = require("../lib/alert_engine");
      await call(alertEngine.acknowledgeAlert, "worker-new",
        {notificationId: invite.id});
      expect(await statusOf("worker-new")).toBe("notInducted");
      // And an induction changes no briefing, video or schedule record.
      const beforeEntry = (await db.doc(`${O}/work_schedules/` +
        `site-1_${MONDAY}/entries/e-1`).get()).data();
      await call(ind.acknowledgeInduction, "worker-new",
        {sessionId, method: "ownDevice", answers: ANSWERS});
      expect((await db.doc(`${O}/briefing_requirements/` +
        "v-1_act-1_worker-new").get()).data().status).toBe("satisfied");
      expect((await db.collection(`${O}/learning_acknowledgements`).get())
        .size).toBe(1);
      expect((await db.doc(`${O}/work_schedules/site-1_${MONDAY}/entries/` +
        "e-1").get()).data()).toEqual(beforeEntry);
    });
});

// ----------------------------------------------------------- refreshers

describe("P3-6: refreshers", () => {
  test("no interval is enabled: nothing has a due date and the job finds " +
    "nothing", async () => {
    await publish();
    const {sessionId} = await call(ind.startInductionSession, "so-1",
      {projectId: "p-1", workerUids: ["worker-1"]});
    await call(ind.acknowledgeInduction, "worker-1",
      {sessionId, method: "ownDevice", answers: ANSWERS});
    expect((await record("worker-1")).validUntil).toBeNull();
    expect((await db.doc(`${O}/induction_programmes/p-1`).get()).data()
      .refresherIntervalDays).toBeNull();
    expect(await ind.expireInductionRefreshers(new Date())).toBe(0);
    expect(await statusOf("worker-1")).toBe("inducted");
  });

  test("the capability works when an interval is set (by data only — no " +
    "callable sets one)", async () => {
    await seedToday(["worker-1"]);
    await publish();
    await db.doc(`${O}/induction_programmes/p-1`)
      .update({refresherIntervalDays: 30});
    const {sessionId} = await call(ind.startInductionSession, "so-1",
      {projectId: "p-1", workerUids: ["worker-1"]});
    await call(ind.acknowledgeInduction, "worker-1",
      {sessionId, method: "ownDevice", answers: ANSWERS});
    const due = (await record("worker-1")).validUntil.toDate();
    expect(Math.round((due - Date.now()) / 86400000)).toBe(30);
    // Past due: refused a GO at once, then the job records it.
    await db.doc(`${O}/induction_records/p-1__worker-1`).update({
      validUntil: Timestamp.fromDate(new Date(Date.now() - 1000))});
    expect(await statusOf("worker-1")).toBe("expired");
    await expect(preStart("worker-1")).rejects.toThrow(/refresher/);
    expect(await ind.expireInductionRefreshers(new Date())).toBe(1);
    expect((await record("worker-1")).status).toBe("expired");
    const history = await db.collection(`${O}/induction_records/` +
      "p-1__worker-1/history").orderBy("at").get();
    expect(history.docs.map((d) => d.data().action))
      .toEqual(["acknowledged", "expired"]);
  });
});

// ------------------------------------------------------------------ C1

/**
 * Changes [uid]'s membership as the platform would ([patch] null deletes
 * it) and delivers the membership trigger with the real before/after.
 */
async function changeMembership(uid, patch, eventId = `evt-${Date.now()}`) {
  const ref = db.doc(`users/${uid}/memberships/${ORG}`);
  const before = await ref.get();
  if (patch === null) await ref.delete();
  else if (before.exists) await ref.update(patch);
  else {
    await ref.set({organizationId: ORG, role: "worker", siteIds: [],
      status: "active", ...patch});
  }
  const after = await ref.get();
  const event = {id: eventId, time: new Date().toISOString(),
    params: {uid, orgId: ORG}, data: {before, after}};
  await mem.onMembershipChangedForInduction.run(event);
  return event;
}

/** [uid] acknowledges the current version on p-1 in a fresh session. */
async function induct(uid, projectId = "p-1") {
  const {sessionId} = await call(ind.startInductionSession, "sm-1",
    {projectId, workerUids: [uid]});
  await call(ind.acknowledgeInduction, uid,
    {sessionId, method: "ownDevice", answers: ANSWERS});
  await call(ind.closeInductionSession, "sm-1", {sessionId});
}

const inductionView = async (uid) =>
  (await call(pre.getMyPreStartCheck, uid, {})).induction;

describe("C1 reconciliation: membership writes made outside the app's " +
  "functions are caught by the trigger", () => {
  test("D-1: an inducted worker removed from every project site and " +
    "added back is Not inducted; GO refused, STOP accepted; history kept",
  async () => {
    await publish();
    await person("worker-new", "worker", ["site-1", "site-2"]);
    await induct("worker-new");
    expect(await statusOf("worker-new")).toBe("inducted");
    // Leaving one site of the project is not leaving the project.
    await changeMembership("worker-new", {siteIds: ["site-2"]});
    expect(await statusOf("worker-new")).toBe("inducted");
    // Leaving its last site is.
    await changeMembership("worker-new", {siteIds: []});
    await changeMembership("worker-new", {siteIds: ["site-1"]});
    expect(await statusOf("worker-new")).toBe("notInducted");
    await seedToday(["worker-new"]);
    expect(await inductionView("worker-new")).toMatchObject({
      status: "notInducted", goAllowed: false});
    await expect(preStart("worker-new")).rejects.toThrow(/STOP/);
    expect((await preStart("worker-new", true)).outcome).toBe("stop");
    // The old record and its history are kept, unchanged.
    const kept = await record("worker-new");
    expect(kept.status).toBe("inducted");
    const history = await db.collection(`${O}/induction_records/` +
      "p-1__worker-new/history").get();
    expect(history.size).toBeGreaterThan(0);
    const programme = (await db.doc(`${O}/induction_programmes/p-1`).get())
      .data();
    expect(programme.membershipBreaks["worker-new"]).toBeDefined();
    const entry = (await audits("induction.membershipBreak"))
      .find((a) => a.metadata.reason === "removedFromProject");
    expect(entry.metadata).toMatchObject({projectId: "p-1",
      workerUid: "worker-new", cause: "reconciliation"});
    // Acknowledging the current version again clears them.
    await induct("worker-new");
    expect(await statusOf("worker-new")).toBe("inducted");
    expect(await inductionView("worker-new")).toMatchObject({
      goAllowed: true});
  });

  test("an Awaiting sign-off or signed-off worker removed and re-added " +
    "does not inherit the B1 exemption", async () => {
    await publish();
    await call(ind.signOffAwaitingWorkers, "sm-1",
      {projectId: "p-1", workerUids: ["worker-2"]});
    expect(await statusOf("worker-1")).toBe("awaitingSignOff");
    expect(await statusOf("worker-2")).toBe("grandfathered");
    for (const [uid, site] of [["worker-1", "site-1"],
      ["worker-2", "site-2"]]) {
      await changeMembership(uid, {siteIds: ["site-3"]});
      await changeMembership(uid, {siteIds: [site]});
      expect(await statusOf(uid)).toBe("notInducted");
    }
    // The snapshot is kept for audit, but no longer exempts worker-1, who
    // cannot be signed off now.
    const programme = (await db.doc(`${O}/induction_programmes/p-1`).get())
      .data();
    expect(programme.awaitingSignOffUids).toContain("worker-1");
    await expect(call(ind.signOffAwaitingWorkers, "sm-1",
      {projectId: "p-1", workerUids: ["worker-1"]}))
      .rejects.toThrow(/not awaiting sign-off/);
    await seedToday(["worker-1"]);
    expect(await inductionView("worker-1")).toMatchObject({
      status: "notInducted", goAllowed: false});
    // Awaiting sign-off without a break still never blocks (B1).
    expect(await statusOf("foreman-1")).toBe("awaitingSignOff");
    await induct("worker-1");
    expect(await statusOf("worker-1")).toBe("inducted");
  });

  test("D-2: a same-day suspension and reactivation is a break",
    async () => {
      await publish();
      await person("worker-new", "worker", ["site-1"]);
      await induct("worker-new");
      await changeMembership("worker-new", {status: "suspended"});
      // Writes while suspended are not further breaks.
      await changeMembership("worker-new", {siteIds: ["site-1", "site-2"]});
      await changeMembership("worker-new", {status: "active"});
      expect(await statusOf("worker-new")).toBe("notInducted");
      const breaks = await audits("induction.membershipBreak");
      expect(breaks.map((b) => b.metadata.reason).sort())
        .toEqual(["joinedProject", "suspended"]);
      await seedToday(["worker-new"]);
      await expect(preStart("worker-new")).rejects.toThrow(/STOP/);
    });

  test("a terminated and recreated membership starts Not inducted",
    async () => {
      await publish();
      await person("worker-new", "worker", ["site-1"]);
      await induct("worker-new");
      await changeMembership("worker-new", null);
      await changeMembership("worker-new", {siteIds: ["site-1"]});
      expect(await statusOf("worker-new")).toBe("notInducted");
      expect((await audits("induction.membershipBreak"))
        .map((a) => a.metadata.reason).sort())
        .toEqual(["joinedProject", "terminated"]);
      expect((await record("worker-new")).status).toBe("inducted");
    });

  test("a temporary absence that changes no membership is not a break",
    async () => {
      await publish();
      await person("worker-new", "worker", ["site-1"]);
      await induct("worker-new");
      // Not scheduled for a while, other membership details changed, and
      // moved between sites of the same project (added before removed).
      await changeMembership("worker-new", {trade: "SYNTHETIC trade"});
      await changeMembership("worker-new", {siteIds: ["site-1", "site-2"]});
      await changeMembership("worker-new", {siteIds: ["site-2"]});
      expect(await statusOf("worker-new")).toBe("inducted");
      expect(await audits("induction.membershipBreak")).toHaveLength(0);
      const programme = (await db.doc(`${O}/induction_programmes/p-1`)
        .get()).data();
      expect(programme.membershipBreaks).toBeUndefined();
    });

  test("breaks are scoped to the project left; repeats are idempotent; " +
    "a break before enforcement does not remove the B1 exemption",
  async () => {
    // A draft exists on p-1 but nothing is published: worker-1 leaves and
    // comes back before enforcement, so is still snapshotted (B1).
    const {versionId} = await call(ind.saveInductionDraft, "admin-1",
      {projectId: "p-1", content: CONTENT});
    await changeMembership("worker-1", {siteIds: []});
    await changeMembership("worker-1", {siteIds: ["site-1"]});
    await languageCheck("p-1", versionId);
    await call(ind.adoptInductionVersion, "admin-1",
      {projectId: "p-1", versionId});
    await verify("so-1", "p-1", versionId);
    await call(ind.publishInductionVersion, "sm-1",
      {projectId: "p-1", versionId});
    expect(await statusOf("worker-1")).toBe("awaitingSignOff");

    await publish(CONTENT, "p-2");
    await person("worker-both", "worker", ["site-1", "site-3"]);
    await induct("worker-both", "p-1");
    await induct("worker-both", "p-2");
    // Leaving p-2 does not touch p-1.
    const event = await changeMembership("worker-both",
      {siteIds: ["site-1"]}, "evt-scope");
    await mem.onMembershipChangedForInduction.run(event);
    await changeMembership("worker-both", {siteIds: ["site-1", "site-3"]});
    const mine = await call(ind.getMyInduction, "worker-both", {});
    const byProject = Object.fromEntries(
      mine.projects.map((p) => [p.projectId, p.status]));
    expect(byProject).toEqual({"p-1": "inducted", "p-2": "notInducted"});
    const breaks = (await audits("induction.membershipBreak"))
      .filter((b) => b.metadata.workerUid === "worker-both");
    expect(breaks.map((b) => [b.metadata.projectId, b.metadata.reason])
      .sort()).toEqual([["p-2", "joinedProject"],
      ["p-2", "removedFromProject"]]);
    // Another project's people are unaffected.
    expect(await statusOf("foreman-1")).toBe("awaitingSignOff");
  });

  test("model: a clearance after the break counts; one before does not",
    () => {
      const t = (ms) => new Date(ms);
      const p = {enforcementStartedAt: t(1000), currentVersionId: "v1",
        awaitingSignOffUids: ["a"], membershipBreaks: {a: t(2000),
          b: t(500)}};
      const s = (record, uid) => model.effectiveInductionStatus(p, record,
        uid, t(9000));
      expect(s(null, "a")).toBe("notInducted");
      expect(s({status: "inducted", versionId: "v1", clearedAt: t(1500)},
        "a")).toBe("notInducted");
      expect(s({status: "inducted", versionId: "v1", clearedAt: t(2000)},
        "a")).toBe("notInducted");
      expect(s({status: "inducted", versionId: "v1", clearedAt: t(2500)},
        "a")).toBe("inducted");
      expect(s({status: "grandfathered", versionId: "v1", clearedAt: null},
        "a")).toBe("notInducted");
      // A break before enforcement started leaves the B1 exemption alone.
      expect(s(null, "b")).toBe("notInducted");
      expect(model.effectiveInductionStatus({...p,
        awaitingSignOffUids: ["b"]}, null, "b", t(9000)))
        .toBe("awaitingSignOff");
    });
});

// ------------------------------------------- C1 synchronous enforcement

/** An Auth account for [uid], so account suspension can disable it. */
async function ensureAuthUser(uid) {
  try {
    await getAuth(app).createUser({uid});
  } catch (e) {
    if (e.code !== "auth/uid-already-exists") throw e;
  }
}

describe("C1 and D-10: a break takes effect in the same commit, with no " +
  "trigger", () => {
  // None of these tests delivers the membership trigger: GO must be
  // refused straight after the callable that causes the break returns.
  const statusIn = async (uid, projectId) => {
    const mine = await call(ind.getMyInduction, uid, {});
    return mine.projects.find((p) => p.projectId === projectId)?.status;
  };

  test("removed from the project's last site and re-assigned: GO refused " +
    "at once, STOP accepted", async () => {
    await publish();
    await person("worker-new", "worker", ["site-1"]);
    await induct("worker-new");
    await seedToday(["worker-new"]);
    expect((await inductionView("worker-new")).goAllowed).toBe(true);
    await call(sites.removeWorkerFromSite, "sm-1",
      {uid: "worker-new", siteId: "site-1"});
    await call(sites.assignWorkerToSite, "sm-1",
      {uid: "worker-new", siteId: "site-1"});
    expect(await inductionView("worker-new")).toMatchObject({
      status: "notInducted", goAllowed: false});
    await expect(preStart("worker-new")).rejects.toThrow(/STOP/);
    expect((await preStart("worker-new", true)).outcome).toBe("stop");
    const causes = (await audits("induction.membershipBreak"))
      .map((a) => [a.metadata.reason, a.metadata.cause]).sort();
    expect(causes).toEqual([["joinedProject", "membership.siteAssigned"],
      ["removedFromProject", "membership.siteRemoved"]]);
  });

  test("D-2: membership suspended and reinstated the same day: GO refused " +
    "at once", async () => {
    await publish();
    await person("worker-new", "worker", ["site-1"]);
    await induct("worker-new");
    await seedToday(["worker-new"]);
    await call(appr.suspendMembership, "sm-1", {uid: "worker-new"});
    await expect(inductionView("worker-new")).rejects.toThrow(/permission/);
    await call(appr.reinstateMembership, "sm-1", {uid: "worker-new"});
    expect(await inductionView("worker-new")).toMatchObject({
      status: "notInducted", goAllowed: false});
    await expect(preStart("worker-new")).rejects.toThrow(/STOP/);
    // Acknowledging the current version clears them again.
    await induct("worker-new");
    expect((await preStart("worker-new")).outcome).toBe("go");
  });

  test("a terminated membership recreated through the app starts Not " +
    "inducted", async () => {
    await db.doc(O).set({name: "JV", status: "active", managedBy: ["sm-1"]});
    await publish();
    await person("worker-new", "worker", ["site-1"]);
    await induct("worker-new");
    // Ended outside the app's functions; no trigger delivered.
    await db.doc(`users/worker-new/memberships/${ORG}`).delete();
    await call(appr.addOrganizationMembership, "foreman-1",
      {uid: "worker-new", role: "worker", siteIds: ["site-1"]});
    expect(await statusIn("worker-new", "p-1")).toBe("notInducted");
    expect((await record("worker-new")).status).toBe("inducted");
  });

  test("D-10: account suspension and same-day reinstatement end clearance " +
    "on every project; others are unaffected", async () => {
    await publish();
    await publish(CONTENT, "p-2");
    await person("worker-both", "worker", ["site-1", "site-3"]);
    await person("worker-new", "worker", ["site-1"]);
    await ensureAuthUser("worker-both");
    await induct("worker-both", "p-1");
    await induct("worker-both", "p-2");
    await induct("worker-new", "p-1");
    await seedToday(["worker-both", "worker-new"]);
    await call(appr.suspendActiveAccount, "sm-1", {uid: "worker-both"});
    await expect(inductionView("worker-both")).rejects.toThrow(/permission/);
    await call(appr.reinstateSuspendedAccount, "sm-1", {uid: "worker-both"});
    expect(await statusIn("worker-both", "p-1")).toBe("notInducted");
    expect(await statusIn("worker-both", "p-2")).toBe("notInducted");
    await expect(preStart("worker-both")).rejects.toThrow(/STOP/);
    expect((await preStart("worker-both", true)).outcome).toBe("stop");
    const reasons = (await audits("induction.membershipBreak"))
      .filter((a) => a.metadata.workerUid === "worker-both")
      .map((a) => [a.metadata.projectId, a.metadata.reason]).sort();
    expect(reasons).toEqual([["p-1", "accountSuspended"],
      ["p-1", "joinedProject"], ["p-2", "accountSuspended"],
      ["p-2", "joinedProject"]]);
    // Nobody else's clearance changes.
    expect(await statusIn("worker-new", "p-1")).toBe("inducted");
    expect((await preStart("worker-new")).outcome).toBe("go");
    // The old records are kept.
    expect((await record("worker-both", "p-2")).status).toBe("inducted");
  });

  test("D-10: a temporary absence without account suspension keeps " +
    "clearance", async () => {
    await publish();
    await person("worker-new", "worker", ["site-1"]);
    await induct("worker-new");
    // Not scheduled for some days: nothing about the account or the
    // membership changes.
    await seedToday(["worker-new"]);
    expect((await preStart("worker-new")).outcome).toBe("go");
    expect(await audits("induction.membershipBreak")).toHaveLength(0);
  });
});

// ------------------------------------------- open-session visibility

describe("open-session visibility: conductors and assisting Foremen", () => {
  test("Site Manager and Safety Officer see currently open sessions in " +
    "the register on every load; closed and other projects' are excluded",
  async () => {
    await publish();
    await publish(CONTENT, "p-2");
    const s1 = await call(ind.startInductionSession, "so-1",
      {projectId: "p-1", workerUids: ["worker-1", "worker-2"],
        assistingForemanUid: "foreman-1"});
    const s2 = await call(ind.startInductionSession, "sm-1",
      {projectId: "p-1", workerUids: ["foreman-1"]});
    const other = await call(ind.startInductionSession, "so-1",
      {projectId: "p-2", workerUids: ["worker-other"],
        assistingForemanUid: "foreman-other"});
    await call(ind.acknowledgeInduction, "worker-1",
      {sessionId: s1.sessionId, method: "ownDevice", answers: ANSWERS});

    // A fresh register load (as on every revisit) carries both open
    // sessions for both conductors, with acknowledgement state.
    for (const uid of ["sm-1", "so-1"]) {
      const reg = await call(ind.getInductionRegister, uid,
        {projectId: "p-1"});
      expect(reg.openSessions.map((s) => s.sessionId).sort())
        .toEqual([s1.sessionId, s2.sessionId].sort());
      const first = reg.openSessions.find((s) => s.sessionId === s1.sessionId);
      expect(first).toMatchObject({projectId: "p-1",
        conductedBy: "so-1", conductorRole: "safetyOfficer",
        assistingForemanUid: "foreman-1", status: "open",
        acknowledgedUids: ["worker-1"]});
      expect(first.invitees).toContainEqual({uid: "worker-1",
        name: "Name worker-1", acknowledged: true});
      expect(first.invitees).toContainEqual({uid: "worker-2",
        name: "Name worker-2", acknowledged: false});
      expect(JSON.stringify(reg.openSessions)).not.toMatch(/phone|\+2547/);
    }
    // The other project's register lists only its own session.
    const reg2 = await call(ind.getInductionRegister, "sm-1",
      {projectId: "p-2"});
    expect(reg2.openSessions.map((s) => s.sessionId))
      .toEqual([other.sessionId]);

    // After closing, a reload no longer lists the closed session.
    await call(ind.closeInductionSession, "sm-1", {sessionId: s1.sessionId});
    const reg3 = await call(ind.getInductionRegister, "so-1",
      {projectId: "p-1"});
    expect(reg3.openSessions.map((s) => s.sessionId)).toEqual([s2.sessionId]);
  });

  test("a Foreman lists only open sessions recorded with them as the " +
    "assisting Foreman, scoped to live projects of their sites", async () => {
    await publish();
    await publish(CONTENT, "p-2");
    const mine = await call(ind.startInductionSession, "so-1",
      {projectId: "p-1", workerUids: ["worker-1", "worker-2"],
        assistingForemanUid: "foreman-1"});
    // Same project, but this Foreman is a participant, not the assistant.
    await call(ind.startInductionSession, "so-1",
      {projectId: "p-1", workerUids: ["foreman-1"]});
    const other = await call(ind.startInductionSession, "so-1",
      {projectId: "p-2", workerUids: ["worker-other"],
        assistingForemanUid: "foreman-other"});
    // An assisting session that has closed is no longer listed.
    const closed = await call(ind.startInductionSession, "so-1",
      {projectId: "p-1", workerUids: ["worker-2"],
        assistingForemanUid: "foreman-1"});
    await call(ind.closeInductionSession, "sm-1",
      {sessionId: closed.sessionId});
    // A mis-scoped record naming foreman-1 on a project none of their
    // sites belongs to must not leak through the site filter.
    await db.doc(`${O}/induction_sessions/synthetic-misscoped`).set({
      organizationId: ORG, projectId: "p-2", versionId: "x", versionNumber: 1,
      conductedBy: "so-1", assistingForemanUid: "foreman-1",
      invitees: ["worker-other"], acknowledgedUids: [], status: "open",
      createdAt: Timestamp.now()});

    const list = await call(ind.getForemanAssistedInductionSessions,
      "foreman-1", {});
    expect(list.sessions.map((s) => s.sessionId)).toEqual([mine.sessionId]);
    expect(list.sessions[0]).toMatchObject({projectId: "p-1",
      assistingForemanUid: "foreman-1", status: "open"});
    expect(list.sessions[0].invitees).toContainEqual({uid: "worker-1",
      name: "Name worker-1", acknowledged: false});
    expect(JSON.stringify(list)).not.toMatch(/phone|\+2547/);
    const otherList = await call(ind.getForemanAssistedInductionSessions,
      "foreman-other", {});
    expect(otherList.sessions.map((s) => s.sessionId))
      .toEqual([other.sessionId]);

    // No other role may use it.
    for (const uid of ["admin-1", "sm-1", "so-1", "worker-1", "worker-2"]) {
      await expect(call(ind.getForemanAssistedInductionSessions, uid, {}))
        .rejects.toThrow(/permission/);
    }

    // Listing grants nothing: a Foreman still cannot start, close or
    // publish a session, nor acknowledge for anyone (including via the
    // assisted path with their own token).
    await expect(call(ind.startInductionSession, "foreman-1",
      {projectId: "p-1", workerUids: ["worker-1"]}))
      .rejects.toThrow(/permission/);
    await expect(call(ind.closeInductionSession, "foreman-1",
      {sessionId: mine.sessionId})).rejects.toThrow(/permission/);
    await expect(call(ind.publishInductionVersion, "foreman-1",
      {projectId: "p-1", versionId: "v-x"})).rejects.toThrow(/permission/);
    await expect(call(ind.acknowledgeInduction, "foreman-1",
      {sessionId: mine.sessionId, method: "ownDevice", answers: ANSWERS}))
      .rejects.toThrow(/not on this induction session/);
    await expect(call(ind.recordAssistedInductionAcknowledgement,
      "foreman-1", {sessionId: mine.sessionId, workerUid: "foreman-1",
        answers: ANSWERS, workerIdToken: await signInToken("foreman-1")}))
      .rejects.toThrow(/own account/);
  });

  test("suspension, site removal or a role change ends assisted-session " +
    "visibility and assistance until restored", async () => {
    await publish();
    const {sessionId} = await call(ind.startInductionSession, "so-1",
      {projectId: "p-1", workerUids: ["worker-1"],
        assistingForemanUid: "foreman-1"});
    const ref = db.doc(`users/foreman-1/memberships/${ORG}`);
    const listIds = async () => (await call(
      ind.getForemanAssistedInductionSessions, "foreman-1", {}))
      .sessions.map((s) => s.sessionId);
    expect(await listIds()).toEqual([sessionId]);

    await ref.update({status: "suspended"});
    await expect(listIds()).rejects.toThrow(/permission/);
    await ref.update({status: "active"});

    // Off every site of the project: nothing is listed, and holding the
    // device for an assisted acknowledgement is refused too.
    await ref.update({siteIds: []});
    expect(await listIds()).toEqual([]);
    await expect(call(ind.recordAssistedInductionAcknowledgement,
      "foreman-1", {sessionId, workerUid: "worker-1", answers: ANSWERS,
        workerIdToken: await signInToken("worker-1")}))
      .rejects.toThrow(/permission/);
    await ref.update({siteIds: ["site-1"]});
    expect(await listIds()).toEqual([sessionId]);

    await ref.update({role: "worker"});
    await expect(listIds()).rejects.toThrow(/permission/);
    await ref.update({role: "foreman"});
    expect(await listIds()).toEqual([sessionId]);

    // Restored, the Foreman can assist again — with the worker's own
    // fresh sign-in only.
    await call(ind.recordAssistedInductionAcknowledgement, "foreman-1",
      {sessionId, workerUid: "worker-1", answers: ANSWERS,
        workerIdToken: await signInToken("worker-1")});
    const ack = (await db.doc(`${O}/induction_acknowledgements/` +
      `${sessionId}__worker-1`).get()).data();
    expect(ack).toMatchObject({declaredBy: "worker-1",
      enteredBy: "foreman-1", method: "assisted"});
  });
});

describe("Safety Officer drafting and session evidence", () => {
  test("the Safety Officer leads induction: she may draft content " +
    "(the Admin still adopts, verified independently)", async () => {
    const {versionId} = await call(ind.saveInductionDraft, "so-1",
      {projectId: "p-1", content: CONTENT});
    expect(versionId).toBeTruthy();
    await expect(call(ind.saveInductionDraft, "worker-1",
      {projectId: "p-1", content: CONTENT})).rejects.toThrow(/permission/);
    await expect(call(ind.saveInductionDraft, "sm-1",
      {projectId: "p-1", content: CONTENT})).rejects.toThrow(/permission/);
  });

  test("evidence files are bucket-verified and stored on the session; " +
    "only conductors attach", async () => {
    const {getStorage} = require("firebase-admin/storage");
    await publish();
    const {sessionId} = await call(ind.startInductionSession, "so-1",
      {projectId: "p-1", workerUids: ["worker-1"]});
    const prefix = `${O}/induction_sessions/${sessionId}/`;
    const fileName = "signed-acknowledgements.pdf";
    const path = `${prefix}${fileName}`;
    const bucket = getStorage().bucket();
    await bucket.file(path).save("%PDF-1.4 synthetic evidence",
      {contentType: "application/pdf"});
    // A Worker cannot attach at all.
    await expect(call(ind.attachInductionEvidence, "worker-1",
      {sessionId, attachments: [{fileName, path, kind: "consentForm"}]}))
      .rejects.toThrow(/permission/);
    // A file that was never uploaded is refused.
    await expect(call(ind.attachInductionEvidence, "so-1",
      {sessionId, attachments: [{fileName: "ghost.pdf",
        path: `${prefix}ghost.pdf`, kind: "safetyPlan"}]}))
      .rejects.toThrow(/not found/);
    // The conductor attaches the verified file with its kind.
    const result = await call(ind.attachInductionEvidence, "so-1",
      {sessionId, attachments: [{fileName, path, kind: "consentForm"}]});
    expect(result).toMatchObject({sessionId, added: 1, total: 1});
    const session = (await db.doc(
      `${O}/induction_sessions/${sessionId}`).get()).data();
    expect(session.evidenceAttachments).toHaveLength(1);
    expect(session.evidenceAttachments[0]).toMatchObject({
      fileName, path, kind: "consentForm", uploadedBy: "so-1"});
    // And the register carries the evidence back.
    const register = await call(ind.getInductionRegister, "so-1",
      {projectId: "p-1"});
    const listed = register.openSessions
      .find((s) => s.sessionId === sessionId);
    expect(listed.evidence).toHaveLength(1);
    expect(listed.evidence[0].fileName).toBe(fileName);
  });
});
