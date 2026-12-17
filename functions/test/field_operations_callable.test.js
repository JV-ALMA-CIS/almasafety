/**
 * P5 (bounded) — the R3 weekly schedule as the source of truth for daily
 * safety meetings, attendance and Pre-Start Checks
 * (`field_operations.ts`, `field_operations_callable.ts`, and the extended
 * `daily_safety_meeting_callable.ts` / `pre_start_check_callable.ts`).
 * RECORD-ONLY: nothing here blocks or clears work. SYNTHETIC fixtures
 * only; issued schedule weeks are seeded directly. Firestore emulator
 * (`npm run test:callables`).
 */

const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");

const PROJECT_ID = "jva-safety-rules-test";
const ORG = "org-jv";
const O = `organizations/${ORG}`;

let app;
let db;
let field;
let meetings;
let preStart;
let model;
let TODAY;
let WEEK;

beforeAll(() => {
  process.env.GCLOUD_PROJECT = PROJECT_ID;
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
  }
  app = getApps()[0] ?? initializeApp({projectId: PROJECT_ID});
  db = getFirestore(app);
  field = require("../lib/field_operations_callable");
  meetings = require("../lib/daily_safety_meeting_callable");
  preStart = require("../lib/pre_start_check_callable");
  model = require("../lib/field_operations");
  TODAY = require("../lib/field_day_context").todaysMeetingDate();
  WEEK = `site-1_${require("../lib/schedule_model").mondayOf(TODAY)}`;
});

afterAll(async () => {
  if (app) await deleteApp(app);
});

const call = (fn, uid, data) => fn.run({auth: {uid, token: {}},
  data: {organizationId: ORG, ...data}, rawRequest: {}});

/** Another day in the same week, for "not today" fixtures. */
function otherDay() {
  const d = new Date(`${TODAY}T12:00:00Z`);
  d.setUTCDate(d.getUTCDate() + (d.getUTCDay() === 0 ? -1 : 1));
  return d.toISOString().slice(0, 10);
}

const entry = (over) => ({
  activityItemId: "act-roof", activityName: "SYNTHETIC Roof sheets",
  kind: "normal", days: [TODAY], sequence: 1, foremanUid: "foreman-1",
  crewUids: ["worker-1", "worker-2"], trade: "Roofing",
  baselineVersionId: "v-1", status: "scheduled",
  requirements: {
    ahas: [{id: "aha-roof", title: "SYNTHETIC AHA roof"}],
    hazards: [{id: "hz-1", ahaId: "aha-roof", description: "Falls",
      riskRating: "High"}],
    controls: [
      {id: "c-1", hazardId: "hz-1", description: "Harness",
        controlType: "ppe"},
      {id: "c-2", hazardId: "hz-1", description: "Edge protection",
        controlType: "engineering"},
    ],
    ppe: ["Harness"],
  },
  ...over,
});

beforeEach(async () => {
  const collections = await db.listCollections();
  await Promise.all(collections.map((c) => db.recursiveDelete(c)));
  const person = async (uid, role, siteIds = ["site-1"], extra = {}) => {
    await db.doc(`users/${uid}`).set({uid, name: `SYNTHETIC ${uid}`,
      accountStatus: "active",
      ...(role === "admin" ? {platformRole: "admin"} : {}), ...extra});
    if (role !== "admin") {
      await db.doc(`users/${uid}/memberships/${ORG}`).set({
        organizationId: ORG, role, status: "active",
        siteIds: role === "siteManager" || role === "safetyOfficer" ?
          [] : siteIds});
    }
  };
  await person("foreman-1", "foreman");
  await person("foreman-2", "foreman");
  await person("foreman-x", "foreman", ["site-2"]);
  for (const w of ["worker-1", "worker-2", "worker-3", "worker-x"]) {
    await person(w, "worker");
  }
  await person("sm-1", "siteManager");
  await person("so-1", "safetyOfficer");
  await person("admin-1", "admin");
  await db.doc(O).set({name: "JV"});
  await db.doc(`${O}/sites/site-1`).set({organizationId: ORG,
    projectId: "project-1", name: "SYNTHETIC Site", status: "active"});

  const week = db.doc(`${O}/work_schedules/${WEEK}`);
  await week.set({organizationId: ORG, siteId: "site-1", status: "issued",
    weekStart: WEEK.split("_")[1]});
  await week.collection("entries").doc("e-roof").set(entry({}));
  await week.collection("entries").doc("e-weld").set(entry({
    activityItemId: "act-weld", activityName: "SYNTHETIC Welding",
    sequence: 2, crewUids: ["worker-3"], requirements: {
      ahas: [{id: "aha-weld", title: "SYNTHETIC AHA weld"}],
      hazards: [], controls: [], ppe: ["Welding mask"]}}));
  await week.collection("entries").doc("e-trench").set(entry({
    activityItemId: "act-trench", activityName: "SYNTHETIC Trench",
    sequence: 3, foremanUid: "foreman-2", crewUids: ["worker-x"]}));
  await week.collection("entries").doc("e-cancelled").set(entry({
    status: "cancelled", sequence: 4}));
  await week.collection("entries").doc("e-other-day").set(entry({
    days: [otherDay()], sequence: 5}));

  // R4 briefing requirements (one satisfied, one outstanding).
  await db.doc(`${O}/briefing_requirements/v-1_act-roof_worker-1`).set({
    status: "satisfied", workerUid: "worker-1"});
  await db.doc(`${O}/briefing_requirements/v-1_act-roof_worker-2`).set({
    status: "required", workerUid: "worker-2"});
});

const ref = (entryId) => ({scheduleId: WEEK, entryId});
const start = (uid, entries, siteId = "site-1") =>
  call(field.startScheduledMeeting, uid, {siteId, entries});
const meetingDoc = async (id) =>
  (await db.doc(`${O}/daily_safety_meetings/${id}`).get()).data();
const attend = (meetingId, workerId, status, extra = {}) =>
  call(meetings.recordMeetingAttendance, "foreman-1",
    {meetingId, workerId, status, ...extra});

