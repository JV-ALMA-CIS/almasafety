/**
 * R1 Stop Work foundation (`stop_work_callable.ts`), as reconciled:
 *  - a stop is RECORDED by a Foreman (own assigned sites) and/or a Safety
 *    Officer (any site); Workers, Site Managers and the Admin do not record
 *    one, and visitors/clients have no platform workflow;
 *  - blocking corrective actions are linked by a Foreman (assigned scope),
 *    Site Manager (operational scope) or Safety Officer (all sites), and
 *    unlinked only by a Safety Officer with a reason and an audit entry;
 *  - ONLY a Safety Officer authorises resumption, at every severity; with
 *    no Safety Officer available work stays stopped, and a Site Manager may
 *    coordinate corrective work and its independent verification but
 *    cannot resume;
 *  - every transition is audited; the right people are notified.
 *
 * Requires `npm run test:callables` (Firestore emulator).
 */

const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");

const PROJECT_ID = "jva-safety-rules-test";
const JV = "org-jv";
const OTHER = "org-other";

let app;
let db;
let recordStopWork;
let linkStopWorkBlockingAction;
let unlinkStopWorkBlockingAction;
let authorizeStopWorkResumption;
let recordStopWorkEmergency;
let recordStopWorkHeadcount;
let updateCorrectiveActionStatus;

beforeAll(() => {
  process.env.GCLOUD_PROJECT = PROJECT_ID;
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
  }
  app = getApps()[0] ?? initializeApp({projectId: PROJECT_ID});
  db = getFirestore(app);
  ({
    recordStopWork,
    linkStopWorkBlockingAction,
    unlinkStopWorkBlockingAction,
    authorizeStopWorkResumption,
    recordStopWorkEmergency,
    recordStopWorkHeadcount,
  } = require("../lib/stop_work_callable"));
  ({updateCorrectiveActionStatus} =
    require("../lib/corrective_action_callable"));
});

afterAll(async () => {
  if (app) await deleteApp(app);
});

async function clearFirestore() {
  const collections = await db.listCollections();
  await Promise.all(collections.map((c) => db.recursiveDelete(c)));
}

function callRequest(uid, data) {
  return {auth: {uid, token: {}}, data, rawRequest: {}};
}

async function seedPerson(uid, organizationId, membership, profile = {}) {
  await db.doc(`users/${uid}`).set({
    uid,
    name: `Name ${uid}`,
    email: `${uid}@example.com`,
    accountStatus: "active",
    ...profile,
  });
  if (membership) {
    await db.doc(`users/${uid}/memberships/${organizationId}`).set({
      organizationId,
      siteIds: [],
      status: "active",
      ...membership,
    });
  }
}

beforeEach(async () => {
  await clearFirestore();
  await db.doc(`organizations/${JV}`).set({name: "JV", managedBy: []});
  await db.doc(`organizations/${JV}/sites/site-1`).set({
    organizationId: JV, projectId: "project-roof", name: "Rosslyn",
    status: "active",
  });
  await db.doc(`organizations/${JV}/sites/site-2`).set({
    organizationId: JV, projectId: "project-build", name: "Mombasa",
    status: "active",
  });
  await db.doc(`organizations/${JV}/activities/act-roof`).set({
    organizationId: JV, siteId: "site-1", name: "Remove old roof",
  });
  await seedPerson("so-1", JV, {role: "safetyOfficer"});
  await seedPerson("so-2", JV, {role: "safetyOfficer"});
  await seedPerson("sm-1", JV, {role: "siteManager"});
  await seedPerson("foreman-1", JV, {role: "foreman", siteIds: ["site-1"]});
  await seedPerson("foreman-2", JV, {role: "foreman", siteIds: ["site-2"]});
  await seedPerson("worker-1", JV, {role: "worker", siteIds: ["site-1"]});
  await seedPerson("worker-2", JV, {role: "worker", siteIds: ["site-2"]});
  await seedPerson("admin-1", JV, null, {platformRole: "admin"});
  await seedPerson("so-other", OTHER, {role: "safetyOfficer"});
  await seedPerson("suspended-fm", JV,
    {role: "foreman", siteIds: ["site-1"], status: "suspended"});
  await seedPerson("pending-fm", JV, {role: "foreman", siteIds: ["site-1"]},
    {accountStatus: "pending"});
});

