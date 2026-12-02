/**
 * P1 — weekly safety coordination (`safety_review_callable.ts`,
 * `safety_review_model.ts`, and the R3/R4 hooks). Approved decisions D1,
 * D2, D5 (proposal v2 §S.2 #13–#15).
 *
 * FIXTURES ARE SYNTHETIC. Requires the Firestore, Auth and Storage
 * emulators (`npm run test:callables`).
 */

const {createHash} = require("crypto");
const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");

const PROJECT_ID = "jva-safety-rules-test";
const BUCKET = `${PROJECT_ID}.appspot.com`;
const ORG = "org-jv";
const O = `organizations/${ORG}`;

let app;
let db;
let rev;
let sch;
let vid;
let govern;
let stopWork;
const model = require("../lib/schedule_model");
const reviewModel = require("../lib/safety_review_model");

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
  rev = require("../lib/safety_review_callable");
  sch = require("../lib/schedule_callable");
  vid = require("../lib/video_callable");
  govern = require("../lib/video_governance_callable");
  stopWork = require("../lib/stop_work_callable");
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

const item = (id, type, parentItemId, fields, extra = {}) => ({id, data: {
  type, parentItemId, fields, status: "active",
  verificationStatus: "verified", sourceText: "SYNTHETIC",
  carriedFromVersionId: null, correctionCount: 0,
  citations: [{documentRevisionId: "rev-1", page: 3, section: null}],
  ...extra}});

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
  item("act-2", "activity", "wp", {name: "SYNTHETIC gutters"}),
  item("aha-2", "aha", "act-2", {title: "SYNTHETIC gutter AHA"}),
  item("hz-2", "hazard", "aha-2", {description: "SYNTHETIC ladder slip"}),
];

async function seedVersion(versionId, items, site = "site-1") {
  for (const i of items) {
    await db.doc(`${O}/safety_plans/plan-${site}/versions/${versionId}/` +
      `items/${i.id}`).set(i.data);
  }
}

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
  await person("so-2", "safetyOfficer");
  await person("admin-1", "admin");
  await person("admin-2", "admin");
  await person("foreman-1", "foreman", ["site-1"]);
  await person("foreman-2", "foreman", ["site-2"]);
  await person("worker-1", "worker", ["site-1"]);
  await person("worker-2", "worker", ["site-2"]);
  await db.doc(O).set({name: "JV"});
  for (const site of ["site-1", "site-2"]) {
    await db.doc(`${O}/sites/${site}`).set({organizationId: ORG,
      projectId: "p-1", name: `SYNTHETIC ${site}`, status: "active",
      activeBaseline: {planId: `plan-${site}`, versionId: "v-1",
        versionNumber: 1, blockedActivityItemIds: [],
        outstandingGapCount: 0}});
    await seedVersion("v-1", V1, site);
  }
});

/** Schedules [activity] next week at [site]; returns ids. */
async function scheduleEntry(site = "site-1", activity = "act-1",
  extra = {}) {
  const weekId = `${site}_${NEXT}`;
  if (!(await db.doc(`${O}/work_schedules/${weekId}`).get()).exists) {
    await call(sch.createScheduleWeek, "sm-1", {siteId: site,
      weekStart: NEXT});
  }
  const {entryId} = await call(sch.scheduleActivity, "sm-1", {
    scheduleId: weekId, activityItemId: activity, days: [day(0)],
    foremanUid: site === "site-1" ? "foreman-1" : "foreman-2",
    crewUids: [site === "site-1" ? "worker-1" : "worker-2"], ...extra});
  return {scheduleId: weekId, entryId};
}

const IN_PERSON = {route: "inPersonBriefing",
  reason: "SYNTHETIC: no approved video yet; Foreman briefs in person"};

const review = (uid, scheduleId, entryId, confirmation = IN_PERSON,
  note) => call(rev.recordEntrySafetyReview, uid, {scheduleId, entryId,
  confirmation, note});

const status = (scheduleId, entryId) =>
  call(sch.getScheduledActivityStatus, "sm-1", {scheduleId, entryId});

/** Marks every briefing requirement satisfied (R4 is tested elsewhere). */
const satisfyBriefings = async () => {
  const all = await db.collection(`${O}/briefing_requirements`).get();
  await Promise.all(all.docs.map((d) => d.ref.update({status: "satisfied"})));
};

let requestCounter = 0;
/** A fresh client request id, as the app generates once per finding. */
const newRequestId = () => `req-${Date.now()}-${++requestCounter}`;

const raise = (uid, scheduleId, entryId, extra = {}) =>
  call(rev.raiseSafetyFinding, uid, {scheduleId, entryId,
    kind: "operational", category: "planCoverage", severity: "blocking",
    text: "SYNTHETIC: edge protection not shown for the north side",
    requestId: newRequestId(), ...extra});

/** A published video for act-1 at site-1, through the R4 pipeline. */
async function publishedVideo() {
  const {videoId, versionId} = await call(vid.createVideo, "admin-1", {
    siteId: "site-1", title: "SYNTHETIC video", activityItemIds: ["act-1"]});
  await uploadFake(videoId, versionId);
  await call(govern.setVideoVersionDetails, "admin-1", {videoId, versionId,
    description: "SYNTHETIC description.",
    learningObjectives: ["SYNTHETIC objective"]});
  await call(vid.submitVideoForReview, "admin-1", {videoId, versionId});
  await call(vid.recordVideoDecision, "admin-2", {videoId, versionId,
    versionNumber: 1, decision: "approved", inPersonReview: {
      reviewerName: "SYNTHETIC Reviewer", capacity: "qualityAnalyst",
      reviewedAt: new Date().toISOString()}});
  await call(vid.publishVideoVersion, "admin-1", {videoId, versionId});
  return {videoId, versionId};
}

