/**
 * @jest-environment node
 *
 * Workers without a phone on their Foreman's device, each with their own
 * PIN; and the incident report's way to the Site Manager.
 */
const {deleteApp, initializeApp} = require("firebase-admin/app");
const {getFirestore, Timestamp} = require("firebase-admin/firestore");

const PROJECT_ID = "jva-safety-rules-test";
const ORG = "org-crew";
const O = `organizations/${ORG}`;
const TODAY = require("../lib/field_day_context").todaysMeetingDate();
const MONDAY = require("../lib/schedule_model").mondayOf(TODAY);
let app;
let db;
let fns;

beforeAll(() => {
  process.env.GCLOUD_PROJECT = PROJECT_ID;
  app = initializeApp({projectId: PROJECT_ID});
  db = getFirestore(app);
  fns = {
    ...require("../lib/crew_session"),
    ...require("../lib/login_pin_callable"),
    ...require("../lib/daily_briefing_callable"),
    ...require("../lib/pre_start_check_callable"),
    ...require("../lib/hazard_callable"),
    ...require("../lib/incident_callable"),
    ...require("../lib/incident_report_callable"),
  };
});

afterAll(async () => {
  if (app) await deleteApp(app);
});

async function person(uid, role, siteIds = []) {
  await db.doc(`users/${uid}`).set({uid, name: `Name ${uid}`,
    accountStatus: "active"});
  await db.doc(`users/${uid}/memberships/${ORG}`).set({
    organizationId: ORG, role, status: "active", siteIds});
}

beforeEach(async () => {
  const collections = await db.listCollections();
  await Promise.all(collections.map((c) => db.recursiveDelete(c)));
  await person("fm", "foreman", ["site-1"]);
  await person("fm-2", "foreman", ["site-1"]);
  await person("wk", "worker", ["site-1"]);
  await person("wk-sched", "worker", ["site-1"]);
  await person("wk-other", "worker", ["site-1"]);
  await person("officer", "safetyOfficer");
  await person("manager", "siteManager");
  await db.doc(`${O}/sites/site-1`).set({organizationId: ORG,
    projectId: "p-1", name: "Site"});
  await db.doc(`${O}/primary_crews/p-1__wk`).set({organizationId: ORG,
    projectId: "p-1", workerUid: "wk", foremanUid: "fm"});
  const week = db.doc(`${O}/work_schedules/site-1_${MONDAY}`);
  await week.set({organizationId: ORG, siteId: "site-1", status: "issued",
    weekStart: MONDAY});
  await week.collection("entries").doc("e-1").set({
    activityItemId: "act-1", activityName: "SYNTHETIC roofing",
    kind: "normal", days: [TODAY], sequence: 1, foremanUid: "fm",
    crewUids: ["wk", "wk-sched"], baselineVersionId: "v-1",
    status: "scheduled",
    requirements: {ppe: [], ahas: [], hazards: [], controls: []}});
  await db.doc(`${O}/sites/site-1/daily_briefings/b-1`).set({
    organizationId: ORG, siteId: "site-1", day: TODAY, status: "published",
    activityItemId: "act-1", activityName: "SYNTHETIC roofing",
    english: "E", kiswahili: "K", recipients: ["fm", "wk", "wk-sched"]});
});

const call = (fn, uid, data = {}) => fns[fn].run({
  auth: uid ? {uid, token: {}} : undefined,
  data: {organizationId: ORG, siteId: "site-1", ...data}, rawRequest: {}});

const incidentCall = (fn, uid, data = {}) => fns[fn].run({
  auth: {uid, token: {}},
  data: {organizationId: ORG, incidentId: "inc-1", ...data}, rawRequest: {}});

async function setPin(uid, pin = "1987", extra = {}) {
  return fns.setLoginPin.run({auth: {uid, token: {
    auth_time: Math.floor(Date.now() / 1000),
    firebase: {sign_in_provider: "password"}}},
  data: {pin, ...extra}, rawRequest: {}});
}

async function open(workerUid = "wk", pin = "1987") {
  const {id, secret} = await call("startCrewSession", "fm",
    {workerUid, pin});
  return {id, secret};
}