function record(uid, overrides = {}) {
  return recordStopWork.run(callRequest(uid, {
    organizationId: JV,
    siteId: "site-1",
    description: "Unsecured edge at the eaves",
    severity: "high",
    ...overrides,
  }));
}

async function event(id) {
  return (await db.doc(`organizations/${JV}/stop_work_events/${id}`).get())
    .data();
}

async function auditFor(id) {
  const snapshot = await db.collection("audit_logs")
    .where("targetDocId", "==", id).get();
  return snapshot.docs.map((d) => d.data().action).sort();
}

async function notificationsFor(id) {
  const snapshot = await db.collection(`organizations/${JV}/notifications`)
    .where("relatedEntityId", "==", id).get();
  return snapshot.docs.map((d) => d.data());
}

const emergency = (uid, id, data = {}) => recordStopWorkEmergency.run(
  callRequest(uid, {organizationId: JV, stopWorkId: id, danger: false,
    ...data}));
const headcount = (uid, id, expected, accounted) =>
  recordStopWorkHeadcount.run(callRequest(uid, {organizationId: JV,
    stopWorkId: id, expected, accounted}));

/** Tries to resume a stop whose record of what happened is complete. */
async function resume(uid, id,
  note = "Edge protection installed and checked") {
  const ref = db.doc(`organizations/${JV}/stop_work_events/${id}`);
  if (!(await ref.get()).data().emergency) {
    await ref.update({emergency: {danger: false}});
  }
  return authorize(uid, id, note);
}

function authorize(uid, id, note = "Checked and safe") {
  return authorizeStopWorkResumption.run(callRequest(uid, {
    organizationId: JV, stopWorkId: id, resumptionNote: note,
  }));
}

function link(uid, id, actionId) {
  return linkStopWorkBlockingAction.run(callRequest(uid, {
    organizationId: JV, stopWorkId: id, correctiveActionId: actionId,
  }));
}

function unlink(uid, id, actionId, reason) {
  return unlinkStopWorkBlockingAction.run(callRequest(uid, {
    organizationId: JV, stopWorkId: id, correctiveActionId: actionId,
    reason,
  }));
}

async function seedAction(id, fields) {
  await db.doc(`organizations/${JV}/corrective_actions/${id}`).set({
    organizationId: JV,
    siteId: "site-1",
    assignedTo: "worker-1",
    submittedBy: "worker-1",
    status: "inProgress",
    ...fields,
  });
}