/** Uploads a synthetic MP4-looking file in English. */
async function uploadFake(videoId, versionId) {
  const bytes = Buffer.alloc(64 * 1024, 7);
  Buffer.from([0, 0, 0, 0x18]).copy(bytes, 0);
  Buffer.from("ftypisom", "latin1").copy(bytes, 4);
  const sha = createHash("sha256").update(bytes).digest("hex");
  const {sessionId} = await call(vid.startVideoUpload, "admin-1", {
    videoId, versionId, language: "en", fileName: "s.mp4",
    contentType: "video/mp4", sha256: sha, sizeBytes: bytes.length,
    durationSeconds: 100});
  await call(vid.uploadVideoChunk, "admin-1", {sessionId, index: 0,
    data: bytes.toString("base64")});
  await call(vid.completeVideoUpload, "admin-1", {sessionId});
}

// ------------------------------------------------------------------ model

describe("model", () => {
  test("D1 reasons and D2 signals", () => {
    const blocks = (review, open = 0, kind = "normal", applies = true) =>
      reviewModel.safetyReviewBlocks({kind, applies,
        entryBaselineVersionId: "v-1", review, openBlockingFindings: open});
    expect(blocks(undefined)).toEqual(["awaitingSafetyReview"]);
    // Audit correction 1: nothing applies outside current/future
    // scheduled entries, whatever the review state.
    expect(blocks(undefined, 2, "normal", false)).toEqual([]);
    expect(reviewModel.reviewApplies({kind: "normal", status: "scheduled",
      weekStart: "2030-01-07", currentMonday: "2030-01-07"})).toBe(true);
    expect(reviewModel.reviewApplies({kind: "normal", status: "scheduled",
      weekStart: "2029-12-31", currentMonday: "2030-01-07"})).toBe(false);
    expect(reviewModel.reviewApplies({kind: "normal", status: "cancelled",
      weekStart: "2030-01-14", currentMonday: "2030-01-07"})).toBe(false);
    expect(blocks({status: "reviewed", reviewedBaselineVersionId: "v-1"}))
      .toEqual([]);
    // A review under another baseline never counts.
    expect(blocks({status: "reviewed", reviewedBaselineVersionId: "v-0"}))
      .toEqual(["awaitingSafetyReview"]);
    expect(blocks({status: "reopened", reviewedBaselineVersionId: "v-1"}))
      .toEqual(["safetyReviewReopened"]);
    expect(blocks({status: "reviewed", reviewedBaselineVersionId: "v-1"}, 1))
      .toEqual(["safetyFinding"]);
    expect(blocks(undefined, 2, "urgentMakeSafe")).toEqual([]);
    expect(reviewModel.reopenSignals({r3ChangedActivity: false,
      reviewedHash: "a", currentHash: "a"})).toEqual([]);
    expect(reviewModel.reopenSignals({r3ChangedActivity: true,
      reviewedHash: "a", currentHash: "a"})).toEqual(["changedActivity"]);
    expect(reviewModel.reopenSignals({r3ChangedActivity: false,
      reviewedHash: "a", currentHash: "b"})).toEqual(["contentFingerprint"]);
    expect(reviewModel.confirmationStaleReason({confirmedVersionId: "x",
      versionStatus: "published", publishedVersionId: "x"})).toBeNull();
    expect(reviewModel.confirmationStaleReason({confirmedVersionId: "x",
      versionStatus: "superseded", publishedVersionId: "y"}))
      .toBe("videoSuperseded");
    expect(reviewModel.confirmationStaleReason({confirmedVersionId: "x",
      versionStatus: "withdrawn", publishedVersionId: null}))
      .toBe("videoWithdrawn");
  });
});

// ---------------------------------------------------------- authorization

describe("authorization — server-side, Safety Officer only", () => {
  test("only an active Safety Officer reviews, raises, closes or reads the " +
    "queue; no role gains scheduling power", async () => {
    const {scheduleId, entryId} = await scheduleEntry();
    for (const uid of ["sm-1", "admin-1", "foreman-1", "worker-1"]) {
      await expect(review(uid, scheduleId, entryId))
        .rejects.toThrow(/permission/);
      await expect(raise(uid, scheduleId, entryId))
        .rejects.toThrow(/permission/);
      await expect(call(rev.getSafetyReviewQueue, uid, {}))
        .rejects.toThrow(/permission/);
    }
    const {findingId} = await raise("so-1", scheduleId, entryId);
    for (const uid of ["sm-1", "admin-1", "foreman-1", "worker-1"]) {
      await expect(call(rev.closeSafetyFinding, uid, {scheduleId, findingId,
        note: "x"})).rejects.toThrow(/permission/);
    }
    for (const uid of ["admin-1", "foreman-1", "worker-1"]) {
      await expect(call(rev.getEntrySafetyReview, uid, {scheduleId,
        entryId})).rejects.toThrow(/permission/);
    }
    // The Safety Officer still cannot schedule, change, cancel or issue.
    await expect(call(sch.scheduleActivity, "so-1", {scheduleId,
      activityItemId: "act-2", days: [day(1)], foremanUid: "foreman-1",
      crewUids: []})).rejects.toThrow(/permission/);
    await expect(call(sch.cancelScheduledActivity, "so-1", {scheduleId,
      entryId, reason: "x"})).rejects.toThrow(/permission/);
    await expect(call(sch.resequenceSchedule, "so-1", {scheduleId,
      orderedEntryIds: [entryId]})).rejects.toThrow(/permission/);
    await expect(call(sch.issueScheduleWeek, "so-1", {scheduleId}))
      .rejects.toThrow(/permission/);
  });

  test("a suspended Safety Officer membership is refused", async () => {
    const {scheduleId, entryId} = await scheduleEntry();
    await db.doc(`users/so-1/memberships/${ORG}`).update({
      status: "suspended"});
    await expect(review("so-1", scheduleId, entryId))
      .rejects.toThrow(/permission/);
  });

  test("any active Safety Officer of the organisation may act, across " +
    "sites (existing authority; no roster assumption)", async () => {
    const a = await scheduleEntry("site-1");
    const b = await scheduleEntry("site-2");
    const queue = await call(rev.getSafetyReviewQueue, "so-2", {});
    expect(queue.items.map((i) => i.siteId).sort())
      .toEqual(["site-1", "site-2"]);
    await review("so-1", a.scheduleId, a.entryId);
    const {findingId} = await raise("so-2", b.scheduleId, b.entryId);
    await call(rev.closeSafetyFinding, "so-1", {scheduleId: b.scheduleId,
      findingId, note: "SYNTHETIC resolved"});
    const onlySite1 = await call(rev.getSafetyReviewQueue, "so-1",
      {siteId: "site-1", includeReviewed: true});
    expect(onlySite1.items.map((i) => i.siteId)).toEqual(["site-1"]);
  });
});