// ===========================================================================
describe("today's field day comes from the issued schedule", () => {
  test("a Foreman sees only their own activities scheduled today, with " +
    "their crews and the crews' record-only statuses", async () => {
    await db.doc(`${O}/pre_start_checks/worker-1_${TODAY}`)
      .set({outcome: "go"});
    const day = await call(field.getMyFieldDay, "foreman-1", {});
    expect(day.date).toBe(TODAY);
    expect(day.sites).toHaveLength(1);
    const entries = day.sites[0].entries;
    expect(entries.map((e) => e.entryId)).toEqual(["e-roof", "e-weld"]);
    expect(entries[0].crew).toEqual([
      {uid: "worker-1", name: "SYNTHETIC worker-1", briefing: "satisfied",
        preStartOutcome: "go"},
      {uid: "worker-2", name: "SYNTHETIC worker-2", briefing: "required",
        preStartOutcome: null},
    ]);
    expect(entries[0]).toMatchObject({ppe: ["Harness"],
      stopWorkActive: false, ahas: [{id: "aha-roof"}]});
  });

  test("a Worker sees only the activities they are crew on", async () => {
    const day = await call(field.getMyFieldDay, "worker-3", {});
    expect(day.sites[0].entries.map((e) => e.entryId)).toEqual(["e-weld"]);
    expect(day.sites[0].entries[0].crew).toEqual([]);
    const none = await call(field.getMyFieldDay, "worker-x", {});
    expect(none.sites[0].entries.map((e) => e.entryId))
      .toEqual(["e-trench"]);
  });

  test("a draft week is not field work", async () => {
    await db.doc(`${O}/work_schedules/${WEEK}`).update({status: "draft"});
    expect((await call(field.getMyFieldDay, "foreman-1", {})).sites)
      .toEqual([]);
  });

  test("Site Managers and the Admin have no field day; the Safety " +
    "Officer sees every site's scheduled work", async () => {
    for (const uid of ["sm-1", "admin-1"]) {
      await expect(call(field.getMyFieldDay, uid, {})).rejects
        .toMatchObject({code: "permission-denied"});
    }
    const day = await call(field.getMyFieldDay, "so-1", {});
    expect(day.role).toBe("safetyOfficer");
    expect(day.sites).toHaveLength(1);
    expect(day.sites[0].entries.map((e) => e.entryId))
      .toEqual(["e-roof", "e-weld", "e-trench"]);
    expect(day.sites[0].entries[0].crew).toHaveLength(2);
  });
});

// ===========================================================================
describe("starting the schedule-linked meeting", () => {
  test("links the Foreman's scheduled activities with their crew, AHAs " +
    "and PPE; deterministic id", async () => {
    const r = await start("foreman-1", [ref("e-roof"), ref("e-weld")]);
    expect(r).toMatchObject({created: true, added: 2, status: "inProgress"});
    expect(r.id).toBe(model.scheduledMeetingId("site-1", TODAY,
      "foreman-1"));
    const m = await meetingDoc(r.id);
    expect(m).toMatchObject({source: "schedule", siteId: "site-1",
      projectId: "project-1", date: TODAY, foremanId: "foreman-1",
      activityIds: [], status: "inProgress",
      scheduleEntryIds: ["e-roof", "e-weld"], baselineAhaIds: [],
      supplementaryBriefings: []});
    expect(m.scheduleLinks[0]).toMatchObject({scheduleId: WEEK,
      entryId: "e-roof", activityItemId: "act-roof",
      crewUids: ["worker-1", "worker-2"], ppe: ["Harness"],
      ahas: [{id: "aha-roof", title: "SYNTHETIC AHA roof"}]});
    const audit = (await db.collection("audit_logs").get()).docs
      .map((d) => d.data().action);
    expect(audit).toContain("meeting.created");
  });

  test("repeated or concurrent starts never duplicate it; activities can " +
    "be added while in progress", async () => {
    const results = await Promise.all([1, 2, 3].map(() =>
      start("foreman-1", [ref("e-roof")])));
    expect(new Set(results.map((r) => r.id)).size).toBe(1);
    expect(results.filter((r) => r.created)).toHaveLength(1);
    const more = await start("foreman-1", [ref("e-roof"), ref("e-weld")]);
    expect(more).toMatchObject({created: false, added: 1});
    expect((await meetingDoc(more.id)).scheduleEntryIds)
      .toEqual(["e-roof", "e-weld"]);
    expect((await db.collection(`${O}/daily_safety_meetings`).get()).size)
      .toBe(1);
  });

  test("only the activity's own Foreman, at their own site, for work " +
    "scheduled today in an issued week", async () => {
    await expect(start("foreman-2", [ref("e-roof")])).rejects
      .toMatchObject({code: "permission-denied"});
    await expect(start("foreman-1", [ref("e-trench")])).rejects
      .toMatchObject({code: "permission-denied"});
    await expect(start("foreman-x", [ref("e-roof")])).rejects
      .toMatchObject({code: "permission-denied"});
    for (const uid of ["worker-1", "sm-1", "admin-1"]) {
      await expect(start(uid, [ref("e-roof")])).rejects
        .toMatchObject({code: "permission-denied"});
    }
    for (const id of ["e-cancelled", "e-other-day", "missing"]) {
      await expect(start("foreman-1", [ref(id)])).rejects
        .toMatchObject({code: "failed-precondition"});
    }
    await expect(start("foreman-1", [{scheduleId: "site-1_2020-01-06",
      entryId: "e-roof"}])).rejects.toMatchObject(
      {code: "failed-precondition"});
    await db.doc(`${O}/work_schedules/${WEEK}`).update({status: "draft"});
    await expect(start("foreman-1", [ref("e-roof")])).rejects
      .toMatchObject({code: "failed-precondition"});
  });

  test("the Safety Officer may start a meeting over any entry; no " +
    "Worker may, subcontractor or not",
  async () => {
    const officerStart = await start("so-1", [ref("e-trench")]);
    expect(officerStart).toMatchObject({created: true, status: "inProgress"});
    const officerMeeting = await meetingDoc(officerStart.id);
    expect(officerMeeting.foremanId).toBe("so-1");
    expect(officerMeeting.recorderDesignation).toBe("safetyOfficer");
    expect(officerMeeting.scheduleEntryIds).toEqual(["e-trench"]);

    await db.doc("users/sub-1").set({uid: "sub-1",
      name: "SYNTHETIC sub-1", accountStatus: "active"});
    await db.doc(`users/sub-1/memberships/${ORG}`).set({
      organizationId: ORG, role: "worker", workerType: "subcontractor",
      status: "active", siteIds: ["site-1"]});
    await db.doc(`${O}/work_schedules/${WEEK}/entries/e-roof`)
      .update({crewUids: ["worker-1", "worker-2", "sub-1"]});
    await expect(start("sub-1", [ref("e-roof")])).rejects
      .toMatchObject({code: "permission-denied"});
  });

  test("legacy activities and legacy AHAs cannot be added to it",
    async () => {
      const {id} = await start("foreman-1", [ref("e-roof")]);
      await expect(call(meetings.updateDailySafetyMeeting, "foreman-1",
        {id, activityIds: ["legacy-act"]})).rejects.toMatchObject(
        {code: "failed-precondition"});
      await expect(call(meetings.updateDailySafetyMeeting, "foreman-1",
        {id, ahaIds: ["legacy-ra"]})).rejects.toMatchObject(
        {code: "failed-precondition"});
    });
});