describe("recordStopWork — anyone on site stops work", () => {
  test("a Foreman records a stop at their own assigned site", async () => {
    const {id} = await record("foreman-1");
    const data = await event(id);
    expect(data.status).toBe("stopped");
    expect(data.recordedBy).toBe("foreman-1");
    expect(data.recordedByRole).toBe("foreman");
    expect(data.projectId).toBe("project-roof");
    expect(await auditFor(id)).toEqual(["stopWork.recorded"]);
  });

  test("a Safety Officer records a stop at any site", async () => {
    await record("so-1");
    const {id} = await record("so-1", {siteId: "site-2"});
    expect((await event(id)).recordedByRole).toBe("safetyOfficer");
  });

  test("a Foreman cannot record at a site they are not assigned to",
    async () => {
      await expect(record("foreman-2")).rejects.toThrow(/permission/);
    });

  test("a Worker at their own site and the Site Manager record stops",
    async () => {
      expect((await event((await record("worker-1")).id)).recordedByRole)
        .toBe("worker");
      expect((await event((await record("sm-1", {siteId: "site-2"})).id))
        .recordedByRole).toBe("siteManager");
      await expect(record("worker-2")).rejects.toThrow(/permission/);
    });

  test("an occupant is recorded by name only", async () => {
    const {id} = await record("worker-1", {reportedBy: {
      name: "SYNTHETIC occupant", relationship: "occupant"}});
    expect((await event(id)).reportedBy).toMatchObject({uid: null,
      relationship: "occupant", name: "SYNTHETIC occupant"});
    await expect(record("worker-1", {reportedBy: {uid: "worker-1",
      relationship: "occupant"}})).rejects.toThrow(/name only/);
  });

  test.each(["admin-1", "suspended-fm", "pending-fm",
    "so-other", "nobody"])("%s cannot record a stop", async (uid) => {
    await expect(record(uid)).rejects.toThrow(/permission/);
    const all = await db.collection(`organizations/${JV}/stop_work_events`)
      .get();
    expect(all.size).toBe(0);
  });

  test("validates severity, description, site and activity", async () => {
    await expect(record("so-1", {severity: "extreme"}))
      .rejects.toThrow(/severity/);
    await expect(record("so-1", {description: " "}))
      .rejects.toThrow(/description/);
    await expect(record("so-1", {siteId: "site-x"})).rejects.toThrow(/site/);
    await expect(record("so-1", {siteId: "site-2", activityId: "act-roof"}))
      .rejects.toThrow(/activity/);
    const {id} = await record("foreman-1", {activityId: "act-roof"});
    expect((await event(id)).activityId).toBe("act-roof");
  });

  test("notifies Safety Officers, Site Managers and the site's Foremen — " +
    "not the recorder or other sites' Foremen", async () => {
    const {id} = await record("foreman-1");
    const notifications = await notificationsFor(id);
    expect(notifications.map((n) => n.recipientUid).sort())
      .toEqual(["sm-1", "so-1", "so-2"]);
    expect(notifications.every((n) => n.type === "stopWork")).toBe(true);
  });

  test("a repeated offline submission is recorded once", async () => {
    const first = await record("foreman-1",
      {clientSubmissionId: "outbox-0001"});
    const second = await record("foreman-1",
      {clientSubmissionId: "outbox-0001"});
    expect(second.id).toBe(first.id);
    expect(second.alreadyRecorded).toBe(true);
    const all = await db.collection(`organizations/${JV}/stop_work_events`)
      .get();
    expect(all.size).toBe(1);
    expect(await auditFor(first.id)).toEqual(["stopWork.recorded"]);
  });
});