// ------------------------------------------------------------------- D1

describe("D1 — entry-level displayed clearance; issuing unaffected", () => {
  test("a normal entry is not cleared until reviewed; issuing still works",
    async () => {
      const {scheduleId, entryId} = await scheduleEntry();
      await satisfyBriefings();
      let s = await status(scheduleId, entryId);
      expect(s.executable).toBe(false);
      expect(s.blocks).toEqual(["awaitingSafetyReview"]);
      expect(s.reasons).toContain(
        "Awaiting the Safety Officer's safety review.");
      // Issuing is the Site Manager's, unaffected by the review.
      await call(sch.issueScheduleWeek, "sm-1", {scheduleId});
      await review("so-1", scheduleId, entryId);
      s = await status(scheduleId, entryId);
      expect(s.blocks).toEqual([]);
      expect(s.executable).toBe(true);
    });

  test("blocking findings hold clearance until a Safety Officer closes " +
    "them; advisory findings never do", async () => {
    const {scheduleId, entryId} = await scheduleEntry();
    await satisfyBriefings();
    await review("so-1", scheduleId, entryId);
    await raise("so-1", scheduleId, entryId, {severity: "advisory"});
    expect((await status(scheduleId, entryId)).executable).toBe(true);
    const {findingId} = await raise("so-1", scheduleId, entryId);
    let s = await status(scheduleId, entryId);
    expect(s.executable).toBe(false);
    expect(s.blocks).toEqual(["safetyFinding"]);
    // A response does not clear it.
    await call(rev.respondToSafetyFinding, "sm-1", {scheduleId, findingId,
      response: "SYNTHETIC: edge protection added to the method"});
    expect((await status(scheduleId, entryId)).executable).toBe(false);
    await call(rev.closeSafetyFinding, "so-1", {scheduleId, findingId,
      note: "SYNTHETIC: checked"});
    s = await status(scheduleId, entryId);
    expect(s.executable).toBe(true);
  });

  test("urgent make-safe entries are outside the weekly review", async () => {
    const {scheduleId, entryId} = await scheduleEntry("site-1", "act-1", {
      kind: "urgentMakeSafe", reason: "SYNTHETIC loose sheet"});
    const s = await status(scheduleId, entryId);
    expect(s.blocks).not.toContain("awaitingSafetyReview");
    await expect(review("so-1", scheduleId, entryId))
      .rejects.toThrow(/own review/);
  });

  test("a stop or gap still blocks a reviewed entry (no bypass)",
    async () => {
      const {scheduleId, entryId} = await scheduleEntry();
      await satisfyBriefings();
      await review("so-1", scheduleId, entryId);
      await call(stopWork.recordStopWork, "foreman-1", {siteId: "site-1",
        description: "SYNTHETIC", severity: "high",
        baselineActivityItemId: "act-1"});
      const s = await status(scheduleId, entryId);
      expect(s.executable).toBe(false);
      expect(s.blocks).toContain("stopWork");
      // The review grants no resumption power.
      const stop = (await db.collection(`${O}/stop_work_events`).get())
        .docs[0];
      await expect(call(stopWork.authorizeStopWorkResumption, "sm-1", {
        stopWorkId: stop.id, resumptionNote: "x"}))
        .rejects.toThrow(/permission/);
    });
});

// ------------------------------------------------------- confirmation

