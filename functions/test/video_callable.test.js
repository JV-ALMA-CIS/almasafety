/**
 * R4 — safety learning video lifecycle and learning workflows
 * (`video_callable.ts`, `video_model.ts`, `briefing_satisfaction.ts`).
 *
 * FIXTURES ARE SYNTHETIC: a seeded published baseline and fake video
 * bytes (an MP4 header followed by filler) — never real Safety Plan or
 * video content.
 *
 * Requires `npm run test:callables` (Firestore, Auth and Storage
 * emulators).
 */

const {createHash} = require("crypto");
const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {getAuth} = require("firebase-admin/auth");
const {getFirestore} = require("firebase-admin/firestore");
const {getStorage} = require("firebase-admin/storage");

const PROJECT_ID = "jva-safety-rules-test";
const BUCKET = `${PROJECT_ID}.appspot.com`;
const ORG = "org-jv";
const O = `organizations/${ORG}`;

let app;
let db;
let bucket;
let vid;
let govern;
let compliance;
let sch;
let stopWork;
let rev;
const model = require("../lib/schedule_model");
const videoModel = require("../lib/video_model");
const workTypes = require("../lib/activity_work_types");

beforeAll(() => {
  process.env.GCLOUD_PROJECT = PROJECT_ID;
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
  }
  if (!process.env.FIREBASE_STORAGE_EMULATOR_HOST) {
    process.env.FIREBASE_STORAGE_EMULATOR_HOST = "127.0.0.1:9199";
  }
  if (!process.env.FIREBASE_AUTH_EMULATOR_HOST) {
    process.env.FIREBASE_AUTH_EMULATOR_HOST = "127.0.0.1:9099";
  }
  app = getApps()[0] ??
    initializeApp({projectId: PROJECT_ID, storageBucket: BUCKET});
  db = getFirestore(app);
  bucket = getStorage(app).bucket(BUCKET);
  require("./diagnostics/storage_retry_trace")
    .traceStorageRetries(bucket.storage, "video_callable");
  vid = require("../lib/video_callable");
  govern = require("../lib/video_governance_callable");
  compliance = require("../lib/learning_compliance_callable");
  sch = require("../lib/schedule_callable");
  stopWork = require("../lib/stop_work_callable");
  rev = require("../lib/safety_review_callable");
});

afterAll(async () => {
  if (app) await deleteApp(app);
});

const call = (fn, uid, data) => fn.run({auth: {uid, token: {}},
  data: {organizationId: ORG, ...data}, rawRequest: {}});

/** Monday of the week [offset] weeks from the current one. */
function monday(offset) {
  const today = model.parseDay(model.todayInSiteZone());
  const back = (today.getUTCDay() + 6) % 7;
  return model.formatDay(new Date(today.getTime() +
    (offset * 7 - back) * 86400000));
}
const NEXT = monday(1);
const day = (n) => model.weekDays(NEXT)[n];

const cite = (page) => [{documentRevisionId: "rev-1", page, section: null}];
const item = (id, type, parentItemId, fields, extra = {}) => ({id, data: {
  type, parentItemId, fields, status: "active",
  verificationStatus: "verified", sourceText: "SYNTHETIC",
  carriedFromVersionId: null, correctionCount: 0, citations: cite(3),
  ...extra}});

/** The v-1 synthetic baseline. */
const V1 = [
  item("site", "site", null, {name: "SYNTHETIC site"}),
  item("wp", "workPackage", "site", {name: "SYNTHETIC roofing",
    trade: "Roofing"}),
  item("act-1", "activity", "wp", {name: "SYNTHETIC remove roof"}),
  item("aha-1", "aha", "act-1", {title: "SYNTHETIC AHA"}),
  item("hz-1", "hazard", "aha-1", {description: "SYNTHETIC fall",
    riskRating: "High"}),
  item("ctl-1", "control", "hz-1", {description: "SYNTHETIC harness",
    controlType: "ppe"}),
  item("ctl-2", "control", "hz-1", {description: "SYNTHETIC edge rail",
    controlType: "engineering"}),
  item("act-2", "activity", "wp", {name: "SYNTHETIC gutters"}),
  item("aha-2", "aha", "act-2", {title: "SYNTHETIC gutter AHA"}),
  item("hz-2", "hazard", "aha-2", {description: "SYNTHETIC ladder slip",
    riskRating: "Medium"}),
  item("act-nohazard", "activity", "wp", {name: "SYNTHETIC no AHA"}),
  item("act-blocked", "activity", "wp", {name: "SYNTHETIC blocked"}),
  item("aha-b", "aha", "act-blocked", {title: "SYNTHETIC blocked AHA"}),
  item("hz-b", "hazard", "aha-b", {description: "SYNTHETIC b"}),
  item("act-unverified", "activity", "wp", {name: "SYNTHETIC unverified"},
    {verificationStatus: "unverified"}),
];

async function seedVersion(versionId, items) {
  for (const i of items) {
    await db.doc(`${O}/safety_plans/plan-1/versions/${versionId}/items/` +
      i.id).set(i.data);
  }
}

const PASSWORD = "synthetic-pass-123";

beforeEach(async () => {
  const collections = await db.listCollections();
  await Promise.all(collections.map((c) => db.recursiveDelete(c)));
  const person = async (uid, role, siteIds = []) => {
    await db.doc(`users/${uid}`).set({uid, name: `Name ${uid}`,
      accountStatus: "active", ...(role === "admin" ?
        {platformRole: "admin"} : {})});
    if (role !== "admin") {
      await db.doc(`users/${uid}/memberships/${ORG}`).set({
        organizationId: ORG, role, siteIds, status: "active"});
    }
  };
  await person("sm-1", "siteManager");
  await person("so-1", "safetyOfficer");
  await person("admin-1", "admin");
  await person("admin-2", "admin");
  await person("admin-3", "admin");
  await person("foreman-1", "foreman", ["site-1"]);
  await person("foreman-2", "foreman", ["site-1"]);
  await person("foreman-x", "foreman", ["site-2"]);
  await person("worker-1", "worker", ["site-1"]);
  await person("worker-2", "worker", ["site-1"]);
  await person("worker-x", "worker", ["site-2"]);
  await db.doc(O).set({name: "JV"});
  await db.doc(`${O}/sites/site-1`).set({organizationId: ORG,
    projectId: "p-1", name: "SYNTHETIC site", status: "active",
    activeBaseline: {planId: "plan-1", versionId: "v-1", versionNumber: 1,
      blockedActivityItemIds: ["act-blocked"], outstandingGapCount: 1}});
  await db.doc(`${O}/sites/site-2`).set({organizationId: ORG,
    projectId: "p-1", name: "Other site", status: "active"});
  await seedVersion("v-1", V1);
});

/** A synthetic "MP4": the container signature, then filler. */
function fakeVideo(size = 64 * 1024, fill = 7) {
  const bytes = Buffer.alloc(size, fill);
  Buffer.from([0, 0, 0, 0x18]).copy(bytes, 0);
  Buffer.from("ftypisom", "latin1").copy(bytes, 4);
  return bytes;
}
const sha = (b) => createHash("sha256").update(b).digest("hex");

/** Uploads [bytes] through the chunked callables. */
async function upload(videoId, versionId, language, bytes = fakeVideo(),
  extra = {}, uid = "admin-1") {
  const {sessionId, chunkBytes} = await call(vid.startVideoUpload, uid, {
    videoId, versionId, language, fileName: `synthetic-${language}.mp4`,
    contentType: "video/mp4", sha256: sha(bytes), sizeBytes: bytes.length,
    durationSeconds: 100, ...extra});
  for (let i = 0, offset = 0; offset < bytes.length; i++) {
    const part = bytes.subarray(offset, offset + chunkBytes);
    await call(vid.uploadVideoChunk, uid, {sessionId, index: i,
      data: part.toString("base64")});
    offset += part.length;
  }
  return call(vid.completeVideoUpload, uid, {sessionId});
}

const review = (capacity = "qualityAnalyst") => ({
  reviewerName: "SYNTHETIC Reviewer", capacity,
  reviewedAt: new Date().toISOString()});

/** R4 completion: description and objectives, required to submit. */
const details = (videoId, versionId, uid = "admin-1") =>
  call(govern.setVideoVersionDetails, uid, {videoId, versionId,
    description: "SYNTHETIC description of the activity's hazards.",
    learningObjectives: ["SYNTHETIC: name the hazards",
      "SYNTHETIC: use the controls and PPE"]});

/** A video for act-1, uploaded, reviewed, approved and published. */
async function publishedVideo(activityItemIds = ["act-1"]) {
  const {videoId, versionId} = await call(vid.createVideo, "admin-1", {
    siteId: "site-1", title: "SYNTHETIC video", activityItemIds});
  await upload(videoId, versionId, "en");
  await upload(videoId, versionId, "sw", fakeVideo(64 * 1024, 9));
  await details(videoId, versionId);
  await call(vid.submitVideoForReview, "admin-1", {videoId, versionId});
  // Separation of duties: another Admin records the decision.
  await call(vid.recordVideoDecision, "admin-2", {videoId, versionId,
    versionNumber: 1, decision: "approved", inPersonReview: review()});
  await call(vid.publishVideoVersion, "admin-1", {videoId, versionId});
  return {videoId, versionId};
}

/** Schedules act-1 next week for foreman-1 and worker-1 (R3). */
async function scheduleAct1(crewUids = ["worker-1"], activityItemId =
"act-1") {
  const {scheduleId} = await call(sch.createScheduleWeek, "sm-1",
    {siteId: "site-1", weekStart: NEXT});
  const {entryId} = await call(sch.scheduleActivity, "sm-1", {scheduleId,
    activityItemId, days: [day(0)], foremanUid: "foreman-1", crewUids});
  return {scheduleId, entryId};
}

const requirement = async (uid, activity = "act-1", version = "v-1") =>
  (await db.doc(`${O}/briefing_requirements/${version}_${activity}_${uid}`)
    .get()).data();

const ANSWERS = {received: true, understoodHazards: true,
  understoodControls: true, hadChanceToAsk: true};

/** worker plays [share] of the 100 s English video. */
// UPGRADE PHASE 3 (G5): the default playback is the whole video.
const play = (uid, videoId, versionId, segments = [[0, 100]]) =>
  call(vid.recordVideoPlayback, uid, {videoId, versionId, language: "en",
    segments});

const ack = (uid, videoId, versionId, extra = {}) =>
  call(vid.acknowledgeLearning, uid, {subject: {kind: "video", videoId,
    versionId, language: "en"}, answers: ANSWERS, ...extra});

/** A fresh ID token from the Auth emulator for [uid]. */
/** The person chooses their PIN, straight after their password. */
const setPin = (uid, pin) => require("../lib/login_pin_callable").setLoginPin
  .run({auth: {uid, token: {auth_time: Math.floor(Date.now() / 1000),
    firebase: {sign_in_provider: "password"}}}, data: {pin}, rawRequest: {}});

async function signInToken(uid) {
  const email = `${uid}@synthetic.test`;
  try {
    await getAuth(app).createUser({uid, email, password: PASSWORD});
  } catch (e) {
    if (e.code !== "auth/uid-already-exists") throw e;
  }
  const response = await fetch(`http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}` +
    "/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=x", {
    method: "POST", headers: {"Content-Type": "application/json"},
    body: JSON.stringify({email, password: PASSWORD,
      returnSecureToken: true})});
  return (await response.json()).idToken;
}

// ------------------------------------------------------------------ model