describe("an emergency reaches everyone on the site", () => {
  const raise = (uid, overrides = {}) => record(uid, {
    description: undefined, severity: undefined, emergencyKind: "fire",
    ...overrides});

  test("a Worker raises one with no typing; the crew, Foremen, Site " +
    "Manager and Safety Officers are told, nobody else", async () => {
    await seedPerson("worker-3", JV, {role: "worker", siteIds: ["site-1"]});
    await db.doc(`organizations/${JV}/sites/site-1`).set(
      {emergency: {assemblyPoint: "Main gate"}}, {merge: true});
    const {id} = await raise("worker-1");
    const stop = await event(id);
    expect(stop).toMatchObject({status: "stopped", severity: "critical",
      emergencyKind: "fire", description: "FIRE",
      baselineActivityItemId: null});
    const sent = await notificationsFor(id);
    expect(sent.map((n) => n.recipientUid).sort())
      .toEqual(["foreman-1", "sm-1", "so-1", "so-2", "worker-3"]);
    expect(sent[0].title)
      .toBe("EMERGENCY / DHARURA: FIRE / MOTO - Rosslyn");
    expect(sent[0].message).toContain("assembly point: Main gate");
    expect(sent[0].message).toContain("Ondoka sasa");
    expect(sent[0].message).not.toContain("sent late");
  });

  test("only at the person's own sites, and only a known kind", async () => {
    await expect(raise("worker-1", {siteId: "site-2"}))
      .rejects.toMatchObject({code: "permission-denied"});
    await expect(raise("admin-1"))
      .rejects.toMatchObject({code: "permission-denied"});
    await expect(raise("worker-1", {emergencyKind: "party"}))
      .rejects.toMatchObject({code: "invalid-argument"});
  });

  test("several people raising the same fire make one record and one " +
    "alert; new details are kept and passed on", async () => {
    const first = await raise("worker-1");
    const before = (await notificationsFor(first.id)).length;
    const second = await raise("foreman-1",
      {clientSubmissionId: "outbox-0002"});
    expect(second).toMatchObject({id: first.id, alreadyRecorded: true});
    expect(await notificationsFor(first.id)).toHaveLength(before);
    const third = await raise("sm-1", {description: "Two on the roof",
      clientSubmissionId: "outbox-0003"});
    await raise("sm-1", {description: "Two on the roof",
      clientSubmissionId: "outbox-0003"});
    expect(third.id).toBe(first.id);
    const stop = await event(first.id);
    expect(stop.alsoRaisedBy.map((o) => [o.uid, o.details])).toEqual([
      ["foreman-1", null], ["sm-1", "Two on the roof"]]);
    const extra = (await notificationsFor(first.id))
      .filter((n) => n.title.includes("more information"));
    expect(extra.map((n) => n.recipientUid).sort())
      .toEqual(["foreman-1", "so-1", "so-2"]);
    expect(extra[0].message).toContain("Two on the roof");
  });

  test("a different emergency, or one long after, is its own record",
    async () => {
      const fire = await raise("worker-1");
      const water = await raise("foreman-1", {emergencyKind: "water"});
      expect(water.id).not.toBe(fire.id);
      await db.doc(`organizations/${JV}/stop_work_events/${fire.id}`)
        .update({recordedAt: new Date(Date.now() - 31 * 60000)});
      expect((await raise("foreman-1")).id).not.toBe(fire.id);
    });

  test("one sent late still alerts everyone, and says when it was raised",
    async () => {
      const {id} = await raise("worker-1",
        {raisedAt: new Date(Date.now() - 3600000).toISOString()});
      const sent = await notificationsFor(id);
      expect(sent.map((n) => n.recipientUid)).toContain("foreman-1");
      expect(sent[0].message).toMatch(/Raised at \d\d:\d\d, sent late/);
      expect((await raise("foreman-1", {emergencyKind: "storm",
        raisedAt: "not a time"})).alreadyRecorded).toBe(false);
    });

  test("the crew gets the all-clear too, from a Safety Officer only",
    async () => {
      const {id} = await raise("foreman-1");
      await recordStopWorkEmergency.run(callRequest("foreman-1", {
        organizationId: JV, stopWorkId: id, danger: false, actions: [],
        hurtCount: 0, hospitalCount: 0}));
      const resume = (uid) => authorizeStopWorkResumption.run(
        callRequest(uid, {organizationId: JV, stopWorkId: id,
          resumptionNote: "Small bin fire, put out."}));
      await expect(resume("foreman-1"))
        .rejects.toMatchObject({code: "permission-denied"});
      await resume("so-1");
      const clear = (await notificationsFor(id))
        .filter((n) => n.title.startsWith("Work may resume"));
      expect(clear.map((n) => n.recipientUid)).toContain("worker-1");
    });
});