describe("confirmation of approved learning content", () => {
  test("only the activity's CURRENT published covering version, in " +
    "languages it has; or the in-person route with a reason", async () => {
    const {scheduleId, entryId} = await scheduleEntry();
    await expect(review("so-1", scheduleId, entryId,
      {route: "inPersonBriefing"})).rejects.toThrow(/reason/);
    await expect(review("so-1", scheduleId, entryId, {route: "other"}))
      .rejects.toThrow(/route/);
    const {videoId, versionId} = await publishedVideo();
    await expect(review("so-1", scheduleId, entryId, {route: "video",
      videoId, versionId, languages: ["sw"]})).rejects.toThrow(/no video in/);
    await expect(review("so-1", scheduleId, entryId, {route: "video",
      videoId, versionId: "not-a-version", languages: ["en"]}))
      .rejects.toThrow(/current published/);
    // A draft version is not approved content.
    const draft = await call(vid.createVideoVersion, "admin-1", {videoId});
    await expect(review("so-1", scheduleId, entryId, {route: "video",
      videoId, versionId: draft.versionId, languages: ["en"]}))
      .rejects.toThrow(/current published/);
    await review("so-1", scheduleId, entryId, {route: "video", videoId,
      versionId, languages: ["en"]}, "SYNTHETIC internal note");
    const stored = (await db.doc(`${O}/work_schedules/${scheduleId}/` +
      `safety_reviews/${entryId}`).get()).data();
    expect(stored).toMatchObject({status: "reviewed", round: 1,
      reviewedBy: "so-1", reviewedBaselineVersionId: "v-1",
      confirmation: {route: "video", videoId, versionId,
        versionNumber: 1, languages: ["en"], stale: false}});
    // Confirmation never changes the video.
    expect((await db.doc(`${O}/learning_videos/${videoId}/video_versions/` +
      versionId).get()).data().status).toBe("published");
  });

  test("D2: a superseded or withdrawn confirmed video makes the " +
    "confirmation stale and returns it to the queue — without blocking",
  async () => {
    const {scheduleId, entryId} = await scheduleEntry();
    await satisfyBriefings();
    const {videoId, versionId} = await publishedVideo();
    await review("so-1", scheduleId, entryId, {route: "video", videoId,
      versionId, languages: ["en"]});
    expect((await call(rev.getSafetyReviewQueue, "so-1", {})).items)
      .toEqual([]);
    // Publish v2: v1 is superseded.
    const v2 = await call(vid.createVideoVersion, "admin-1", {videoId});
    await uploadFake(videoId, v2.versionId);
    await call(govern.setVideoVersionDetails, "admin-1", {videoId,
      versionId: v2.versionId,
      description: "SYNTHETIC description.",
      learningObjectives: ["SYNTHETIC objective"]});
    await call(vid.submitVideoForReview, "admin-1", {videoId,
      versionId: v2.versionId});
    await call(vid.recordVideoDecision, "admin-2", {videoId,
      versionId: v2.versionId, versionNumber: 2, decision: "approved",
      inPersonReview: {reviewerName: "SYNTHETIC", capacity:
        "ceoOrProjectManager", reviewedAt: new Date().toISOString()}});
    await call(vid.publishVideoVersion, "admin-1", {videoId,
      versionId: v2.versionId});
    const stored = (await db.doc(`${O}/work_schedules/${scheduleId}/` +
      `safety_reviews/${entryId}`).get()).data();
    expect(stored.confirmation).toMatchObject({stale: true,
      staleReason: "videoSuperseded"});
    const queue = (await call(rev.getSafetyReviewQueue, "so-1", {})).items;
    expect(queue).toHaveLength(1);
    expect(queue[0]).toMatchObject({entryId, reviewStatus: "reviewed",
      confirmationStaleReason: "videoSuperseded"});
    // Not a clearance block. (Clearance can still be held by R4 briefings,
    // which publishing re-settles from evidence; no review block is added.)
    expect((await status(scheduleId, entryId)).blocks).toEqual([]);
    // Re-confirming the new version clears the staleness.
    await review("so-1", scheduleId, entryId, {route: "video", videoId,
      versionId: v2.versionId, languages: ["en"]});
    expect((await call(rev.getSafetyReviewQueue, "so-1", {})).items)
      .toEqual([]);
    // Withdrawal marks it stale again.
    await call(vid.withdrawVideoVersion, "admin-1", {videoId,
      versionId: v2.versionId, reason: "SYNTHETIC error"});
    const after = (await db.doc(`${O}/work_schedules/${scheduleId}/` +
      `safety_reviews/${entryId}`).get()).data();
    expect(after.confirmation.staleReason).toBe("videoWithdrawn");
    expect((await status(scheduleId, entryId)).blocks)
      .not.toContain("awaitingSafetyReview");
  });
});

// ------------------------------------------------------------------- D2

describe("D2 — re-review on a new baseline (conservative union)", () => {
  const rebaseTo = async (items) => {
    await seedVersion("v-2", items);
    await db.doc(`${O}/sites/site-1`).update({activeBaseline: {
      planId: "plan-site-1", versionId: "v-2", versionNumber: 2,
      blockedActivityItemIds: [], outstandingGapCount: 0}});
    await call(sch.retryScheduleRebase, "sm-1", {siteId: "site-1"});
  };
  const carried = (i) => ({...i, data: {...i.data,
    carriedFromVersionId: "v-1"}});
  const reviewDoc = async (scheduleId, entryId) => (await db.doc(
    `${O}/work_schedules/${scheduleId}/safety_reviews/${entryId}`).get())
    .data();

  test("unchanged content is carried forward; still reviewed", async () => {
    const {scheduleId, entryId} = await scheduleEntry();
    await review("so-1", scheduleId, entryId);
    await rebaseTo(V1.map(carried));
    const r = await reviewDoc(scheduleId, entryId);
    expect(r.status).toBe("reviewed");
    expect(r.reviewedBaselineVersionId).toBe("v-2");
    expect((await status(scheduleId, entryId)).blocks)
      .not.toContain("awaitingSafetyReview");
  });

  test("R3 changedActivity alone re-opens (identical text corrected)",
    async () => {
      const {scheduleId, entryId} = await scheduleEntry();
      await review("so-1", scheduleId, entryId);
      await rebaseTo(V1.map(carried).map((i) => i.id === "ctl-1" ?
        {...i, data: {...i.data, correctionCount: 1}} : i));
      const r = await reviewDoc(scheduleId, entryId);
      expect(r.status).toBe("reopened");
      expect(r.reopened.signals).toEqual(["changedActivity"]);
      expect((await status(scheduleId, entryId)).blocks)
        .toContain("safetyReviewReopened");
    });

  test("the R4 fingerprint alone re-opens (content differs, R3 says " +
    "carried forward)", async () => {
    const {scheduleId, entryId} = await scheduleEntry();
    await review("so-1", scheduleId, entryId);
    await rebaseTo(V1.map(carried).map((i) => i.id === "ctl-1" ?
      {...i, data: {...i.data, fields: {description: "SYNTHETIC lanyard",
        controlType: "ppe"}}} : i));
    const r = await reviewDoc(scheduleId, entryId);
    expect(r.status).toBe("reopened");
    expect(r.reopened.signals).toEqual(["contentFingerprint"]);
    // A new review closes the loop.
    await review("so-1", scheduleId, entryId);
    expect((await reviewDoc(scheduleId, entryId)).round).toBe(2);
    expect((await status(scheduleId, entryId)).blocks)
      .not.toContain("safetyReviewReopened");
  });

  test("crew, day and sequence changes alone do not re-open", async () => {
    const {scheduleId, entryId} = await scheduleEntry();
    await review("so-1", scheduleId, entryId);
    await call(sch.updateScheduledActivity, "sm-1", {scheduleId, entryId,
      days: [day(2)], crewUids: []});
    const second = await scheduleEntry("site-1", "act-2");
    await call(sch.resequenceSchedule, "sm-1", {scheduleId,
      orderedEntryIds: [second.entryId, entryId]});
    expect((await reviewDoc(scheduleId, entryId)).status).toBe("reviewed");
  });
});