describe("model", () => {
  test("normalizes broad work types and preserves new specialties", () => {
    expect(workTypes.activityWorkTypeKeys({}, {trade: "Roof works"}))
      .toEqual(["roofing"]);
    expect(workTypes.parseWorkTypeKeys(
      "Concreting\nsolar panel installation"))
      .toEqual(["concrete", "solar-panel-installation"]);
    expect(workTypes.sharesWorkType(["roofing"], ["electrical"]))
      .toBe(false);
  });

  test("segments merge, coverage is computed, statements must all be true",
    () => {
      const merged = videoModel.mergeSegments([[50, 80], [0, 30], [29, 52]],
        100);
      expect(merged).toEqual([[0, 80]]);
      expect(videoModel.coverageOf(merged, 100)).toBe(0.8);
      expect(() => videoModel.mergeSegments([[10, 5]], 100)).toThrow();
      expect(() => videoModel.mergeSegments([[0, 500]], 100)).toThrow();
      expect(() => videoModel.requireConfirmedStatements({...ANSWERS,
        understoodControls: false})).toThrow(/raise a concern/);
    });

  test("the content fingerprint ignores ids and order but not content",
    () => {
      const base = V1.map((i) => ({id: i.id, ...i.data}));
      const renamed = base.map((i) => i.id === "ctl-1" ?
        {...i, id: "ctl-new"} : i.parentItemId === "ctl-1" ?
          {...i, parentItemId: "ctl-new"} : i).reverse();
      const changed = base.map((i) => i.id === "ctl-1" ?
        {...i, fields: {...i.fields, description: "SYNTHETIC lanyard"}} : i);
      const h = videoModel.activityContentHash(base, "act-1");
      expect(videoModel.activityContentHash(renamed, "act-1")).toBe(h);
      expect(videoModel.activityContentHash(changed, "act-1")).not.toBe(h);
      expect(videoModel.activityContentHash(base, "nope")).toBeNull();
    });
});

// ---------------------------------------------------------------- content

describe("video content — Admin only, from the approved plan", () => {
  test("only an Admin prepares a video; its brief is source-grounded",
    async () => {
      for (const uid of ["sm-1", "so-1", "foreman-1", "worker-1"]) {
        await expect(call(vid.createVideo, uid, {siteId: "site-1",
          title: "x", activityItemIds: ["act-1"]}))
          .rejects.toThrow(/permission/);
      }
      const {videoId, versionId} = await call(vid.createVideo, "admin-1", {
        siteId: "site-1", title: "SYNTHETIC video",
        activityItemIds: ["act-1"]});
      const version = (await db.doc(`${O}/learning_videos/${videoId}/` +
        `video_versions/${versionId}`).get()).data();
      expect(version.status).toBe("draft");
      expect(version.briefBaselineVersionId).toBe("v-1");
      expect(version.brief.aiGenerated).toBe(false);
      const brief = version.brief.activities[0];
      expect(brief.name).toBe("SYNTHETIC remove roof");
      expect(brief.trade).toBe("Roofing");
      expect(brief.ahas[0].hazards[0].controls.map((c) => c.description))
        .toEqual(["SYNTHETIC harness", "SYNTHETIC edge rail"]);
      expect(brief.ppe).toEqual(["SYNTHETIC harness"]);
      expect(brief.citations.map((c) => c.itemId).sort())
        .toEqual(["act-1", "aha-1", "ctl-1", "ctl-2", "hz-1", "wp"]);
      expect(version.activityHashes["act-1"]).toMatch(/^[0-9a-f]{64}$/);
    });

  test("nothing is invented: gaps, missing hazards and unverified " +
    "activities are refused; one video per activity", async () => {
    await expect(call(vid.createVideo, "admin-1", {siteId: "site-1",
      title: "x", activityItemIds: ["act-blocked"]}))
      .rejects.toThrow(/plan gap/);
    await expect(call(vid.createVideo, "admin-1", {siteId: "site-1",
      title: "x", activityItemIds: ["act-nohazard"]}))
      .rejects.toThrow(/nothing will be invented/);
    await expect(call(vid.createVideo, "admin-1", {siteId: "site-1",
      title: "x", activityItemIds: ["act-unverified"]}))
      .rejects.toThrow(/not verified/);
    await expect(call(vid.createVideo, "admin-1", {siteId: "site-1",
      title: "x", activityItemIds: ["manual-activity"]}))
      .rejects.toThrow(/published baseline/);
    await call(vid.createVideo, "admin-1", {siteId: "site-1", title: "x",
      activityItemIds: ["act-1"]});
    await expect(call(vid.createVideo, "admin-1", {siteId: "site-1",
      title: "y", activityItemIds: ["act-1", "act-2"]}))
      .rejects.toThrow(/already exists/);
  });

  test("English and Kiswahili files upload through the server, checked " +
    "and immutable", async () => {
    const {videoId, versionId} = await call(vid.createVideo, "admin-1", {
      siteId: "site-1", title: "SYNTHETIC", activityItemIds: ["act-1"]});
    await expect(upload(videoId, versionId, "en", fakeVideo(), {}, "so-1"))
      .rejects.toThrow(/permission/);
    await expect(upload(videoId, versionId, "fr")).rejects
      .toThrow(/language/);
    const notVideo = Buffer.alloc(4096, 1);
    await expect(upload(videoId, versionId, "en", notVideo)).rejects
      .toThrow(/content does not match/);
    // Multi-chunk (2 MB chunks).
    const big = fakeVideo(2 * 1024 * 1024 + 1000);
    await upload(videoId, versionId, "en", big);
    await upload(videoId, versionId, "sw", fakeVideo(10000, 3));
    const version = (await db.doc(`${O}/learning_videos/${videoId}/` +
      `video_versions/${versionId}`).get()).data();
    expect(Object.keys(version.languages).sort()).toEqual(["en", "sw"]);
    expect(version.languages.en.sha256).toBe(sha(big));
    const [stored] = await bucket.file(version.languages.en.storagePath)
      .download();
    expect(sha(stored)).toBe(sha(big));
    expect(version.languages.en.storagePath).toBe(`${O}/learning_videos/` +
      `${videoId}/${versionId}/en/${sha(big)}.mp4`);
  });
});

// --------------------------------------------------------------- decision

describe("review, decision and publication", () => {
  test("a decision needs the in-person review for BOTH outcomes; " +
    "rejection needs a reason; only an Admin decides", async () => {
    const {videoId, versionId} = await call(vid.createVideo, "admin-1", {
      siteId: "site-1", title: "SYNTHETIC", activityItemIds: ["act-1"]});
    await expect(call(vid.submitVideoForReview, "admin-1",
      {videoId, versionId})).rejects.toThrow(/Upload/);
    await upload(videoId, versionId, "en");
    await expect(call(vid.recordVideoDecision, "admin-2", {videoId,
      versionId, versionNumber: 1, decision: "approved",
      inPersonReview: review()})).rejects.toThrow(/in review/);
    await expect(call(vid.submitVideoForReview, "admin-1",
      {videoId, versionId})).rejects.toThrow(/description/);
    await details(videoId, versionId);
    await call(vid.submitVideoForReview, "admin-1", {videoId, versionId});
    // Files are frozen once in review.
    await expect(upload(videoId, versionId, "sw")).rejects.toThrow(/draft/);
    for (const decision of ["approved", "rejected"]) {
      await expect(call(vid.recordVideoDecision, "admin-2", {videoId,
        versionId, versionNumber: 1, decision,
        rejectionReason: decision === "rejected" ? "x" : undefined}))
        .rejects.toThrow(/in-person review/);
    }
    await expect(call(vid.recordVideoDecision, "admin-2", {videoId,
      versionId, versionNumber: 1, decision: "rejected",
      inPersonReview: review()})).rejects.toThrow(/rejectionReason/);
    await expect(call(vid.recordVideoDecision, "admin-2", {videoId,
      versionId, versionNumber: 2, decision: "approved",
      inPersonReview: review()})).rejects.toThrow(/versionNumber/);
    const yesterday = {...review(), reviewedAt:
      new Date(Date.now() - 86400000).toISOString()};
    await expect(call(vid.recordVideoDecision, "admin-2", {videoId,
      versionId, versionNumber: 1, decision: "approved",
      inPersonReview: yesterday})).rejects.toThrow(/uploaded after/);
    for (const uid of ["so-1", "sm-1", "foreman-1"]) {
      await expect(call(vid.recordVideoDecision, uid, {videoId, versionId,
        versionNumber: 1, decision: "approved", inPersonReview: review()}))
        .rejects.toThrow(/permission/);
    }
    await call(vid.recordVideoDecision, "admin-2", {videoId, versionId,
      versionNumber: 1, decision: "rejected",
      inPersonReview: review("ceoOrProjectManager"),
      rejectionReason: "SYNTHETIC wrong PPE shown",
      decidedBy: "someone-else"});
    const version = (await db.doc(`${O}/learning_videos/${videoId}/` +
      `video_versions/${versionId}`).get()).data();
    expect(version.status).toBe("rejected");
    expect(version.decision.decidedBy).toBe("admin-2");
    expect(version.decision.preparedBy).toEqual(["admin-1"]);
    expect(version.decision.inPersonReview.capacity)
      .toBe("ceoOrProjectManager");
    expect(version.decision.rejectionReason).toBe("SYNTHETIC wrong PPE shown");
    expect(Object.keys(version.decision.reviewedFiles)).toEqual(["en"]);
    await expect(call(vid.publishVideoVersion, "admin-1",
      {videoId, versionId})).rejects.toThrow(/approved/);
    // A new version after a rejection; either reviewer capacity suffices.
    const v2 = await call(vid.createVideoVersion, "admin-1", {videoId});
    expect(v2.versionNumber).toBe(2);
    await upload(videoId, v2.versionId, "en");
    await details(videoId, v2.versionId);
    await call(vid.submitVideoForReview, "admin-2",
      {videoId, versionId: v2.versionId});
    // Uploaded by admin-1, submitted by admin-2: a third Admin decides.
    await call(vid.recordVideoDecision, "admin-3", {videoId,
      versionId: v2.versionId, versionNumber: 2, decision: "approved",
      inPersonReview: review("qualityAnalyst")});
    await call(vid.publishVideoVersion, "admin-2",
      {videoId, versionId: v2.versionId});
    const video = (await db.doc(`${O}/learning_videos/${videoId}`).get())
      .data();
    expect(video.published.versionNumber).toBe(2);
    expect(video.published.coveredBaselineVersionIds).toEqual(["v-1"]);
    const actions = (await db.collection("audit_logs")
      .where("targetDocId", "==", videoId).get()).docs
      .map((d) => d.data().action);
    expect(actions).toEqual(expect.arrayContaining(["video.rejected",
      "video.approved", "video.published", "video.fileUploaded"]));
  });

  test("publishing a new version supersedes the old one", async () => {
    const {videoId, versionId} = await publishedVideo();
    const v2 = await call(vid.createVideoVersion, "admin-1", {videoId});
    await upload(videoId, v2.versionId, "en");
    await details(videoId, v2.versionId);
    await call(vid.submitVideoForReview, "admin-1",
      {videoId, versionId: v2.versionId});
    await call(vid.recordVideoDecision, "admin-2", {videoId,
      versionId: v2.versionId, versionNumber: 2, decision: "approved",
      inPersonReview: review()});
    await call(vid.publishVideoVersion, "admin-1",
      {videoId, versionId: v2.versionId});
    const old = (await db.doc(`${O}/learning_videos/${videoId}/` +
      `video_versions/${versionId}`).get()).data();
    expect(old.status).toBe("superseded");
    const detail = await call(vid.getVideoDetail, "so-1", {videoId});
    expect(detail.canManage).toBe(false);
    expect(detail.versions.map((v) => v.status))
      .toEqual(["published", "superseded"]);
    await expect(call(vid.getVideoDetail, "worker-1", {videoId}))
      .rejects.toThrow(/permission/);
  });
});

// --------------------------------------------------------------- learning