describe("reportedBy — who originally called the stop", () => {
  test("is optional and null when absent", async () => {
    const {id} = await record("foreman-1");
    expect((await event(id)).reportedBy).toBeNull();
  });

  test("a visitor or the client is recorded by name, separate from the " +
    "recorder, with no account", async () => {
    const {id} = await record("foreman-1", {reportedBy: {
      name: "J. Kamau", relationship: "client",
      organizationName: "Embassy facilities team"}});
    const data = await event(id);
    expect(data.recordedBy).toBe("foreman-1");
    expect(data.reportedBy).toEqual({name: "J. Kamau",
      relationship: "client", uid: null,
      organizationName: "Embassy facilities team"});
    const users = await db.collection("users").get();
    expect(users.docs.map((d) => d.id)).not.toContain("J. Kamau");
  });

  test("a platform member can be referenced by uid; their name is used",
    async () => {
      const {id} = await record("so-1", {reportedBy: {uid: "worker-1",
        relationship: "worker"}});
      expect((await event(id)).reportedBy).toEqual({name: "Name worker-1",
        relationship: "worker", uid: "worker-1", organizationName: null});
    });

  test("visitors and clients can never be referenced by uid", async () => {
    for (const relationship of ["visitor", "client"]) {
      await expect(record("foreman-1", {reportedBy: {uid: "worker-1",
        relationship}})).rejects.toThrow(/no platform account/);
    }
  });

  test("a uid must be an active member of this organization", async () => {
    for (const uid of ["so-other", "pending-fm", "suspended-fm", "ghost"]) {
      await expect(record("so-1", {reportedBy: {uid,
        relationship: "foreman"}})).rejects.toThrow(/active member/);
    }
  });

  test("validates relationship, name and fields; keeps no contact details",
    async () => {
      await expect(record("foreman-1", {reportedBy: {name: "X",
        relationship: "passer-by"}})).rejects.toThrow(/relationship/);
      await expect(record("foreman-1", {reportedBy: {
        relationship: "visitor"}})).rejects.toThrow(/name is required/);
      await expect(record("foreman-1", {reportedBy: {name: "X",
        relationship: "visitor", phone: "+254700000000"}}))
        .rejects.toThrow(/may only contain/);
      await expect(record("foreman-1", {reportedBy: "J. Kamau"}))
        .rejects.toThrow(/object/);
    });

  test("the audit entry records the relationship, not the name", async () => {
    const {id} = await record("foreman-1", {reportedBy: {name: "J. Kamau",
      relationship: "visitor"}});
    const audit = (await db.collection("audit_logs")
      .where("targetDocId", "==", id).get()).docs[0].data();
    expect(audit.metadata.reportedByRelationship).toBe("visitor");
    expect(JSON.stringify(audit)).not.toContain("Kamau");
  });

  test("reportedBy grants nobody a way to record at another site",
    async () => {
      await expect(record("worker-2", {reportedBy: {uid: "worker-1",
        relationship: "worker"}})).rejects.toThrow(/permission/);
    });
});

describe("authorizeStopWorkResumption — Safety Officer only", () => {
  test.each(["low", "medium", "high", "critical"])(
    "at %s severity only a Safety Officer may resume", async (severity) => {
      const {id} = await record("foreman-1", {severity});
      for (const uid of ["worker-1", "foreman-1", "sm-1", "admin-1",
        "so-other"]) {
        await expect(resume(uid, id)).rejects.toThrow(/permission/);
      }
      expect((await event(id)).status).toBe("stopped");
      await resume("so-1", id);
      const data = await event(id);
      expect(data.status).toBe("resumed");
      expect(data.resumedBy).toBe("so-1");
      expect(data.resumptionNote).toMatch(/Edge protection/);
    });

  test("the Safety Officer who recorded a stop may also resume it",
    async () => {
      const {id} = await record("so-1");
      await resume("so-1", id);
      expect((await event(id)).status).toBe("resumed");
    });

  test("with no Safety Officer available, work remains stopped — the " +
    "Site Manager cannot resume it", async () => {
    const {id} = await record("foreman-1");
    // Both Safety Officers become unavailable.
    for (const uid of ["so-1", "so-2"]) {
      await db.doc(`users/${uid}/memberships/${JV}`)
        .update({status: "suspended"});
    }
    for (const uid of ["so-1", "so-2", "sm-1", "foreman-1", "admin-1"]) {
      await expect(resume(uid, id)).rejects.toThrow(/permission/);
    }
    expect((await event(id)).status).toBe("stopped");
    expect(await auditFor(id)).toEqual(["stopWork.recorded"]);
  });

  test("resumption is audited, notifies the recorder, and is terminal",
    async () => {
      const {id} = await record("foreman-1");
      await resume("so-1", id);
      expect(await auditFor(id)).toEqual(["stopWork.recorded",
        "stopWork.resumed"]);
      const recipients = (await notificationsFor(id))
        .filter((n) => n.title.startsWith("Work may resume"))
        .map((n) => n.recipientUid).sort();
      expect(recipients).toEqual(["foreman-1", "sm-1", "so-2"]);
      await expect(resume("so-2", id)).rejects.toThrow(/already resumed/);
    });

  test("a resumption note is required", async () => {
    const {id} = await record("foreman-1");
    await expect(resume("so-1", id, "  ")).rejects.toThrow(/resumptionNote/);
  });
});

