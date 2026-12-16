/**
 * R3 scheduling — `schedule_callable.ts`, `schedule_model.ts`.
 *
 * FIXTURES ARE SYNTHETIC: a seeded published baseline, not real Safety
 * Plan content. Dates are computed from "today" in the site time zone, so
 * the tests schedule NEXT week (always in the future).
 *
 * Requires `npm run test:callables` (Firestore emulator).
 */

const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");

const PROJECT_ID = "jva-safety-rules-test";
const ORG = "org-jv";
const O = `organizations/${ORG}`;

let app;
let db;
let sch;
let stopWork;
let org;
let rev;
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
  stopWork = require("../lib/stop_work_callable");
  org = require("../lib/organization_callable");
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
  await person("foreman-2", "foreman", ["site-2"]);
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

const schedule = async (data = {}) => {
  const {scheduleId} = await call(sch.createScheduleWeek, "sm-1",
    {siteId: "site-1", weekStart: NEXT});
  const add = (uid, extra) => call(sch.scheduleActivity, uid, {scheduleId,
    activityItemId: "act-1", days: [day(0), day(1)],
    foremanUid: "foreman-1", crewUids: ["worker-1"], ...data, ...extra});
  return {scheduleId, add};
};
const entry = async (scheduleId, entryId) => (await db.doc(
  `${O}/work_schedules/${scheduleId}/entries/${entryId}`).get()).data();
const history = async (scheduleId) => (await db.collection(
  `${O}/work_schedules/${scheduleId}/history`).get()).docs
  .map((d) => d.data().kind).sort();
const briefings = async () => (await db.collection(
  `${O}/briefing_requirements`).get()).docs.map((d) => d.data());
/** Stands in for R4/R5 completing every briefing. */
const satisfyBriefings = async () => {
  const all = await db.collection(`${O}/briefing_requirements`).get();
  await Promise.all(all.docs.map((d) => d.ref.update({status: "satisfied"})));
};

describe("what can be scheduled — the published baseline only", () => {
  test("the catalogue lists baseline activities with requirements and " +
    "blocks", async () => {
    const result = await call(sch.getSiteScheduleCatalogue, "sm-1",
      {siteId: "site-1"});
    const byId = Object.fromEntries(result.activities
      .map((a) => [a.activityItemId, a]));
    expect(Object.keys(byId).sort()).toEqual(["act-1", "act-2",
      "act-blocked", "act-unverified"]);
    expect(byId["act-1"].blocks).toEqual([]);
    expect(byId["act-1"].requirements).toEqual(expect.objectContaining({
      trade: "Roofing", workPackageName: "SYNTHETIC roofing",
      ppe: ["SYNTHETIC harness"]}));
    expect(byId["act-1"].requirements.hazards[0].riskRating).toBe("High");
    expect(byId["act-blocked"].blocks).toEqual(["outstandingGap"]);
    expect(byId["act-unverified"].blocks).toEqual(["notVerified"]);
  });

  test("Site Managers, Safety Officers and the site's crew read it; " +
    "others do not", async () => {
    for (const uid of ["sm-1", "so-1", "foreman-1", "worker-1"]) {
      await call(sch.getSiteScheduleCatalogue, uid, {siteId: "site-1"});
    }
    for (const uid of ["admin-1", "foreman-2", "worker-3"]) {
      await expect(call(sch.getSiteScheduleCatalogue, uid,
        {siteId: "site-1"})).rejects.toThrow(/permission/);
    }
  });
});

describe("published Safety Plan requirements by project", () => {
  test("groups the verified activity hierarchy under its project and site",
    async () => {
      const result = await call(
        sch.getOrganizationPublishedPlanCatalogues,
        "sm-1",
        {}
      );
      const project = result.projects.find((item) => item.siteId === "site-1");
      expect(project).toEqual(expect.objectContaining({
        projectId: "p-1",
        projectName: "SYNTHETIC project",
        siteName: "SYNTHETIC site",
        baseline: expect.objectContaining({
          planId: "plan-1",
          versionId: "v-1",
          versionNumber: 1,
        }),
      }));
      const activity = project.activities.find((item) =>
        item.activityItemId === "act-1");
      expect(activity.requirements.ahas).toEqual([
        {id: "aha-1", title: "SYNTHETIC AHA", siteWide: false},
      ]);
      expect(activity.requirements.hazards).toContainEqual(
        expect.objectContaining({
          id: "hz-1",
          ahaId: "aha-1",
          description: "SYNTHETIC fall",
        })
      );
      expect(activity.requirements.controls).toContainEqual(
        expect.objectContaining({
          id: "ctl-1",
          hazardId: "hz-1",
          description: "SYNTHETIC harness",
        })
      );
    }
  );

  test("site-wide AHAs are included in each activity's requirements",
    async () => {
      await db.doc(`${O}/safety_plans/plan-1/versions/v-1/items/aha-site`)
        .set({
          type: "aha", parentItemId: "site", fields: {
            title: "SYNTHETIC site-wide AHA",
          }, status: "active", verificationStatus: "verified",
        });
      await db.doc(`${O}/safety_plans/plan-1/versions/v-1/items/hz-site`)
        .set({
          type: "hazard", parentItemId: "aha-site", fields: {
            description: "SYNTHETIC general site hazard",
          }, status: "active", verificationStatus: "verified",
        });
      await db.doc(`${O}/safety_plans/plan-1/versions/v-1/items/ctl-site`)
        .set({
          type: "control", parentItemId: "hz-site", fields: {
            description: "SYNTHETIC site-wide control",
          }, status: "active", verificationStatus: "verified",
        });

      const result = await call(
        sch.getOrganizationPublishedPlanCatalogues,
        "sm-1",
        {}
      );
      const project = result.projects.find((item) => item.siteId === "site-1");
      const act1 = project.activities.find((item) =>
        item.activityItemId === "act-1");
      const act2 = project.activities.find((item) =>
        item.activityItemId === "act-2");
      expect(act1.requirements.ahas).toContainEqual({
        id: "aha-site", title: "SYNTHETIC site-wide AHA", siteWide: true,
      });
      expect(act2.requirements.hazards).toContainEqual(
        expect.objectContaining({
          id: "hz-site",
          description: "SYNTHETIC general site hazard",
        })
      );
      expect(act2.requirements.controls).toContainEqual(
        expect.objectContaining({
          id: "ctl-site",
          description: "SYNTHETIC site-wide control",
        })
      );
    });

  test("crew see only assigned projects while the Safety Officer sees all",
    async () => {
      const worker = await call(
        sch.getOrganizationPublishedPlanCatalogues,
        "worker-1",
        {}
      );
      expect(worker.projects.map((project) => project.siteId)).toEqual([
        "site-1",
      ]);

      const officer = await call(
        sch.getOrganizationPublishedPlanCatalogues,
        "so-1",
        {}
      );
      expect(officer.projects.map((project) => project.siteId).sort())
        .toEqual(["site-1", "site-2"]);

      const admin = await call(
        sch.getOrganizationPublishedPlanCatalogues,
        "org-admin-1",
        {}
      );
      expect(admin.projects.map((project) => project.siteId).sort())
        .toEqual(["site-1", "site-2"]);

      await expect(call(
        sch.getOrganizationPublishedPlanCatalogues,
        "unknown-user",
        {}
      )).rejects.toThrow(/permission/);
    }
  );
});