// ===========================================================================
describe("attendance against the scheduled crew", () => {
  test("crew members are recorded present, late (with a note) or absent, " +
    "linked to their scheduled activities", async () => {
    const {id} = await start("foreman-1", [ref("e-roof"), ref("e-weld")]);
    await attend(id, "worker-1", "present");
    await attend(id, "worker-2", "late", {note: "Arrived 07:20"});
    await attend(id, "worker-3", "absent", {note: "Sick"});
    const rec = async (w) => (await db.doc(
      `${O}/daily_safety_meetings/${id}/attendance/${w}`).get()).data();
    expect(await rec("worker-1")).toMatchObject({status: "present",
      entryIds: ["e-roof"], note: null});
    expect(await rec("worker-2")).toMatchObject({status: "late",
      note: "Arrived 07:20", entryIds: ["e-roof"]});
    expect(await rec("worker-3")).toMatchObject({status: "absent",
      note: "Sick", entryIds: ["e-weld"]});
  });

  test("a worker at the site but not on the crew cannot be recorded",
    async () => {
      const {id} = await start("foreman-1", [ref("e-roof")]);
      await expect(attend(id, "worker-x", "present")).rejects
        .toMatchObject({code: "failed-precondition"});
      await expect(attend(id, "worker-3", "present")).rejects
        .toMatchObject({code: "failed-precondition"});
      await expect(attend(id, "worker-1", "excused")).rejects
        .toMatchObject({code: "invalid-argument"});
      await expect(attend(id, "worker-1", "absent",
        {note: "x".repeat(301)})).rejects.toMatchObject(
        {code: "invalid-argument"});
    });

  test("a worker added to the crew after the meeting started can attend",
    async () => {
      const {id} = await start("foreman-1", [ref("e-roof")]);
      await db.doc(`${O}/work_schedules/${WEEK}/entries/e-roof`).update({
        crewUids: ["worker-1", "worker-2", "worker-3"]});
      await attend(id, "worker-3", "present");
    });

  test("a repeated (offline-replayed) mark is stored once", async () => {
    const {id} = await start("foreman-1", [ref("e-roof")]);
    await attend(id, "worker-1", "present");
    await attend(id, "worker-1", "present");
    expect((await db.collection(
      `${O}/daily_safety_meetings/${id}/attendance`).get()).size).toBe(1);
  });

  test("another Foreman cannot record on this meeting", async () => {
    const {id} = await start("foreman-1", [ref("e-roof")]);
    await expect(call(meetings.recordMeetingAttendance, "foreman-2",
      {meetingId: id, workerId: "worker-1", status: "present"})).rejects
      .toMatchObject({code: "permission-denied"});
  });
});

// ===========================================================================
describe("topics, plan AHAs, concerns and completion", () => {
  const topic = (id, pointId, extra = {}) =>
    call(meetings.saveMeetingForemanPoint, "foreman-1", {meetingId: id,
      pointId, title: "SYNTHETIC working at height", ...extra});
  const complete = (id, extra = {}) =>
    call(meetings.completeDailySafetyMeeting, "foreman-1", {id, ...extra});

  test("completion needs a topic and one covered plan AHA per scheduled " +
    "activity; the coverage is audited", async () => {
    const {id} = await start("foreman-1", [ref("e-roof"), ref("e-weld")]);
    await expect(complete(id)).rejects.toMatchObject(
      {code: "failed-precondition", message: expect.stringMatching(
        /meeting point/)});
    await topic(id, "topic00000001", {activityId: "e-roof"});
    await expect(complete(id)).rejects.toMatchObject(
      {code: "failed-precondition", message: expect.stringMatching(
        /SYNTHETIC Roof sheets, SYNTHETIC Welding/)});
    await call(field.setScheduledMeetingAhaCoverage, "foreman-1",
      {meetingId: id, ahaItemIds: ["aha-roof"]});
    await expect(complete(id)).rejects.toMatchObject(
      {message: expect.stringMatching(/SYNTHETIC Welding\./)});
    await expect(call(field.setScheduledMeetingAhaCoverage, "foreman-1",
      {meetingId: id, ahaItemIds: ["aha-elsewhere"]})).rejects
      .toMatchObject({code: "invalid-argument"});
    await call(field.setScheduledMeetingAhaCoverage, "foreman-1",
      {meetingId: id, ahaItemIds: ["aha-roof", "aha-weld"]});
    await complete(id, {crewOutcome: "go"});
    const m = await meetingDoc(id);
    expect(m).toMatchObject({status: "completed", crewOutcome: "go",
      baselineAhaIds: ["aha-roof", "aha-weld"]});
    const completed = (await db.collection("audit_logs")
      .where("action", "==", "meeting.completed").get()).docs[0].data();
    expect(completed.metadata).toMatchObject({
      scheduleEntryIds: ["e-roof", "e-weld"]});
    // Frozen after completion.
    await expect(call(field.setScheduledMeetingAhaCoverage, "foreman-1",
      {meetingId: id, ahaItemIds: []})).rejects.toMatchObject(
      {code: "failed-precondition"});
    await expect(start("foreman-1", [ref("e-roof")])).resolves
      .toMatchObject({created: false, added: 0, status: "completed"});
  });

  test("a topic or a concern may name one of its scheduled activities " +
    "only", async () => {
    const {id} = await start("foreman-1", [ref("e-roof")]);
    await expect(topic(id, "topic00000002", {activityId: "e-trench"}))
      .rejects.toBeDefined();
    const c = await call(meetings.addMeetingConcern, "foreman-1", {
      meetingId: id, description: "SYNTHETIC loose sheet",
      category: "safety", entryId: "e-roof"});
    expect((await db.doc(`${O}/daily_safety_meetings/${id}/concerns/` +
      c.id).get()).data()).toMatchObject({entryId: "e-roof"});
    await expect(call(meetings.addMeetingConcern, "foreman-1", {
      meetingId: id, description: "x", category: "safety",
      entryId: "e-trench"})).rejects.toMatchObject(
      {code: "invalid-argument"});
  });
});