// ------------------------------------------------------------------- D5

describe("D5 — who responds, and only a Safety Officer closes", () => {
  test("the Site Manager responds to operational findings but cannot " +
    "close them or respond to content ones", async () => {
    const {scheduleId, entryId} = await scheduleEntry();
    const op = await raise("so-1", scheduleId, entryId);
    const content = await raise("so-1", scheduleId, entryId, {
      kind: "learningContent", category: "videoMissing",
      text: "SYNTHETIC: no video for this activity"});
    await expect(call(rev.respondToSafetyFinding, "foreman-1", {scheduleId,
      findingId: op.findingId, response: "x"})).rejects.toThrow(/permission/);
    await expect(call(rev.respondToSafetyFinding, "admin-1", {scheduleId,
      findingId: op.findingId, response: "x"})).rejects.toThrow(/permission/);
    await call(rev.respondToSafetyFinding, "sm-1", {scheduleId,
      findingId: op.findingId, response: "SYNTHETIC: method updated"});
    await expect(call(rev.respondToSafetyFinding, "sm-1", {scheduleId,
      findingId: content.findingId, response: "x"}))
      .rejects.toThrow(/does not exist/);
    await expect(call(rev.closeSafetyFinding, "sm-1", {scheduleId,
      findingId: op.findingId, note: "x"})).rejects.toThrow(/permission/);
    const detail = await call(rev.getEntrySafetyReview, "sm-1", {scheduleId,
      entryId});
    const f = detail.findings.find((x) => x.findingId === op.findingId);
    expect(f.status).toBe("open");
    expect(f.responses[0]).toMatchObject({by: "sm-1", role: "siteManager"});
    expect(detail.canReview).toBe(false);
    expect(detail.history).toEqual([]);
  });

  test("the Admin responds to learning-content issues through a " +
    "content-only record, and cannot close them", async () => {
    const {scheduleId, entryId} = await scheduleEntry();
    const {videoId} = await publishedVideo();
    await expect(raise("so-1", scheduleId, entryId, {kind: "learningContent",
      category: "planCoverage"})).rejects.toThrow(/category/);
    const content = await raise("so-1", scheduleId, entryId, {
      kind: "learningContent", category: "videoOutdated", videoId,
      severity: "advisory", text: "SYNTHETIC: shows old harness type"});
    await raise("so-1", scheduleId, entryId);
    const listed = await call(rev.listLearningContentIssues, "admin-1", {});
    expect(listed.canRespond).toBe(true);
    expect(listed.issues).toHaveLength(1);
    const issue = listed.issues[0];
    expect(issue).toMatchObject({issueId: content.findingId,
      activityName: "SYNTHETIC remove roof", category: "videoOutdated",
      videoTitle: "SYNTHETIC video", status: "open"});
    // Content only: no schedule, week, crew or people.
    for (const key of ["scheduleId", "weekStart", "entryId", "crewUids",
      "foremanUid", "raisedBy", "days"]) {
      expect(issue).not.toHaveProperty(key);
    }
    for (const uid of ["sm-1", "so-1", "foreman-1"]) {
      await expect(call(rev.respondToLearningContentIssue, uid, {
        issueId: content.findingId, response: "x"}))
        .rejects.toThrow(/permission/);
    }
    await call(rev.respondToLearningContentIssue, "admin-1", {
      issueId: content.findingId,
      response: "SYNTHETIC: new version in preparation"});
    // Still open until a Safety Officer closes it.
    expect((await call(rev.listLearningContentIssues, "so-1", {}))
      .issues[0].status).toBe("open");
    await call(rev.closeSafetyFinding, "so-1", {scheduleId,
      findingId: content.findingId, note: "SYNTHETIC: v2 confirmed"});
    const closed = (await call(rev.listLearningContentIssues, "admin-1", {}))
      .issues[0];
    expect(closed.status).toBe("closed");
    expect(closed.responses[0]).toMatchObject({role: "admin"});
    await expect(call(rev.listLearningContentIssues, "worker-1", {}))
      .rejects.toThrow(/permission/);
    await expect(call(rev.closeSafetyFinding, "so-1", {scheduleId,
      findingId: content.findingId, note: "again"}))
      .rejects.toThrow(/already closed/);
  });
});

// ---------------------------------------------------- audit and isolation