describe("what happened, and everyone accounted for", () => {
  const hurt = {danger: true, actions: ["evacuated", "ambulance"],
    hurtCount: 2, hospitalCount: 1, hospital: "SYNTHETIC hospital"};

  /** Gives foreman-1 published work at site-1 today. */
  async function workToday() {
    const model = require("../lib/schedule_model");
    const today = model.todayInSiteZone();
    const week = db.doc(`organizations/${JV}/work_schedules/` +
      `site-1_${model.mondayOf(today)}`);
    await week.set({organizationId: JV, siteId: "site-1", status: "issued",
      weekStart: model.mondayOf(today)});
    await week.collection("entries").doc("e-1").set({status: "scheduled",
      days: [today], foremanUid: "foreman-1", crewUids: ["worker-1"]});
  }

  test("work cannot resume until what happened is recorded", async () => {
    const {id} = await record("worker-1");
    await expect(authorize("so-1", id)).rejects.toThrow(/what happened/);
    await emergency("foreman-1", id);
    await authorize("so-1", id);
    expect((await event(id)).status).toBe("resumed");
    await expect(emergency("so-1", id)).rejects.toThrow(/already resumed/);
  });

  test("the site's Foremen, Site Manager and Safety Officers record it; " +
    "numbers only", async () => {
    const {id} = await record("worker-1");
    for (const uid of ["worker-1", "foreman-2", "admin-1", "so-other"]) {
      await expect(emergency(uid, id, hurt)).rejects.toThrow(/permission/);
      await expect(headcount(uid, id, 5, 5)).rejects.toThrow(/permission/);
    }
    await emergency("sm-1", id, hurt);
    expect((await event(id)).emergency).toMatchObject({danger: true,
      actions: ["evacuated", "ambulance"], hurtCount: 2, hospitalCount: 1,
      hospital: "SYNTHETIC hospital", recordedBy: "sm-1",
      recordedByName: "Name sm-1"});
    expect(await auditFor(id)).toEqual(["stopWork.emergencyRecorded",
      "stopWork.recorded"]);
    for (const bad of [{hospitalCount: 3}, {hurtCount: -1},
      {hurtCount: 1.5}, {actions: ["panic"]}, {danger: "yes"}]) {
      await expect(emergency("sm-1", id, {...hurt, ...bad}))
        .rejects.toThrow();
    }
    await expect(headcount("sm-1", id, 4, 5)).rejects.toThrow(/more than/);
  });

  test("after danger every Foreman at work that day counts their crew",
    async () => {
      await workToday();
      const {id} = await record("worker-1");
      await emergency("so-1", id, hurt);
      await expect(authorize("so-1", id))
        .rejects.toThrow(/Waiting for the headcount from: Name foreman-1/);
      await headcount("foreman-1", id, 20, 19);
      await expect(authorize("so-1", id)).rejects.toThrow(/19\/20/);
      await headcount("foreman-1", id, 20, 20);
      expect((await event(id)).headcounts["foreman-1"]).toMatchObject({
        name: "Name foreman-1", wholeSite: false, expected: 20,
        accounted: 20});
      await authorize("so-1", id);
    });

  test("a whole-site count stands in for the Foremen's", async () => {
    await workToday();
    const {id} = await record("worker-1");
    await emergency("so-1", id, hurt);
    await headcount("sm-1", id, 40, 40);
    await authorize("so-1", id);
    expect((await event(id)).status).toBe("resumed");
  });

  test("with nobody scheduled, danger still needs one count", async () => {
    const {id} = await record("worker-1");
    await emergency("so-1", id, hurt);
    await expect(authorize("so-1", id)).rejects.toThrow(/headcount/);
  });
});

