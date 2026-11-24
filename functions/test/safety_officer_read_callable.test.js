/**
 * Phase 2 tests for the Safety Officer's READ-ONLY callable access:
 * `getSiteActivities`, `getSiteCrewPreStartChecks`, `getCrewLearningRecords`
 * and `listOrganizationUsers` now admit an ACTIVE `safetyOfficer` membership
 * (organization-wide, `siteIds: []`) — and nothing else changes: every
 * write / approval / assignment / closure callable still refuses her.
 *
 * Same shape as `approval_callable.test.js`: handlers run via `.run()`
 * against the Firestore (and Auth) emulator — `npm run test:callables`.
 */

const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");

const PROJECT_ID = "jva-safety-rules-test";
const JV = "org-jv";
const OTHER = "org-other";
const SO = "so-1";

let app;
let db;
let reads;
let writes;

beforeAll(() => {
  process.env.GCLOUD_PROJECT = PROJECT_ID;
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
  }
  app = getApps()[0] ?? initializeApp({projectId: PROJECT_ID});
  db = getFirestore(app);

  const activity = require("../lib/activity_callable");
  const preStart = require("../lib/pre_start_check_callable");
  const learning = require("../lib/worker_learning_callable");
  const approval = require("../lib/approval_callable");
  reads = {
    getSiteActivities: activity.getSiteActivities,
    getSiteCrewPreStartChecks: preStart.getSiteCrewPreStartChecks,
    getCrewLearningRecords: learning.getCrewLearningRecords,
    listOrganizationUsers: approval.listOrganizationUsers,
  };

  const hazard = require("../lib/hazard_callable");
  const action = require("../lib/corrective_action_callable");
  const incident = require("../lib/incident_callable");
  const alert = require("../lib/safety_alert_callable");
  const inspection = require("../lib/inspection_callable");
  const aha = require("../lib/risk_assessment_callable");
  const safetyLearning = require("../lib/safety_learning_callable");
  const manHours = require("../lib/man_hours_callable");
  const safetyMeeting = require("../lib/safety_meeting_callable");
  const meeting = require("../lib/daily_safety_meeting_callable");
  const organization = require("../lib/organization_callable");
  const siteAssignment = require("../lib/site_assignment_callable");
  const emergency = require("../lib/site_emergency_callable");
  writes = {
    hazard, action, incident, alert, inspection, aha, safetyLearning,
    manHours, safetyMeeting, meeting, organization, approval, activity,
    siteAssignment, emergency,
  };
});

afterAll(async () => {
  if (app) await deleteApp(app);
});

async function clearFirestore() {
  const collections = await db.listCollections();
  await Promise.all(collections.map((c) => db.recursiveDelete(c)));
}

function call(uid, data) {
  return {auth: uid ? {uid, token: {}} : undefined, data, rawRequest: {}};
}

async function seedPerson(
  uid, organizationId, role, overrides = {}, extra = {}
) {
  await db.doc(`users/${uid}`).set({
    uid, name: `Name ${uid}`, email: `${uid}@example.com`,
    phone: "+254700000000", accountStatus: "active", ...extra,
  });
  if (organizationId) {
    await db.doc(`users/${uid}/memberships/${organizationId}`).set({
      organizationId, role, workerType: null, trade: null, siteIds: [],
      supervisorUid: null, status: "active", ...overrides,
    });
  }
}

/** One organization: 2 projects, 3 sites, an active activity at site-3
 * with one assigned worker, a pre-start check and a learning record. */
async function seedOrganization(organizationId) {
  const root = `organizations/${organizationId}`;
  await db.doc(root).set({name: organizationId, status: "active",
    managedBy: []});
  await db.doc(`${root}/projects/project-1`).set({organizationId,
    name: "Rosslyn", status: "active"});
  await db.doc(`${root}/projects/project-2`).set({organizationId,
    name: "Italian Embassy", status: "active"});
  for (const [siteId, projectId] of [
    ["site-1", "project-1"], ["site-2", "project-1"], ["site-3", "project-2"],
  ]) {
    await db.doc(`${root}/sites/${siteId}`).set({organizationId, projectId,
      name: siteId, status: "active"});
  }
  await db.doc(`${root}/activities/activity-3`).set({organizationId,
    projectId: "project-2", siteId: "site-3", name: "Electrical",
    code: "EL", status: "active"});
  await db.doc(`${root}/activities/activity-3/assignments/wk-${organizationId}`)
    .set({uid: `wk-${organizationId}`, activityId: "activity-3"});
  await db.doc(`${root}/worker_learning_records/` +
    `wk-${organizationId}_learning-1`).set({organizationId,
    workerUid: `wk-${organizationId}`, learningId: "learning-1",
    status: "completed"});
}