describe("Gantt to operational schedule import", () => {
  test("stages verified work as unassigned draft entries and is idempotent",
    async () => {
      await db.doc(`${O}/sites/site-1`).update({activeGantt: {
        revisionId: "gantt-r1", predecessorRevisionId: null,
      }});
      const runRef = db.doc(`${O}/sites/site-1/gantt_import_runs/run-1`);
      await runRef.set({organizationId: ORG, siteId: "site-1",
        status: "completed", documentRevisionId: "gantt-r1"});
      await runRef.collection("proposals").doc("p-1").set({
        activity: "SYNTHETIC remove roof", workPackage: "SYNTHETIC roofing",
        startDate: day(0), endDate: day(1), durationDays: 2,
        dependencies: [], sourceText: "SYNTHETIC Gantt row",
        sequenceOrder: 1, documentRevisionId: "gantt-r1",
      });

      for (const uid of ["admin-1", "so-1", "foreman-1"]) {
        await expect(call(sch.populateScheduleFromGantt, uid,
          {siteId: "site-1", runId: "run-1"})).rejects.toThrow(/permission/);
      }
      const result = await call(sch.populateScheduleFromGantt, "sm-1",
        {siteId: "site-1", runId: "run-1"});
      expect(result).toEqual(expect.objectContaining({createdEntries: 1,
        pendingAssignments: 1, status: "completed"}));
      const scheduleId = `site-1_${NEXT}`;
      const entryDoc = await db.doc(
        `${O}/work_schedules/${scheduleId}/entries/g_run-1_p-1_${NEXT}`)
        .get();
      expect(entryDoc.data()).toEqual(expect.objectContaining({
        activityItemId: "act-1", status: "scheduled",
        assignmentStatus: "required", foremanUid: null, crewUids: [],
        ganttSource: expect.objectContaining({documentRevisionId: "gantt-r1",
          worksheet: null, row: null}),
      }));
      const replay = await call(sch.populateScheduleFromGantt, "sm-1",
        {siteId: "site-1", runId: "run-1"});
      expect(replay.alreadyImported).toBe(true);
      expect((await db.collection(`${O}/work_schedules/${scheduleId}/entries`)
        .get()).size).toBe(1);
    });

  test("refuses a superseded Gantt revision", async () => {
    await db.doc(`${O}/sites/site-1`).update({activeGantt: {
      revisionId: "gantt-r2", predecessorRevisionId: "gantt-r1",
    }});
    await db.doc(`${O}/sites/site-1/gantt_import_runs/run-1`).set({
      status: "completed", documentRevisionId: "gantt-r1",
    });
    await expect(call(sch.populateScheduleFromGantt, "sm-1",
      {siteId: "site-1", runId: "run-1"})).rejects.toThrow(/current/);
  });
});

describe("weeks", () => {
  test("only a Site Manager opens a current or future week of a site " +
    "with a baseline", async () => {
    for (const uid of ["admin-1", "so-1", "foreman-1", "worker-1"]) {
      await expect(call(sch.createScheduleWeek, uid, {siteId: "site-1",
        weekStart: NEXT})).rejects.toThrow(/permission/);
    }
    await expect(call(sch.createScheduleWeek, "sm-1", {siteId: "site-1",
      weekStart: monday(-1)})).rejects.toThrow(/passed/);
    await expect(call(sch.createScheduleWeek, "sm-1", {siteId: "site-1",
      weekStart: day(1)})).rejects.toThrow(/Monday/);
    await expect(call(sch.createScheduleWeek, "sm-1", {siteId: "site-2",
      weekStart: NEXT})).rejects.toThrow(/no published Safety Plan/);
    const {scheduleId} = await call(sch.createScheduleWeek, "sm-1",
      {siteId: "site-1", weekStart: NEXT});
    expect(scheduleId).toBe(`site-1_${NEXT}`);
    const week = (await db.doc(`${O}/work_schedules/${scheduleId}`).get())
      .data();
    expect(week).toEqual(expect.objectContaining({status: "draft",
      baselineVersionId: "v-1"}));
    await expect(call(sch.createScheduleWeek, "sm-1", {siteId: "site-1",
      weekStart: NEXT})).rejects.toThrow(/already open/);
  });
});

