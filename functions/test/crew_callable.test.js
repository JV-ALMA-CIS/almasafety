/**
 * UPGRADE PHASE 1 — primary crews (`crew_callable.ts`).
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
let crew;

beforeAll(() => {
  process.env.GCLOUD_PROJECT = PROJECT_ID;
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
  }
  app = getApps()[0] ?? initializeApp({projectId: PROJECT_ID});
  db = getFirestore(app);
  crew = require("../lib/crew_callable");
});

afterAll(async () => {
  if (app) await deleteApp(app);
});

const call = (fn, uid, data) => fn.run({auth: {uid, token: {}},
  data: {organizationId: ORG, siteId: "site-1", ...data}, rawRequest: {}});

beforeEach(async () => {
  const collections = await db.listCollections();
  await Promise.all(collections.map((c) => db.recursiveDelete(c)));
  const person = async (uid, role, siteIds = [], extra = {}) => {
    await db.doc(`users/${uid}`).set({uid, name: `Name ${uid}`,
      accountStatus: "active", ...(role === "admin" ?
        {platformRole: "admin"} : {})});
    if (role !== "admin") {
      await db.doc(`users/${uid}/memberships/${ORG}`).set({
        organizationId: ORG, role, siteIds, status: "active", ...extra});
    }
  };
  await person("sm-1", "siteManager");
  await person("so-1", "safetyOfficer");
  await person("admin-1", "admin");
  await person("foreman-1", "foreman", ["site-1"]);
  await person("foreman-2", "foreman", ["site-1"]);
  await person("foreman-other", "foreman", ["site-2"]);
  await person("worker-1", "worker", ["site-1"]);
  await person("worker-2", "worker", ["site-1"]);
  await person("worker-other", "worker", ["site-2"]);
  await person("worker-suspended", "worker", ["site-1"],
    {status: "suspended"});
  await db.doc(O).set({name: "JV"});
  await db.doc(`${O}/projects/p-1`).set({organizationId: ORG,
    name: "SYNTHETIC project", status: "active"});
  await db.doc(`${O}/sites/site-1`).set({organizationId: ORG,
    projectId: "p-1", name: "SYNTHETIC site", status: "active"});
  await db.doc(`${O}/sites/site-2`).set({organizationId: ORG,
    projectId: "p-1", name: "SYNTHETIC site 2", status: "active"});
});

describe("primary crews", () => {
  test("only a Site Manager sets crews; a Foreman reads their own site's",
    async () => {
      for (const uid of ["so-1", "admin-1", "worker-1"]) {
        await expect(call(crew.getSiteCrews, uid, {}))
          .rejects.toThrow(/permission/);
      }
      expect((await call(crew.getSiteCrews, "foreman-1", {})).siteId)
        .toBe("site-1");
      await expect(call(crew.getSiteCrews, "foreman-1", {siteId: "site-2"}))
        .rejects.toThrow(/permission/);
      for (const uid of ["so-1", "admin-1", "foreman-1", "worker-1"]) {
        await expect(call(crew.setPrimaryForeman, uid,
          {workerUid: "worker-1", foremanUid: "foreman-1"}))
          .rejects.toThrow(/permission/);
      }
      await expect(crew.getSiteCrews.run({data: {organizationId: ORG,
        siteId: "site-1"}, rawRequest: {}})).rejects.toThrow(/permission/);
    });

  test("lists the site's active people, with no primary Foreman yet",
    async () => {
      const result = await call(crew.getSiteCrews, "sm-1", {});
      expect(result.projectId).toBe("p-1");
      expect(result.foremen.map((f) => f.uid)).toEqual(
        ["foreman-1", "foreman-2"]);
      expect(result.workers).toEqual([
        {uid: "worker-1", name: "Name worker-1", primaryForemanUid: null},
        {uid: "worker-2", name: "Name worker-2", primaryForemanUid: null},
      ]);
    });

  test("one primary Foreman per worker per project; changes are audited",
    async () => {
      await call(crew.setPrimaryForeman, "sm-1",
        {workerUid: "worker-1", foremanUid: "foreman-1"});
      await call(crew.setPrimaryForeman, "sm-1",
        {workerUid: "worker-1", foremanUid: "foreman-2"});
      await call(crew.setPrimaryForeman, "sm-1",
        {workerUid: "worker-2", foremanUid: "foreman-1"});
      const docs = await db.collection(`${O}/primary_crews`).get();
      expect(docs.size).toBe(2);
      const doc = (await db.doc(`${O}/primary_crews/p-1__worker-1`).get())
        .data();
      expect(doc).toEqual(expect.objectContaining({projectId: "p-1",
        workerUid: "worker-1", foremanUid: "foreman-2", updatedBy: "sm-1"}));
      const result = await call(crew.getSiteCrews, "sm-1", {});
      expect(result.workers.map((w) => w.primaryForemanUid))
        .toEqual(["foreman-2", "foreman-1"]);
      const audits = (await db.collection("audit_logs")
        .where("action", "==", "crew.primaryForemanSet").get()).docs
        .map((d) => d.data().metadata);
      expect(audits).toHaveLength(3);
      expect(audits).toContainEqual(expect.objectContaining({
        workerUid: "worker-1", before: "foreman-1", after: "foreman-2"}));
    });

  test("clearing a primary Foreman keeps the record with null", async () => {
    await call(crew.setPrimaryForeman, "sm-1",
      {workerUid: "worker-1", foremanUid: "foreman-1"});
    await call(crew.setPrimaryForeman, "sm-1",
      {workerUid: "worker-1", foremanUid: null});
    const doc = (await db.doc(`${O}/primary_crews/p-1__worker-1`).get())
      .data();
    expect(doc.foremanUid).toBeNull();
    const result = await call(crew.getSiteCrews, "sm-1", {});
    expect(result.workers[0].primaryForemanUid).toBeNull();
  });

  test("worker and Foreman must be active and on this site", async () => {
    await expect(call(crew.setPrimaryForeman, "sm-1",
      {workerUid: "worker-other", foremanUid: "foreman-1"}))
      .rejects.toThrow(/Worker must be an active worker/);
    await expect(call(crew.setPrimaryForeman, "sm-1",
      {workerUid: "worker-suspended", foremanUid: "foreman-1"}))
      .rejects.toThrow(/Worker must be an active worker/);
    await expect(call(crew.setPrimaryForeman, "sm-1",
      {workerUid: "worker-1", foremanUid: "foreman-other"}))
      .rejects.toThrow(/Foreman must be an active foreman/);
    await expect(call(crew.setPrimaryForeman, "sm-1",
      {workerUid: "foreman-1", foremanUid: "foreman-2"}))
      .rejects.toThrow(/Worker must be an active worker/);
    expect((await db.collection(`${O}/primary_crews`).get()).size).toBe(0);
  });

  test("a primary Foreman who left the site is not offered as the crew",
    async () => {
      await call(crew.setPrimaryForeman, "sm-1",
        {workerUid: "worker-1", foremanUid: "foreman-1"});
      await db.doc(`users/foreman-1/memberships/${ORG}`).update({
        siteIds: ["site-2"]});
      const result = await call(crew.getSiteCrews, "sm-1", {});
      expect(result.foremen.map((f) => f.uid)).toEqual(["foreman-2"]);
      expect(result.workers[0].primaryForemanUid).toBeNull();
    });

  test("ids that could steer a document path are refused", async () => {
    for (const bad of ["site-1/../x", "a/b", "..", "site 1", "x".repeat(129)]) {
      await expect(call(crew.getSiteCrews, "sm-1", {siteId: bad}))
        .rejects.toThrow(/not a valid id|at most/);
    }
    for (const [field, bad] of [["workerUid", "worker-1/memberships/x"],
      ["foremanUid", "foreman-1/x"], ["workerUid", ""],
      ["organizationId", "org-jv/sites"]]) {
      await expect(call(crew.setPrimaryForeman, "sm-1", {workerUid:
        "worker-1", foremanUid: "foreman-1", [field]: bad}))
        .rejects.toThrow(/not a valid id|required/);
    }
    expect((await db.collection(`${O}/primary_crews`).get()).size).toBe(0);
    expect((await db.collection("audit_logs").get()).size).toBe(0);
  });

  test("a primary Foreman change never touches a scheduled activity, " +
    "draft or published, nor its individual crew exceptions", async () => {
    const weeks = {
      "site-1_2026-11-30": "issued",
      "site-1_2026-12-07": "draft",
    };
    const entries = {};
    for (const [scheduleId, status] of Object.entries(weeks)) {
      await db.doc(`${O}/work_schedules/${scheduleId}`).set({
        organizationId: ORG, siteId: "site-1", status});
      const value = {activityItemId: "act-1", status: "scheduled",
        kind: "normal", foremanUid: "foreman-1",
        // worker-2 added as an exception for this activity only.
        crewUids: ["worker-1", "worker-2"]};
      await db.doc(`${O}/work_schedules/${scheduleId}/entries/e-1`)
        .set(value);
      entries[scheduleId] = value;
    }
    await call(crew.setPrimaryForeman, "sm-1",
      {workerUid: "worker-1", foremanUid: "foreman-2"});
    await call(crew.setPrimaryForeman, "sm-1",
      {workerUid: "worker-2", foremanUid: null});
    for (const scheduleId of Object.keys(weeks)) {
      const week = (await db.doc(`${O}/work_schedules/${scheduleId}`).get())
        .data();
      expect(week.status).toBe(weeks[scheduleId]);
      expect((await db.doc(`${O}/work_schedules/${scheduleId}/entries/e-1`)
        .get()).data()).toEqual(entries[scheduleId]);
      expect((await db.collection(`${O}/work_schedules/${scheduleId}/history`)
        .get()).size).toBe(0);
    }
  });

  test("a Foreman's whole crew is set at once", async () => {
    const set = (uid, foremanUid, workerUids) =>
      call(crew.setForemanCrew, uid, {foremanUid, workerUids});
    const of = async () => Object.fromEntries((await call(crew.getSiteCrews,
      "sm-1", {})).workers.map((w) => [w.uid, w.primaryForemanUid]));
    for (const uid of ["so-1", "admin-1", "worker-1", "foreman-other"]) {
      await expect(set(uid, "foreman-1", ["worker-1"]))
        .rejects.toThrow(/permission/);
    }
    expect(await set("sm-1", "foreman-1", ["worker-1", "worker-2"]))
      .toEqual({foremanUid: "foreman-1", crewCount: 2, added: 2, removed: 0});
    expect(await of()).toMatchObject({"worker-1": "foreman-1",
      "worker-2": "foreman-1"});
    // A Foreman manages their own crew, and takes nobody from another's.
    await expect(set("foreman-2", "foreman-1", []))
      .rejects.toThrow(/permission/);
    await expect(set("foreman-2", "foreman-2", ["worker-2"]))
      .rejects.toThrow(/another Foreman's crew/);
    await set("foreman-1", "foreman-1", ["worker-1"]);
    await set("foreman-2", "foreman-2", ["worker-2"]);
    expect(await of()).toMatchObject({"worker-1": "foreman-1",
      "worker-2": "foreman-2"});
    // The Site Manager may move anyone.
    await set("sm-1", "foreman-1", ["worker-1", "worker-2"]);
    expect((await of())["worker-2"]).toBe("foreman-1");
    for (const bad of ["worker-other", "worker-suspended", "foreman-2"]) {
      await expect(set("sm-1", "foreman-1", [bad]))
        .rejects.toThrow(/active worker/);
    }
  });

  test("an unknown site is refused", async () => {
    await expect(call(crew.getSiteCrews, "sm-1", {siteId: "nope"}))
      .rejects.toThrow(/does not exist/);
  });
});