beforeEach(async () => {
  await clearFirestore();
  await seedOrganization(JV);
  await seedOrganization(OTHER);
  await seedPerson(SO, JV, "safetyOfficer");
  await seedPerson(`wk-${JV}`, JV, "worker", {siteIds: ["site-3"]});
  await seedPerson(`wk-${OTHER}`, OTHER, "worker", {siteIds: ["site-3"]});
  await seedPerson("sm-1", JV, "siteManager");
  await seedPerson("fm-1", JV, "foreman", {siteIds: ["site-1"]});
  await seedPerson("suspended-wk", JV, "worker", {},
    {accountStatus: "suspended"});
});

// ---------------------------------------------------------------------------
describe("Safety Officer read callables — allowed in her organization", () => {
  test("getSiteActivities: any site, no site assignment needed", async () => {
    const result = await reads.getSiteActivities.run(call(SO, {
      organizationId: JV, siteId: "site-3",
    }));
    expect(result.activities.map((a) => a.id)).toEqual(["activity-3"]);
  });

  test("getSiteCrewPreStartChecks: any site's crew", async () => {
    const result = await reads.getSiteCrewPreStartChecks.run(call(SO, {
      organizationId: JV, siteId: "site-3",
    }));
    expect(result.siteId).toBe("site-3");
    expect(result.workers.map((w) => w.workerId)).toContain(`wk-${JV}`);
  });

  test("getCrewLearningRecords: any worker of the organization", async () => {
    const result = await reads.getCrewLearningRecords.run(call(SO, {
      organizationId: JV, workerUids: [`wk-${JV}`],
    }));
    expect(result.records).toHaveLength(1);
    expect(result.records[0].workerUid).toBe(`wk-${JV}`);
  });

  test("listOrganizationUsers: active users of HER organization only, " +
    "phone numbers withheld", async () => {
    const result = await reads.listOrganizationUsers.run(call(SO, {
      organizationId: JV,
    }));
    const uids = result.users.map((u) => u.uid).sort();
    expect(uids).toEqual(
      ["fm-1", "sm-1", SO, `wk-${JV}`].sort()
    );
    expect(result.users.every((u) => u.organizationId === JV)).toBe(true);
    expect(result.users.every((u) => u.phone === null)).toBe(true);
    expect(uids).not.toContain(`wk-${OTHER}`);
    expect(uids).not.toContain("suspended-wk");
  });

  test("listOrganizationUsers: suspended/rejected lists stay reviewer-only",
    async () => {
      for (const accountStatus of ["suspended", "rejected"]) {
        await expect(reads.listOrganizationUsers.run(call(SO, {
          organizationId: JV, accountStatus,
        }))).rejects.toMatchObject({code: "permission-denied"});
      }
    });

  test("existing roles unchanged: Site Manager still lists with phones; " +
    "Foreman still refused another site's activities", async () => {
    const managerList = await reads.listOrganizationUsers.run(call("sm-1", {
      organizationId: JV,
    }));
    expect(managerList.users.some((u) => u.phone !== null)).toBe(true);
    await expect(reads.getSiteActivities.run(call("fm-1", {
      organizationId: JV, siteId: "site-3",
    }))).rejects.toMatchObject({code: "permission-denied"});
    await expect(reads.getSiteCrewPreStartChecks.run(call("fm-1", {
      organizationId: JV, siteId: "site-3",
    }))).rejects.toMatchObject({code: "permission-denied"});
  });
});

