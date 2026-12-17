const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");
const {createHash} = require("crypto");
const {setAiProviderForTesting} = require("../lib/ai_extraction_provider");

const PROJECT_ID = "jva-safety-rules-test";
const ORG = "org-briefings";
const O = `organizations/${ORG}`;
let app;
let db;
let briefing;

test("briefing reminder slots point at today's and tomorrow's work", () => {
  const {briefingDayForSlot} = require("../lib/daily_briefing_callable");
  expect(briefingDayForSlot("2026-12-06", "morning")).toBe("2026-12-06");
  expect(briefingDayForSlot("2026-12-06", "evening")).toBe("2026-12-07");
  expect(briefingDayForSlot("2026-12-31", "evening")).toBe("2027-01-01");
});

beforeAll(() => {
  process.env.GCLOUD_PROJECT = PROJECT_ID;
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
  }
  app = getApps()[0] ?? initializeApp({projectId: PROJECT_ID});
  db = getFirestore(app);
  briefing = require("../lib/daily_briefing_callable");
});

afterAll(async () => {
  setAiProviderForTesting(null);
  if (app) await deleteApp(app);
});

beforeEach(async () => {
  const collections = await db.listCollections();
  await Promise.all(collections.map((collection) =>
    db.recursiveDelete(collection)));
  await db.doc(O).set({name: "SYNTHETIC organization"});
  const account = async (uid, role, siteIds = []) => {
    await db.doc(`users/${uid}`).set({uid, name: `Synthetic ${uid}`,
      accountStatus: "active", ...(role === "admin" ?
        {platformRole: "admin"} : {})});
    if (role !== "admin") {
      await db.doc(`users/${uid}/memberships/${ORG}`).set({
        organizationId: ORG, role, status: "active", siteIds,
      });
    }
  };
  await account("officer", "safetyOfficer");
  await account("manager", "siteManager");
  await account("foreman", "foreman", ["site-1"]);
  await account("worker", "worker", ["site-1"]);
  await account("outsider", "worker", ["site-2"]);
  await account("admin", "admin");
  await db.doc(`${O}/sites/site-1`).set({organizationId: ORG,
    activeBaseline: {planId: "plan-1", versionId: "v-1"}});
});

const call = (fn, uid, data) => fn.run({auth: {uid, token: {}},
  data: {organizationId: ORG, siteId: "site-1", ...data}, rawRequest: {}});

function briefingData(extra = {}) {
  const source = "SYNTHETIC adopted AHA";
  const sourceHash = createHash("sha256").update(`${source}|worker`)
    .digest("hex");
  return {organizationId: ORG, siteId: "site-1", day: "2026-12-07",
    scheduleId: "site-1_2026-12-07", entryId: "entry-1",
    baselineVersionId: "v-1", activityItemId: "act-1",
    activityName: "SYNTHETIC roofing", recipients: ["worker"],
    sourceHash, source,
    status: "proposed", english: "SYNTHETIC English instruction",
    kiswahili: "Maelekezo ya Kiswahili ya mfano",
    visualMappings: [{visualId: "fall_protection",
      control: "SYNTHETIC guard rail"}], reviewedBy: null, ...extra};
}

