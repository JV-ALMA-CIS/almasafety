/**
 * Planning work in one step — `schedule_planning_callable.ts`.
 *
 * FIXTURES ARE SYNTHETIC. Requires `npm run test:callables` (emulators).
 */

const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");

const PROJECT_ID = "jva-safety-rules-test";
const ORG = "org-jv";
const O = `organizations/${ORG}`;

let app;
let db;
let sch;
let plan;
let crew;
// Pure date helpers — safe to load before the emulator settings.
const model = require("../lib/schedule_model");

beforeAll(() => {
  process.env.GCLOUD_PROJECT = PROJECT_ID;
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
  }
  app = getApps()[0] ?? initializeApp({projectId: PROJECT_ID});
  db = getFirestore(app);
  sch = require("../lib/schedule_callable");
  plan = require("../lib/schedule_planning_callable");
  crew = require("../lib/crew_callable");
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
  carriedFromVersionId: null, correctionCount: 0, ...extra}});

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
  item("act-blocked", "activity", "wp", {name: "SYNTHETIC blocked"}),
  item("act-unverified", "activity", "wp", {name: "SYNTHETIC unverified"},
    {verificationStatus: "unverified"}),
  item("act-withdrawn", "activity", "wp", {name: "SYNTHETIC withdrawn"},
    {status: "withdrawn"}),
];

async function seedVersion(versionId, items) {
  for (const i of items) {
    await db.doc(`${O}/safety_plans/plan-1/versions/${versionId}/items/` +
      i.id).set(i.data);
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
  await person("admin-1", "admin");
  await person("org-admin-1", "siteManager");
  await db.doc(`users/org-admin-1/memberships/${ORG}`).update({
    role: "admin",
  });
  await person("foreman-1", "foreman", ["site-1"]);
  await person("foreman-2", "foreman", ["site-1"]);
  await person("worker-1", "worker", ["site-1"]);
  await person("worker-2", "worker", ["site-1"]);
  await person("worker-3", "worker", ["site-2"]);
  await db.doc(O).set({name: "JV"});
  await db.doc(`${O}/projects/p-1`).set({organizationId: ORG,
    name: "SYNTHETIC project", status: "active"});
  await db.doc(`${O}/sites/site-1`).set({organizationId: ORG,
    projectId: "p-1", name: "SYNTHETIC site", status: "active",
    activeBaseline: {planId: "plan-1", versionId: "v-1", versionNumber: 1,
      blockedActivityItemIds: ["act-blocked"], outstandingGapCount: 1}});
  await db.doc(`${O}/sites/site-2`).set({organizationId: ORG,
    projectId: "p-1", name: "No baseline", status: "active"});
  await seedVersion("v-1", V1);
});

const plus = (from, days) => model.formatDay(new Date(
  model.parseDay(from).getTime() + days * 86400000));
const work = (uid, data = {}) => call(plan.scheduleWork, uid, {
  siteId: "site-1", submissionId: "sub-1", days: [day(0), day(2)],
  urgent: false, items: [{activityItemId: "act-1",
    foremanUids: ["foreman-1"]}], ...data});
const entriesOf = async (weekStart = NEXT) => (await db.collection(
  `${O}/work_schedules/site-1_${weekStart}/entries`).get()).docs
  .map((d) => ({id: d.id, ...d.data()}));
const setCrew = (foremanUid, workerUids) => call(crew.setForemanCrew,
  "sm-1", {siteId: "site-1", foremanUid, workerUids});