// ===========================================================================
describe("supplementary briefings (a meeting record, never R4 evidence)",
  () => {
    const brief = (id, over = {}) => call(field.recordSupplementaryBriefing,
      "foreman-1", {meetingId: id, briefingId: "brief-0000001",
        entryId: "e-roof", topic: "SYNTHETIC new anchor points",
        workerUids: ["worker-1", "worker-2"],
        capturedAt: new Date().toISOString(), ...over});

    test("recorded for the activity's crew; idempotent; conflicting " +
      "replays refused", async () => {
      const {id} = await start("foreman-1", [ref("e-roof"), ref("e-weld")]);
      expect(await brief(id)).toMatchObject({alreadyRecorded: false});
      expect(await brief(id)).toMatchObject({alreadyRecorded: true});
      await expect(brief(id, {topic: "different"})).rejects
        .toMatchObject({code: "already-exists"});
      const m = await meetingDoc(id);
      expect(m.supplementaryBriefings).toHaveLength(1);
      expect(m.supplementaryBriefings[0]).toMatchObject({
        id: "brief-0000001", entryId: "e-roof",
        activityName: "SYNTHETIC Roof sheets", recordedBy: "foreman-1",
        workerUids: ["worker-1", "worker-2"], afterCompletion: false});
    });

    test("only the activity's crew, only the meeting's activities",
      async () => {
        const {id} = await start("foreman-1", [ref("e-roof")]);
        await expect(brief(id, {briefingId: "brief-0000002",
          workerUids: ["worker-3"]})).rejects.toMatchObject(
          {code: "invalid-argument"});
        await expect(brief(id, {briefingId: "brief-0000003",
          entryId: "e-weld", workerUids: ["worker-3"]})).rejects
          .toMatchObject({code: "invalid-argument"});
        await expect(call(field.recordSupplementaryBriefing, "foreman-2", {
          meetingId: id, briefingId: "brief-0000004", entryId: "e-roof",
          topic: "x", workerUids: ["worker-1"]})).rejects.toMatchObject(
          {code: "permission-denied"});
      });

    test("never touches R4 briefing requirements, acknowledgements or " +
      "alternative briefings; accepted after completion", async () => {
      const {id} = await start("foreman-1", [ref("e-roof")]);
      const before = (await db.doc(
        `${O}/briefing_requirements/v-1_act-roof_worker-2`).get()).data();
      await call(meetings.saveMeetingForemanPoint, "foreman-1",
        {meetingId: id, pointId: "topic00000003", title: "SYNTHETIC"});
      await call(field.setScheduledMeetingAhaCoverage, "foreman-1",
        {meetingId: id, ahaItemIds: ["aha-roof"]});
      // A recording may be in the crew's own language: it needs a summary.
      await db.doc(`${O}/daily_safety_meetings/${id}/evidence/a-1`)
        .set({fileType: "audio/mp4"});
      await expect(call(meetings.completeDailySafetyMeeting, "foreman-1",
        {id})).rejects.toThrow(/short summary/);
      await call(meetings.setMeetingSummary, "foreman-1",
        {meetingId: id, summary: "SYNTHETIC what was said"});
      await call(meetings.completeDailySafetyMeeting, "foreman-1", {id});
      expect(await brief(id)).toMatchObject({alreadyRecorded: false});
      expect((await meetingDoc(id)).supplementaryBriefings[0]
        .afterCompletion).toBe(true);
      expect((await db.doc(
        `${O}/briefing_requirements/v-1_act-roof_worker-2`).get()).data())
        .toEqual(before);
      for (const col of ["alternative_briefings", "learning_acknowledgements",
        "video_playback"]) {
        expect((await db.collection(`${O}/${col}`).get()).size).toBe(0);
      }
    });
  });