describe("blocking corrective actions", () => {
  test("must be completed (independently verified) before resumption",
    async () => {
      const {id} = await record("foreman-1");
      await seedAction("ca-1", {});
      await link("sm-1", id, "ca-1");
      await expect(resume("so-1", id)).rejects.toThrow(/must be completed/);
      await seedAction("ca-1", {status: "completed", completedBy: "foreman-1"});
      await resume("so-1", id);
      expect((await event(id)).status).toBe("resumed");
    });

  test("a completion verified by the person who did the work does not count",
    async () => {
      const {id} = await record("foreman-1");
      await seedAction("ca-1", {status: "completed", completedBy: "worker-1"});
      await link("foreman-1", id, "ca-1");
      await expect(resume("so-1", id)).rejects.toThrow(/another reviewer/);
    });

  test("a Safety Officer who did the work cannot authorise resumption",
    async () => {
      const {id} = await record("foreman-1");
      await seedAction("ca-1", {status: "completed", assignedTo: "so-1",
        submittedBy: "so-1", completedBy: "foreman-1"});
      await link("sm-1", id, "ca-1");
      await expect(resume("so-1", id)).rejects.toThrow(/another reviewer/);
      await resume("so-2", id);
    });

  test("Foreman links within their assigned scope only", async () => {
    const stop1 = (await record("so-1")).id;
    const stop2 = (await record("so-1", {siteId: "site-2"})).id;
    await seedAction("ca-1", {});
    await seedAction("ca-2", {siteId: "site-2"});
    await link("foreman-1", stop1, "ca-1");
    await expect(link("foreman-1", stop2, "ca-2"))
      .rejects.toThrow(/permission/);
    await expect(link("foreman-2", stop1, "ca-1"))
      .rejects.toThrow(/permission|already linked/);
  });

  test("Site Manager links across the operational scope; Safety Officer " +
    "across all sites", async () => {
    const stop1 = (await record("so-1")).id;
    const stop2 = (await record("so-1", {siteId: "site-2"})).id;
    await seedAction("ca-1", {});
    await seedAction("ca-2", {siteId: "site-2"});
    await seedAction("ca-3", {siteId: "site-2"});
    await link("sm-1", stop1, "ca-1");
    await link("sm-1", stop2, "ca-2");
    await link("so-1", stop2, "ca-3");
    expect((await event(stop2)).blockingCorrectiveActionIds.sort())
      .toEqual(["ca-2", "ca-3"]);
  });

  test("Workers, the Admin and another organization cannot link",
    async () => {
      const {id} = await record("foreman-1");
      await seedAction("ca-1", {});
      for (const uid of ["worker-1", "admin-1", "so-other"]) {
        await expect(link(uid, id, "ca-1")).rejects.toThrow(/permission/);
      }
      await link("foreman-1", id, "ca-1");
      await expect(link("so-1", id, "ca-1")).rejects.toThrow(/already linked/);
    });

  test("an action from another site cannot be linked", async () => {
    const {id} = await record("foreman-1");
    await seedAction("ca-x", {siteId: "site-2"});
    await expect(link("sm-1", id, "ca-x")).rejects.toThrow(/different site/);
  });

  test("only a Safety Officer may unlink — with a mandatory reason and an " +
    "audit entry", async () => {
    const {id} = await record("foreman-1");
    await seedAction("ca-1", {});
    await link("sm-1", id, "ca-1");
    for (const uid of ["sm-1", "foreman-1", "worker-1", "admin-1"]) {
      await expect(unlink(uid, id, "ca-1", "Linked in error"))
        .rejects.toThrow(/permission/);
    }
    await expect(unlink("so-1", id, "ca-1", " ")).rejects.toThrow(/reason/);
    await expect(unlink("so-1", id, "ca-1")).rejects.toThrow(/reason/);
    await unlink("so-1", id, "ca-1", "Linked in error");
    expect((await event(id)).blockingCorrectiveActionIds).toEqual([]);
    const audit = (await db.collection("audit_logs")
      .where("targetDocId", "==", id)
      .where("action", "==", "stopWork.blockingActionUnlinked").get()).docs;
    expect(audit).toHaveLength(1);
    expect(audit[0].data().actorUid).toBe("so-1");
    expect(audit[0].data().metadata.reason).toBe("Linked in error");
  });

  test("a Site Manager coordinates the corrective work and its independent " +
    "verification, then only the Safety Officer resumes", async () => {
    const {id} = await record("foreman-1");
    await seedAction("ca-1", {status: "submittedForReview"});
    await link("sm-1", id, "ca-1");
    // Independent verification by the Site Manager (not the worker who
    // did the work).
    await updateCorrectiveActionStatus.run(callRequest("sm-1", {
      organizationId: JV, actionId: "ca-1", status: "completed"}));
    await expect(resume("sm-1", id)).rejects.toThrow(/permission/);
    expect((await event(id)).status).toBe("stopped");
    await resume("so-1", id);
    expect((await event(id)).status).toBe("resumed");
  });
});