describe("audit history and crew isolation", () => {
  test("every review event is recorded server-side and audited — never in " +
    "the crew-readable R3 history", async () => {
    const {scheduleId, entryId} = await scheduleEntry();
    await review("so-1", scheduleId, entryId, IN_PERSON, "SYNTHETIC note");
    const {findingId} = await raise("so-1", scheduleId, entryId);
    await call(rev.respondToSafetyFinding, "sm-1", {scheduleId, findingId,
      response: "SYNTHETIC"});
    await call(rev.closeSafetyFinding, "so-1", {scheduleId, findingId,
      note: "SYNTHETIC"});
    const kinds = (await db.collection(`${O}/work_schedules/${scheduleId}/` +
      "safety_review_history").get()).docs.map((d) => d.data().kind).sort();
    expect(kinds).toEqual(["findingClosed", "findingRaised",
      "findingResponded", "reviewRecorded"]);
    const actions = (await db.collection("audit_logs")
      .where("targetDocId", "==", scheduleId).get()).docs
      .map((d) => d.data().action);
    expect(actions).toEqual(expect.arrayContaining(["safetyReview.recorded",
      "safetyReview.findingRaised", "safetyReview.findingResponded",
      "safetyReview.findingClosed"]));
    const r3History = (await db.collection(`${O}/work_schedules/` +
      `${scheduleId}/history`).get()).docs.map((d) => d.data().kind);
    expect(r3History.some((k) => /finding|review/i.test(k) &&
      k !== "makeSafeReviewed")).toBe(false);
  });

  test("crews see only the displayed clearance reason; managers and " +
    "officers see the review summary", async () => {
    const {scheduleId, entryId} = await scheduleEntry();
    await raise("so-1", scheduleId, entryId);
    const asWorker = await call(sch.getScheduleWeekView, "worker-1", {
      siteId: "site-1", weekStart: NEXT});
    const e = asWorker.entries.find((x) => x.entryId === entryId);
    expect(e).not.toHaveProperty("safetyReview");
    expect(JSON.stringify(asWorker)).not.toMatch(/edge protection/);
    expect(e.clearance.reasons).toContain(
      "A blocking safety finding is open; only a Safety Officer can close " +
      "it.");
    const asManager = await call(sch.getScheduleWeekView, "sm-1", {
      siteId: "site-1", weekStart: NEXT});
    expect(asManager.entries.find((x) => x.entryId === entryId)
      .safetyReview).toMatchObject({status: "pending", openBlocking: 1});
    // The Safety Officer's internal note is not shown to the Site Manager.
    await review("so-1", scheduleId, entryId, IN_PERSON, "SYNTHETIC secret");
    expect((await call(rev.getEntrySafetyReview, "sm-1", {scheduleId,
      entryId})).review.note).toBeNull();
    expect((await call(rev.getEntrySafetyReview, "so-1", {scheduleId,
      entryId})).review.note).toBe("SYNTHETIC secret");
  });
});

// ------------------------------------------------- P1 audit corrections

describe("audit correction 1 — only scheduled entries of current or " +
  "future site-local weeks", () => {
  const PAST = monday(-1);
  const pastId = `site-1_${PAST}`;
  const seedPast = async () => {
    await db.doc(`${O}/work_schedules/${pastId}`).set({organizationId: ORG,
      siteId: "site-1", weekStart: PAST, status: "issued",
      baselinePlanId: "plan-site-1", baselineVersionId: "v-1",
      baselineVersionNumber: 1});
    await db.doc(`${O}/work_schedules/${pastId}/entries/past-1`).set({
      organizationId: ORG, siteId: "site-1", scheduleId: pastId,
      weekStart: PAST, activityItemId: "act-1",
      activityName: "SYNTHETIC remove roof", kind: "normal",
      status: "scheduled", days: [model.weekDays(PAST)[0]],
      foremanUid: "foreman-1", crewUids: ["worker-1"],
      baselineVersionId: "v-1", sequence: 1});
    // An earlier review record, which must be preserved untouched.
    await db.doc(`${O}/work_schedules/${pastId}/safety_reviews/past-1`).set({
      entryId: "past-1", status: "reviewed", round: 1,
      reviewedBy: "so-1", reviewedBaselineVersionId: "v-1",
      confirmation: {route: "inPersonBriefing", reason: "SYNTHETIC"}});
  };

  test("a past-week entry carries no review reason, cannot be reviewed " +
    "or get a new finding, and its record stays readable", async () => {
    await seedPast();
    const s = await call(sch.getScheduledActivityStatus, "sm-1",
      {scheduleId: pastId, entryId: "past-1"});
    for (const b of ["awaitingSafetyReview", "safetyReviewReopened",
      "safetyFinding"]) {
      expect(s.blocks).not.toContain(b);
    }
    await expect(review("so-1", pastId, "past-1"))
      .rejects.toThrow(/in the past/);
    await expect(raise("so-1", pastId, "past-1"))
      .rejects.toThrow(/in the past/);
    const before = (await db.doc(`${O}/work_schedules/${pastId}/` +
      "safety_reviews/past-1").get()).data();
    const detail = await call(rev.getEntrySafetyReview, "so-1",
      {scheduleId: pastId, entryId: "past-1"});
    expect(detail.applies).toBe(false);
    expect(detail.canReview).toBe(false);
    expect(detail.review.round).toBe(1);
    expect((await db.doc(`${O}/work_schedules/${pastId}/` +
      "safety_reviews/past-1").get()).data()).toEqual(before);
    expect((await call(rev.getSafetyReviewQueue, "so-1",
      {includeReviewed: true})).items.map((i) => i.entryId))
      .not.toContain("past-1");
  });

  test("cancelled and needs-replanning entries carry no review reason " +
    "and cannot be reviewed", async () => {
    const {scheduleId, entryId} = await scheduleEntry();
    await call(sch.cancelScheduledActivity, "sm-1", {scheduleId, entryId,
      reason: "SYNTHETIC weather"});
    const s = await status(scheduleId, entryId);
    expect(s.blocks).not.toContain("awaitingSafetyReview");
    expect(s.reasons).toContain("It is cancelled.");
    expect(s.reasons).not.toContain(
      "Awaiting the Safety Officer's safety review.");
    await expect(review("so-1", scheduleId, entryId))
      .rejects.toThrow(/Only scheduled work/);
    const second = await scheduleEntry("site-1", "act-2");
    await db.doc(`${O}/work_schedules/${scheduleId}/entries/` +
      second.entryId).update({status: "needsReplanning"});
    expect((await status(scheduleId, second.entryId)).blocks)
      .not.toContain("awaitingSafetyReview");
    const view = await call(sch.getScheduleWeekView, "sm-1", {
      siteId: "site-1", weekStart: NEXT});
    expect(view.entries.find((e) => e.entryId === entryId).safetyReview
      .applies).toBe(false);
  });

  test("the current week still applies", async () => {
    const CURRENT = monday(0);
    const days = model.weekDays(CURRENT);
    const today = model.todayInSiteZone();
    await call(sch.createScheduleWeek, "sm-1", {siteId: "site-1",
      weekStart: CURRENT});
    const {entryId} = await call(sch.scheduleActivity, "sm-1", {
      scheduleId: `site-1_${CURRENT}`, activityItemId: "act-1",
      days: [days.find((d) => d >= today)], foremanUid: "foreman-1",
      crewUids: []});
    expect((await status(`site-1_${CURRENT}`, entryId)).blocks)
      .toContain("awaitingSafetyReview");
  });
});