// ===========================================================================
describe("Pre-Start Checks from the schedule", () => {
  const myCheck = (uid) => call(preStart.getMyPreStartCheck, uid, {});
  const answerAll = (questions, over = {}) => questions.map((q) =>
    ({questionId: q.id, answer: over[q.id]?.answer ?? "yes",
      note: over[q.id]?.note ?? null}));

  test("questions add each scheduled activity's PPE and controls; the " +
    "statuses are shown and snapshotted, never enforced", async () => {
    await db.doc(`${O}/stop_work_events/sw-1`).set({siteId: "site-1",
      status: "stopped", baselineActivityItemId: "act-roof"});
    await db.doc(`${O}/hazards/h-1`).set({siteId: "site-1",
      status: "reported"});
    await db.doc(`${O}/hazards/h-2`).set({siteId: "site-1",
      status: "closed"});
    await db.doc(`${O}/corrective_actions/ca-1`).set({assignedTo: "worker-2",
      status: "open"});
    await db.doc(`${O}/corrective_actions/ca-2`).set({assignedTo: "worker-2",
      status: "completed"});

    const view = await myCheck("worker-2");
    const ids = view.questions.map((q) => q.id);
    expect(ids).toEqual(expect.arrayContaining(["std-ppe", "std-fit",
      "ctl-e-roof"]));
    expect(view.questions.find((q) => q.id === "std-ppe").prompt)
      .toMatch(/SYNTHETIC Roof sheets: .*Harness/);
    expect(view.schedule).toEqual({
      entries: [expect.objectContaining({entryId: "e-roof",
        activityName: "SYNTHETIC Roof sheets", briefing: "required",
        ppe: ["Harness"], stopWorkActive: true, foremanUid: "foreman-1"})],
      openHazardsAtSite: 1, myOpenCorrectiveActions: 1});

    // A GO is still a GO: nothing here blocks (D-6, D-11 undecided).
    const r = await call(preStart.submitPreStartCheck, "worker-2",
      {answers: answerAll(view.questions)});
    expect(r.outcome).toBe("go");
    const check = (await db.doc(`${O}/pre_start_checks/worker-2_${TODAY}`)
      .get()).data();
    expect(check).toMatchObject({source: "schedule", siteId: "site-1",
      activityIds: [], fieldStatus: {openHazardsAtSite: 1,
        myOpenCorrectiveActions: 1}});
    expect(check.scheduleEntries[0]).toMatchObject({entryId: "e-roof",
      briefing: "required", stopWorkActive: true});
    expect(check.answers.map((a) => a.questionId)).toContain("ctl-e-roof");
  });

  test("missing PPE answered 'cannot fix' is the worker's own STOP, " +
    "attached to their Foreman's meeting only", async () => {
    const view = await myCheck("worker-1");
    await call(preStart.submitPreStartCheck, "worker-1", {answers:
      answerAll(view.questions, {"std-ppe": {answer: "cannotFix",
        note: "SYNTHETIC harness damaged"}})});
    const viewX = await myCheck("worker-x");
    await call(preStart.submitPreStartCheck, "worker-x", {answers:
      answerAll(viewX.questions, {"std-fit": {answer: "cannotFix",
        note: "SYNTHETIC unwell"}})});

    const {id} = await start("foreman-1", [ref("e-roof")]);
    const concerns = (await db.collection(
      `${O}/daily_safety_meetings/${id}/concerns`).get()).docs
      .map((d) => d.data());
    expect(concerns).toHaveLength(1);
    expect(concerns[0]).toMatchObject({reportedBy: "worker-1",
      source: "preStartCheck"});
    expect(concerns[0].description).toMatch(/harness damaged/);
    // worker-x's STOP waits for their own Foreman's meeting.
    expect((await db.doc(`${O}/pre_start_checks/worker-x_${TODAY}`).get())
      .data().concernId).toBeNull();
  });

  test("a STOP after the meeting started goes straight to it", async () => {
    const {id} = await start("foreman-1", [ref("e-roof")]);
    const view = await myCheck("worker-2");
    await call(preStart.submitPreStartCheck, "worker-2", {answers:
      answerAll(view.questions, {"std-fit": {answer: "cannotFix",
        note: "SYNTHETIC dizzy"}})});
    expect((await db.doc(`${O}/pre_start_checks/worker-2_${TODAY}`).get())
      .data().meetingId).toBe(id);
  });

  test("a duplicate (replayed) submission is refused; the first stands",
    async () => {
      const view = await myCheck("worker-3");
      await call(preStart.submitPreStartCheck, "worker-3",
        {answers: answerAll(view.questions)});
      await expect(call(preStart.submitPreStartCheck, "worker-3",
        {answers: answerAll(view.questions)})).rejects.toMatchObject(
        {code: "already-exists"});
    });

  test("a worker with nothing scheduled has no check (the retired " +
    "manual-activity fallback is gone)", async () => {
    await db.doc(`${O}/work_schedules/${WEEK}`).update({status: "draft"});
    await expect(myCheck("worker-1")).rejects.toThrow(
      /no scheduled work today/);
  });
});

// ===========================================================================
describe("historical and legacy records are untouched", () => {
  test("a legacy meeting (no schedule link) is a read-only record: " +
    "attendance history stays, it can no longer be completed",
  async () => {
    await db.doc(`${O}/daily_safety_meetings/legacy-1`).set({
      organizationId: ORG, projectId: "project-1", siteId: "site-1",
      date: TODAY, foremanId: "foreman-1", activityIds: [],
      meetingPointIds: [], status: "inProgress", concernCount: 0});
    await attend("legacy-1", "worker-x", "present");
    const rec = (await db.doc(
      `${O}/daily_safety_meetings/legacy-1/attendance/worker-x`).get())
      .data();
    expect(rec.entryIds).toBeUndefined();
    await call(meetings.saveMeetingForemanPoint, "foreman-1", {
      meetingId: "legacy-1", pointId: "topic00000009", title: "SYNTHETIC"});
    await expect(call(meetings.completeDailySafetyMeeting, "foreman-1",
      {id: "legacy-1"})).rejects.toMatchObject({message:
      expect.stringMatching(/retired manual-activity workflow/)});
    await expect(call(field.setScheduledMeetingAhaCoverage, "foreman-1",
      {meetingId: "legacy-1", ahaItemIds: []})).rejects.toMatchObject(
      {code: "failed-precondition"});
  });

  test("starting a schedule-linked meeting never changes an existing " +
    "historical meeting or check", async () => {
    await db.doc(`${O}/daily_safety_meetings/old-1`).set({
      organizationId: ORG, siteId: "site-1", date: "2026-01-05",
      foremanId: "foreman-1", activityIds: ["legacy-act"],
      status: "completed"});
    await db.doc(`${O}/pre_start_checks/worker-1_2026-01-05`).set({
      siteId: "site-1", date: "2026-01-05", outcome: "stop",
      workerUid: "worker-1"});
    const before = [
      (await db.doc(`${O}/daily_safety_meetings/old-1`).get()).data(),
      (await db.doc(`${O}/pre_start_checks/worker-1_2026-01-05`).get())
        .data(),
    ];
    await start("foreman-1", [ref("e-roof")]);
    expect([
      (await db.doc(`${O}/daily_safety_meetings/old-1`).get()).data(),
      (await db.doc(`${O}/pre_start_checks/worker-1_2026-01-05`).get())
        .data(),
    ]).toEqual(before);
  });
});