describe("daily visual briefings", () => {
  test("briefing safety basis requires adopted, verified AHA, hazard and " +
    "control", () => {
    const source = [
      {id: "aha", type: "aha", parentItemId: "activity",
        status: "active", verificationStatus: "verified"},
      {id: "hazard", type: "hazard", parentItemId: "aha",
        status: "active", verificationStatus: "verified"},
      {id: "control", type: "control", parentItemId: "hazard",
        status: "active", verificationStatus: "verified"},
    ];
    expect(briefing.hasVerifiedBriefingBasis(source)).toBe(true);
    expect(briefing.hasVerifiedBriefingBasis(source.slice(0, 2))).toBe(false);
    expect(briefing.hasVerifiedBriefingBasis(source.map((item) =>
      item.id === "control" ? {...item, verificationStatus: "unverified"} :
        item))).toBe(false);
  });

  test("Sunday preparation creates drafts from issued work and verified AHA",
    async () => {
      const {setAiProviderForTesting} =
        require("../lib/ai_extraction_provider");
      setAiProviderForTesting({name: "synthetic", model: "test", location: null,
        extract: async () => ({rawText: JSON.stringify({
          english: "SYNTHETIC English instruction",
          kiswahili: "Maelekezo ya Kiswahili ya mfano",
          visualMappings: [{visualId: "fall_protection",
            control: "SYNTHETIC guard rail"}],
        })})});
      await db.doc(`${O}/safety_plans/plan-1/versions/v-1/items/act-1`)
        .set({type: "activity", parentItemId: "wp-1", status: "active",
          verificationStatus: "verified", fields: {name: "SYNTHETIC roofing"}});
      await db.doc(`${O}/safety_plans/plan-1/versions/v-1/items/aha-1`)
        .set({type: "aha", parentItemId: "act-1", status: "active",
          verificationStatus: "verified", fields: {title: "SYNTHETIC AHA"}});
      await db.doc(`${O}/safety_plans/plan-1/versions/v-1/items/hz-1`)
        .set({type: "hazard", parentItemId: "aha-1", status: "active",
          verificationStatus: "verified",
          fields: {description: "SYNTHETIC fall"}});
      await db.doc(`${O}/safety_plans/plan-1/versions/v-1/items/ctl-1`)
        .set({type: "control", parentItemId: "hz-1", status: "active",
          verificationStatus: "verified",
          fields: {description: "SYNTHETIC guard rail"}});
      await db.doc(
        `${O}/work_schedules/site-1_2026-12-07`).set({
        status: "issued", siteId: "site-1", weekStart: "2026-12-07",
      });
      await db.doc(`${O}/work_schedules/site-1_2026-12-07/entries/entry-1`)
        .set({status: "scheduled", baselineVersionId: "v-1",
          activityItemId: "act-1", days: ["2026-12-07", "2026-12-08"],
          foremanUid: null, crewUids: ["worker"]});

      const result = await briefing.prepareNextWeekBriefings(
        new Date("2026-12-06T08:00:00Z"));
      expect(result.created).toBe(2);
      const saved = await db.collection(`${O}/sites/site-1/daily_briefings`)
        .get();
      expect(saved.docs.map((d) => d.data().status)).toEqual([
        "proposed", "proposed",
      ]);
      expect(saved.docs.map((d) => d.data().day).sort()).toEqual([
        "2026-12-07", "2026-12-08",
      ]);
      expect(saved.docs[0].data()).toEqual(expect.objectContaining({
        baselineVersionId: "v-1", recipients: ["worker"],
        kiswahili: "Maelekezo ya Kiswahili ya mfano",
      }));
      // Picture cards quote the verified plan.
      expect(saved.docs[0].data().cards).toEqual({hazards: [
        {hazard: "SYNTHETIC fall", controls: ["SYNTHETIC guard rail"]}],
      ppe: []});
      const again = await briefing.prepareNextWeekBriefings(
        new Date("2026-12-06T08:00:00Z"));
      expect(again.created).toBe(0);
    });

  describe("the Safety Officer publishes in one step", () => {
    let ref;
    let checks;
    const entryPath =
      `${O}/work_schedules/site-1_2026-12-07/entries/entry-1`;
    const languageCheck = (issues) => {
      checks = 0;
      setAiProviderForTesting({name: "synthetic", model: "test",
        location: null, extract: async () => {
          checks++;
          if (issues instanceof Error) throw issues;
          return {rawText: JSON.stringify({issues})};
        }});
    };
    const review = (uid, data) => call(briefing.reviewDailyBriefing, uid,
      {briefingId: "brief-1", ...data});
    const stored = async () => (await ref.get()).data();
    const seen = async (uid) =>
      (await call(briefing.getDailyBriefings, uid, {})).briefings;

    beforeEach(async () => {
      languageCheck([]);
      ref = db.doc(`${O}/sites/site-1/daily_briefings/brief-1`);
      const source = "SYNTHETIC adopted AHA";
      const sourceHash = createHash("sha256")
        .update(`${source}|foreman,worker`).digest("hex");
      await ref.set(briefingData({recipients: ["worker", "foreman"],
        source, sourceHash}));
      await db.doc(`${O}/work_schedules/site-1_2026-12-07`).set({
        status: "issued",
      });
      await db.doc(entryPath).set({status: "scheduled",
        days: ["2026-12-07"], foremanUid: "foreman", crewUids: ["worker"]});
    });

    test("a briefing prepared before picture cards still shows its " +
      "hazards and controls", async () => {
      expect((await seen("officer"))[0].cards)
        .toEqual({hazards: [], ppe: []});
      await ref.update({source: JSON.stringify({hazards: ["SYNTHETIC dust"],
        controls: ["SYNTHETIC damp down"]})});
      expect((await seen("officer"))[0].cards).toEqual({ppe: [], hazards: [
        {hazard: "SYNTHETIC dust", controls: []},
        {hazard: "", controls: ["SYNTHETIC damp down"]}]});
      // The plan's own paperwork and section titles are never a card.
      await ref.update({cards: {ppe: ["Helmet", "Helmet"], hazards: [
        {hazard: "4. General controls", controls: ["SYNTHETIC clear routes",
          "Admin: Uploads Safety Plan and Gantt."]},
        {hazard: "Roles and responsibilities",
          controls: ["Adopt eligible proposals."]},
        {hazard: "SYNTHETIC dust", controls: ["SYNTHETIC damp down"]}]}});
      expect((await seen("officer"))[0].cards).toEqual({ppe: ["Helmet"],
        hazards: [{hazard: "", controls: ["SYNTHETIC clear routes"]},
          {hazard: "SYNTHETIC dust", controls: ["SYNTHETIC damp down"]}]});
    });

    test("publishing sends it to the crew; nobody else may", async () => {
      for (const uid of ["manager", "admin", "foreman", "worker"]) {
        await expect(review(uid, {decision: "publish"}))
          .rejects.toThrow(/permission/);
      }
      expect(await seen("worker")).toHaveLength(0);
      expect(await review("officer", {decision: "publish"}))
        .toEqual({status: "published", days: 1});
      expect(await stored()).toMatchObject({status: "published",
        reviewedBy: "officer"});

      expect(await seen("worker")).toHaveLength(1);
      await call(briefing.acknowledgeDailyBriefing, "worker",
        {briefingId: "brief-1"});
      await expect(call(briefing.getDailyBriefings, "outsider", {}))
        .rejects.toThrow(/permission/);
      expect(await seen("manager")).toHaveLength(1);
      expect((await seen("foreman"))[0]).toMatchObject({recipientCount: 2,
        acknowledgedCount: 1,
        recipientStatus: expect.arrayContaining([
          {uid: "worker", name: "Synthetic worker", acknowledged: true},
        ]), acknowledged: false});
      // A Foreman confirms too, and is told so.
      await call(briefing.acknowledgeDailyBriefing, "foreman",
        {briefingId: "brief-1", ready: true});
      expect((await seen("foreman"))[0]).toMatchObject({acknowledged: true,
        acknowledgedCount: 2});
      expect((await db.doc(`organizations/${ORG}/sites/site-1/` +
        "daily_briefings/brief-1/acknowledgements/foreman").get()).data())
        .toMatchObject({ready: true, workerUid: "foreman"});
      const audit = await db.collection("audit_logs").get();
      expect(audit.docs.map((d) => d.data().action).sort()).toEqual([
        "dailyBriefing.acknowledged", "dailyBriefing.acknowledged",
        "dailyBriefing.publish"]);
    });

    test("the other days of the same work are published with it", async () => {
      const first = await stored();
      const at = (id) => db.doc(`${O}/sites/site-1/daily_briefings/${id}`);
      await at("brief-2").set({...first, day: "2026-12-08"});
      await at("edited").set({...first, english: "SYNTHETIC different"});
      await at("other-work").set({...first, entryId: "entry-2"});
      expect(await review("officer", {decision: "publish",
        english: "SYNTHETIC corrected"}))
        .toEqual({status: "published", days: 2});
      expect((await at("brief-2").get()).data()).toMatchObject({
        status: "published", english: "SYNTHETIC corrected"});
      for (const id of ["edited", "other-work"]) {
        expect((await at(id).get()).data().status).toBe("proposed");
      }
    });

    test("a changed crew blocks publishing", async () => {
      await db.doc(entryPath).update({crewUids: ["outsider"]});
      await expect(review("officer", {decision: "publish"}))
        .rejects.toThrow(/schedule/);
      expect((await stored()).status).toBe("proposed");
    });

    test("language issues are shown before publishing; only edited text is " +
      "checked again", async () => {
      languageCheck(["SYNTHETIC: guard rail is missing in Kiswahili"]);
      expect(await review("officer", {decision: "publish"})).toEqual({
        status: "languageIssues",
        issues: ["SYNTHETIC: guard rail is missing in Kiswahili"]});
      expect((await stored()).status).toBe("proposed");
      expect((await seen("officer"))[0].kiswahiliCheck.result)
        .toBe("issues");
      await review("officer", {decision: "publish",
        confirmLanguageIssues: true});
      expect(checks).toBe(1);
      // The crew is told it was checked, not what was found.
      expect((await seen("worker"))[0].kiswahiliCheck)
        .toEqual({result: "issues", issues: []});
    });

    test("editing the Kiswahili is recorded and rechecked", async () => {
      await review("officer", {decision: "publish",
        kiswahili: "SYNTHETIC maneno mapya"});
      expect(checks).toBe(1);
      expect(await stored()).toMatchObject({
        kiswahili: "SYNTHETIC maneno mapya",
        kiswahiliSource: "aiEditedBySafetyOfficer",
        kiswahiliCheck: {result: "noIssues"}});
    });

    test("a failed check does not block the Safety Officer", async () => {
      languageCheck(new Error("SYNTHETIC outage"));
      expect(await review("officer", {decision: "publish"}))
        .toEqual({status: "published", days: 1});
      expect((await stored()).kiswahiliCheck.result).toBe("unavailable");
    });
  });

  test("daily text acknowledgement satisfies only its assigned activity",
    async () => {
      const ref = db.doc(`${O}/sites/site-1/daily_briefings/brief-1`);
      await ref.set(briefingData({status: "published"}));
      const requirement = db.doc(`${O}/briefing_requirements/req-1`);
      await requirement.set({status: "required", workerUid: "worker",
        siteId: "site-1", planId: "plan-1", baselineVersionId: "v-1",
        activityItemId: "act-1"});
      await call(briefing.acknowledgeDailyBriefing, "worker",
        {briefingId: "brief-1"});
      await call(briefing.acknowledgeDailyBriefing, "worker",
        {briefingId: "brief-1"});
      const acknowledgement = await ref.collection("acknowledgements")
        .doc("worker").get();
      expect(acknowledgement.exists).toBe(true);
      expect((await requirement.get()).data()).toEqual(expect.objectContaining({
        status: "satisfied",
        satisfiedBy: expect.objectContaining({kind: "dailyTextBriefing",
          briefingId: "brief-1"}),
        videoWatched: false,
      }));
      expect((await ref.get()).data().acknowledgedBy).toEqual(["worker"]);
      // Audit goes to the server-only top-level log, never under the org.
      const audit = await db.collection("audit_logs")
        .where("action", "==", "dailyBriefing.acknowledged").get();
      expect(audit.size).toBe(1);
      expect(audit.docs[0].data()).toMatchObject({organizationId: ORG,
        actorUid: "worker", targetDocId: "brief-1"});
      expect((await db.collection(`${O}/audit_logs`).get()).size).toBe(0);
    });

  test("07:00 delivery is idempotent and reconciles changed assignments",
    async () => {
      const {todayInSiteZone, mondayOf} = require("../lib/schedule_model");
      const day = todayInSiteZone(new Date());
      const weekStart = mondayOf(day);
      const scheduleId = `site-1_${weekStart}`;
      await db.doc(`${O}/work_schedules/${scheduleId}`).set({
        status: "issued", siteId: "site-1", weekStart,
      });
      const entryRef = db.doc(`${O}/work_schedules/${scheduleId}/entries/e-1`);
      await entryRef.set({status: "scheduled", days: [day],
        foremanUid: null, crewUids: ["worker"]});
      const source = "SYNTHETIC scheduled AHA briefing";
      const sourceHash = createHash("sha256").update(`${source}|worker`)
        .digest("hex");
      await db.doc(`${O}/sites/site-1/daily_briefings/d-1`).set({
        ...briefingData({status: "published", day, scheduleId, entryId: "e-1",
          source, sourceHash}),
      });

      const morningRun = new Date(`${day}T04:00:00.000Z`).toISOString();
      await briefing.deliverDailyBriefingNotifications.run({
        scheduleTime: morningRun,
      });
      await briefing.deliverDailyBriefingNotifications.run({
        scheduleTime: morningRun,
      });
      let notifications = await db.collection(`${O}/notifications`)
        .where("relatedEntityId", "==", "d-1").get();
      expect(notifications.size).toBe(1);
      expect(notifications.docs[0].data().route)
        .toBe("/briefings?dailyBriefing=d-1");

      const tomorrowDate = new Date(`${day}T12:00:00Z`);
      tomorrowDate.setUTCDate(tomorrowDate.getUTCDate() + 1);
      const tomorrow = tomorrowDate.toISOString().slice(0, 10);
      const tomorrowScheduleId = `site-1_${mondayOf(tomorrow)}`;
      await db.doc(`${O}/work_schedules/${tomorrowScheduleId}`).set({
        status: "issued", siteId: "site-1", weekStart: mondayOf(tomorrow),
      });
      await db.doc(`${O}/work_schedules/${tomorrowScheduleId}/entries/e-2`)
        .set({status: "scheduled", days: [tomorrow], foremanUid: null,
          crewUids: ["worker"]});
      await db.doc(`${O}/sites/site-1/daily_briefings/d-evening`).set({
        ...briefingData({status: "published", day: tomorrow,
          scheduleId: tomorrowScheduleId, entryId: "e-2", source, sourceHash}),
      });
      const eveningRun = new Date(`${day}T16:00:00.000Z`).toISOString();
      await briefing.deliverDailyBriefingNotifications.run({
        scheduleTime: eveningRun,
      });
      const eveningNotification = await db.collection(`${O}/notifications`)
        .where("relatedEntityId", "==", "d-evening").get();
      expect(eveningNotification.size).toBe(1);
      expect(eveningNotification.docs[0].data().title).toContain("tomorrow's");

      await db.doc(`${O}/sites/site-1/daily_briefings/d-2`).set({
        ...briefingData({status: "published", day, scheduleId, entryId: "e-1",
          source, sourceHash}),
      });
      await entryRef.update({crewUids: ["outsider"]});
      await briefing.deliverDailyBriefingNotifications.run({
        scheduleTime: morningRun,
      });
      const stale = await db.doc(`${O}/sites/site-1/daily_briefings/d-2`).get();
      expect(stale.data().status).toBe("stale");
      notifications = await db.collection(`${O}/notifications`)
        .where("relatedEntityId", "==", "d-2").get();
      expect(notifications.size).toBe(0);
    });

  test("future schedule edits preserve acknowledged briefings and notify " +
    "only active assigned crew", async () => {
    const {todayInSiteZone} = require("../lib/schedule_model");
    const dayDate = new Date(`${todayInSiteZone(new Date())}T12:00:00Z`);
    dayDate.setUTCDate(dayDate.getUTCDate() + 2);
    const day = dayDate.toISOString().slice(0, 10);
    const scheduleId = "site-1_week";
    const entryRef = db.doc(`${O}/work_schedules/${scheduleId}/entries/e-2`);
    await entryRef.set({siteId: "site-1", status: "scheduled", days: [day],
      foremanUid: null, crewUids: ["worker"]});
    const source = "SYNTHETIC future work";
    const sourceHash = createHash("sha256").update(`${source}|worker`)
      .digest("hex");
    const collection = `${O}/sites/site-1/daily_briefings`;
    await db.doc(`${collection}/unacknowledged`).set(briefingData({day,
      scheduleId, entryId: "e-2", source, sourceHash, status: "published"}));
    const acknowledged = db.doc(`${collection}/acknowledged`);
    await acknowledged.set(briefingData({day, scheduleId, entryId: "e-2",
      source, sourceHash, status: "published"}));
    await acknowledged.collection("acknowledgements").doc("worker").set({
      workerUid: "worker"});
    const before = await entryRef.get();
    await entryRef.update({days: [day, `${day}x`]});
    const after = await entryRef.get();
    await briefing.reconcileDailyBriefingsAfterScheduleChange.run({
      id: "synthetic-schedule-edit", data: {before, after},
      params: {orgId: ORG, siteId: "site-1", scheduleId, entryId: "e-2"},
    });
    expect((await db.doc(`${collection}/unacknowledged`).get()).data().status)
      .toBe("stale");
    expect((await acknowledged.get()).data().status).toBe("published");
    const sent = await db.collection(`${O}/notifications`)
      .where("title", "==", "Your upcoming work briefing changed").get();
    expect(sent.docs.map((doc) => doc.data().recipientUid)).toEqual(["worker"]);
  });
});