const audits = async (action) => (await db.collection("audit_logs").get())
  .docs.map((d) => d.data()).filter((a) => a.action === action);

describe("the crew on the Foreman's device", () => {
  test("lists the Foreman's crew and scheduled workers only", async () => {
    await setPin("wk", "1987", {trustDevice: false});
    const {workers} = await call("getCrewToday", "fm");
    expect(workers).toEqual([
      {uid: "wk", name: "Name wk", hasPin: true, briefingsToConfirm: 1,
        preStartOutcome: null},
      {uid: "wk-sched", name: "Name wk-sched", hasPin: false,
        briefingsToConfirm: 1, preStartOutcome: null},
    ]);
    for (const uid of ["wk", "officer", "manager", null]) {
      await expect(call("getCrewToday", uid)).rejects
        .toMatchObject({code: "permission-denied"});
    }
  });

  test("a PIN chosen there does not trust the Foreman's device", async () => {
    expect(await setPin("wk", "1987", {trustDevice: false}))
      .toEqual({saved: true});
    expect((await db.collection("login_pins/wk/devices").get()).size).toBe(0);
  });

  test("the worker's PIN confirms the briefing as the worker", async () => {
    await setPin("wk");
    const crewSession = await open();
    const seen = await call("getDailyBriefings", "fm", {crewSession});
    expect(seen.briefings).toHaveLength(1);
    expect(seen.briefings[0].acknowledged).toBe(false);
    expect(seen.briefings[0].recipientStatus).toEqual([]);
    await call("acknowledgeDailyBriefing", "fm",
      {crewSession, briefingId: "b-1", ready: true});
    const acks = `${O}/sites/site-1/daily_briefings/b-1/acknowledgements`;
    expect((await db.doc(`${acks}/wk`).get()).data()).toMatchObject({
      workerUid: "wk", ready: true, onForemanDevice: {foremanUid: "fm",
        foremanName: "Name fm", confirmedWith: "pin",
        sessionId: crewSession.id}});
    expect((await db.doc(`${acks}/fm`).get()).exists).toBe(false);
    const [entry] = await audits("dailyBriefing.acknowledged");
    expect(entry.actorUid).toBe("wk");
    const {workers} = await call("getCrewToday", "fm");
    expect(workers[0].briefingsToConfirm).toBe(0);
  });

  test("Pre-Start, hazard and incident are the worker's own", async () => {
    await setPin("wk");
    const crewSession = await open();
    const mine = await call("getMyPreStartCheck", "fm", {crewSession});
    await call("submitPreStartCheck", "fm", {crewSession,
      answers: mine.questions.map((q) => ({questionId: q.id,
        answer: "yes"}))});
    const check = (await db.doc(`${O}/pre_start_checks/wk_${TODAY}`).get())
      .data();
    expect(check).toMatchObject({workerUid: "wk", workerName: "Name wk",
      onForemanDevice: {foremanUid: "fm"}});
    await call("createHazard", "fm", {crewSession, hazardId: "hz-1",
      category: "other", kind: "hazard", description: "SYNTHETIC"});
    expect((await db.doc(`${O}/hazards/hz-1`).get()).data()).toMatchObject({
      reportedByUid: "wk", onForemanDevice: {foremanUid: "fm"}});
    await call("createIncident", "fm", {crewSession, incidentId: "inc-1",
      type: "injury", description: "SYNTHETIC",
      occurredAt: new Date().toISOString()});
    expect((await db.doc(`${O}/incidents/inc-1`).get()).data())
      .toMatchObject({reportedByUid: "wk",
        onForemanDevice: {foremanUid: "fm"}});
  });

  test("without a session nothing changes: a Foreman has no Pre-Start, and " +
    "their own record names no device", async () => {
    await expect(call("getMyPreStartCheck", "fm")).rejects
      .toMatchObject({code: "failed-precondition"});
    await call("acknowledgeDailyBriefing", "fm", {briefingId: "b-1"});
    const ack = (await db.doc(`${O}/sites/site-1/daily_briefings/b-1/` +
      "acknowledgements/fm").get()).data();
    expect(ack.onForemanDevice).toBeUndefined();
  });

  test("only for the Foreman's own people, and only with a PIN", async () => {
    await setPin("wk-other");
    await setPin("wk");
    await expect(open("wk-other")).rejects
      .toMatchObject({code: "permission-denied"});
    await expect(open("wk-sched")).rejects.toMatchObject({
      code: "failed-precondition", details: {reason: "no-pin"}});
    for (const uid of ["fm-2", "wk", "officer"]) {
      await expect(call("startCrewSession", uid, {workerUid: "wk",
        pin: "1987"})).rejects.toMatchObject({code: "permission-denied"});
    }
  });

  test("wrong PINs lock it, then need a new PIN", async () => {
    await setPin("wk");
    const tries = [];
    for (let i = 0; i < 5; i++) {
      tries.push(await open("wk", "5555").catch((e) => e.details.reason));
    }
    expect(tries).toEqual(["wrong-pin", "wrong-pin", "wrong-pin",
      "wrong-pin", "locked"]);
    await expect(open()).rejects.toMatchObject({code: "resource-exhausted"});
    const pinRef = db.doc("login_pins/wk");
    await pinRef.update({crewLockedUntil: Timestamp.fromMillis(1)});
    for (let i = 0; i < 5; i++) await open("wk", "5555").catch(() => null);
    await expect(open()).rejects.toMatchObject({
      details: {reason: "no-pin"}});
    await setPin("wk", "1990");
    expect((await open("wk", "1990")).id).toBeTruthy();
  });

  test("tries sent together are all counted", async () => {
    await setPin("wk");
    await Promise.all(Array.from({length: 5}, () =>
      open("wk", "5555").catch(() => null)));
    expect((await db.doc("login_pins/wk").get()).data().crewFailedAttempts)
      .toBe(5);
  });

  test("a session is refused when ended, expired, or not its own",
    async () => {
      await setPin("wk");
      const crewSession = await open();
      const use = (uid, data) => call("getDailyBriefings", uid, data);
      await expect(use("fm-2", {crewSession})).rejects
        .toMatchObject({code: "permission-denied"});
      await expect(use("fm", {crewSession: {...crewSession, secret: "x"}}))
        .rejects.toMatchObject({code: "permission-denied"});
      await expect(use("fm", {crewSession, siteId: "site-2"})).rejects
        .toMatchObject({code: "permission-denied"});
      await expect(use("fm", {crewSession: null})).rejects
        .toMatchObject({code: "invalid-argument"});
      const ref = db.doc(`crew_sessions/${crewSession.id}`);
      expect(JSON.stringify((await ref.get()).data()))
        .not.toContain(crewSession.secret);
      await ref.update({expiresAt: Timestamp.fromMillis(1)});
      await expect(use("fm", {crewSession})).rejects.toMatchObject({
        details: {reason: "crew-session-over"}});
      const second = await open();
      await call("endCrewSession", "fm", {crewSession: second});
      await expect(use("fm", {crewSession: second})).rejects.toMatchObject({
        details: {reason: "crew-session-over"}});
    });

  test("a Foreman taken off the site, or a suspended worker, ends it",
    async () => {
      await setPin("wk");
      const crewSession = await open();
      await db.doc("users/wk").update({accountStatus: "suspended"});
      await expect(call("getDailyBriefings", "fm", {crewSession})).rejects
        .toMatchObject({code: "permission-denied"});
      await db.doc("users/wk").update({accountStatus: "active"});
      await db.doc(`users/fm/memberships/${ORG}`).update({siteIds: []});
      await expect(call("getDailyBriefings", "fm", {crewSession})).rejects
        .toMatchObject({code: "permission-denied"});
    });
});