describe("audit correction 2 — open blocking findings stay in the queue",
  () => {
    const inQueue = async (entryId) => (await call(rev.getSafetyReviewQueue,
      "so-1", {})).items.some((i) => i.entryId === entryId);

    test("before and after the Site Manager's response, until a Safety " +
      "Officer closes it", async () => {
      const {scheduleId, entryId} = await scheduleEntry();
      await review("so-1", scheduleId, entryId);
      expect(await inQueue(entryId)).toBe(false);
      const {findingId} = await raise("so-1", scheduleId, entryId);
      expect(await inQueue(entryId)).toBe(true);
      await call(rev.respondToSafetyFinding, "sm-1", {scheduleId, findingId,
        response: "SYNTHETIC fixed"});
      expect(await inQueue(entryId)).toBe(true);
      const f = (await db.doc(`${O}/work_schedules/${scheduleId}/` +
        `safety_findings/${findingId}`).get()).data();
      expect(f.status).toBe("open");
      await call(rev.closeSafetyFinding, "so-1", {scheduleId, findingId,
        note: "SYNTHETIC checked"});
      expect(await inQueue(entryId)).toBe(false);
    });

    test("advisory findings keep their behaviour: not blocking, listed " +
      "only once responded", async () => {
      const {scheduleId, entryId} = await scheduleEntry();
      await satisfyBriefings();
      await review("so-1", scheduleId, entryId);
      const {findingId} = await raise("so-1", scheduleId, entryId,
        {severity: "advisory"});
      expect(await inQueue(entryId)).toBe(false);
      expect((await status(scheduleId, entryId)).executable).toBe(true);
      await call(rev.respondToSafetyFinding, "sm-1", {scheduleId, findingId,
        response: "SYNTHETIC noted"});
      expect(await inQueue(entryId)).toBe(true);
      expect((await status(scheduleId, entryId)).blocks)
        .not.toContain("safetyFinding");
    });
  });

describe("audit correction 3 — idempotent finding creation", () => {
  const countAll = async (scheduleId) => ({
    findings: (await db.collection(`${O}/work_schedules/${scheduleId}/` +
      "safety_findings").get()).size,
    issues: (await db.collection(`${O}/learning_content_issues`).get()).size,
    raisedEvents: (await db.collection(`${O}/work_schedules/${scheduleId}/` +
      "safety_review_history").where("kind", "==", "findingRaised").get())
      .size,
    audits: (await db.collection("audit_logs")
      .where("action", "==", "safetyReview.findingRaised").get()).size,
  });

  test("a retried request returns the original finding and writes " +
    "nothing again", async () => {
    const {scheduleId, entryId} = await scheduleEntry();
    const req = {kind: "learningContent", category: "videoMissing",
      text: "SYNTHETIC no video", requestId: "retry-request-0001"};
    const first = await raise("so-1", scheduleId, entryId, req);
    const again = await raise("so-1", scheduleId, entryId, req);
    expect(first.alreadyRecorded).toBe(false);
    expect(again).toEqual({...first, alreadyRecorded: true});
    expect(await countAll(scheduleId)).toEqual({findings: 1, issues: 1,
      raisedEvents: 1, audits: 1});
  });

  test("distinct requests stay distinct; a reused id with different " +
    "content is refused, not merged", async () => {
    const {scheduleId, entryId} = await scheduleEntry();
    await raise("so-1", scheduleId, entryId,
      {requestId: "distinct-request-a"});
    await raise("so-1", scheduleId, entryId,
      {requestId: "distinct-request-b"});
    expect((await countAll(scheduleId)).findings).toBe(2);
    await expect(raise("so-1", scheduleId, entryId,
      {requestId: "distinct-request-a", text: "SYNTHETIC something else"}))
      .rejects.toThrow(/already used for a different finding/);
    await raise("so-2", scheduleId, entryId,
      {requestId: "distinct-request-a"});
    expect((await countAll(scheduleId)).findings).toBe(3);
    await expect(raise("so-1", scheduleId, entryId, {requestId: "x"}))
      .rejects.toThrow(/requestId/);
  });
});