// ---------------------------------------------------------------------------
describe("Safety Officer read callables — refused outside her scope", () => {
  const readCalls = (organizationId) => [
    ["getSiteActivities", {organizationId, siteId: "site-3"}],
    ["getSiteCrewPreStartChecks", {organizationId, siteId: "site-3"}],
    ["getCrewLearningRecords",
      {organizationId, workerUids: [`wk-${organizationId}`]}],
    ["listOrganizationUsers", {organizationId}],
  ];

  async function expectAllRefused(uid, organizationId) {
    for (const [name, data] of readCalls(organizationId)) {
      await expect(reads[name].run(call(uid, data)))
        .rejects.toMatchObject({code: "permission-denied"});
    }
  }

  test("an unrelated tenant's organization", async () => {
    await expectAllRefused(SO, OTHER);
  });

  test("an invalid / nonexistent organization id", async () => {
    await expectAllRefused(SO, "org-does-not-exist");
  });

  test("a suspended membership", async () => {
    await seedPerson(SO, JV, "safetyOfficer", {status: "suspended"});
    await expectAllRefused(SO, JV);
  });

  test("a suspended account", async () => {
    await seedPerson(SO, JV, "safetyOfficer", {},
      {accountStatus: "suspended"});
    await expectAllRefused(SO, JV);
  });

  test("a malformed membership carrying site ids", async () => {
    await seedPerson(SO, JV, "safetyOfficer", {siteIds: ["site-3"]});
    await expectAllRefused(SO, JV);
  });

  test("an unauthenticated caller", async () => {
    await expectAllRefused(null, JV);
  });

  test("a Worker gains no organization-wide read", async () => {
    await expect(reads.getSiteCrewPreStartChecks.run(call(`wk-${JV}`, {
      organizationId: JV, siteId: "site-3",
    }))).rejects.toMatchObject({code: "permission-denied"});
    await expect(reads.getCrewLearningRecords.run(call(`wk-${JV}`, {
      organizationId: JV, workerUids: [`wk-${JV}`],
    }))).rejects.toMatchObject({code: "permission-denied"});
    await expect(reads.listOrganizationUsers.run(call(`wk-${JV}`, {
      organizationId: JV,
    }))).rejects.toMatchObject({code: "permission-denied"});
  });
});