// ===================================================== R4/P5 completion (C)
describe("meeting record: summary and site-local time", () => {
  test("the Foreman sets the summary while in progress; validated; " +
    "audited; still editable after submission, frozen once accepted; " +
    "the local start time is kept",
  async () => {
    const {id} = await start("foreman-1", [ref("e-roof")]);
    expect((await meetingDoc(id)).startedLocalTime)
      .toMatch(/^([01]\d|2[0-3]):[0-5]\d$/);
    const set = (summary, uid = "foreman-1") =>
      call(meetings.setMeetingSummary, uid, {meetingId: id, summary});
    await expect(set("")).rejects.toMatchObject({code: "invalid-argument"});
    await expect(set("x".repeat(2001))).rejects.toMatchObject(
      {code: "invalid-argument"});
    await expect(set("SYNTHETIC", "foreman-2")).rejects.toMatchObject(
      {code: "permission-denied"});
    await set("SYNTHETIC covered anchor points and edge protection.");
    expect((await meetingDoc(id)).summary)
      .toBe("SYNTHETIC covered anchor points and edge protection.");
    const audits = await db.collection("audit_logs")
      .where("action", "==", "meeting.summarySet").get();
    expect(audits.size).toBe(1);
    await call(meetings.saveMeetingForemanPoint, "foreman-1",
      {meetingId: id, pointId: "topic00000009", title: "SYNTHETIC"});
    await call(field.setScheduledMeetingAhaCoverage, "foreman-1",
      {meetingId: id, ahaItemIds: ["aha-roof"]});
    await call(meetings.completeDailySafetyMeeting, "foreman-1", {id});
    // Submitted but not yet accepted: the recorder may still correct it.
    await set("changed later");
    expect((await meetingDoc(id)).summary).toBe("changed later");
    // Acceptance freezes the record.
    await db.doc(`${O}/daily_safety_meetings/${id}`)
      .update({review: {state: "accepted"}});
    await expect(set("too late")).rejects.toMatchObject(
      {code: "failed-precondition"});
  });
});

describe("late arrival and absence", () => {
  test("a late arrival's supplementary briefing is linked to their late " +
    "attendance; it is refused for someone not marked late; an absence " +
    "is kept with its reason", async () => {
    const {id} = await start("foreman-1", [ref("e-roof")]);
    await attend(id, "worker-1", "late", {note: "SYNTHETIC arrived 07:40"});
    await attend(id, "worker-2", "absent", {note: "SYNTHETIC sick"});
    const lateBrief = (workers, briefingId) =>
      call(field.recordSupplementaryBriefing, "foreman-1", {meetingId: id,
        briefingId, entryId: "e-roof", lateArrival: true,
        topic: "SYNTHETIC what was missed: anchor points",
        workerUids: workers});
    await expect(lateBrief(["worker-2"], "late-0000001")).rejects
      .toThrow(/late first/);
    await lateBrief(["worker-1"], "late-0000002");
    const att = (w) => db.doc(`${O}/daily_safety_meetings/${id}/` +
      `attendance/${w}`).get().then((d) => d.data());
    expect(await att("worker-1")).toMatchObject({status: "late",
      note: "SYNTHETIC arrived 07:40",
      supplementaryBriefingIds: ["late-0000002"]});
    expect(await att("worker-2")).toMatchObject({status: "absent",
      note: "SYNTHETIC sick"});
    expect((await meetingDoc(id)).supplementaryBriefings[0]).toMatchObject(
      {id: "late-0000002", lateArrival: true, workerUids: ["worker-1"]});
    // Re-marking keeps the link (merge, never dropped).
    await attend(id, "worker-1", "late", {note: "SYNTHETIC 07:45"});
    expect((await att("worker-1")).supplementaryBriefingIds)
      .toEqual(["late-0000002"]);
  });
});

describe("offline-safe sync: idempotency and explicit conflicts", () => {
  test("a meeting started offline replays once on the same day and is " +
    "refused explicitly on a later day", async () => {
    const body = {siteId: "site-1", entries: [ref("e-roof")]};
    const first = await call(field.startScheduledMeeting, "foreman-1",
      {...body, forDate: TODAY});
    const again = await call(field.startScheduledMeeting, "foreman-1",
      {...body, forDate: TODAY});
    expect(again).toMatchObject({id: first.id, created: false});
    await expect(call(field.startScheduledMeeting, "foreman-1",
      {...body, forDate: "2020-01-06"})).rejects.toThrow(
      /without signal.*not recorded/);
    expect((await db.collection(`${O}/daily_safety_meetings`).get()).size)
      .toBe(1);
  });

  test("a concern with the app's id is stored once; the same id with " +
    "other content is refused, never overwritten", async () => {
    const {id} = await start("foreman-1", [ref("e-roof")]);
    const add = (description) => call(meetings.addMeetingConcern,
      "foreman-1", {meetingId: id, concernId: "concern-0000001",
        description, category: "safety", entryId: "e-roof"});
    expect(await add("SYNTHETIC loose sheet")).not
      .toHaveProperty("alreadyRecorded", true);
    expect(await add("SYNTHETIC loose sheet")).toMatchObject(
      {alreadyRecorded: true});
    await expect(add("SYNTHETIC something else")).rejects.toMatchObject(
      {code: "already-exists"});
    const m = await meetingDoc(id);
    expect(m.concernCount).toBe(1);
    expect((await db.doc(`${O}/daily_safety_meetings/${id}/concerns/` +
      "concern-0000001").get()).data().description)
      .toBe("SYNTHETIC loose sheet");
  });

  test("attendance changed meanwhile is never silently overwritten",
    async () => {
      const {id} = await start("foreman-1", [ref("e-roof")]);
      // Phone A (offline) saw no record and marks present.
      await attend(id, "worker-1", "present", {basisStatus: "none"});
      // Phone B, also from "none", says absent: refused, explains.
      await expect(attend(id, "worker-1", "absent",
        {basisStatus: "none"})).rejects.toMatchObject({code: "aborted"});
      // The same mark replayed is harmless.
      expect(await attend(id, "worker-1", "present",
        {basisStatus: "none"})).toMatchObject({alreadyRecorded: true});
      // From what is stored now, a deliberate change is accepted.
      await attend(id, "worker-1", "late", {basisStatus: "present"});
      const doc = (await db.doc(`${O}/daily_safety_meetings/${id}/` +
        "attendance/worker-1").get()).data();
      expect(doc.status).toBe("late");
      const trail = (await db.collection("audit_logs")
        .where("action", "==", "meeting.attendanceRecorded").get()).docs
        .map((d) => d.data().metadata.after.status);
      expect(trail.sort()).toEqual(["late", "present"]);
    });
});