describe("from the reporter to the Site Manager", () => {
  beforeEach(async () => {
    await db.doc(`${O}/incidents/inc-1`).set({organizationId: ORG,
      projectId: "p-1", siteId: "site-1", reportedByUid: "wk",
      type: "injury", description: "What I saw", status: "reported"});
  });
  const incident = async () =>
    (await db.doc(`${O}/incidents/inc-1`).get()).data();
  const inbox = async (uid) => (await db.collectionGroup("notifications")
    .get()).docs.map((d) => d.data()).filter((n) => n.recipientUid === uid);

  test("the Foreman's actions carry both names", async () => {
    await fns.setOwnSafetyOfficerName.run({auth: {uid: "fm", token: {}},
      data: {organizationId: ORG, name: " Asha "}, rawRequest: {}});
    await incidentCall("recordIncidentActionsTaken", "fm",
      {text: "Area closed"});
    await incidentCall("recordIncidentActionsTaken", "fm", {text: "Fixed"});
    const data = await incident();
    expect(data.actionsTaken).toHaveLength(2);
    expect(data.actionsTaken[0]).toMatchObject({text: "Area closed",
      byName: "Name fm", safetyOfficerName: "Asha"});
    expect(data.description).toBe("What I saw");
    expect(await inbox("officer")).toHaveLength(2);
    expect(await inbox("manager")).toHaveLength(0);
  });

  test("the Safety Officer's report goes to the Site Manager", async () => {
    await incidentCall("saveIncidentReview", "officer", {text: "Draft"});
    expect((await incident()).sentToSiteManagerAt).toBeUndefined();
    expect(await inbox("manager")).toHaveLength(0);
    await incidentCall("saveIncidentReview", "officer",
      {text: "Final", send: true});
    const data = await incident();
    expect(data.officerReport).toMatchObject({text: "Final",
      byName: "Name officer"});
    expect(data.sentToSiteManagerAt).toBeTruthy();
    expect(data.description).toBe("What I saw");
    expect(await inbox("manager")).toHaveLength(1);
    expect((await audits("incident.reviewSent"))[0].metadata)
      .toEqual({before: "Draft", after: "Final"});
    await incidentCall("recordIncidentActionsTaken", "fm", {text: "More"});
    expect(await inbox("manager")).toHaveLength(2);
  });

  test("only the right people, and not once closed", async () => {
    for (const uid of ["wk", "manager", "officer"]) {
      await expect(incidentCall("recordIncidentActionsTaken", uid,
        {text: "x"})).rejects.toMatchObject({code: "permission-denied"});
    }
    for (const uid of ["wk", "manager", "fm"]) {
      await expect(incidentCall("saveIncidentReview", uid, {text: "x"}))
        .rejects.toMatchObject({code: "permission-denied"});
    }
    await person("fm-far", "foreman", ["site-9"]);
    await expect(incidentCall("recordIncidentActionsTaken", "fm-far",
      {text: "x"})).rejects.toMatchObject({code: "permission-denied"});
    await db.doc(`${O}/incidents/inc-1`).update({status: "closed"});
    await expect(incidentCall("saveIncidentReview", "officer", {text: "x"}))
      .rejects.toMatchObject({code: "failed-precondition"});
  });

  test("files must exist, stay after sending, and are the uploader's",
    async () => {
      const {getStorage} = require("firebase-admin/storage");
      const path = `${O}/incidents/inc-1/photo.jpg`;
      const file = {attachmentId: "f-1", name: "photo.jpg",
        storagePath: path, downloadUrl: "https://x", fileType: "image/jpeg"};
      await expect(incidentCall("addIncidentAttachment", "officer",
        {...file, storagePath: `${O}/incidents/other/photo.jpg`})).rejects
        .toMatchObject({code: "failed-precondition"});
      await expect(incidentCall("addIncidentAttachment", "officer",
        {...file, fileType: "text/html"})).rejects
        .toMatchObject({code: "invalid-argument"});
      const bucket = jest.spyOn(getStorage().constructor.prototype, "bucket")
        .mockReturnValue({file: () => ({
          getMetadata: async () => [{size: 10}]})});
      try {
        await incidentCall("addIncidentAttachment", "officer", file);
        expect((await incident()).attachments).toEqual([
          expect.objectContaining({id: "f-1", uploadedByName: "Name officer",
            sizeBytes: 10})]);
        await expect(incidentCall("removeIncidentAttachment", "fm",
          {attachmentId: "f-1"})).rejects
          .toMatchObject({code: "permission-denied"});
        await incidentCall("saveIncidentReview", "officer",
          {text: "Final", send: true});
        await expect(incidentCall("removeIncidentAttachment", "officer",
          {attachmentId: "f-1"})).rejects
          .toMatchObject({code: "failed-precondition"});
      } finally {
        bucket.mockRestore();
      }
    });
});