describe("scheduling baseline activities", () => {
  test("snapshots the AHA, hazards, controls and PPE; requires briefings " +
    "for the Foreman and crew; records history", async () => {
    const {scheduleId, add} = await schedule();
    const {entryId} = await add("sm-1");
    const e = await entry(scheduleId, entryId);
    expect(e).toEqual(expect.objectContaining({activityItemId: "act-1",
      kind: "normal", authorizesNormalWork: true, trade: "Roofing",
      foremanUid: "foreman-1", crewUids: ["worker-1"],
      baselineVersionId: "v-1", sequence: 1, status: "scheduled",
      days: [day(0), day(1)]}));
    expect(e.requirements.ppe).toEqual(["SYNTHETIC harness"]);
    expect(e.requirements.controls).toHaveLength(2);
    const required = await briefings();
    expect(required.map((b) => b.workerUid).sort())
      .toEqual(["foreman-1", "worker-1"]);
    expect(required.every((b) => b.reason === "initial" &&
      b.baselineVersionId === "v-1")).toBe(true);
    expect(await history(scheduleId))
      .toEqual(["entryScheduled", "weekCreated"]);
  });

  test("nothing outside the approved baseline can be scheduled", async () => {
    const {add} = await schedule();
    for (const activityItemId of ["act-unknown", "act-withdrawn", "aha-1"]) {
      await expect(add("sm-1", {activityItemId}))
        .rejects.toThrow(/not in the site's published baseline/);
    }
    await expect(add("sm-1", {activityItemId: "act-unverified"}))
      .rejects.toThrow(/not verified/);
  });

  test("an activity blocked by an outstanding gap cannot be normally " +
    "scheduled", async () => {
    const {add} = await schedule();
    await expect(add("sm-1", {activityItemId: "act-blocked"}))
      .rejects.toThrow(/outstanding Safety Plan gap/);
  });

  test("only a Site Manager schedules; people must belong to the site",
    async () => {
      const {add} = await schedule();
      for (const uid of ["admin-1", "so-1", "foreman-1", "worker-1"]) {
        await expect(add(uid)).rejects.toThrow(/permission/);
      }
      await expect(add("sm-1", {foremanUid: "foreman-2"}))
        .rejects.toThrow(/Foreman must be an active foreman/);
      await expect(add("sm-1", {crewUids: ["worker-3"]}))
        .rejects.toThrow(/crew member/);
      await expect(add("sm-1", {foremanUid: "worker-1"}))
        .rejects.toThrow(/Foreman/);
    });

  test("days must fall in the week; one entry per activity per week",
    async () => {
      const {add} = await schedule();
      await expect(add("sm-1", {days: [monday(2)]}))
        .rejects.toThrow(/within the scheduled week/);
      await expect(add("sm-1", {days: []})).rejects.toThrow(/at least one/);
      await add("sm-1");
      await expect(add("sm-1")).rejects.toThrow(/already scheduled/);
    });

  test("UPGRADE PHASE 1 (G4): only the Site Manager changes, cancels, " +
    "reorders or issues a week — never the Safety Officer", async () => {
    const {scheduleId, add} = await schedule();
    const {entryId} = await add("sm-1");
    for (const uid of ["so-1", "admin-1", "foreman-1", "worker-1"]) {
      await expect(call(sch.updateScheduledActivity, uid, {scheduleId,
        entryId, days: [day(0)]})).rejects.toThrow(/permission/);
      await expect(call(sch.cancelScheduledActivity, uid, {scheduleId,
        entryId, reason: "SYNTHETIC"})).rejects.toThrow(/permission/);
      await expect(call(sch.resequenceSchedule, uid, {scheduleId,
        orderedEntryIds: [entryId]})).rejects.toThrow(/permission/);
      await expect(call(sch.issueScheduleWeek, uid, {scheduleId}))
        .rejects.toThrow(/permission/);
    }
    const week = (await db.doc(`${O}/work_schedules/${scheduleId}`).get())
      .data();
    expect(week.status).toBe("draft");
    expect(await entry(scheduleId, entryId)).toMatchObject({
      status: "scheduled", days: [day(0), day(1)]});
  });

  test("different activities can be scheduled in the same week", async () => {
    const {scheduleId, add} = await schedule();
    await add("sm-1", {activityItemId: "act-1"});
    await add("sm-1", {activityItemId: "act-2"});
    const entries = await db.collection(
      `${O}/work_schedules/${scheduleId}/entries`).get();
    expect(entries.size).toBe(2);
    expect(entries.docs.map((doc) => doc.data().activityItemId).sort())
      .toEqual(["act-1", "act-2"]);
  });

  test("a draft activity can be added before a Foreman is assigned, but " +
    "the week cannot be issued until assignment", async () => {
    const {scheduleId, add} = await schedule();
    const result = await add("sm-1", {foremanUid: null, crewUids: []});
    const record = await entry(scheduleId, result.entryId);
    expect(record).toMatchObject({foremanUid: null,
      assignmentStatus: "required"});
    await expect(call(sch.issueScheduleWeek, "sm-1", {scheduleId}))
      .rejects.toThrow(/Assign a Foreman/);
    await call(sch.updateScheduledActivity, "sm-1", {scheduleId,
      entryId: result.entryId, foremanUid: "foreman-1",
      crewUids: ["worker-1"]});
    expect(await entry(scheduleId, result.entryId)).toMatchObject({
      foremanUid: "foreman-1", assignmentStatus: "assigned"});
  });
});

describe("Stop Work restrictions", () => {
  const stop = (fields) => db.collection(`${O}/stop_work_events`).add({
    organizationId: ORG, siteId: "site-1", status: "stopped",
    activityId: null, baselineActivityItemId: null, ...fields});

  test("a site-wide stop blocks all normal scheduling at the site",
    async () => {
      const {add} = await schedule();
      await stop({});
      await expect(add("sm-1")).rejects.toThrow(/Work is stopped/);
      await expect(add("sm-1", {activityItemId: "act-2"}))
        .rejects.toThrow(/Work is stopped/);
    });

  test("an activity stop blocks only that activity", async () => {
    const {add} = await schedule();
    await stop({baselineActivityItemId: "act-1"});
    await expect(add("sm-1")).rejects.toThrow(/Work is stopped/);
    await add("sm-1", {activityItemId: "act-2"});
  });

  test("a legacy activity stop cannot be mapped, so it blocks the site",
    async () => {
      const {add} = await schedule();
      await stop({activityId: "legacy-activity"});
      await expect(add("sm-1", {activityItemId: "act-2"}))
        .rejects.toThrow(/Work is stopped/);
    });

  test("a resumed stop no longer blocks", async () => {
    const {add} = await schedule();
    const ref = await stop({});
    await ref.update({status: "resumed"});
    await add("sm-1");
  });

  test("recordStopWork can name a baseline activity — only a real one",
    async () => {
      await expect(call(stopWork.recordStopWork, "foreman-1", {
        siteId: "site-1", description: "SYNTHETIC", severity: "high",
        baselineActivityItemId: "act-withdrawn"}))
        .rejects.toThrow(/not in this site's published baseline/);
      const {id} = await call(stopWork.recordStopWork, "foreman-1", {
        siteId: "site-1", description: "SYNTHETIC", severity: "high",
        baselineActivityItemId: "act-1"});
      const recorded = (await db.doc(`${O}/stop_work_events/${id}`).get())
        .data();
      expect(recorded.baselineActivityItemId).toBe("act-1");
    });
});

describe("urgent make-safe — an exception, never normal work", () => {
  test("may be recorded for a blocked activity, one day, with a reason; " +
    "it is flagged and not executable as normal work", async () => {
    const {scheduleId, add} = await schedule();
    await db.collection(`${O}/stop_work_events`).add({organizationId: ORG,
      siteId: "site-1", status: "stopped", baselineActivityItemId: null});
    await expect(add("sm-1", {activityItemId: "act-blocked",
      kind: "urgentMakeSafe", days: [day(0)]})).rejects.toThrow(/reason/);
    await expect(add("sm-1", {activityItemId: "act-blocked",
      kind: "urgentMakeSafe", days: [day(0), day(1)],
      reason: "Secure loose sheeting"})).rejects.toThrow(/single day/);
    await expect(add("sm-1", {activityItemId: "act-withdrawn",
      kind: "urgentMakeSafe", days: [day(0)], reason: "x"}))
      .rejects.toThrow(/not in the site's published baseline/);
    const {entryId} = await add("sm-1", {activityItemId: "act-blocked",
      kind: "urgentMakeSafe", days: [day(0)],
      reason: "Secure loose sheeting before the storm"});
    const e = await entry(scheduleId, entryId);
    expect(e).toEqual(expect.objectContaining({kind: "urgentMakeSafe",
      authorizesNormalWork: false,
      makeSafeReason: "Secure loose sheeting before the storm"}));
    const status = await call(sch.getScheduledActivityStatus, "foreman-1",
      {scheduleId, entryId});
    expect(status.executable).toBe(false);
    expect(status.makeSafeOnly).toBe(true);
    await expect(call(sch.updateScheduledActivity, "sm-1", {scheduleId,
      entryId, days: [day(1)]})).rejects.toThrow(/only be cancelled/);
  });
});

describe("issuing and material changes", () => {
  test("an issued week needs a reason for every change; all changes are " +
    "in the history", async () => {
    const {scheduleId, add} = await schedule();
    await expect(call(sch.issueScheduleWeek, "sm-1", {scheduleId}))
      .rejects.toThrow(/Schedule some work/);
    const {entryId} = await add("sm-1");
    await call(sch.issueScheduleWeek, "sm-1", {scheduleId});
    await expect(call(sch.updateScheduledActivity, "sm-1", {scheduleId,
      entryId, days: [day(2)]})).rejects.toThrow(/give the reason/);
    await call(sch.updateScheduledActivity, "sm-1", {scheduleId, entryId,
      days: [day(2)], crewUids: ["worker-1", "worker-2"],
      reason: "Rain on Monday"});
    const changed = await entry(scheduleId, entryId);
    expect(changed.days).toEqual([day(2)]);
    const changes = (await db.collection(
      `${O}/work_schedules/${scheduleId}/history`)
      .where("kind", "==", "entryChanged").get()).docs[0].data();
    expect(changes.reason).toBe("Rain on Monday");
    expect(changes.before.days).toEqual([day(0), day(1)]);
    expect(changes.after.days).toEqual([day(2)]);
    expect((await briefings()).map((b) => b.workerUid).sort())
      .toEqual(["foreman-1", "worker-1", "worker-2"]);
    // Adding work is not a change to what was published: no reason asked.
    await call(sch.scheduleActivity, "sm-1", {scheduleId,
      activityItemId: "act-2", days: [day(3)], foremanUid: "foreman-1"});
  });

  test("marking published work urgent needs no reason; days already " +
    "worked stay when it is changed", async () => {
    const {scheduleId, add} = await schedule();
    const {entryId} = await add("sm-1");
    await call(sch.issueScheduleWeek, "sm-1", {scheduleId});
    await call(sch.updateScheduledActivity, "sm-1", {scheduleId, entryId,
      urgent: true});
    expect((await entry(scheduleId, entryId)).urgent).toBe(true);
    await expect(call(sch.updateScheduledActivity, "sm-1", {scheduleId,
      entryId, urgent: false, days: [day(2)]})).rejects.toThrow(/reason/);
    // As if the week were under way: last week's Monday is in the past.
    const past = monday(-1);
    await db.doc(`${O}/work_schedules/${scheduleId}/entries/${entryId}`)
      .update({days: [past, day(0)]});
    await call(sch.updateScheduledActivity, "sm-1", {scheduleId, entryId,
      days: [day(3)], reason: "Rain"});
    expect((await entry(scheduleId, entryId)).days).toEqual([past, day(3)]);
  });

  test("issuing is refused while an entry is blocked", async () => {
    const {scheduleId, add} = await schedule();
    await add("sm-1");
    await db.collection(`${O}/stop_work_events`).add({organizationId: ORG,
      siteId: "site-1", status: "stopped", baselineActivityItemId: "act-1"});
    await expect(call(sch.issueScheduleWeek, "sm-1", {scheduleId}))
      .rejects.toThrow(/Work is stopped/);
  });

  test("cancelling needs a reason and keeps the entry", async () => {
    const {scheduleId, add} = await schedule();
    const {entryId} = await add("sm-1");
    await expect(call(sch.cancelScheduledActivity, "sm-1", {scheduleId,
      entryId})).rejects.toThrow(/reason/);
    await call(sch.cancelScheduledActivity, "sm-1", {scheduleId, entryId,
      reason: "Materials not delivered"});
    expect((await entry(scheduleId, entryId)).status).toBe("cancelled");
  });

  test("resequencing lists every scheduled entry once", async () => {
    const {scheduleId, add} = await schedule();
    const first = (await add("sm-1")).entryId;
    const second = (await add("sm-1", {activityItemId: "act-2"})).entryId;
    await expect(call(sch.resequenceSchedule, "sm-1", {scheduleId,
      orderedEntryIds: [second]})).rejects.toThrow(/exactly once/);
    await call(sch.resequenceSchedule, "sm-1", {scheduleId,
      orderedEntryIds: [second, first]});
    expect((await entry(scheduleId, second)).sequence).toBe(1);
    expect((await entry(scheduleId, first)).sequence).toBe(2);
    expect(await history(scheduleId)).toContain("resequenced");
  });
});

describe("execution status", () => {
  test("normal scheduled work is executable until a stop or a gap blocks " +
    "it", async () => {
    const {scheduleId, add} = await schedule();
    const {entryId} = await add("sm-1");
    const status = () => call(sch.getScheduledActivityStatus, "worker-1",
      {scheduleId, entryId});
    // Not cleared while an assigned person's briefing is outstanding.
    const first = await status();
    expect(first.executable).toBe(false);
    expect(first.outstandingBriefings).toEqual(["foreman-1", "worker-1"]);
    await satisfyBriefings();
    // P1 (approved D1): a normal entry is also not cleared until the
    // Safety Officer's review is complete.
    expect((await status()).blocks).toEqual(["awaitingSafetyReview"]);
    await call(rev.recordEntrySafetyReview, "so-1", {scheduleId, entryId,
      confirmation: {route: "inPersonBriefing", reason: "SYNTHETIC"}});
    expect((await status()).executable).toBe(true);
    const stopRef = await db.collection(`${O}/stop_work_events`).add({
      organizationId: ORG, siteId: "site-1", status: "stopped",
      baselineActivityItemId: "act-1"});
    expect(await status()).toEqual(expect.objectContaining({
      executable: false, blocks: ["stopWork"]}));
    await stopRef.update({status: "resumed"});
    expect((await status()).executable).toBe(true);
    await db.doc(`${O}/sites/site-1`).update({
      "activeBaseline.blockedActivityItemIds": ["act-1"]});
    expect((await status()).blocks).toEqual(["outstandingGap"]);
    await expect(call(sch.getScheduledActivityStatus, "worker-3",
      {scheduleId, entryId})).rejects.toThrow(/permission/);
  });
});

describe("a new baseline — rebasing without losing history", () => {
  test("current and future weeks move to the new baseline; changed " +
    "activities need supplementary briefings; removed ones need " +
    "replanning; past weeks are untouched", async () => {
    const {scheduleId, add} = await schedule();
    const changedEntry = (await add("sm-1")).entryId;
    const unchangedEntry = (await add("sm-1", {activityItemId: "act-2",
      crewUids: ["worker-2"]})).entryId;
    // A past week, planned against v-1, kept as evidence.
    const pastId = `site-1_${monday(-1)}`;
    await db.doc(`${O}/work_schedules/${pastId}`).set({siteId: "site-1",
      weekStart: monday(-1), baselineVersionId: "v-1", status: "issued"});
    await db.doc(`${O}/work_schedules/${pastId}/entries/old`).set({
      activityItemId: "act-1", status: "scheduled", kind: "normal",
      baselineVersionId: "v-1", foremanUid: "foreman-1", crewUids: []});

    // v-2: act-1's control corrected (changed); act-2 unchanged; a new
    // activity; act-blocked withdrawn.
    const carried = (i) => ({...i, data: {...i.data,
      carriedFromVersionId: "v-1"}});
    const v2 = V1.map(carried).map((i) => i.id === "ctl-1" ?
      {...i, data: {...i.data, correctionCount: 1}} :
      i.id === "act-2" ?
        i :
        i.id === "act-blocked" ?
          {...i, data: {...i.data, status: "withdrawn"}} :
          i);
    v2.push(item("act-3", "activity", "wp", {name: "SYNTHETIC new roof"}));
    await seedVersion("v-2", v2);
    await db.doc(`${O}/sites/site-1`).update({activeBaseline: {
      planId: "plan-1", versionId: "v-2", versionNumber: 2,
      blockedActivityItemIds: [], outstandingGapCount: 0}});

    const result = await sch.rebaseSchedulesForBaseline({organizationId: ORG,
      siteId: "site-1"});
    expect(result).toEqual({weeks: 1, rebased: 2, needsReplanning: 0});
    const week = (await db.doc(`${O}/work_schedules/${scheduleId}`).get())
      .data();
    expect(week.baselineVersionId).toBe("v-2");
    const e = await entry(scheduleId, changedEntry);
    expect(e.baselineVersionId).toBe("v-2");
    expect(e.originalBaselineVersionId).toBe("v-1");
    expect(e.rebasedFromVersionIds).toEqual(["v-1"]);
    const v2Briefings = (await briefings())
      .filter((b) => b.baselineVersionId === "v-2");
    const reasonOf = (uid, activity) => v2Briefings.find((b) =>
      b.workerUid === uid && b.activityItemId === activity)?.reason;
    expect(reasonOf("worker-1", "act-1")).toBe("changedActivity");
    expect(reasonOf("worker-2", "act-2")).toBe("carriedForward");
    // v-1 briefing evidence is kept: the Foreman on both activities, and
    // each activity's crew member.
    expect((await briefings()).filter((b) => b.baselineVersionId === "v-1"))
      .toHaveLength(4);
    // History records the rebase; the past week is untouched.
    expect(await history(scheduleId)).toContain("baselineRebased");
    const past = (await db.doc(`${O}/work_schedules/${pastId}/entries/old`)
      .get()).data();
    expect(past.baselineVersionId).toBe("v-1");
    expect((await entry(scheduleId, unchangedEntry)).baselineVersionId)
      .toBe("v-2");
  });

  test("an entry whose activity left the baseline needs replanning",
    async () => {
      const {scheduleId, add} = await schedule();
      const {entryId} = await add("sm-1", {activityItemId: "act-2"});
      await seedVersion("v-3", V1.map((i) => i.id === "act-2" ?
        {...i, data: {...i.data, status: "withdrawn",
          carriedFromVersionId: "v-1"}} :
        {...i, data: {...i.data, carriedFromVersionId: "v-1"}}));
      await db.doc(`${O}/sites/site-1`).update({activeBaseline: {
        planId: "plan-1", versionId: "v-3", versionNumber: 3,
        blockedActivityItemIds: []}});
      const result = await sch.rebaseSchedulesForBaseline({
        organizationId: ORG, siteId: "site-1"});
      expect(result.needsReplanning).toBe(1);
      expect((await entry(scheduleId, entryId)).status)
        .toBe("needsReplanning");
      const status = await call(sch.getScheduledActivityStatus, "sm-1",
        {scheduleId, entryId});
      expect(status.executable).toBe(false);
    });

  test("a week planned against a superseded baseline must be rebased " +
    "before changes", async () => {
    const {scheduleId} = await schedule();
    await db.doc(`${O}/sites/site-1`).update({
      "activeBaseline.versionId": "v-9"});
    await expect(call(sch.scheduleActivity, "sm-1", {scheduleId,
      activityItemId: "act-1", days: [day(0)], foremanUid: "foreman-1"}))
      .rejects.toThrow(/superseded baseline/);
  });
});

describe("model", () => {
  test("changedActivities finds new and changed activities", () => {
    const items = [
      {id: "a", type: "activity", parentItemId: "w", status: "active",
        carriedFromVersionId: "v1", correctionCount: 0},
      {id: "h", type: "hazard", parentItemId: "aha", status: "active",
        carriedFromVersionId: null},
      {id: "aha", type: "aha", parentItemId: "a", status: "active",
        carriedFromVersionId: "v1"},
      {id: "b", type: "activity", parentItemId: "w", status: "active",
        carriedFromVersionId: null},
      {id: "c", type: "activity", parentItemId: "w", status: "active",
        carriedFromVersionId: "v1", correctionCount: 0},
    ];
    expect(model.changedActivities(items))
      .toEqual({added: ["b"], changed: ["a"]});
  });
});

describe("R3 completion", () => {
  test("the site's time zone is used, defaulting to Africa/Nairobi",
    async () => {
      expect(model.siteTimeZone({})).toBe("Africa/Nairobi");
      expect(model.siteTimeZone({timeZone: "Not/AZone"}))
        .toBe("Africa/Nairobi");
      expect(model.siteTimeZone({timeZone: "Europe/Rome"})).toBe("Europe/Rome");
      const instant = new Date("2026-11-29T22:30:00Z");
      expect(model.todayInSiteZone(instant, "Africa/Nairobi"))
        .toBe("2026-11-30");
      expect(model.todayInSiteZone(instant, "America/New_York"))
        .toBe("2026-11-29");

      await expect(call(org.updateSite, "admin-1", {id: "site-1",
        timeZone: "Mars/Olympus"})).rejects.toThrow(/IANA time zone/);
      await expect(call(org.updateSite, "sm-1", {id: "site-1",
        timeZone: "Europe/Rome"})).rejects.toThrow(/permission/);
      await call(org.updateSite, "admin-1", {id: "site-1",
        timeZone: "Europe/Rome"});
      const view = await call(sch.getScheduleWeekView, "sm-1",
        {siteId: "site-1", weekStart: NEXT});
      expect(view.timeZone).toBe("Europe/Rome");
      expect(view.today).toBe(model.todayInSiteZone(new Date(), "Europe/Rome"));
    });

  test("only the Admin sets a site's time zone; the change is audited " +
    "and leaves the site's status alone", async () => {
    for (const uid of ["sm-1", "so-1", "foreman-1", "worker-1"]) {
      await expect(call(org.updateSite, uid, {id: "site-1",
        timeZone: "Europe/Rome"})).rejects.toThrow(/permission/);
    }
    const siteRef = db.doc(`${O}/sites/site-1`);
    expect((await siteRef.get()).get("timeZone")).toBeUndefined();
    const statusBefore = (await siteRef.get()).get("status");

    for (const bad of ["", "Nairobi", 42, null]) {
      await expect(call(org.updateSite, "admin-1", {id: "site-1",
        timeZone: bad})).rejects.toThrow(/IANA time zone/);
    }
    // Identity fields stay refused even alongside a valid time zone.
    await expect(call(org.updateSite, "admin-1", {id: "site-1",
      timeZone: "Europe/Rome", name: "Renamed"}))
      .rejects.toThrow(/published Safety Plan/);

    await call(org.updateSite, "admin-1", {id: "site-1",
      timeZone: "Africa/Kampala"});
    let site = await siteRef.get();
    expect(site.get("timeZone")).toBe("Africa/Kampala");
    expect(site.get("status")).toBe(statusBefore);
    expect(site.get("updatedBy")).toBe("admin-1");
    // Back to the default.
    await call(org.updateSite, "admin-1", {id: "site-1",
      timeZone: "Africa/Nairobi"});
    site = await siteRef.get();
    expect(site.get("timeZone")).toBe("Africa/Nairobi");

    const audits = (await db.collection("audit_logs")
      .where("action", "==", "site.timeZoneChanged").get()).docs
      .map((d) => d.data())
      .filter((a) => a.targetDocId === "site-1")
      .map((a) => [a.actorUid, a.metadata.before, a.metadata.after]);
    expect(audits).toEqual(expect.arrayContaining([
      ["admin-1", null, "Africa/Kampala"],
      ["admin-1", "Africa/Kampala", "Africa/Nairobi"],
    ]));
    expect(audits).toHaveLength(2);
  });

  test("a failed switch-over is recorded and audited, locks the stale " +
    "week, and a Site Manager's retry completes it", async () => {
    const {scheduleId, add} = await schedule();
    const {entryId} = await add("sm-1");
    // A malformed entry makes the switch-over fail part-way.
    await db.doc(`${O}/work_schedules/${scheduleId}/entries/broken`).set({
      activityItemId: "act-2", status: "scheduled", kind: "normal",
      baselineVersionId: "v-1", foremanUid: "foreman-1", crewUids: null});
    await seedVersion("v-2", V1.map((i) => ({...i, data: {...i.data,
      carriedFromVersionId: "v-1"}})));
    await db.doc(`${O}/sites/site-1`).update({activeBaseline: {
      planId: "plan-1", versionId: "v-2", versionNumber: 2,
      blockedActivityItemIds: []},
    scheduleRebase: {status: "pending", targetVersionId: "v-2",
      attempts: 0}});

    await expect(sch.runTrackedScheduleRebase({organizationId: ORG,
      siteId: "site-1", actorUid: null})).rejects.toThrow();
    let site = (await db.doc(`${O}/sites/site-1`).get()).data();
    expect(site.scheduleRebase).toEqual(expect.objectContaining({
      status: "failed", targetVersionId: "v-2", attempts: 1}));
    expect(site.scheduleRebase.error).toBeTruthy();
    const failed = await db.collection("audit_logs")
      .where("action", "==", "schedule.rebaseFailed").get();
    expect(failed.size).toBe(1);

    // The week is still on v-1: nothing may change or issue it.
    const stale = /superseded baseline/;
    await expect(call(sch.issueScheduleWeek, "sm-1", {scheduleId}))
      .rejects.toThrow(stale);
    await expect(call(sch.cancelScheduledActivity, "sm-1", {scheduleId,
      entryId, reason: "x"})).rejects.toThrow(stale);
    await expect(call(sch.resequenceSchedule, "sm-1", {scheduleId,
      orderedEntryIds: [entryId, "broken"]})).rejects.toThrow(stale);
    await expect(call(sch.updateScheduledActivity, "sm-1", {scheduleId,
      entryId, days: [day(2)]})).rejects.toThrow(stale);
    const view = await call(sch.getScheduleWeekView, "sm-1",
      {siteId: "site-1", weekStart: NEXT});
    expect(view.week.onCurrentBaseline).toBe(false);
    expect(view.scheduleRebase.status).toBe("failed");

    // Only a Site Manager retries; after the data is repaired it completes.
    for (const uid of ["admin-1", "so-1", "foreman-1"]) {
      await expect(call(sch.retryScheduleRebase, uid, {siteId: "site-1"}))
        .rejects.toThrow(/permission/);
    }
    await db.doc(`${O}/work_schedules/${scheduleId}/entries/broken`)
      .update({crewUids: []});
    const retried = await call(sch.retryScheduleRebase, "sm-1",
      {siteId: "site-1"});
    expect(retried.status).toBe("completed");
    site = (await db.doc(`${O}/sites/site-1`).get()).data();
    expect(site.scheduleRebase).toEqual(expect.objectContaining({
      status: "completed", attempts: 2, lastAttemptBy: "sm-1"}));
    expect((await db.doc(`${O}/work_schedules/${scheduleId}`).get()).data()
      .baselineVersionId).toBe("v-2");
    // Idempotent: running again changes nothing and still completes.
    const again = await call(sch.retryScheduleRebase, "sm-1",
      {siteId: "site-1"});
    expect(again).toEqual(expect.objectContaining({weeks: 0, rebased: 0}));
    await call(sch.cancelScheduledActivity, "sm-1", {scheduleId, entryId,
      reason: "Now on the new baseline"});
  });

  test("UPGRADE PHASE 1 (G4): the separate make-safe review is retired; " +
    "make-safe still authorises nothing", async () => {
    const {scheduleId, add} = await schedule();
    await db.collection(`${O}/stop_work_events`).add({organizationId: ORG,
      siteId: "site-1", status: "stopped", baselineActivityItemId: null});
    const {entryId} = await add("sm-1", {activityItemId: "act-blocked",
      kind: "urgentMakeSafe", days: [day(0)],
      reason: "Secure loose sheeting"});

    for (const uid of ["sm-1", "admin-1", "foreman-1"]) {
      await expect(call(sch.listMakeSafeRecords, uid, {}))
        .rejects.toThrow(/permission/);
    }
    const {records} = await call(sch.listMakeSafeRecords, "so-1", {});
    // New make-safe entries carry no review state.
    expect(records).toEqual([expect.objectContaining({scheduleId, entryId,
      siteId: "site-1", reason: "Secure loose sheeting", review: null})]);

    // Other roles keep the opaque refusal; the Safety Officer is told the
    // action is retired, and nothing is written.
    await expect(call(sch.reviewMakeSafeEntry, "sm-1", {scheduleId,
      entryId, outcome: "acknowledged", note: "x"}))
      .rejects.toThrow(/permission/);
    await expect(call(sch.reviewMakeSafeEntry, "so-1", {scheduleId,
      entryId, outcome: "concernRaised", note: "x"}))
      .rejects.toThrow(/retired/);
    const e = await entry(scheduleId, entryId);
    expect(e.makeSafeReview).toBeNull();
    expect(e.authorizesNormalWork).toBe(false);
    await satisfyBriefings();
    const status = await call(sch.getScheduledActivityStatus, "so-1",
      {scheduleId, entryId});
    expect(status.executable).toBe(false);
    const stops = await db.collection(`${O}/stop_work_events`)
      .where("status", "==", "stopped").get();
    expect(stops.size).toBe(1);
    expect(await history(scheduleId)).not.toContain("makeSafeReviewed");
  });

  test("the week view: everything for managers and Safety Officers, only " +
    "their own work for the crew, nothing for the Admin", async () => {
    const {add} = await schedule();
    await add("sm-1");
    await add("sm-1", {activityItemId: "act-2", crewUids: ["worker-2"]});
    const asManager = await call(sch.getScheduleWeekView, "sm-1",
      {siteId: "site-1", weekStart: NEXT});
    expect(asManager.entries).toHaveLength(2);
    expect(asManager.canSchedule).toBe(true);
    expect(asManager.names["worker-1"]).toBe("Name worker-1");
    expect(asManager.entries[0].clearance.outstandingBriefings)
      .toEqual(["foreman-1", "worker-1"]);
    const asOfficer = await call(sch.getScheduleWeekView, "so-1",
      {siteId: "site-1", weekStart: NEXT});
    expect(asOfficer.entries).toHaveLength(2);
    expect(asOfficer.canSchedule).toBe(false);
    const asWorker = await call(sch.getScheduleWeekView, "worker-2",
      {siteId: "site-1", weekStart: NEXT});
    expect(asWorker.entries.map((x) => x.activityItemId)).toEqual(["act-2"]);
    expect(asWorker.canSchedule).toBe(false);
    const asForeman = await call(sch.getScheduleWeekView, "foreman-1",
      {siteId: "site-1", weekStart: NEXT});
    expect(asForeman.entries).toHaveLength(2);
    for (const uid of ["admin-1", "worker-3", "foreman-2"]) {
      await expect(call(sch.getScheduleWeekView, uid, {siteId: "site-1",
        weekStart: NEXT})).rejects.toThrow(/permission/);
    }
  });

  test("the planner lists the site's people for Site Managers only",
    async () => {
      const asManager = await call(sch.getSiteScheduleCatalogue, "sm-1",
        {siteId: "site-1"});
      expect(asManager.people.foremen.map((p) => p.uid)).toEqual(["foreman-1"]);
      expect(asManager.people.workers.map((p) => p.uid).sort())
        .toEqual(["worker-1", "worker-2"]);
      const asCrew = await call(sch.getSiteScheduleCatalogue, "worker-1",
        {siteId: "site-1"});
      expect(asCrew.people).toEqual({foremen: [], workers: []});
    });
});

describe("manual activities and Foreman crew confirmation", () => {
  test("a manual activity needs no reason, is flagged, and prepares " +
    "no briefings", async () => {
    const {scheduleId} = await call(sch.createScheduleWeek, "sm-1",
      {siteId: "site-1", weekStart: NEXT});
    await call(sch.scheduleActivity, "sm-1", {scheduleId,
      kind: "manual", activityName: "No reason given", days: [day(0)],
      foremanUid: "foreman-1", crewUids: ["worker-1"]});
    const {entryId} = await call(sch.scheduleActivity, "sm-1", {scheduleId,
      kind: "manual", activityName: "Make good boards",
      reason: "Sub-activity missing from the extraction",
      days: [day(0)], foremanUid: "foreman-1", crewUids: ["worker-1"]});
    const e = await entry(scheduleId, entryId);
    expect(e.kind).toBe("manual");
    expect(e.activityItemId).toBeNull();
    expect(e.activityName).toBe("Make good boards");
    expect(e.manualReason).toContain("missing");
    expect(e.authorizesNormalWork).toBe(true);
    expect(await briefings()).toEqual([]);
    expect(await history(scheduleId)).toContain("manualEntryScheduled");
    // A second manual entry with the same name is allowed (sub-works).
    const second = await call(sch.scheduleActivity, "sm-1", {scheduleId,
      kind: "manual", activityName: "Make good boards",
      reason: "Second gang", days: [day(1)],
      foremanUid: "foreman-1", crewUids: []});
    expect(second.entryId).not.toBe(entryId);
  });

  test("the entry's Foreman confirms his crew; another Foreman and " +
    "a worker cannot", async () => {
    const {scheduleId, add} = await schedule();
    const {entryId} = await add("sm-1");
    // Another foreman (not on this site/entry) and the worker: refused.
    await expect(call(sch.confirmScheduleCrew, "foreman-2", {scheduleId,
      entryId, crewUids: ["worker-2"]})).rejects.toThrow(/permission/);
    await expect(call(sch.confirmScheduleCrew, "worker-1", {scheduleId,
      entryId, crewUids: ["worker-2"]})).rejects.toThrow(/permission/);
    // His own Foreman: crew changes, days/activity untouched.
    await call(sch.confirmScheduleCrew, "foreman-1", {scheduleId, entryId,
      crewUids: ["worker-2"]});
    const e = await entry(scheduleId, entryId);
    expect(e.crewUids).toEqual(["worker-2"]);
    expect(e.foremanUid).toBe("foreman-1");
    expect(await history(scheduleId)).toContain("crewConfirmed");
  });
});

describe("project induction blocks assignment until complete", () => {
  // Enforcement started on p-1: foreman-1 and worker-2 are inducted on
  // the current version; worker-1 has never been inducted.
  async function enforceInduction() {
    const {Timestamp} = require("firebase-admin/firestore");
    await db.doc(`${O}/induction_programmes/p-1`).set({
      currentVersionId: "iv-1", enforcementStartedAt: Timestamp.now(),
      awaitingSignOffUids: []});
    for (const uid of ["foreman-1", "worker-2"]) {
      await db.doc(`${O}/induction_records/p-1__${uid}`).set({
        status: "inducted", versionId: "iv-1",
        inductedAt: Timestamp.now(), validUntil: null});
    }
  }

  test("a non-inducted worker cannot be scheduled normally, but " +
    "urgent make-safe work is exempt", async () => {
    await enforceInduction();
    const {add} = await schedule();
    await expect(add("sm-1", {crewUids: ["worker-1"]}))
      .rejects.toThrow(/induction/);
    const ok = await add("sm-1", {crewUids: ["worker-2"]});
    expect(ok.entryId).toBeTruthy();
    const safe = await add("sm-1", {kind: "urgentMakeSafe",
      activityItemId: "act-2",
      reason: "Loose boards over the walkway", days: [day(2)],
      crewUids: ["worker-1"]});
    expect(safe.entryId).toBeTruthy();
  });

  test("the Foreman cannot confirm a non-inducted crew member, and " +
    "the Site Manager cannot change an entry to one", async () => {
    await enforceInduction();
    const {scheduleId, add} = await schedule();
    const {entryId} = await add("sm-1", {crewUids: ["worker-2"]});
    await expect(call(sch.confirmScheduleCrew, "foreman-1", {scheduleId,
      entryId, crewUids: ["worker-1"]})).rejects.toThrow(/induction/);
    await expect(call(sch.updateScheduledActivity, "sm-1", {scheduleId,
      entryId, crewUids: ["worker-1"]})).rejects.toThrow(/induction/);
    const e = await entry(scheduleId, entryId);
    expect(e.crewUids).toEqual(["worker-2"]);
  });
});