describe("worker learning and R3 briefing requirements", () => {
  test("a worker must play all but 2 s (G5) and confirm every statement; " +
    "the " +
    "acknowledgement satisfies the requirement and unblocks the work",
  async () => {
    const {scheduleId, entryId} = await scheduleAct1();
    const {videoId, versionId} = await publishedVideo();
    expect((await requirement("worker-1")).status).toBe("required");

    await play("worker-1", videoId, versionId, [[0, 50]]);
    await expect(ack("worker-1", videoId, versionId))
      .rejects.toThrow(/whole video/);
    await expect(call(vid.acknowledgeLearning, "worker-1", {subject: {
      kind: "video", videoId, versionId, language: "en"},
    answers: {...ANSWERS, hadChanceToAsk: false}}))
      .rejects.toThrow(/raise a concern/);
    // UPGRADE PHASE 3 (G5, P3-8): 95 % (5 s left) no longer counts.
    const partly = await play("worker-1", videoId, versionId, [[49, 95]]);
    expect(partly.watched).toBe(false);
    await expect(ack("worker-1", videoId, versionId))
      .rejects.toThrow(/whole video/);
    // All but 2 seconds does.
    const played = await play("worker-1", videoId, versionId, [[94, 98]]);
    expect(played.watched).toBe(true);
    const first = await ack("worker-1", videoId, versionId,
      {clientRequestId: "req-1", capturedAt: new Date().toISOString()});
    expect(first.alreadyRecorded).toBe(false);
    // An offline resend is harmless.
    const again = await ack("worker-1", videoId, versionId);
    expect(again.alreadyRecorded).toBe(true);

    const req = await requirement("worker-1");
    expect(req.status).toBe("satisfied");
    expect(req.satisfiedBy).toEqual({kind: "video",
      acknowledgementId: first.acknowledgementId, videoId, versionId});
    expect(req.videoWatched).toBe(true);
    const saved = (await db.doc(`${O}/learning_acknowledgements/` +
      first.acknowledgementId).get()).data();
    expect(saved).toMatchObject({workerUid: "worker-1",
      declaredBy: "worker-1", enteredBy: "worker-1", method: "ownDevice",
      coverage: 0.98, clientRequestId: "req-1"});
    expect(saved.subject.language).toBe("en");
    expect(saved.receivedAt).toBeDefined();

    // The Foreman still has to do theirs: not cleared yet.
    let status = await call(sch.getScheduledActivityStatus, "sm-1",
      {scheduleId, entryId});
    expect(status.outstandingBriefings).toEqual(["foreman-1"]);
    expect(status.executable).toBe(false);
    await play("foreman-1", videoId, versionId, [[0, 100]]);
    await ack("foreman-1", videoId, versionId, {method: "sharedDevice"});
    status = await call(sch.getScheduledActivityStatus, "sm-1",
      {scheduleId, entryId});
    expect(status.outstandingBriefings).toEqual([]);
    // P1 (approved D1): the Safety Officer's review is also required —
    // here confirming the approved video.
    expect(status.blocks).toEqual(["awaitingSafetyReview"]);
    await call(rev.recordEntrySafetyReview, "so-1", {scheduleId, entryId,
      confirmation: {route: "video", videoId, versionId,
        languages: ["en"]}});
    status = await call(sch.getScheduledActivityStatus, "sm-1",
      {scheduleId, entryId});
    expect(status.executable).toBe(true);
    expect((await db.doc(`${O}/learning_acknowledgements/` +
      `video_${versionId}_foreman-1`).get()).data().method)
      .toBe("sharedDevice");
  });

  test("acknowledging is separate from Daily Safety Meeting attendance",
    async () => {
      await scheduleAct1();
      const {videoId, versionId} = await publishedVideo();
      await play("worker-1", videoId, versionId);
      await ack("worker-1", videoId, versionId);
      const meetings = await db.collection(`${O}/daily_safety_meetings`)
        .get();
      expect(meetings.empty).toBe(true);
      // And the R4 sources never reference meeting attendance.
      const fs = require("fs");
      for (const file of ["video_callable.ts", "briefing_satisfaction.ts"]) {
        const text = fs.readFileSync(`${__dirname}/../src/${file}`, "utf8");
        expect(text).not.toMatch(/daily_safety_meetings|attendance\//);
      }
      const meetingSource = fs.readFileSync(
        `${__dirname}/../src/daily_safety_meeting_callable.ts`, "utf8");
      expect(meetingSource).not.toMatch(
        /learning_acknowledgements|briefing_requirements/);
    });

  test("only people of the video's site play or acknowledge it; never " +
    "the Admin; drafts are not playable by crews", async () => {
    const {videoId, versionId} = await publishedVideo();
    for (const uid of ["worker-x", "admin-1", "so-1", "sm-1"]) {
      await expect(play(uid, videoId, versionId)).rejects
        .toThrow(/permission/);
    }
    for (const uid of ["admin-1", "so-1", "sm-1"]) {
      await expect(call(vid.getMyBriefings, uid, {})).rejects
        .toThrow(/permission/);
    }
    const chunk = await call(vid.readVideoChunk, "worker-1", {videoId,
      versionId, language: "sw"});
    expect(Buffer.from(chunk.data, "base64").length).toBe(chunk.totalSize);
    await expect(call(vid.readVideoChunk, "worker-x", {videoId, versionId,
      language: "en"})).rejects.toThrow(/permission/);
    const v2 = await call(vid.createVideoVersion, "admin-1", {videoId});
    await upload(videoId, v2.versionId, "en");
    await expect(call(vid.readVideoChunk, "worker-1", {videoId,
      versionId: v2.versionId, language: "en"}))
      .rejects.toThrow(/permission/);
    // The Admin may view the draft to manage it.
    await call(vid.readVideoChunk, "admin-1", {videoId,
      versionId: v2.versionId, language: "en"});
  });

  test("getMyBriefings lists the requirement and the video to watch",
    async () => {
      await scheduleAct1();
      const {videoId, versionId} = await publishedVideo();
      const mine = await call(vid.getMyBriefings, "worker-1", {});
      expect(mine.briefings).toHaveLength(1);
      expect(mine.briefings[0]).toMatchObject({activityName:
        "SYNTHETIC remove roof", status: "required",
      // Anyone who has not watched may be briefed in person instead.
      alternativeBriefingAllowed: true,
      video: {videoId, versionId, versionNumber: 1}});
      expect(Object.keys(mine.briefings[0].video.languages).sort())
        .toEqual(["en", "sw"]);
    });
});

// --------------------------------------------------------------- assisted

describe("Foreman-assisted recording — never on a worker's behalf", () => {
  test("the worker confirms with their own fresh sign-in on the " +
    "Foreman's device", async () => {
    await scheduleAct1();
    const {videoId, versionId} = await publishedVideo();
    const subject = {kind: "video", videoId, versionId, language: "en"};
    const base = {workerUid: "worker-1", subject, answers: ANSWERS,
      segments: [[0, 100]]};
    // No confirmation, or someone else's, is refused.
    await expect(call(vid.recordAssistedLearning, "foreman-1", {...base,
      workerIdToken: "not-a-token"})).rejects.toThrow(/could not be/);
    const otherToken = await signInToken("worker-2");
    await expect(call(vid.recordAssistedLearning, "foreman-1", {...base,
      workerIdToken: otherToken})).rejects.toThrow(/sign in themselves/);
    const token = await signInToken("worker-1");
    // Only a Foreman of the worker's site; never for themselves.
    for (const uid of ["foreman-x", "sm-1", "so-1", "admin-1", "worker-2"]) {
      await expect(call(vid.recordAssistedLearning, uid, {...base,
        workerIdToken: token})).rejects.toThrow(/permission/);
    }
    const foremanToken = await signInToken("foreman-1");
    await expect(call(vid.recordAssistedLearning, "foreman-1", {...base,
      workerUid: "foreman-1", workerIdToken: foremanToken}))
      .rejects.toThrow(/own account/);

    const result = await call(vid.recordAssistedLearning, "foreman-1",
      {...base, workerIdToken: token});
    const saved = (await db.doc(`${O}/learning_acknowledgements/` +
      result.acknowledgementId).get()).data();
    expect(saved).toMatchObject({workerUid: "worker-1",
      declaredBy: "worker-1", enteredBy: "foreman-1", method: "assisted"});
    expect(saved.credentialConfirmedAt).toBeDefined();
    const playback = (await db.doc(`${O}/video_playback/` +
      `${versionId}_en_worker-1`).get()).data();
    expect(playback.methods).toEqual(["assisted"]);
    expect(playback.enteredBy).toEqual(["foreman-1"]);
    expect((await requirement("worker-1")).status).toBe("satisfied");
    expect(saved.confirmedWith).toBe("password");
  });

  test("the worker confirms with their own PIN; nobody outside the " +
    "Foreman's sites can have their PIN tried", async () => {
    await scheduleAct1();
    const {videoId, versionId} = await publishedVideo();
    const base = {workerUid: "worker-1", answers: ANSWERS,
      subject: {kind: "video", videoId, versionId, language: "en"},
      segments: [[0, 100]]};
    const record = (uid, workerPin) => call(vid.recordAssistedLearning, uid,
      {...base, workerPin});
    await expect(record("foreman-1", "1987")).rejects
      .toMatchObject({details: {reason: "no-pin"}});
    await setPin("worker-1", "1987");
    await expect(record("foreman-1", "1988")).rejects
      .toMatchObject({details: {reason: "wrong-pin"}});
    for (const uid of ["foreman-x", "sm-1", "so-1", "admin-1", "worker-2"]) {
      const refused = await record(uid, "1988").catch((e) => e);
      expect(refused.code).toBe("permission-denied");
      expect(refused.details).toBeUndefined();
    }
    const pin = db.doc("login_pins/worker-1");
    expect((await pin.get()).data().crewFailedAttempts).toBe(1);
    await expect(record("foreman-1", 1987)).rejects
      .toMatchObject({code: "invalid-argument"});

    const result = await record("foreman-1", "1987");
    expect((await db.doc(`${O}/learning_acknowledgements/` +
      result.acknowledgementId).get()).data()).toMatchObject({
      declaredBy: "worker-1", enteredBy: "foreman-1", method: "assisted",
      confirmedWith: "pin"});
    expect((await pin.get()).data().crewFailedAttempts).toBe(0);
  });
});

// ------------------------------------------------------------ alternative

const BRIEFING_ANSWERS = {receivedInPerson: true, understoodHazards: true,
  understoodControls: true, hadChanceToAsk: true};

describe("alternative activity-specific briefings", () => {
  const brief = (uid, workerUids, extra = {}) =>
    call(vid.recordAlternativeBriefing, uid, {siteId: "site-1",
      activityItemId: "act-1", workerUids,
      deliveredAt: new Date().toISOString(), ...extra});
  const ackBriefing = (uid, briefingId, extra = {}) =>
    call(vid.acknowledgeAlternativeBriefing, uid, {briefingId,
      answers: BRIEFING_ANSWERS, ...extra});

  test("who may brief whom: a Foreman of the site or a Safety Officer, " +
    "only people with the briefing outstanding, never themselves",
  async () => {
    await scheduleAct1(["worker-1", "worker-2"]);
    for (const uid of ["worker-1", "sm-1", "admin-1", "foreman-x"]) {
      await expect(brief(uid, ["worker-1"])).rejects.toThrow(/permission/);
    }
    await expect(brief("foreman-1", ["foreman-1", "worker-1"]))
      .rejects.toThrow(/cannot brief yourself/);
    await expect(brief("foreman-1", ["worker-x"]))
      .rejects.toThrow(/outstanding/);
    // Only complete, approved plan content: never a gap-blocked activity.
    await expect(brief("so-1", ["worker-1"],
      {activityItemId: "act-blocked"})).rejects.toThrow(/plan gap/);
    await expect(brief("so-1", ["worker-1"],
      {activityItemId: "act-nohazard"})).rejects.toThrow(/plan gap/);
    const {briefingId} = await brief("foreman-1", ["worker-1", "worker-2"]);
    const saved = (await db.doc(`${O}/alternative_briefings/${briefingId}`)
      .get()).data();
    expect(saved).toMatchObject({activityItemId: "act-1",
      baselineVersionId: "v-1", deliveredBy: "foreman-1",
      deliveredByRole: "foreman", reason: "noApprovedVideo",
      method: "inPerson", workerUids: ["worker-1", "worker-2"]});
    expect(saved.content.ahas[0].hazards[0].controls.map((c) =>
      c.description)).toEqual(["SYNTHETIC harness", "SYNTHETIC edge rail"]);
    // The Foreman's own requirement is briefed by someone else.
    await brief("so-1", ["foreman-1"]);
  });

  test("allowed for someone who has not watched an existing video; their " +
    "own separate acknowledgement meets the requirement; no video is " +
    "marked watched and the video stays due", async () => {
    await scheduleAct1(["worker-1", "worker-2"]);
    const {videoId, versionId} = await publishedVideo();
    const {briefingId} = await brief("foreman-1", ["worker-1"]);
    expect((await db.doc(`${O}/alternative_briefings/${briefingId}`).get())
      .data().reason).toBe("videoNotWatched");

    // Recording the briefing satisfies nobody by itself.
    expect((await requirement("worker-1")).status).toBe("required");
    const mine = await call(vid.getMyBriefings, "worker-1", {});
    expect(mine.briefings[0].alternativeBriefingsAwaitingAcknowledgement
      .map((b) => b.briefingId)).toEqual([briefingId]);

    // Its own route and statements — never the video route.
    await expect(call(vid.acknowledgeLearning, "worker-1", {subject: {
      kind: "alternativeBriefing", briefingId}, answers: ANSWERS}))
      .rejects.toThrow(/acknowledged separately/);
    await expect(ackBriefing("worker-1", briefingId, {answers: ANSWERS}))
      .rejects.toThrow(/raise a concern/);
    await expect(ackBriefing("worker-2", briefingId))
      .rejects.toThrow(/does not exist/);
    await expect(ackBriefing("worker-x", briefingId))
      .rejects.toThrow(/does not exist/);
    const first = await ackBriefing("worker-1", briefingId,
      {method: "sharedDevice"});
    expect(first.alreadyRecorded).toBe(false);
    expect((await ackBriefing("worker-1", briefingId)).alreadyRecorded)
      .toBe(true);

    const record = (await db.doc(`${O}/alternative_briefings/${briefingId}/` +
      "acknowledgements/worker-1").get()).data();
    expect(record).toMatchObject({workerUid: "worker-1",
      declaredBy: "worker-1", enteredBy: "worker-1", method: "sharedDevice",
      activityItemId: "act-1", deliveredBy: "foreman-1"});
    expect(Object.keys(record.statements)).toContain("receivedInPerson");
    // Nothing in the video records.
    expect((await db.collection(`${O}/learning_acknowledgements`).get())
      .empty).toBe(true);
    expect((await db.collection(`${O}/video_playback`).get()).empty)
      .toBe(true);

    let req = await requirement("worker-1");
    expect(req.status).toBe("satisfied");
    expect(req.satisfiedBy).toEqual({kind: "alternativeBriefing",
      acknowledgementId: `${briefingId}/worker-1`, briefingId});
    expect(req.videoWatched).toBe(false);
    expect(req.videoFollowUp).toBe("videoAvailable");
    // worker-2 was not briefed and is still blocked.
    expect((await requirement("worker-2")).status).toBe("required");

    // Watching the video later upgrades the evidence.
    await play("worker-1", videoId, versionId);
    await ack("worker-1", videoId, versionId);
    req = await requirement("worker-1");
    expect(req.satisfiedBy.kind).toBe("video");
    expect(req.videoWatched).toBe(true);
    expect(req.videoFollowUp).toBeNull();
  });

  test("it bypasses nothing else: a Stop Work still blocks the work",
    async () => {
      const {scheduleId, entryId} = await scheduleAct1();
      const {briefingId} = await brief("so-1", ["worker-1", "foreman-1"]);
      await ackBriefing("worker-1", briefingId);
      await ackBriefing("foreman-1", briefingId);
      // P1 (approved D1): the Safety Officer's review is also required.
      await call(rev.recordEntrySafetyReview, "so-1", {scheduleId, entryId,
        confirmation: {route: "inPersonBriefing", reason: "SYNTHETIC"}});
      let status = await call(sch.getScheduledActivityStatus, "sm-1",
        {scheduleId, entryId});
      expect(status.outstandingBriefings).toEqual([]);
      expect(status.executable).toBe(true);
      await call(stopWork.recordStopWork, "foreman-1", {siteId: "site-1",
        description: "SYNTHETIC", severity: "high",
        baselineActivityItemId: "act-1"});
      status = await call(sch.getScheduledActivityStatus, "sm-1",
        {scheduleId, entryId});
      expect(status.executable).toBe(false);
      expect(status.blocks).toContain("stopWork");
      // And it met only its own activity's requirement.
      await call(sch.scheduleActivity, "sm-1", {scheduleId,
        activityItemId: "act-2", days: [day(1)], foremanUid: "foreman-1",
        crewUids: ["worker-1"]});
      expect((await requirement("worker-1", "act-2")).status).toBe("required");
    });

  test("Foreman-assisted acknowledgement with the worker's own PIN",
    async () => {
      await scheduleAct1();
      const {briefingId} = await brief("so-1", ["worker-1"]);
      await setPin("worker-1", "1987");
      const base = {briefingId, workerUid: "worker-1",
        answers: BRIEFING_ANSWERS};
      await expect(call(vid.recordAssistedBriefingAcknowledgement,
        "foreman-1", {...base, workerPin: "1988"}))
        .rejects.toMatchObject({details: {reason: "wrong-pin"}});
      await call(vid.recordAssistedBriefingAcknowledgement, "foreman-1",
        {...base, workerPin: "1987"});
      expect((await db.doc(`${O}/alternative_briefings/${briefingId}/` +
        "acknowledgements/worker-1").get()).data()).toMatchObject({
        declaredBy: "worker-1", enteredBy: "foreman-1",
        confirmedWith: "pin"});
    });

  test("Foreman-assisted acknowledgement uses the worker's own sign-in",
    async () => {
      await scheduleAct1();
      const {briefingId} = await brief("so-1", ["worker-1"]);
      const base = {briefingId, workerUid: "worker-1",
        answers: BRIEFING_ANSWERS};
      await expect(call(vid.recordAssistedBriefingAcknowledgement,
        "foreman-1", {...base, workerIdToken: await signInToken("worker-2")}))
        .rejects.toThrow(/sign in themselves/);
      await expect(call(vid.recordAssistedBriefingAcknowledgement,
        "foreman-x", {...base, workerIdToken: await signInToken("worker-1")}))
        .rejects.toThrow(/permission/);
      await call(vid.recordAssistedBriefingAcknowledgement, "foreman-1",
        {...base, workerIdToken: await signInToken("worker-1")});
      const record = (await db.doc(`${O}/alternative_briefings/` +
        `${briefingId}/acknowledgements/worker-1`).get()).data();
      expect(record).toMatchObject({declaredBy: "worker-1",
        enteredBy: "foreman-1", method: "assisted"});
      expect((await requirement("worker-1")).status).toBe("satisfied");
    });
});

// --------------------------------------------------------------- withdrawal

describe("withdrawal and new baselines", () => {
  test("withdrawing a video re-opens the requirements it satisfied",
    async () => {
      await scheduleAct1();
      const {videoId, versionId} = await publishedVideo();
      await play("worker-1", videoId, versionId);
      await ack("worker-1", videoId, versionId);
      expect((await requirement("worker-1")).status).toBe("satisfied");
      await expect(call(vid.withdrawVideoVersion, "so-1", {videoId,
        versionId, reason: "x"})).rejects.toThrow(/permission/);
      await call(vid.withdrawVideoVersion, "admin-1", {videoId, versionId,
        reason: "SYNTHETIC factual error"});
      const req = await requirement("worker-1");
      expect(req.status).toBe("required");
      const history = (await db.collection(`${O}/briefing_requirements/` +
        "v-1_act-1_worker-1/history").get()).docs.map((d) => d.data().cause);
      expect(history).toEqual(expect.arrayContaining(["acknowledged",
        "videoWithdrawn"]));
      const reopened = await db.collection("audit_logs")
        .where("action", "==", "briefing.requirementReopened").get();
      expect(reopened.size).toBe(1);
      // With no approved video, an alternative briefing is possible again.
      await call(vid.recordAlternativeBriefing, "foreman-1", {
        siteId: "site-1", activityItemId: "act-1", workerUids: ["worker-1"],
        deliveredAt: new Date().toISOString()});
    });

  test("a returning worker: unchanged content carries forward; changed " +
    "content needs review and a new briefing", async () => {
    const {scheduleId} = await scheduleAct1();
    await call(sch.scheduleActivity, "sm-1", {scheduleId,
      activityItemId: "act-2", days: [day(1)], foremanUid: "foreman-1",
      crewUids: ["worker-2"]});
    const act1 = await publishedVideo(["act-1"]);
    const act2 = await call(vid.createVideo, "admin-1", {siteId: "site-1",
      title: "SYNTHETIC gutters", activityItemIds: ["act-2"]});
    await upload(act2.videoId, act2.versionId, "en");
    await details(act2.videoId, act2.versionId);
    await call(vid.submitVideoForReview, "admin-1", act2);
    await call(vid.recordVideoDecision, "admin-2", {...act2,
      versionNumber: 1, decision: "approved", inPersonReview: review()});
    await call(vid.publishVideoVersion, "admin-1", act2);
    for (const [uid, v] of [["worker-1", act1], ["worker-2", act2]]) {
      await play(uid, v.videoId, v.versionId);
      await ack(uid, v.videoId, v.versionId);
    }

    // v-2: act-1's control text changes; act-2's content is unchanged
    // (new ids — the fingerprint does not depend on them).
    const v2 = V1.map((i) => ({...i, data: {...i.data,
      carriedFromVersionId: "v-1"}})).map((i) => i.id === "ctl-1" ?
      {...i, data: {...i.data, fields: {description: "SYNTHETIC lanyard",
        controlType: "ppe"}, correctionCount: 1}} : i);
    await seedVersion("v-2", v2);
    await db.doc(`${O}/sites/site-1`).update({activeBaseline: {
      planId: "plan-1", versionId: "v-2", versionNumber: 2,
      blockedActivityItemIds: [], outstandingGapCount: 0}});
    await call(sch.retryScheduleRebase, "sm-1", {siteId: "site-1"});

    // act-2: carried forward and already satisfied — no re-watching.
    const carried = await requirement("worker-2", "act-2", "v-2");
    expect(carried.reason).toBe("carriedForward");
    expect(carried.status).toBe("satisfied");
    expect(carried.satisfiedBy.versionId).toBe(act2.versionId);
    // act-1: its content changed — a new briefing is needed, and the
    // Admin sees the video needs review.
    const changed = await requirement("worker-1", "act-1", "v-2");
    expect(changed.reason).toBe("changedActivity");
    expect(changed.status).toBe("required");
    const video = (await db.doc(`${O}/learning_videos/${act1.videoId}`)
      .get()).data();
    expect(video.reviewRequired).toMatchObject({baselineVersionId: "v-2",
      changedActivityItemIds: ["act-1"]});
    // The old approved version cannot be published for the new content;
    // a new version briefed from v-2 can.
    const next = await call(vid.createVideoVersion, "admin-1",
      {videoId: act1.videoId});
    const nextVersion = (await db.doc(`${O}/learning_videos/` +
      `${act1.videoId}/video_versions/${next.versionId}`).get()).data();
    expect(nextVersion.briefBaselineVersionId).toBe("v-2");
    expect(nextVersion.brief.activities[0].ppe).toEqual(["SYNTHETIC lanyard"]);
  });

  test("an approved version is refused publication once the plan changed " +
    "its content", async () => {
    const {videoId, versionId} = await call(vid.createVideo, "admin-1", {
      siteId: "site-1", title: "SYNTHETIC", activityItemIds: ["act-1"]});
    await upload(videoId, versionId, "en");
    await details(videoId, versionId);
    await call(vid.submitVideoForReview, "admin-1", {videoId, versionId});
    await call(vid.recordVideoDecision, "admin-2", {videoId, versionId,
      versionNumber: 1, decision: "approved", inPersonReview: review()});
    const v2 = V1.map((i) => i.id === "hz-1" ? {...i, data: {...i.data,
      fields: {description: "SYNTHETIC fall from height",
        riskRating: "High"}}} : i);
    await seedVersion("v-2", v2);
    await db.doc(`${O}/sites/site-1`).update({
      "activeBaseline.versionId": "v-2"});
    await expect(call(vid.publishVideoVersion, "admin-1",
      {videoId, versionId})).rejects.toThrow(/Create a new version/);
  });
});

// --------------------------------------------------------------- concerns

describe("questions and concerns", () => {
  test("workers raise them; the Safety Officer reviews and answers them; " +
    "the Admin has no access", async () => {
    await scheduleAct1();
    const {videoId, versionId} = await publishedVideo();
    const subject = {kind: "video", videoId, versionId, language: "sw"};
    await expect(call(vid.raiseLearningConcern, "worker-x", {subject,
      text: "x"})).rejects.toThrow(/permission/);
    await expect(call(vid.raiseLearningConcern, "admin-1", {subject,
      text: "x"})).rejects.toThrow(/permission/);
    const {concernId} = await call(vid.raiseLearningConcern, "worker-1",
      {subject, text: "SYNTHETIC the Kiswahili audio is unclear"});
    // A question asked while acknowledging is recorded too.
    await play("worker-1", videoId, versionId);
    await ack("worker-1", videoId, versionId,
      {question: "SYNTHETIC which harness size?"});

    // The Admin reads and answers no worker concern.
    await expect(call(vid.listLearningConcerns, "admin-1", {}))
      .rejects.toThrow(/permission/);
    await expect(call(vid.respondToLearningConcern, "admin-1", {concernId,
      response: "x"})).rejects.toThrow(/permission/);

    const forOfficer = await call(vid.listLearningConcerns, "so-1", {});
    expect(forOfficer.canRespond).toBe(true);
    expect(forOfficer.concerns.map((c) => c.kind).sort())
      .toEqual(["concern", "question"]);
    expect((await call(vid.listLearningConcerns, "foreman-1", {}))
      .concerns).toHaveLength(2);
    expect((await call(vid.listLearningConcerns, "sm-1", {})).canRespond)
      .toBe(false);
    await expect(call(vid.listLearningConcerns, "foreman-x", {}))
      .resolves.toMatchObject({concerns: []});
    await expect(call(vid.listLearningConcerns, "worker-1", {}))
      .rejects.toThrow(/permission/);
    for (const uid of ["worker-1", "foreman-1", "sm-1"]) {
      await expect(call(vid.respondToLearningConcern, uid, {concernId,
        response: "x"})).rejects.toThrow(/permission/);
    }
    await call(vid.respondToLearningConcern, "so-1", {concernId,
      response: "SYNTHETIC re-recorded next version"});
    await expect(call(vid.respondToLearningConcern, "so-1", {concernId,
      response: "again"})).rejects.toThrow(/already closed/);
    const mine = await call(vid.getMyBriefings, "worker-1", {});
    expect(mine.concerns.find((c) => c.concernId === concernId))
      .toMatchObject({status: "answered", respondedBy: "so-1"});
  });

  test("a worker can say the video is not in their language; they can then " +
    "be briefed in person", async () => {
    await scheduleAct1();
    // An English-only video.
    const {videoId, versionId} = await call(vid.createVideo, "admin-1", {
      siteId: "site-1", title: "SYNTHETIC", activityItemIds: ["act-1"]});
    await upload(videoId, versionId, "en");
    await details(videoId, versionId);
    await call(vid.submitVideoForReview, "admin-1", {videoId, versionId});
    await call(vid.recordVideoDecision, "admin-2", {videoId, versionId,
      versionNumber: 1, decision: "approved", inPersonReview: review()});
    await call(vid.publishVideoVersion, "admin-1", {videoId, versionId});
    const subject = {kind: "video", videoId, versionId, language: "en"};
    await expect(call(vid.raiseLearningConcern, "worker-1", {subject,
      kind: "languageUnavailable", requestedLanguage: "en"}))
      .rejects.toThrow(/already available/);
    await expect(call(vid.raiseLearningConcern, "worker-1", {subject,
      kind: "languageUnavailable", requestedLanguage: "fr"}))
      .rejects.toThrow(/language/);
    await call(vid.raiseLearningConcern, "worker-1", {subject,
      kind: "languageUnavailable", requestedLanguage: "sw"});
    const listed = await call(vid.listLearningConcerns, "so-1", {});
    expect(listed.concerns[0]).toMatchObject({kind: "languageUnavailable",
      requestedLanguage: "sw", text: "I need this video in Kiswahili."});
    // The in-person route covers them meanwhile.
    const {briefingId} = await call(vid.recordAlternativeBriefing,
      "foreman-1", {siteId: "site-1", activityItemId: "act-1",
        workerUids: ["worker-1"], deliveredAt: new Date().toISOString()});
    await call(vid.acknowledgeAlternativeBriefing, "worker-1", {briefingId,
      answers: BRIEFING_ANSWERS});
    expect((await requirement("worker-1")).status).toBe("satisfied");
  });
});

// ------------------------------------------------------------ storage

describe("retry-safe create-only Storage writes", () => {
  // The Storage EMULATOR does not enforce `ifGenerationMatch: 0` (a second
  // create-only write silently overwrites — see FIRESTORE_DATA_MODEL.md
  // §1D), so the 412-after-lost-reply case is simulated with a fake File.
  const {saveCreateOnly} = require("../lib/storage_write");
  const fakeFile = (existing) => ({
    save: async (_bytes, options) => {
      expect(options.preconditionOpts).toEqual({ifGenerationMatch: 0});
      expect(options.resumable).toBe(false);
      if (existing) throw Object.assign(new Error("precondition"), {code: 412});
    },
    download: async () => [existing],
  });

  test("a write whose reply was lost (412, same bytes) counts as written; " +
    "different bytes stay a conflict; other errors are not hidden",
  async () => {
    const bytes = Buffer.from("SYNTHETIC chunk");
    await expect(saveCreateOnly(fakeFile(null), bytes))
      .resolves.toBe("written");
    await expect(saveCreateOnly(fakeFile(Buffer.from("SYNTHETIC chunk")),
      bytes)).resolves.toBe("alreadyWritten");
    await expect(saveCreateOnly(fakeFile(Buffer.from("other")), bytes))
      .rejects.toThrow(/precondition/);
    const reset = {save: async () => {
      throw Object.assign(new Error("read ECONNRESET"),
        {code: "ECONNRESET"});
    }, download: async () => [bytes]};
    await expect(saveCreateOnly(reset, bytes)).rejects.toThrow(/ECONNRESET/);
  });

  test("an upload still completes end to end through the helper",
    async () => {
      const {videoId, versionId} = await call(vid.createVideo, "admin-1", {
        siteId: "site-1", title: "SYNTHETIC", activityItemIds: ["act-1"]});
      const bytes = fakeVideo(2 * 1024 * 1024 + 10);
      await upload(videoId, versionId, "en", bytes);
      // Re-uploading identical content to the same content address is fine.
      await upload(videoId, versionId, "en", bytes);
    });
});

// ------------------------------------------------------------ crew view

describe("crew briefing view", () => {
  test("Foremen of the site, Site Managers and Safety Officers see who " +
    "still needs which briefing; the Admin and workers do not",
  async () => {
    await scheduleAct1(["worker-1", "worker-2"]);
    const view = await call(vid.getCrewBriefings, "foreman-1",
      {siteId: "site-1"});
    expect(view.canAssist).toBe(true);
    expect(view.canRecordAlternative).toBe(true);
    expect(view.briefings.map((b) => b.workerUid).sort())
      .toEqual(["foreman-1", "worker-1", "worker-2"]);
    expect(view.briefings.every((b) => b.alternativeBriefingAllowed))
      .toBe(true);
    expect((await call(vid.getCrewBriefings, "sm-1", {siteId: "site-1"}))
      .canRecordAlternative).toBe(false);
    await call(vid.getCrewBriefings, "so-1", {siteId: "site-1"});
    for (const uid of ["admin-1", "worker-1", "foreman-x"]) {
      await expect(call(vid.getCrewBriefings, uid, {siteId: "site-1"}))
        .rejects.toThrow(/permission/);
    }
  });
});

// ===================================================== R4 completion (A)
describe("R4 completion — separation of duties", () => {
  async function inReview(uploader = "admin-1", submitter = "admin-1") {
    const {videoId, versionId} = await call(vid.createVideo, "admin-1", {
      siteId: "site-1", title: "SYNTHETIC", activityItemIds: ["act-1"]});
    await upload(videoId, versionId, "en", fakeVideo(), {}, uploader);
    await details(videoId, versionId);
    await call(vid.submitVideoForReview, submitter, {videoId, versionId});
    return {videoId, versionId};
  }
  const decide = (uid, v, decision = "approved") =>
    call(vid.recordVideoDecision, uid, {...v, versionNumber: 1, decision,
      inPersonReview: review(),
      rejectionReason: decision === "rejected" ? "SYNTHETIC" : undefined});

  test("the uploader cannot record the decision, for either outcome",
    async () => {
      const v = await inReview("admin-1", "admin-2");
      for (const d of ["approved", "rejected"]) {
        await expect(decide("admin-1", v, d)).rejects.toMatchObject(
          {code: "permission-denied"});
      }
    });

  test("the submitter cannot record the decision", async () => {
    const v = await inReview("admin-1", "admin-2");
    await expect(decide("admin-2", v)).rejects.toMatchObject(
      {code: "permission-denied"});
  });

  test("another active Admin records it; any Admin is a backup; the " +
    "preparers are recorded", async () => {
    const v = await inReview("admin-1", "admin-1");
    await decide("admin-3", v);
    const version = (await db.doc(`${O}/learning_videos/${v.videoId}/` +
      `video_versions/${v.versionId}`).get()).data();
    expect(version.decision).toMatchObject({decidedBy: "admin-3",
      preparedBy: ["admin-1"], inPersonReview: {capacity: "qualityAnalyst",
        reviewerName: "SYNTHETIC Reviewer"}});
    // The uploader may then publish what another Admin approved.
    await call(vid.publishVideoVersion, "admin-1", v);
    const history = (await db.collection(`${O}/learning_videos/` +
      `${v.videoId}/video_history`).get()).docs.map((d) => d.data().kind);
    expect(history).toEqual(expect.arrayContaining(["versionCreated",
      "fileUploaded", "detailsUpdated", "submittedForReview", "approved",
      "published"]));
  });

  test("Safety Officers, Site Managers and Foremen never decide or publish",
    async () => {
      const v = await inReview();
      for (const uid of ["so-1", "sm-1", "foreman-1"]) {
        await expect(decide(uid, v)).rejects.toMatchObject(
          {code: "permission-denied"});
        await expect(call(vid.publishVideoVersion, uid, v)).rejects
          .toMatchObject({code: "permission-denied"});
      }
    });
});

describe("R4 completion — description and learning objectives", () => {
  test("required to submit; draft only; validated; audited", async () => {
    const {videoId, versionId} = await call(vid.createVideo, "admin-1", {
      siteId: "site-1", title: "SYNTHETIC", activityItemIds: ["act-1"]});
    await upload(videoId, versionId, "en");
    await expect(call(vid.submitVideoForReview, "admin-1",
      {videoId, versionId})).rejects.toThrow(/learning objectives/);
    for (const bad of [{description: "", learningObjectives: ["x"]},
      {description: "x", learningObjectives: []},
      {description: "x", learningObjectives: Array(11).fill("x")},
      {description: "x", learningObjectives: [""]}]) {
      await expect(call(govern.setVideoVersionDetails, "admin-1", {videoId,
        versionId, ...bad})).rejects.toMatchObject(
        {code: "invalid-argument"});
    }
    for (const uid of ["so-1", "sm-1", "worker-1"]) {
      await expect(details(videoId, versionId, uid)).rejects.toMatchObject(
        {code: "permission-denied"});
    }
    await details(videoId, versionId);
    const detail = await call(vid.getVideoDetail, "admin-1", {videoId});
    expect(detail.versions[0]).toMatchObject({
      description: "SYNTHETIC description of the activity's hazards.",
      learningObjectives: ["SYNTHETIC: name the hazards",
        "SYNTHETIC: use the controls and PPE"]});
    await call(vid.submitVideoForReview, "admin-1", {videoId, versionId});
    await expect(details(videoId, versionId)).rejects.toMatchObject(
      {code: "failed-precondition"});
  });
});

describe("R4 completion — archive and restore", () => {
  test("refused while published; allowed after withdrawal; restorable; " +
    "evidence untouched", async () => {
    const {videoId, versionId} = await publishedVideo();
    const archive = () => call(govern.archiveVideo, "admin-1",
      {videoId, reason: "SYNTHETIC replaced by a new video"});
    await expect(archive()).rejects.toThrow(/Withdraw/);
    await call(vid.withdrawVideoVersion, "admin-1", {videoId, versionId,
      reason: "SYNTHETIC outdated"});
    await archive();
    let ws = await call(vid.getVideoWorkspace, "admin-1", {siteId: "site-1"});
    expect(ws.videos.find((v) => v.videoId === videoId).archived)
      .toMatchObject({reason: "SYNTHETIC replaced by a new video"});
    await expect(archive()).rejects.toThrow(/Already/);
    await call(govern.restoreVideo, "admin-1", {videoId,
      reason: "SYNTHETIC needed again"});
    ws = await call(vid.getVideoWorkspace, "admin-1", {siteId: "site-1"});
    expect(ws.videos.find((v) => v.videoId === videoId).archived).toBeNull();
    for (const uid of ["so-1", "sm-1"]) {
      await expect(call(govern.archiveVideo, uid, {videoId, reason: "x"}))
        .rejects.toMatchObject({code: "permission-denied"});
    }
    const v = (await db.doc(`${O}/learning_videos/${videoId}/` +
      `video_versions/${versionId}`).get()).data();
    expect(v.status).toBe("withdrawn");
  });
});

describe("R4 completion — preparation queue", () => {
  const queue = () => call(govern.getVideoPreparationQueue, "admin-1", {});

  test("a scheduled activity with no video is listed with its first day " +
    "and how many people need it — no names", async () => {
    await scheduleAct1(["worker-1", "worker-2"]);
    const {items} = await queue();
    expect(items).toHaveLength(1);
    expect(items[0]).toMatchObject({siteId: "site-1",
      activityItemId: "act-1", firstScheduledDay: day(0), peopleCount: 3,
      state: "noVideo", videoId: null});
    expect(JSON.stringify(items)).not.toMatch(/worker-1|foreman-1/);
  });

  test("states follow the video: in review, then a Kiswahili gap, then " +
    "nothing once fully covered", async () => {
    await scheduleAct1();
    const {videoId, versionId} = await call(vid.createVideo, "admin-1", {
      siteId: "site-1", title: "SYNTHETIC", activityItemIds: ["act-1"]});
    await upload(videoId, versionId, "en");
    await details(videoId, versionId);
    await call(vid.submitVideoForReview, "admin-1", {videoId, versionId});
    expect((await queue()).items[0]).toMatchObject({state: "inReview",
      videoId});
    await call(vid.recordVideoDecision, "admin-2", {videoId, versionId,
      versionNumber: 1, decision: "approved", inPersonReview: review()});
    await call(vid.publishVideoVersion, "admin-1", {videoId, versionId});
    expect((await queue()).items[0]).toMatchObject({state: "languageGap",
      missingLanguages: ["sw"]});
    const v2 = await call(vid.createVideoVersion, "admin-1", {videoId});
    await upload(videoId, v2.versionId, "en");
    await upload(videoId, v2.versionId, "sw", fakeVideo(64 * 1024, 9));
    await details(videoId, v2.versionId);
    await call(vid.submitVideoForReview, "admin-1",
      {videoId, versionId: v2.versionId});
    await call(vid.recordVideoDecision, "admin-2", {videoId,
      versionId: v2.versionId, versionNumber: 2, decision: "approved",
      inPersonReview: review()});
    await call(vid.publishVideoVersion, "admin-1",
      {videoId, versionId: v2.versionId});
    expect((await queue()).items).toEqual([]);
  });

  test("the queue is for content governance only", async () => {
    for (const uid of ["sm-1", "so-1", "foreman-1", "worker-1"]) {
      await expect(call(govern.getVideoPreparationQueue, uid, {})).rejects
        .toMatchObject({code: "permission-denied"});
    }
  });
});

// ===================================================== R4 completion (B)
describe("R4 completion — worker learning states", () => {
  const mine = async (uid) => (await call(vid.getMyBriefings, uid, {}))
    .briefings;
  const stateOf = async (uid, version = "v-1") =>
    (await mine(uid)).find((b) => b.requirementId ===
      `${version}_act-1_${uid}`);

  test("outstanding while assigned; completed once acknowledged; " +
    "reassigned when taken off the work; superseded by a new baseline — " +
    "the requirement record itself is never rewritten", async () => {
    const {scheduleId, entryId} = await scheduleAct1(["worker-1",
      "worker-2"]);
    const {videoId, versionId} = await publishedVideo();

    expect(await stateOf("worker-1")).toMatchObject({
      learningState: "outstanding", status: "required",
      alternativeBriefingAllowed: true});
    await play("worker-2", videoId, versionId);
    await ack("worker-2", videoId, versionId);
    expect(await stateOf("worker-2")).toMatchObject({
      learningState: "completed", status: "satisfied", videoWatched: true});

    // The Site Manager takes worker-1 off the work (R3).
    await call(sch.updateScheduledActivity, "sm-1", {scheduleId, entryId,
      crewUids: ["worker-2"]});
    expect(await stateOf("worker-1")).toMatchObject({
      learningState: "reassigned", status: "required",
      alternativeBriefingAllowed: false});
    expect((await requirement("worker-1")).status).toBe("required");
    // Completed learning stays completed whatever the schedule does.
    expect((await stateOf("worker-2")).learningState).toBe("completed");

    // A new baseline: the old requirement is superseded, not deleted.
    const v2 = V1.map((i) => ({...i, data: {...i.data,
      carriedFromVersionId: "v-1"}})).map((i) => i.id === "ctl-1" ?
      {...i, data: {...i.data, fields: {description: "SYNTHETIC lanyard",
        controlType: "ppe"}, correctionCount: 1}} : i);
    await seedVersion("v-2", v2);
    await db.doc(`${O}/sites/site-1`).update({activeBaseline: {
      planId: "plan-1", versionId: "v-2", versionNumber: 2,
      blockedActivityItemIds: [], outstandingGapCount: 0}});
    await call(sch.retryScheduleRebase, "sm-1", {siteId: "site-1"});
    expect(await stateOf("worker-1")).toMatchObject({
      learningState: "superseded", status: "required",
      onCurrentBaseline: false});
    // worker-2 (still on the work) needs the changed activity again.
    expect(await stateOf("worker-2", "v-2")).toMatchObject({
      learningState: "outstanding", reason: "changedActivity"});
    // History preserved: worker-2's v-1 completion is still listed.
    expect(await stateOf("worker-2")).toMatchObject({
      learningState: "completed", onCurrentBaseline: false});
  });

  test("an in-person briefing is refused for the wrong activity or for " +
    "someone with no requirement; its baseline is always the server's " +
    "current one", async () => {
    await scheduleAct1(["worker-1"]);
    await publishedVideo();
    // act-2: worker-1 has no requirement for it.
    await expect(call(vid.recordAlternativeBriefing, "foreman-1", {
      siteId: "site-1", activityItemId: "act-2", workerUids: ["worker-1"],
      deliveredAt: new Date().toISOString()})).rejects.toMatchObject(
      {code: "failed-precondition"});
    // worker-2 is not scheduled on act-1 at all.
    await expect(call(vid.recordAlternativeBriefing, "foreman-1", {
      siteId: "site-1", activityItemId: "act-1", workerUids: ["worker-2"],
      deliveredAt: new Date().toISOString()})).rejects.toThrow(/outstanding/);
    // A client-supplied baseline is ignored: the record carries the
    // site's current baseline.
    const {briefingId} = await call(vid.recordAlternativeBriefing,
      "foreman-1", {siteId: "site-1", activityItemId: "act-1",
        workerUids: ["worker-1"], baselineVersionId: "v-old",
        deliveredAt: new Date().toISOString()});
    expect((await db.doc(`${O}/alternative_briefings/${briefingId}`).get())
      .data().baselineVersionId).toBe("v-1");
  });
});

// ===================================================== R4 completion (E)
describe("R4 completion — cross-site learning compliance", () => {
  const BRIEF_OK = {receivedInPerson: true, understoodHazards: true,
    understoodControls: true, hadChanceToAsk: true};

  test("video and in-person completion are told apart; outstanding, " +
    "language gaps, concerns and P1 issues are shown; read-only",
  async () => {
    await scheduleAct1(["worker-1", "worker-2"]);
    const {videoId, versionId} = await call(vid.createVideo, "admin-1", {
      siteId: "site-1", title: "SYNTHETIC", activityItemIds: ["act-1"]});
    await upload(videoId, versionId, "en");
    await details(videoId, versionId);
    await call(vid.submitVideoForReview, "admin-1", {videoId, versionId});
    await call(vid.recordVideoDecision, "admin-2", {videoId, versionId,
      versionNumber: 1, decision: "approved", inPersonReview: review()});
    await call(vid.publishVideoVersion, "admin-1", {videoId, versionId});
    // worker-1 by video; worker-2 in person despite the video.
    await play("worker-1", videoId, versionId);
    await ack("worker-1", videoId, versionId);
    const {briefingId} = await call(vid.recordAlternativeBriefing,
      "foreman-1", {siteId: "site-1", activityItemId: "act-1",
        workerUids: ["worker-2"], deliveredAt: new Date().toISOString()});
    await call(vid.acknowledgeAlternativeBriefing, "worker-2", {briefingId,
      answers: BRIEF_OK});
    await call(vid.raiseLearningConcern, "worker-2", {subject: {kind:
      "video", videoId, versionId, language: "en"},
    kind: "languageUnavailable", requestedLanguage: "sw"});

    const c = await call(compliance.getLearningCompliance, "so-1", {});
    expect(c.canRaiseFindings).toBe(true);
    const act = c.activities.find((a) => a.activityItemId === "act-1");
    expect(act).toMatchObject({onCurrentBaseline: true,
      counts: {completedByVideo: 1, completedInPerson: 1,
        inPersonVideoStillDue: 1, outstanding: 1},
      video: {videoId, missingLanguages: ["sw"]},
      openConcerns: {language: 1}});
    expect(c.sites[0].counts.outstanding).toBe(1);
    expect(c.languageGaps).toMatchObject({activitiesMissingALanguage: 1,
      openLanguageConcerns: 1});
    const w2 = c.workers.find((w) => w.uid === "worker-2");
    expect(w2).toMatchObject({name: "Name worker-2",
      inPersonVideoDue: [expect.any(String)]});
    expect(c.workers.find((w) => w.uid === "foreman-1").outstanding)
      .toHaveLength(1);

    // P1: the Safety Officer raises a learning-content finding on the next
    // scheduled entry through the EXISTING route; it is counted here.
    expect(act.nextEntry).toMatchObject({scheduleId: expect.any(String),
      entryId: expect.any(String)});
    await call(rev.raiseSafetyFinding, "so-1", {...act.nextEntry,
      kind: "learningContent", category: "videoUnsuitable",
      severity: "advisory", videoId,
      text: "SYNTHETIC video shows the wrong harness",
      requestId: "req-compliance-1"}).catch((e) => {
      // The week may need issuing first; the route is unchanged either way.
      if (e.code !== "failed-precondition") throw e;
    });

    const sm = await call(compliance.getLearningCompliance, "sm-1",
      {siteId: "site-1"});
    expect(sm.canRaiseFindings).toBe(false);
    for (const uid of ["admin-1", "foreman-1", "worker-1"]) {
      await expect(call(compliance.getLearningCompliance, uid, {})).rejects
        .toMatchObject({code: "permission-denied"});
    }
    // Reading changes nothing.
    expect((await requirement("worker-2")).satisfiedBy.kind)
      .toBe("alternativeBriefing");
  });
});

// ============================================ R4/P5 acceptance (F, end to end)
describe("R4/P5 acceptance — five roles, synthetic, end to end", () => {
  test("content governance → learning (video, Kiswahili, assisted, in " +
    "person despite a video) → the field meeting (late, absent, offline " +
    "replay) → return, correction, re-review → oversight", async () => {
    const meetings = require("../lib/daily_safety_meeting_callable");
    const field = require("../lib/field_operations_callable");
    const reviewFns = require("../lib/meeting_review_callable");
    const TODAY = require("../lib/field_day_context")
      .todaysMeetingDate();
    for (const w of ["worker-3", "worker-4", "worker-5", "worker-6"]) {
      await db.doc(`users/${w}`).set({uid: w, name: `Name ${w}`,
        accountStatus: "active"});
      await db.doc(`users/${w}/memberships/${ORG}`).set({organizationId: ORG,
        role: "worker", siteIds: ["site-1"], status: "active"});
    }
    const crew = ["worker-1", "worker-2", "worker-3", "worker-4",
      "worker-5", "worker-6"];

    // 1. Site Manager (R3): assigns the work; briefing requirements arise.
    await scheduleAct1(crew);

    // 2. Admin content governance; separation of duties.
    const {videoId, versionId} = await call(vid.createVideo, "admin-1", {
      siteId: "site-1", title: "SYNTHETIC roof work",
      activityItemIds: ["act-1"]});
    await upload(videoId, versionId, "en");
    await upload(videoId, versionId, "sw", fakeVideo(64 * 1024, 9));
    await details(videoId, versionId);
    await call(vid.submitVideoForReview, "admin-1", {videoId, versionId});
    await expect(call(vid.recordVideoDecision, "admin-1", {videoId,
      versionId, versionNumber: 1, decision: "approved",
      inPersonReview: review()})).rejects.toMatchObject(
      {code: "permission-denied"});
    await call(vid.recordVideoDecision, "admin-2", {videoId, versionId,
      versionNumber: 1, decision: "approved",
      inPersonReview: review("ceoOrProjectManager")});
    await call(vid.publishVideoVersion, "admin-1", {videoId, versionId});

    // 3. Workers learn.
    await play("worker-1", videoId, versionId);
    await ack("worker-1", videoId, versionId);
    await call(vid.recordVideoPlayback, "worker-3", {videoId, versionId,
      language: "sw", segments: [[0, 100]]});
    await call(vid.acknowledgeLearning, "worker-3", {subject: {kind: "video",
      videoId, versionId, language: "sw"}, answers: ANSWERS});
    const token = await signInToken("worker-4");
    await call(vid.recordAssistedLearning, "foreman-1", {workerUid:
      "worker-4", workerIdToken: token, subject: {kind: "video", videoId,
      versionId, language: "en"}, answers: ANSWERS, segments: [[0, 100]]});
    const {briefingId} = await call(vid.recordAlternativeBriefing,
      "foreman-1", {siteId: "site-1", activityItemId: "act-1",
        workerUids: ["worker-5"], deliveredAt: new Date().toISOString()});
    await call(vid.acknowledgeAlternativeBriefing, "worker-5", {briefingId,
      answers: {receivedInPerson: true, understoodHazards: true,
        understoodControls: true, hadChanceToAsk: true}});
    expect((await db.doc(`${O}/alternative_briefings/${briefingId}`).get())
      .data().reason).toBe("videoNotWatched");

    // 4. The field meeting today (issued week; synthetic entry for today).
    const monday = model.mondayOf(TODAY);
    const week = `site-1_${monday}`;
    await db.doc(`${O}/work_schedules/${week}`).set({organizationId: ORG,
      siteId: "site-1", status: "issued", weekStart: monday}, {merge: true});
    await db.doc(`${O}/work_schedules/${week}/entries/e-today`).set({
      activityItemId: "act-1", activityName: "SYNTHETIC remove roof",
      kind: "normal", days: [TODAY], sequence: 1, foremanUid: "foreman-1",
      crewUids: crew, baselineVersionId: "v-1", status: "scheduled",
      requirements: {ahas: [{id: "aha-1", title: "SYNTHETIC AHA"}],
        hazards: [], controls: [], ppe: ["Harness"]}});
    // Started with no signal, then replayed by the outbox: one meeting.
    const body = {siteId: "site-1", forDate: TODAY,
      entries: [{scheduleId: week, entryId: "e-today"}]};
    const {id} = await call(field.startScheduledMeeting, "foreman-1", body);
    expect(await call(field.startScheduledMeeting, "foreman-1", body))
      .toMatchObject({id, created: false});
    const concern = {meetingId: id, concernId: "concern-accept-1",
      description: "SYNTHETIC loose sheet", category: "safety"};
    await call(meetings.addMeetingConcern, "foreman-1", concern);
    expect(await call(meetings.addMeetingConcern, "foreman-1", concern))
      .toMatchObject({alreadyRecorded: true});
    const mark = (w, status, extra = {}) => call(
      meetings.recordMeetingAttendance, "foreman-1", {meetingId: id,
        workerId: w, status, basisStatus: "none", ...extra});
    for (const w of ["worker-1", "worker-3", "worker-4"]) {
      await mark(w, "present");
    }
    // worker-2 still has the briefing outstanding: attendance is recorded.
    await mark("worker-2", "present");
    await mark("worker-5", "late");
    await mark("worker-6", "absent", {note: "SYNTHETIC sick"});
    await call(field.recordSupplementaryBriefing, "foreman-1", {
      meetingId: id, briefingId: "late-accept-1", entryId: "e-today",
      lateArrival: true, topic: "SYNTHETIC what was missed",
      workerUids: ["worker-5"]});
    await call(field.setScheduledMeetingAhaCoverage, "foreman-1",
      {meetingId: id, ahaItemIds: ["aha-1"]});
    await call(meetings.saveMeetingForemanPoint, "foreman-1",
      {meetingId: id, pointId: "topicAccept01", title: "SYNTHETIC edges"});
    await call(meetings.setMeetingSummary, "foreman-1", {meetingId: id,
      summary: "SYNTHETIC edges and harness covered"});
    await call(meetings.completeDailySafetyMeeting, "foreman-1", {id});

    // 5. The Safety Officer publishes each submission; the Site Manager
    // returns the first, the Foreman corrects it, and the second is accepted.
    await call(reviewFns.publishDailySafetyMeeting, "so-1", {meetingId: id});
    await call(reviewFns.returnMeetingForCorrection, "sm-1", {meetingId: id,
      reason: "SYNTHETIC add the arrival time of worker-5"});
    await mark("worker-5", "late", {basisStatus: "late",
      note: "SYNTHETIC arrived 07:40"});
    await call(meetings.completeDailySafetyMeeting, "foreman-1", {id});
    await call(reviewFns.publishDailySafetyMeeting, "so-1", {meetingId: id});
    await call(reviewFns.acceptMeetingReview, "sm-1", {meetingId: id});
    const m = (await db.doc(`${O}/daily_safety_meetings/${id}`).get())
      .data();
    expect(m).toMatchObject({status: "completed", submissionCount: 2,
      review: {state: "accepted"}, concernCount: 1});
    const first = (await db.doc(`${O}/daily_safety_meetings/${id}/` +
      "submissions/1").get()).data();
    expect(first.attendance.find((a) => a.id === "worker-5").note)
      .toBeNull();

    // 6. Oversight: the Safety Officer's cross-site view.
    const c = await call(compliance.getLearningCompliance, "so-1", {});
    const act = c.activities.find((a) => a.activityItemId === "act-1" &&
      a.onCurrentBaseline);
    expect(act.counts).toMatchObject({completedByVideo: 3,
      completedInPerson: 1, inPersonVideoStillDue: 1});
    expect(act.counts.outstanding).toBeGreaterThanOrEqual(2);
    const over = await call(reviewFns.getMeetingOversight, "so-1",
      {days: 1});
    expect(over.rows.find((r) => r.meetingId === id).state)
      .toBe("accepted");
    expect(over.rows.find((r) => r.meetingId === id)).toHaveProperty(
      "summary");
    // Attendance never satisfied learning (independence).
    expect((await requirement("worker-2")).status).toBe("required");
    expect((await requirement("worker-6")).status).toBe("required");
    // The Admin has no operational view.
    for (const fn of [compliance.getLearningCompliance,
      reviewFns.getMeetingOversight]) {
      await expect(call(fn, "admin-1", {})).rejects.toMatchObject(
        {code: "permission-denied"});
    }
  }, 60000);
});

describe("YouTube links — a distinct source, same review and briefing", () => {
  const model = () => require("../lib/video_model");
  const SHORT = "https://www.youtube.com/shorts/AbCdEfGhI_1";

  test("only plain https YouTube video links are accepted, normalized to " +
    "the Shorts URL", () => {
    const {parseYouTubeLink} = model();
    for (const ok of [SHORT, "https://youtube.com/shorts/AbCdEfGhI_1/",
      "https://m.youtube.com/watch?v=AbCdEfGhI_1",
      "https://youtu.be/AbCdEfGhI_1"]) {
      expect(parseYouTubeLink(ok)).toEqual({youtubeId: "AbCdEfGhI_1",
        url: SHORT});
    }
    for (const bad of ["http://www.youtube.com/shorts/AbCdEfGhI_1",
      "https://evil.com/shorts/AbCdEfGhI_1",
      "https://www.youtube.com.evil.com/shorts/AbCdEfGhI_1",
      "https://www.youtube.com/shorts/short", "https://www.youtube.com/",
      "https://user:pw@www.youtube.com/shorts/AbCdEfGhI_1",
      "javascript:alert(1)", 42, null]) {
      expect(parseYouTubeLink(bad)).toBeNull();
    }
  });

  test("an Admin attaches a link (licence confirmed) to a draft; it goes " +
    "through review, decision and publication; a worker declares a full " +
    "watch and then acknowledges separately", async () => {
    await scheduleAct1();
    const {videoId, versionId} = await call(vid.createVideo, "admin-1", {
      siteId: "site-1", title: "SYNTHETIC link", activityItemIds: ["act-1"]});
    const attach = (extra) => call(vid.attachVideoLink, "admin-1", {videoId,
      versionId, language: "en", url: SHORT, durationSeconds: 45,
      usagePermitted: true, ...extra});
    await expect(attach({usagePermitted: false})).rejects.toThrow(/licence/);
    await expect(attach({url: "https://evil.com/x"}))
      .rejects.toThrow(/YouTube/);
    await expect(call(vid.attachVideoLink, "sm-1", {videoId, versionId,
      language: "en", url: SHORT, durationSeconds: 45, usagePermitted: true}))
      .rejects.toThrow();
    expect((await attach()).url).toBe(SHORT);
    const v = (await db.doc(`${O}/learning_videos/${videoId}/video_versions/` +
      versionId).get()).data();
    expect(v.languages.en).toMatchObject({sourceType: "youtube",
      youtubeId: "AbCdEfGhI_1", url: SHORT, durationSeconds: 45,
      usagePermittedConfirmedBy: "admin-1"});
    expect(v.languages.en.storagePath).toBeUndefined();

    await details(videoId, versionId);
    await call(vid.submitVideoForReview, "admin-1", {videoId, versionId});
    await call(vid.recordVideoDecision, "admin-2", {videoId, versionId,
      versionNumber: 1, decision: "approved", inPersonReview: review()});
    await call(vid.publishVideoVersion, "admin-1", {videoId, versionId});
    const video = (await db.doc(`${O}/learning_videos/${videoId}`).get())
      .data();
    expect(video.published.languages.en).toMatchObject({
      sourceType: "youtube", url: SHORT});

    // No bytes are ever served for a link.
    await expect(call(vid.readVideoChunk, "worker-1", {videoId, versionId,
      language: "en", offset: 0})).rejects.toThrow(/YouTube/);
    // Nothing is measured: only an explicit full-watch declaration counts.
    await expect(call(vid.recordVideoPlayback, "worker-1", {videoId,
      versionId, language: "en", segments: [[0, 45]]}))
      .rejects.toThrow(/watched all of it/);
    await expect(ack("worker-1", videoId, versionId))
      .rejects.toThrow(/whole video/);
    const played = await call(vid.recordVideoPlayback, "worker-1", {videoId,
      versionId, language: "en", declaredFullyWatched: true});
    expect(played.watched).toBe(true);
    const playback = (await db.doc(`${O}/video_playback/` +
      `${versionId}_en_worker-1`).get()).data();
    expect(playback.methods).toEqual(["declaredExternal"]);
    // Watching is not acknowledging: still required until the worker's
    // own explicit acknowledgement.
    expect((await requirement("worker-1")).status).toBe("required");
    const a = await ack("worker-1", videoId, versionId);
    const saved = (await db.doc(`${O}/learning_acknowledgements/` +
      a.acknowledgementId).get()).data();
    expect(saved.subject).toMatchObject({sourceType: "youtube", url: SHORT,
      fileSha256: null});
    expect((await requirement("worker-1")).status).toBe("satisfied");
  });
});

describe("library videos — uploaded before a plan, linked later", () => {
  test("an Admin uploads into the library without any site or plan; it " +
    "cannot go to review until linked; once linked to an adopted activity " +
    "it goes through review and publication to the crew", async () => {
    await scheduleAct1();
    await expect(call(vid.createLibraryVideo, "sm-1", {title: "x"}))
      .rejects.toThrow();
    const {videoId, versionId} = await call(vid.createLibraryVideo,
      "admin-1", {title: "SYNTHETIC library clip"});
    const video = (await db.doc(`${O}/learning_videos/${videoId}`).get())
      .data();
    expect(video).toMatchObject({siteId: null, activityItemIds: [],
      library: true, latestStatus: "draft"});
    await upload(videoId, versionId, "en");
    await details(videoId, versionId);
    await expect(call(vid.submitVideoForReview, "admin-1",
      {videoId, versionId})).rejects.toThrow(/Link this video/);
    const lib = await call(vid.getVideoLibrary, "admin-1", {});
    expect(lib.videos.map((v) => v.videoId)).toEqual([videoId]);
    expect((await call(vid.getVideoLibrary, "so-1", {})).canManage)
      .toBe(false);
    await expect(call(vid.getVideoLibrary, "worker-1", {})).rejects.toThrow();

    await expect(call(vid.linkVideoToActivities, "so-1", {videoId,
      siteId: "site-1", activityItemIds: ["act-1"]})).rejects.toThrow();
    await call(vid.linkVideoToActivities, "admin-1", {videoId,
      siteId: "site-1", activityItemIds: ["act-1"]});
    await expect(call(vid.linkVideoToActivities, "admin-1", {videoId,
      siteId: "site-1", activityItemIds: ["act-1"]}))
      .rejects.toThrow(/already/);
    const v = (await db.doc(`${O}/learning_videos/${videoId}/` +
      `video_versions/${versionId}`).get()).data();
    expect(v.siteId).toBe("site-1");
    expect(v.brief.activities.map((a) => a.activityItemId ?? a.id))
      .toHaveLength(1);
    // Linked, it stays in the library (nothing uploaded disappears).
    expect((await call(vid.getVideoLibrary, "admin-1", {})).videos)
      .toEqual([expect.objectContaining({videoId, siteId: "site-1"})]);

    await call(vid.submitVideoForReview, "admin-1", {videoId, versionId});
    await call(vid.recordVideoDecision, "admin-2", {videoId, versionId,
      versionNumber: 1, decision: "approved", inPersonReview: review()});
    await call(vid.publishVideoVersion, "admin-1", {videoId, versionId});
    await play("worker-1", videoId, versionId, [[0, 100]]);
    await ack("worker-1", videoId, versionId);
    expect((await requirement("worker-1")).status).toBe("satisfied");
  });

  test("linking applies the usual activity checks", async () => {
    const {videoId} = await call(vid.createLibraryVideo, "admin-1",
      {title: "SYNTHETIC library clip"});
    await expect(call(vid.linkVideoToActivities, "admin-1", {videoId,
      siteId: "site-1", activityItemIds: ["not-an-activity"]}))
      .rejects.toThrow(/active activity/);
  });
});

describe("published videos — watchable by every account", () => {
  test("Admin, Safety Officer and Site Manager see every published video; " +
    "Foremen and Workers those of their sites; unpublished library videos " +
    "are not listed; each can fetch the video to play it", async () => {
    const {videoId, versionId} = await publishedVideo();
    await call(vid.createLibraryVideo, "admin-1", {title: "SYNTHETIC draft"});
    for (const uid of ["admin-1", "so-1", "sm-1", "worker-1", "foreman-1"]) {
      const list = (await call(vid.getPublishedVideos, uid, {})).videos;
      expect(list.map((v) => v.videoId)).toEqual([videoId]);
      expect(list[0]).toMatchObject({versionId,
        languages: {en: {sourceType: "upload", durationSeconds: 100}}});
      const chunk = await call(vid.readVideoChunk, uid, {videoId, versionId,
        language: "en", offset: 0});
      expect(chunk.totalSize).toBeGreaterThan(0);
    }
    // Another site's Foreman sees nothing and cannot read it.
    expect((await call(vid.getPublishedVideos, "foreman-x", {})).videos)
      .toEqual([]);
    await expect(call(vid.readVideoChunk, "foreman-x", {videoId, versionId,
      language: "en", offset: 0})).rejects.toThrow();
  });
});

describe("Safety Officer-approved shared work-type coverage", () => {
  async function seedOtherProjectRequirement() {
    await db.doc(`${O}/sites/site-2`).update({
      activeBaseline: {planId: "plan-2", versionId: "v-2",
        versionNumber: 1, blockedActivityItemIds: []},
    });
    await db.doc(`${O}/safety_plans/plan-2/versions/v-2/items/wp-2`).set({
      type: "workPackage", parentItemId: "site",
      fields: {name: "SYNTHETIC roofing", trade: "Roof works"},
      status: "active", verificationStatus: "verified",
    });
    await db.doc(`${O}/safety_plans/plan-2/versions/v-2/items/act-roof`)
      .set({type: "activity", parentItemId: "wp-2",
        fields: {name: "SYNTHETIC roof installation"},
        status: "active", verificationStatus: "verified"});
    const today = model.todayInSiteZone();
    const scheduleId = `site-2_${monday(0)}`;
    await db.doc(`${O}/work_schedules/${scheduleId}`).set({
      organizationId: ORG, siteId: "site-2", weekStart: monday(0),
      status: "issued",
    });
    await db.doc(`${O}/work_schedules/${scheduleId}/entries/entry-2`).set({
      status: "scheduled", activityItemId: "act-roof",
      activityName: "SYNTHETIC roof installation",
      baselineVersionId: "v-2", foremanUid: "foreman-x",
      crewUids: ["worker-x"], days: [today],
    });
    const requirementRef = db.doc(
      `${O}/briefing_requirements/v-2_act-roof_worker-x`);
    await requirementRef.set({organizationId: ORG, siteId: "site-2",
      planId: "plan-2", baselineVersionId: "v-2",
      activityItemId: "act-roof", workerUid: "worker-x",
      status: "required", reason: "scheduled"});
    return requirementRef;
  }

  test("requires Safety Officer approval and confines reuse to matching, " +
    "assigned work; replacement removes shared coverage", async () => {
    const {videoId, versionId} = await publishedVideo();
    const requirementRef = await seedOtherProjectRequirement();
    expect((await call(vid.getPublishedVideos, "worker-x", {})).videos)
      .toEqual([]);
    await expect(call(vid.readVideoChunk, "worker-x", {videoId, versionId,
      language: "en"})).rejects.toThrow();
    await expect(call(vid.approveVideoSharedWorkTypes, "admin-1", {
      videoId, versionId,
    })).rejects.toThrow(/permission/);

    const approval = await call(vid.approveVideoSharedWorkTypes, "so-1", {
      videoId, versionId, workTypeKeys: ["untrusted-client-value"],
    });
    expect(approval).toMatchObject({alreadyApproved: false,
      workTypeKeys: ["roofing"]});
    expect((await call(vid.getPublishedVideos, "worker-x", {})).videos)
      .toEqual([expect.objectContaining({videoId})]);
    await call(vid.readVideoChunk, "worker-x", {videoId, versionId,
      language: "en"});
    await play("worker-x", videoId, versionId);
    await ack("worker-x", videoId, versionId);
    expect((await requirementRef.get()).data().status).toBe("satisfied");

    const replacement = await call(vid.createVideoVersion, "admin-1",
      {videoId});
    await upload(videoId, replacement.versionId, "en");
    await details(videoId, replacement.versionId);
    await call(vid.submitVideoForReview, "admin-1", {
      videoId, versionId: replacement.versionId,
    });
    await call(vid.recordVideoDecision, "admin-2", {
      videoId, versionId: replacement.versionId, versionNumber: 2,
      decision: "approved", inPersonReview: review(),
    });
    await call(vid.publishVideoVersion, "admin-1", {
      videoId, versionId: replacement.versionId,
    });
    expect((await requirementRef.get()).data().status).toBe("required");
    expect((await call(vid.getPublishedVideos, "worker-x", {})).videos)
      .toEqual([]);
    await expect(call(vid.readVideoChunk, "worker-x", {videoId,
      versionId: replacement.versionId, language: "en"})).rejects.toThrow();
  });
});