// ---------------------------------------------------------------------------
describe("Safety Officer still cannot write, approve, assign or close", () => {
  beforeEach(async () => {
    const root = `organizations/${JV}`;
    await db.doc(`${root}/hazards/hazard-1`).set({organizationId: JV,
      projectId: "project-2", siteId: "site-3", reportedByUid: `wk-${JV}`,
      status: "reported", category: "other", description: "x"});
    await db.doc(`${root}/corrective_actions/action-1`).set({
      organizationId: JV, projectId: "project-2", siteId: "site-3",
      title: "Fix", description: "x", assignedTo: `wk-${JV}`,
      assignedBy: "sm-1", dueDate: new Date(), status: "submittedForReview",
    });
    await db.doc(`${root}/incidents/incident-1`).set({organizationId: JV,
      projectId: "project-2", siteId: "site-3", reportedByUid: `wk-${JV}`,
      type: "injury", description: "x", occurredAt: new Date(),
      status: "underInvestigation", severity: "minor",
      correctiveActionIds: []});
    await db.doc(`${root}/safety_alerts/alert-1`).set({organizationId: JV,
      projectId: "project-2", siteId: "site-3", status: "active",
      title: "x", message: "x", severity: "high"});
    await db.doc(`${root}/inspections/inspection-1`).set({
      organizationId: JV, siteId: "site-3", status: "submitted",
      inspectorUid: "sm-1"});
    await db.doc(`${root}/risk_assessments/aha-1`).set({organizationId: JV,
      siteId: "site-3", status: "draft", preparedByUid: "sm-1"});
  });

  const due = new Date(Date.now() + 86400000).toISOString();
  const attempts = () => [
    ["acknowledgeHazard", writes.hazard.acknowledgeHazard,
      {organizationId: JV, hazardId: "hazard-1"}],
    ["closeHazard", writes.hazard.closeHazard,
      {organizationId: JV, hazardId: "hazard-1"}],
    ["linkHazardCorrectiveAction", writes.hazard.linkHazardCorrectiveAction,
      {organizationId: JV, hazardId: "hazard-1", title: "Fix",
        description: "x", assignedTo: `wk-${JV}`, dueDate: due}],
    ["createHazard", writes.hazard.createHazard,
      {organizationId: JV, siteId: "site-3", hazardId: "hazard-new",
        category: "other", description: "x"}],
    ["updateCorrectiveActionStatus",
      writes.action.updateCorrectiveActionStatus,
      {organizationId: JV, actionId: "action-1", status: "completed"}],
    ["startIncidentInvestigation", writes.incident.startIncidentInvestigation,
      {organizationId: JV, incidentId: "incident-1", severity: "minor"}],
    ["closeIncident", writes.incident.closeIncident,
      {organizationId: JV, incidentId: "incident-1", rootCause: "x"}],
    ["createIncident", writes.incident.createIncident,
      {organizationId: JV, siteId: "site-3", incidentId: "incident-new",
        type: "injury", description: "x",
        occurredAt: new Date(Date.now() - 60000).toISOString()}],
    ["createSafetyAlert", writes.alert.createSafetyAlert,
      {organizationId: JV, projectId: "project-2", siteId: "site-3",
        title: "x", description: "x", severity: "high",
        category: "safety"}],
    ["acknowledgeSafetyAlert", writes.alert.acknowledgeSafetyAlert,
      {organizationId: JV, alertId: "alert-1"}],
    ["resolveSafetyAlert", writes.alert.resolveSafetyAlert,
      {organizationId: JV, alertId: "alert-1"}],
    ["signOffInspection", writes.inspection.signOffInspection,
      {organizationId: JV, inspectionId: "inspection-1"}],
    ["startInspection", writes.inspection.startInspection,
      {organizationId: JV, siteId: "site-3", templateId: "t-1"}],
    ["acceptRiskAssessment", writes.aha.acceptRiskAssessment,
      {organizationId: JV, id: "aha-1"}],
    ["createSafetyRequirement", writes.safetyLearning.createSafetyRequirement,
      {organizationId: JV, title: "x", requiredLearningIds: []}],
    ["saveManHours", writes.manHours.saveManHours,
      {organizationId: JV, siteId: "site-3", month: "2026-10", hours: 1,
        workers: 1}],
    ["markManHoursReported", writes.manHours.markManHoursReported,
      {organizationId: JV, month: "2026-10"}],
    ["recordSafetyMeeting", writes.safetyMeeting.recordSafetyMeeting,
      {organizationId: JV, kind: "weeklyEmployee", siteId: "site-3"}],
    ["createProject", writes.organization.createProject,
      {organizationId: JV, name: "x", code: "x"}],
    ["createSite", writes.organization.createSite,
      {organizationId: JV, projectId: "project-2", name: "x", code: "x"}],
    ["createActivity", writes.activity.createActivity,
      {organizationId: JV, projectId: "project-2", siteId: "site-3",
        name: "x", code: "x"}],
    ["updateSiteEmergencyInfo", writes.emergency.updateSiteEmergencyInfo,
      {organizationId: JV, siteId: "site-3", contacts: []}],
    ["assignWorkerToSite", writes.siteAssignment.assignWorkerToSite,
      {organizationId: JV, uid: `wk-${JV}`, siteId: "site-1"}],
    ["approvePendingAccount", writes.approval.approvePendingAccount,
      {organizationId: JV, uid: "pending-1", role: "worker"}],
    ["suspendMembership", writes.approval.suspendMembership,
      {organizationId: JV, uid: `wk-${JV}`}],
    ["changeMembershipRole", writes.approval.changeMembershipRole,
      {organizationId: JV, uid: `wk-${JV}`, role: "safetyOfficer"}],
  ];

  test("every write / approval / assignment / closure callable refuses her " +
    "with permission-denied, and nothing changes", async () => {
    const before = await snapshotState();
    const results = [];
    for (const [name, handler, data] of attempts()) {
      let code = "succeeded";
      try {
        await handler.run(call(SO, data));
      } catch (error) {
        code = error.code;
      }
      results.push({name, code});
    }
    expect(results).toEqual(
      results.map(({name}) => ({name, code: "permission-denied"}))
    );
    expect(await snapshotState()).toEqual(before);
  });

  async function snapshotState() {
    const root = `organizations/${JV}`;
    const paths = [
      `${root}/hazards/hazard-1`, `${root}/corrective_actions/action-1`,
      `${root}/incidents/incident-1`, `${root}/safety_alerts/alert-1`,
      `${root}/inspections/inspection-1`, `${root}/risk_assessments/aha-1`,
      `users/wk-${JV}/memberships/${JV}`,
    ];
    const state = {};
    for (const path of paths) {
      const data = (await db.doc(path).get()).data();
      state[path] = data ? {status: data.status, role: data.role,
        siteIds: data.siteIds} : null;
    }
    for (const collection of ["projects", "sites", "activities", "hazards",
      "incidents", "safety_alerts", "safety_requirements", "man_hours",
      "safety_meetings"]) {
      state[collection] =
        (await db.collection(`${root}/${collection}`).get()).size;
    }
    return state;
  }
});