describe("scheduleWork", () => {
  test("only the Site Manager plans", async () => {
    for (const uid of ["so-1", "foreman-1", "worker-1", "admin-1",
      "org-admin-1"]) {
      await expect(work(uid)).rejects.toThrow(/permission/);
      await expect(call(plan.getScheduleOverview, uid, {weekStart: NEXT}))
        .rejects.toThrow(/permission/);
    }
  });

  test("several activities and Foremen at once, with each Foreman's own " +
    "crew and nobody picked by hand", async () => {
    await setCrew("foreman-1", ["worker-1"]);
    await setCrew("foreman-2", ["worker-2"]);
    const result = await work("sm-1", {urgent: true, items: [
      {activityItemId: "act-1", subActivities: ["Scaffold base"],
        foremanUids: ["foreman-1", "foreman-2"]},
      {activityItemId: "act-2", foremanUids: ["foreman-1"]},
      {name: "Clear the yard", foremanUids: []}]});
    expect(result).toEqual({created: 4, weeks: [NEXT],
      unpublished: [NEXT], skipped: [],
      leftOut: []});
    const entries = await entriesOf();
    const of = (activity, foreman) => entries.find((e) =>
      e.activityName === activity && e.foremanUid === foreman);
    expect(of("SYNTHETIC remove roof", "foreman-1")).toMatchObject({
      crewUids: ["worker-1"], subActivities: ["Scaffold base"],
      urgent: true, kind: "normal", days: [day(0), day(2)]});
    expect(of("SYNTHETIC remove roof", "foreman-2").crewUids)
      .toEqual(["worker-2"]);
    expect(of("Clear the yard", null)).toMatchObject({kind: "manual",
      assignmentStatus: "required", activityItemId: null});
    // Sub-activities are offered again next time.
    const catalogue = await call(sch.getSiteScheduleCatalogue, "sm-1",
      {siteId: "site-1"});
    expect(catalogue.activities.find((a) => a.activityItemId === "act-1")
      .subActivities).toEqual(["Scaffold base"]);
    // The Safety Officer is asked for the unplanned work's controls.
    const asked = (await db.collection(`${O}/notifications`)
      .where("recipientUid", "==", "so-1").get()).docs.map((d) => d.data());
    expect(asked).toHaveLength(1);
    expect(asked[0].message).toContain("Clear the yard");
  });

  test("any dates from today, across weeks, into a published week too",
    async () => {
      const today = model.todayInSiteZone();
      const dates = [today, plus(today, 1), plus(today, 20)];
      const weeks = [...new Set(dates.map(model.mondayOf))];
      const first = await work("sm-1", {days: dates});
      expect(first.weeks).toEqual(weeks);
      const all = (await Promise.all(weeks.map(entriesOf))).flat();
      expect(all.flatMap((e) => e.days).sort()).toEqual(dates);
      await call(sch.issueScheduleWeek, "sm-1",
        {scheduleId: `site-1_${weeks[0]}`});
      const second = await work("sm-1", {submissionId: "sub-2",
        days: [today], items: [{activityItemId: "act-2",
          foremanUids: ["foreman-1"]}]});
      expect(second).toMatchObject({created: 1, skipped: [],
        unpublished: []});
      for (const bad of [plus(today, -1), plus(today, 400), "soon"]) {
        await expect(work("sm-1", {days: [bad]})).rejects.toThrow(/date|day/);
      }
    });

  test("sending it twice adds nothing twice", async () => {
    await work("sm-1");
    expect(await work("sm-1")).toMatchObject({created: 0, skipped: []});
    expect(await entriesOf()).toHaveLength(1);
    const again = await work("sm-1", {submissionId: "sub-2"});
    expect(again.created).toBe(0);
    expect(again.skipped[0].reason).toContain("Already scheduled");
  });

  test("what cannot be scheduled is named and the rest is saved",
    async () => {
      const result = await work("sm-1", {items: [
        {activityItemId: "act-blocked", foremanUids: ["foreman-1"]},
        {activityItemId: "act-1", foremanUids: ["foreman-1", "worker-1"]}]});
      expect(result.created).toBe(1);
      expect(result.skipped.map((s) => s.activity)).toEqual([
        "SYNTHETIC blocked", "SYNTHETIC remove roof"]);
    });

  test("a stop of the whole site holds back every kind of work",
    async () => {
      await db.collection(`${O}/stop_work_events`).add({organizationId: ORG,
        siteId: "site-1", status: "stopped"});
      const result = await work("sm-1", {items: [{activityItemId: "act-1"},
        {name: "Clear the yard"}]});
      expect(result.created).toBe(0);
      expect(result.skipped).toHaveLength(2);
    });

  test("Workers without induction are left out by name, not the crew",
    async () => {
      const {Timestamp} = require("firebase-admin/firestore");
      await setCrew("foreman-1", ["worker-1", "worker-2"]);
      await db.doc(`${O}/induction_programmes/p-1`).set({
        currentVersionId: "iv-1", enforcementStartedAt: Timestamp.now(),
        awaitingSignOffUids: []});
      for (const uid of ["foreman-1", "worker-2"]) {
        await db.doc(`${O}/induction_records/p-1__${uid}`).set({
          status: "inducted", versionId: "iv-1",
          inductedAt: Timestamp.now(), validUntil: null});
      }
      const result = await work("sm-1", {items: [{activityItemId: "act-1",
        foremanUids: ["foreman-1", "foreman-2"]}]});
      expect(result).toMatchObject({created: 1, leftOut: ["Name worker-1"]});
      expect(result.skipped[0]).toMatchObject({foreman: "Name foreman-2"});
      expect(result.skipped[0].reason).toContain("induction");
      expect((await entriesOf())[0].crewUids).toEqual(["worker-2"]);
    });
});

describe("controls for work that is not in the Safety Plan", () => {
  test("only a Safety Officer sets them, for that kind of work only",
    async () => {
      await work("sm-1", {items: [{name: "Clear the yard",
        foremanUids: ["foreman-1"]}, {activityItemId: "act-1"}]});
      const entries = await entriesOf();
      const check = (uid, kind, controls = "SYNTHETIC gloves") => call(
        plan.checkManualActivity, uid, {scheduleId: `site-1_${NEXT}`,
          entryId: entries.find((e) => e.kind === kind).id, controls});
      for (const uid of ["sm-1", "foreman-1", "worker-1", "admin-1"]) {
        await expect(check(uid, "manual")).rejects.toThrow(/permission/);
      }
      await expect(check("so-1", "normal")).rejects.toThrow(/not in the/);
      await expect(check("so-1", "manual", " ")).rejects.toThrow();
      await check("so-1", "manual");
      expect((await entriesOf()).find((e) => e.kind === "manual")
        .manualCheck).toMatchObject({controls: "SYNTHETIC gloves",
        byUid: "so-1", byName: "Name so-1"});
    });
});

describe("getScheduleOverview", () => {
  test("every active site's week at a glance", async () => {
    await work("sm-1", {urgent: true, items: [{activityItemId: "act-1",
      foremanUids: ["foreman-1"]}, {activityItemId: "act-2"}]});
    const {sites} = await call(plan.getScheduleOverview, "sm-1",
      {weekStart: NEXT});
    const first = sites.find((s) => s.siteId === "site-1");
    expect(first).toMatchObject({
      siteId: "site-1", status: "draft", hasPlan: true, activities: 2,
      needForeman: 1, urgent: 2});
    // What the calendar draws.
    expect(first.work).toHaveLength(2);
    expect(first.work).toContainEqual({name: "SYNTHETIC remove roof",
      days: [day(0), day(2)], urgent: true, needsForeman: false});
    expect(sites.find((s) => s.siteId === "site-2")).toMatchObject({
      status: "notStarted", hasPlan: false, activities: 0});
  });
});