describe("D7: learning never blocks the field meeting", () => {
  test("a crew member with an outstanding R4 briefing is still marked " +
    "present, and the meeting completes", async () => {
    const {id} = await start("foreman-1", [ref("e-roof")]);
    expect((await db.doc(`${O}/briefing_requirements/v-1_act-roof_worker-2`)
      .get()).data().status).toBe("required");
    await attend(id, "worker-2", "present");
    await call(meetings.saveMeetingForemanPoint, "foreman-1",
      {meetingId: id, pointId: "topic00000011", title: "SYNTHETIC"});
    await call(field.setScheduledMeetingAhaCoverage, "foreman-1",
      {meetingId: id, ahaItemIds: ["aha-roof"]});
    expect(await call(meetings.completeDailySafetyMeeting, "foreman-1",
      {id})).toMatchObject({status: "completed"});
    // Attendance never satisfies learning either.
    expect((await db.doc(`${O}/briefing_requirements/v-1_act-roof_worker-2`)
      .get()).data().status).toBe("required");
  });
});

// ===================================================== R4/P5 completion (D)
describe("Site Manager review: submissions, return, resubmission", () => {
  let review;
  beforeAll(() => {
    review = require("../lib/meeting_review_callable");
  });

  /** Starts and completes foreman-1's meeting with one late crew member. */
  async function submitted() {
    const {id} = await start("foreman-1", [ref("e-roof")]);
    await attend(id, "worker-1", "present");
    await attend(id, "worker-2", "late", {note: "SYNTHETIC 07:40"});
    await call(meetings.setMeetingSummary, "foreman-1", {meetingId: id,
      summary: "SYNTHETIC first summary"});
    await call(meetings.saveMeetingForemanPoint, "foreman-1",
      {meetingId: id, pointId: "topic00000021", title: "SYNTHETIC"});
    await call(field.setScheduledMeetingAhaCoverage, "foreman-1",
      {meetingId: id, ahaItemIds: ["aha-roof"]});
    await call(meetings.completeDailySafetyMeeting, "foreman-1", {id});
    return id;
  }
  const sub = (id, n) => db.doc(`${O}/daily_safety_meetings/${id}/` +
    `submissions/${n}`).get().then((d) => d.data());

  test("each completion is an immutable submission; the Safety Officer " +
    "edits and publishes it; the Site Manager returns it with a reason, " +
    "it is corrected, resubmitted, published and accepted — the " +
    "original is kept", async () => {
    const id = await submitted();
    let m = await meetingDoc(id);
    expect(m).toMatchObject({status: "completed", submissionCount: 1,
      review: {state: "submitted", submissionNumber: 1}});
    const first = await sub(id, 1);
    expect(first).toMatchObject({submissionNumber: 1,
      submittedBy: "foreman-1", answersCorrection: null,
      meeting: {summary: "SYNTHETIC first summary", status: "completed",
        baselineAhaIds: ["aha-roof"]}});
    expect(first.attendance.map((a) => [a.id, a.status]).sort())
      .toEqual([["worker-1", "present"], ["worker-2", "late"]]);
    expect(first.foreman_points).toHaveLength(1);

    // The Site Manager cannot act before Safety Officer publication.
    await expect(call(review.returnMeetingForCorrection, "sm-1",
      {meetingId: id, reason: "too soon"})).rejects.toMatchObject(
      {code: "failed-precondition"});

    // The Safety Officer reviews: edits the summary (audited), then
    // publishes — freezing the published snapshot exactly as published.
    await call(meetings.setMeetingSummary, "so-1", {meetingId: id,
      summary: "SYNTHETIC officer-edited summary"});
    await call(review.publishDailySafetyMeeting, "so-1", {meetingId: id});
    m = await meetingDoc(id);
    expect(m.review).toMatchObject({state: "published",
      submissionNumber: 1, publishedBy: "so-1"});
    const publication1 = await db.doc(`${O}/daily_safety_meetings/${id}/` +
      "publications/1").get().then((d) => d.data());
    expect(publication1).toMatchObject({publicationNumber: 1,
      publishedBy: "so-1",
      meeting: {summary: "SYNTHETIC officer-edited summary"}});
    // The original submission snapshot still holds the recorder's words.
    expect((await sub(id, 1)).meeting.summary)
      .toBe("SYNTHETIC first summary");

    await call(review.returnMeetingForCorrection, "sm-1", {meetingId: id,
      reason: "SYNTHETIC worker-2 was absent, not late"});
    m = await meetingDoc(id);
    expect(m).toMatchObject({status: "inProgress",
      correction: {reason: "SYNTHETIC worker-2 was absent, not late",
        returnedBy: "sm-1", submissionNumber: 1},
      review: {state: "returned", by: "sm-1"}});
    expect(m.returns).toHaveLength(1);

    // The Foreman corrects through the ordinary, audited callables.
    await attend(id, "worker-2", "absent", {note: "SYNTHETIC sick",
      basisStatus: "late"});
    await call(meetings.setMeetingSummary, "foreman-1", {meetingId: id,
      summary: "SYNTHETIC corrected summary"});
    await call(meetings.completeDailySafetyMeeting, "foreman-1", {id});
    m = await meetingDoc(id);
    expect(m).toMatchObject({status: "completed", submissionCount: 2,
      correction: null, review: {state: "submitted", submissionNumber: 2}});
    const second = await sub(id, 2);
    expect(second.answersCorrection).toMatchObject({
      reason: "SYNTHETIC worker-2 was absent, not late"});
    expect(second.meeting.summary).toBe("SYNTHETIC corrected summary");
    expect(second.attendance.find((a) => a.id === "worker-2").status)
      .toBe("absent");
    // Submission 1 is untouched.
    expect(await sub(id, 1)).toEqual(first);

    // The Site Manager still cannot accept before publication again.
    await expect(call(review.acceptMeetingReview, "sm-1",
      {meetingId: id})).rejects.toMatchObject(
      {code: "failed-precondition"});
    await call(review.publishDailySafetyMeeting, "so-1", {meetingId: id});
    const publication2 = await db.doc(`${O}/daily_safety_meetings/${id}/` +
      "publications/2").get().then((d) => d.data());
    expect(publication2.meeting.summary)
      .toBe("SYNTHETIC corrected summary");

    await call(review.acceptMeetingReview, "sm-1", {meetingId: id});
    expect((await meetingDoc(id)).review).toMatchObject({state: "accepted",
      submissionNumber: 2, by: "sm-1", publishedBy: "so-1"});
    const actions = (await db.collection("audit_logs")
      .where("targetDocId", "==", id).get()).docs
      .map((d) => d.data().action);
    expect(actions).toEqual(expect.arrayContaining(["meeting.completed",
      "meeting.published", "meeting.returnedForCorrection",
      "meeting.resubmitted", "meeting.reviewAccepted",
      "meeting.summarySet"]));
  });

  test("only the Safety Officer publishes; only the Site Manager " +
    "returns or accepts, and only once published; a reason is required",
  async () => {
    const id = await submitted();
    for (const uid of ["sm-1", "admin-1", "foreman-1", "worker-1"]) {
      await expect(call(review.publishDailySafetyMeeting, uid,
        {meetingId: id})).rejects.toMatchObject(
        {code: "permission-denied"});
    }
    // Unpublished: the Site Manager cannot return or accept yet.
    await expect(call(review.returnMeetingForCorrection, "sm-1",
      {meetingId: id, reason: "x"})).rejects.toMatchObject(
      {code: "failed-precondition"});
    await expect(call(review.acceptMeetingReview, "sm-1",
      {meetingId: id})).rejects.toMatchObject(
      {code: "failed-precondition"});

    await call(review.publishDailySafetyMeeting, "so-1", {meetingId: id});
    expect((await meetingDoc(id)).review.state).toBe("published");
    // The Safety Officer never returns or accepts.
    for (const fn of [review.returnMeetingForCorrection,
      review.acceptMeetingReview]) {
      await expect(call(fn, "so-1", {meetingId: id, reason: "x"}))
        .rejects.toMatchObject({code: "permission-denied"});
    }
    await expect(call(review.returnMeetingForCorrection, "sm-1",
      {meetingId: id, reason: " "})).rejects.toMatchObject(
      {code: "invalid-argument"});
    await call(review.acceptMeetingReview, "sm-1", {meetingId: id});
    await expect(call(review.returnMeetingForCorrection, "sm-1",
      {meetingId: id, reason: "late"})).rejects.toMatchObject(
      {code: "failed-precondition"});
    const {id: open} = await start("foreman-2", [ref("e-trench")]);
    await expect(call(review.acceptMeetingReview, "sm-1",
      {meetingId: open})).rejects.toMatchObject(
      {code: "failed-precondition"});
    await expect(call(review.publishDailySafetyMeeting, "so-1",
      {meetingId: open})).rejects.toMatchObject(
      {code: "failed-precondition"});
  });
});