describe("P2a Q9 — the directly named recorder on resumption", () => {
  // The recorder is moved off site-1 so they are NOT among the site's
  // Foremen any more: only the direct `recordedBy` path can reach them.
  async function recordedThenMoved() {
    const {id} = await record("foreman-1");
    await db.doc(`users/foreman-1/memberships/${JV}`)
      .update({siteIds: ["site-2"]});
    return id;
  }
  const resumedTo = async (id) => (await notificationsFor(id))
    .filter((n) => n.title.startsWith("Work may resume"))
    .map((n) => n.recipientUid).sort();

  test("an eligible active recorder is still told work may resume",
    async () => {
      const id = await recordedThenMoved();
      await resume("so-1", id);
      expect(await resumedTo(id)).toEqual(["foreman-1", "sm-1", "so-2"]);
    });

  for (const [label, change] of [
    ["a suspended account", (uid) =>
      db.doc(`users/${uid}`).update({accountStatus: "suspended"})],
    ["a rejected account", (uid) =>
      db.doc(`users/${uid}`).update({accountStatus: "rejected"})],
    ["a pending account", (uid) =>
      db.doc(`users/${uid}`).update({accountStatus: "pending"})],
    ["a missing profile", (uid) => db.doc(`users/${uid}`).delete()],
    ["an inactive membership", (uid) =>
      db.doc(`users/${uid}/memberships/${JV}`)
        .update({status: "suspended"})],
    ["a missing membership", (uid) =>
      db.doc(`users/${uid}/memberships/${JV}`).delete()],
    ["an admin membership", (uid) =>
      db.doc(`users/${uid}/memberships/${JV}`).update({role: "admin"})],
    ["an Admin profile", (uid) =>
      db.doc(`users/${uid}`).update({platformRole: "admin"})],
  ]) {
    test(`a recorder with ${label} is not notified; everyone else is`,
      async () => {
        const id = await recordedThenMoved();
        await change("foreman-1");
        await resume("so-1", id);
        expect((await event(id)).status).toBe("resumed");
        expect(await resumedTo(id)).toEqual(["sm-1", "so-2"]);
      });
  }
});