describe("audit corrections 4 and 5 — stale confirmations", () => {
  const publishV2 = async (videoId) => {
    const v2 = await call(vid.createVideoVersion, "admin-1", {videoId});
    await uploadFake(videoId, v2.versionId);
    await call(govern.setVideoVersionDetails, "admin-1", {videoId,
      versionId: v2.versionId,
      description: "SYNTHETIC description.",
      learningObjectives: ["SYNTHETIC objective"]});
    await call(vid.submitVideoForReview, "admin-1", {videoId,
      versionId: v2.versionId});
    await call(vid.recordVideoDecision, "admin-2", {videoId,
      versionId: v2.versionId, versionNumber: 2, decision: "approved",
      inPersonReview: {reviewerName: "SYNTHETIC", capacity:
        "qualityAnalyst", reviewedAt: new Date().toISOString()}});
    await call(vid.publishVideoVersion, "admin-1", {videoId,
      versionId: v2.versionId});
    return v2.versionId;
  };

  test("a late stale-marking transaction never marks a confirmation the " +
    "Safety Officer has meanwhile renewed", async () => {
    const {scheduleId, entryId} = await scheduleEntry();
    const {videoId, versionId: v1} = await publishedVideo();
    await review("so-1", scheduleId, entryId, {route: "video", videoId,
      versionId: v1, languages: ["en"]});
    const v2 = await publishV2(videoId);
    await review("so-1", scheduleId, entryId, {route: "video", videoId,
      versionId: v2, languages: ["en"]});
    const ref = db.doc(`${O}/work_schedules/${scheduleId}/safety_reviews/` +
      entryId);
    const marked = await rev.markConfirmationStaleIfCurrent(ref, {
      organizationId: ORG, scheduleId, entryId, versionId: v1,
      reason: "videoSuperseded", actorUid: "admin-1"});
    expect(marked).toBe(false);
    expect((await ref.get()).data().confirmation).toMatchObject({
      versionId: v2, stale: false});
    expect(await rev.markConfirmationStaleIfCurrent(ref, {organizationId:
      ORG, scheduleId, entryId, versionId: v2, reason: "videoWithdrawn",
    actorUid: "admin-1"})).toBe(true);
    expect(await rev.markConfirmationStaleIfCurrent(ref, {organizationId:
      ORG, scheduleId, entryId, versionId: v2, reason: "videoWithdrawn",
    actorUid: "admin-1"})).toBe(false);
  });

  test("a failed stale write is still reported stale by the week view, " +
    "the queue and the detail — and never blocks", async () => {
    const {scheduleId, entryId} = await scheduleEntry();
    const {videoId, versionId} = await publishedVideo();
    await review("so-1", scheduleId, entryId, {route: "video", videoId,
      versionId, languages: ["en"]});
    await publishV2(videoId);
    await db.doc(`${O}/work_schedules/${scheduleId}/safety_reviews/` +
      entryId).update({"confirmation.stale": false,
      "confirmation.staleReason": null});
    const view = await call(sch.getScheduleWeekView, "sm-1", {
      siteId: "site-1", weekStart: NEXT});
    expect(view.entries.find((e) => e.entryId === entryId).safetyReview
      .confirmationStale).toBe(true);
    const queue = (await call(rev.getSafetyReviewQueue, "so-1", {})).items;
    expect(queue.find((i) => i.entryId === entryId)
      .confirmationStaleReason).toBe("videoSuperseded");
    expect((await call(rev.getEntrySafetyReview, "so-1", {scheduleId,
      entryId})).review.confirmation.stale).toBe(true);
    expect((await status(scheduleId, entryId)).blocks).toEqual([]);
  });
});

describe("audit correction 6 — closure note reaches the Admin issue", () => {
  test("content only, with the Safety Officer's closing note", async () => {
    const {scheduleId, entryId} = await scheduleEntry();
    const {findingId} = await raise("so-1", scheduleId, entryId, {
      kind: "learningContent", category: "videoUnsuitable",
      text: "SYNTHETIC shows unsafe ladder use"});
    await call(rev.closeSafetyFinding, "so-1", {scheduleId, findingId,
      note: "SYNTHETIC: replaced by v2"});
    const issue = (await call(rev.listLearningContentIssues, "admin-1",
      {})).issues[0];
    expect(issue).toMatchObject({issueId: findingId, status: "closed",
      closeNote: "SYNTHETIC: replaced by v2"});
    for (const key of ["scheduleId", "weekStart", "entryId", "closedBy",
      "raisedBy", "crewUids"]) {
      expect(issue).not.toHaveProperty(key);
    }
    expect((await db.doc(`${O}/work_schedules/${scheduleId}/` +
      `safety_findings/${findingId}`).get()).data().closeNote)
      .toBe("SYNTHETIC: replaced by v2");
  });
});

describe("audit correction 7 — plan-version safety net (emulator)", () => {
  test("a review recorded against another baseline counts as awaiting " +
    "review in clearance, queue, detail and week view", async () => {
    const {scheduleId, entryId} = await scheduleEntry();
    await review("so-1", scheduleId, entryId);
    await db.doc(`${O}/work_schedules/${scheduleId}/safety_reviews/` +
      entryId).update({reviewedBaselineVersionId: "v-0"});
    expect((await status(scheduleId, entryId)).blocks)
      .toContain("awaitingSafetyReview");
    const item = (await call(rev.getSafetyReviewQueue, "so-1", {})).items
      .find((i) => i.entryId === entryId);
    expect(item.reviewStatus).toBe("pending");
    expect((await call(rev.getEntrySafetyReview, "so-1", {scheduleId,
      entryId})).review.status).toBe("pending");
    const view = await call(sch.getScheduleWeekView, "sm-1", {
      siteId: "site-1", weekStart: NEXT});
    expect(view.entries.find((e) => e.entryId === entryId).safetyReview
      .status).toBe("pending");
    await review("so-1", scheduleId, entryId);
    expect((await status(scheduleId, entryId)).blocks)
      .not.toContain("awaitingSafetyReview");
  });
});