describe("missing and overdue meetings from the schedule", () => {
  let review;
  let addDays;
  beforeAll(() => {
    review = require("../lib/meeting_review_callable");
    addDays = require("../lib/learning_assignments").addDays;
  });

  test("expected per site, Foreman and scheduled day; missing, overdue, " +
    "not started and in progress are told apart; no learning is shown",
  async () => {
    const yesterday = addDays(TODAY, -1);
    const weekY = `site-1_${require("../lib/schedule_model")
      .mondayOf(yesterday)}`;
    const wy = db.doc(`${O}/work_schedules/${weekY}`);
    await wy.set({organizationId: ORG, siteId: "site-1", status: "issued",
      weekStart: weekY.split("_")[1]}, {merge: true});
    await wy.collection("entries").doc("e-y1").set(entry({days: [yesterday],
      foremanUid: "foreman-1", sequence: 11}));
    await wy.collection("entries").doc("e-y2").set(entry({days: [yesterday],
      foremanUid: "foreman-2", crewUids: ["worker-x"], sequence: 12}));
    // foreman-1 started yesterday's meeting but never completed it.
    await db.doc(`${O}/daily_safety_meetings/` +
      `sched-site-1-${yesterday}-foreman-1`).set({organizationId: ORG,
      siteId: "site-1", projectId: "project-1", foremanId: "foreman-1",
      date: yesterday, status: "inProgress", source: "schedule"});
    await start("foreman-1", [ref("e-roof")]);

    const {rows, counts} = await call(review.getMeetingOversight, "so-1",
      {days: 3});
    const state = (date, f) => rows.find((r) => r.date === date &&
      r.foremanUid === f)?.state;
    expect(state(yesterday, "foreman-2")).toBe("missing");
    expect(state(yesterday, "foreman-1")).toBe("overdue");
    expect(state(TODAY, "foreman-1")).toBe("inProgress");
    expect(state(TODAY, "foreman-2")).toBe("notStarted");
    expect(rows[0].state).toBe("missing");
    expect(counts.missing).toBe(1);
    expect(rows.find((r) => r.foremanUid === "foreman-1").foremanName)
      .toBe("SYNTHETIC foreman-1");
    expect(JSON.stringify(rows)).not.toMatch(/briefing|learning/i);
    for (const uid of ["admin-1", "foreman-1", "worker-1"]) {
      await expect(call(review.getMeetingOversight, uid, {})).rejects
        .toMatchObject({code: "permission-denied"});
    }
  });
});

describe("project induction blocks recording a daily meeting", () => {
  async function enforceInduction(inductForeman) {
    const {Timestamp} = require("firebase-admin/firestore");
    await db.doc(`${O}/induction_programmes/project-1`).set({
      currentVersionId: "iv-1", enforcementStartedAt: Timestamp.now(),
      awaitingSignOffUids: []});
    if (inductForeman) {
      await db.doc(`${O}/induction_records/project-1__foreman-1`).set({
        status: "inducted", versionId: "iv-1",
        inductedAt: Timestamp.now(), validUntil: null});
    }
  }

  test("a Foreman who has not completed project induction cannot " +
    "start today's meeting; the Safety Officer still can", async () => {
    await enforceInduction(false);
    await expect(start("foreman-1", [ref("e-roof")]))
      .rejects.toThrow(/induction/);
    const byOfficer = await start("so-1", [ref("e-roof")]);
    expect(byOfficer.id).toBeTruthy();
  });

  test("once inducted on the current version he can record again",
    async () => {
      await enforceInduction(true);
      const started = await start("foreman-1", [ref("e-roof")]);
      expect(started.id).toBeTruthy();
    });
});
