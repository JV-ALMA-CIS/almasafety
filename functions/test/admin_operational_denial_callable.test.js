/**
 * R1 REGRESSION: the restricted, system-only Admin performs NO operational
 * safety action through ANY callable — current or legacy — and nothing it
 * attempts changes a stored safety record. System administration (people,
 * memberships, permissions, organization/project/site structure) still
 * works for Admin.
 *
 * Every operational callable exported from `index.ts` is listed below with
 * plausible arguments against real seeded records, so a refusal proves the
 * authorization check, not a missing record. Each must fail with
 * `permission-denied`.
 *
 * Requires `npm run test:callables` (Firestore emulator).
 */

const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");

const PROJECT_ID = "jva-safety-rules-test";
const ORG = "org-jv";
const ADMIN = "admin-1";

let app;
let db;
let fns;

beforeAll(() => {
  process.env.GCLOUD_PROJECT = PROJECT_ID;
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
  }
  // `index` initializes the default app itself, so load it first.
  fns = require("../lib/index");
  app = getApps()[0] ?? initializeApp({projectId: PROJECT_ID});
  db = getFirestore(app);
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

const O = `organizations/${ORG}`;

async function seed() {
  await db.doc(`users/${ADMIN}`).set({uid: ADMIN, name: "Admin",
    email: "admin@example.com", accountStatus: "active",
    platformRole: "admin"});
  const member = async (uid, role, siteIds = []) => {
    await db.doc(`users/${uid}`).set({uid, name: uid,
      email: `${uid}@example.com`, accountStatus: "active"});
    await db.doc(`users/${uid}/memberships/${ORG}`).set({organizationId: ORG,
      role, siteIds, status: "active"});
  };
  await member("sm-1", "siteManager");
  await member("foreman-1", "foreman", ["site-1"]);
  await member("worker-1", "worker", ["site-1"]);
  await member("so-1", "safetyOfficer");

  await db.doc(O).set({name: "JV ALMA CIS", managedBy: []});
  await db.doc(`${O}/projects/project-1`).set({organizationId: ORG,
    name: "Rosslyn", code: "RR", status: "active"});
  await db.doc(`${O}/sites/site-1`).set({organizationId: ORG,
    projectId: "project-1", name: "Rosslyn Ridge", code: "RR1",
    status: "active"});
  await db.doc(`${O}/activities/act-1`).set({organizationId: ORG,
    projectId: "project-1", siteId: "site-1", name: "Remove old roof",
    code: "ROOF", status: "active"});
  await db.doc(`${O}/hazards/hz-1`).set({organizationId: ORG,
    siteId: "site-1", projectId: "project-1", status: "open",
    reportedBy: "worker-1", category: "fall", description: "Open edge"});
  await db.doc(`${O}/incidents/inc-1`).set({organizationId: ORG,
    siteId: "site-1", status: "underInvestigation", reportedByUid:
    "worker-1", type: "nearMiss", severity: "minor"});
  await db.doc(`${O}/corrective_actions/ca-1`).set({organizationId: ORG,
    siteId: "site-1", status: "submittedForReview", assignedTo: "worker-1",
    submittedBy: "worker-1", title: "Fit guardrail"});
  await db.doc(`${O}/inspection_templates/tpl-1`).set({organizationId: ORG,
    name: "Daily", kind: "daily", status: "active", sections: []});
  await db.doc(`${O}/inspections/insp-1`).set({organizationId: ORG,
    siteId: "site-1", templateId: "tpl-1", status: "inProgress",
    inspectorUid: "sm-1"});
  await db.doc(`${O}/risk_assessments/aha-1`).set({organizationId: ORG,
    siteId: "site-1", status: "draft", revision: 1});
  await db.doc(`${O}/safety_alerts/alert-1`).set({organizationId: ORG,
    siteId: "site-1", status: "active", severity: "high", title: "Wind"});
  await db.doc(`${O}/safety_learning/v-1`).set({organizationId: ORG,
    title: "Roof safety", type: "video", status: "active",
    contentReference: "https://www.youtube.com/watch?v=jfKfPfyJRdk"});
  await db.doc(`${O}/safety_learning/v-1/knowledge_check_questions/q-1`)
    .set({prompt: "Q", options: [{id: "a", text: "A"},
      {id: "b", text: "B"}], correctOptionId: "a", order: 0});
  await db.doc(`${O}/safety_requirements/req-1`).set({organizationId: ORG,
    title: "Roof", requiredLearningIds: ["v-1"], status: "active"});
  await db.doc(`${O}/safety_meeting_points/mp-1`).set({organizationId: ORG,
    title: "Ladders", category: "fall", status: "active"});
  await db.doc(`${O}/daily_safety_meetings/dsm-1`).set({organizationId: ORG,
    siteId: "site-1", projectId: "project-1", foremanId: "foreman-1",
    status: "inProgress", date: "2026-11-26", activityIds: ["act-1"]});
  await db.doc(`${O}/stop_work_events/sw-1`).set({organizationId: ORG,
    siteId: "site-1", status: "stopped", severity: "high",
    initiatedBy: "worker-1", blockingCorrectiveActionIds: []});
}

/** Every stored document under the organization, as path -> data JSON. */
async function snapshotOrganization() {
  const out = {};
  async function walk(ref) {
    for (const collection of await ref.listCollections()) {
      for (const doc of (await collection.get()).docs) {
        out[doc.ref.path] = JSON.stringify(doc.data());
        await walk(doc.ref);
      }
    }
  }
  await walk(db.doc(O));
  return out;
}

beforeEach(async () => {
  await clearFirestore();
  await seed();
});

const site = {organizationId: ORG, siteId: "site-1"};

// [callable, arguments] — every OPERATIONAL safety action.
const OPERATIONAL = [
  // Stop Work
  ["recordStopWork", {...site, description: "Edge", severity: "high"}],
  ["recordStopWorkEmergency", {organizationId: ORG, stopWorkId: "sw-1",
    danger: false}],
  ["recordStopWorkHeadcount", {organizationId: ORG, stopWorkId: "sw-1",
    expected: 1, accounted: 1}],
  ["linkStopWorkBlockingAction", {organizationId: ORG, stopWorkId: "sw-1",
    correctiveActionId: "ca-1"}],
  ["unlinkStopWorkBlockingAction", {organizationId: ORG, stopWorkId: "sw-1",
    correctiveActionId: "ca-1", reason: "x"}],
  ["authorizeStopWorkResumption", {organizationId: ORG, stopWorkId: "sw-1",
    resumptionNote: "ok"}],
  // Corrective actions — including verification
  ["updateCorrectiveActionStatus", {organizationId: ORG, actionId: "ca-1",
    status: "completed"}],
  ["submitCorrectiveActionForReview", {organizationId: ORG,
    actionId: "ca-1", completionNote: "done"}],
  ["createCorrectiveAction", {organizationId: ORG, meetingId: "dsm-1",
    title: "Fix", description: "Fix it", assignedTo: "worker-1",
    dueDate: "2026-12-31", priority: "high"}],
  // Hazards
  ["createHazard", {...site, hazardId: "hz-new",
    category: "workingAtHeight", kind: "hazard", description: "Edge"}],
  ["acknowledgeHazard", {organizationId: ORG, hazardId: "hz-1"}],
  ["linkHazardCorrectiveAction", {organizationId: ORG, hazardId: "hz-1",
    title: "Fix", description: "Fix it", assignedTo: "worker-1",
    dueDate: "2026-12-31T00:00:00Z"}],
  ["closeHazard", {organizationId: ORG, hazardId: "hz-1",
    resolutionNote: "x"}],
  // Incidents
  ["createIncident", {...site, incidentId: "inc-new", type: "injury",
    description: "Slip", occurredAt: "2026-11-25T08:00:00Z"}],
  ["startIncidentInvestigation", {organizationId: ORG,
    incidentId: "inc-1", severity: "minor"}],
  ["linkIncidentCorrectiveAction", {organizationId: ORG,
    incidentId: "inc-1", rootCause: "x", title: "Fix",
    description: "Fix it", assignedTo: "worker-1",
    dueDate: "2026-12-31T00:00:00Z"}],
  ["closeIncident", {organizationId: ORG, incidentId: "inc-1",
    rootCause: "x", closureNote: "x"}],
  ["setIncidentReportingLevel", {organizationId: ORG, incidentId: "inc-1",
    level: "immediate"}],
  ["recordIncidentReportingStep", {organizationId: ORG,
    incidentId: "inc-1", stepId: "notified"}],
  // Inspections
  // (Checklist templates are content the Admin does manage — G3.)
  ["startInspection", {...site, templateId: "tpl-1"}],
  ["recordInspectionItem", {organizationId: ORG, inspectionId: "insp-1",
    itemId: "i1", result: "ok"}],
  ["submitInspection", {organizationId: ORG, inspectionId: "insp-1"}],
  ["signOffInspection", {organizationId: ORG, inspectionId: "insp-1"}],
  // Risk assessments (AHA)
  ["saveRiskAssessment", {...site, featureOfWork: "Roofing", steps: []}],
  ["acceptRiskAssessment", {organizationId: ORG, id: "aha-1"}],
  ["reviseRiskAssessment", {organizationId: ORG, id: "aha-1"}],
  ["discardRiskAssessmentDraft", {organizationId: ORG, id: "aha-1"}],
  // Safety alerts
  ["createSafetyAlert", {...site, projectId: "project-1", title: "Wind",
    description: "High wind", severity: "high", category: "safety"}],
  ["acknowledgeSafetyAlert", {organizationId: ORG, alertId: "alert-1"}],
  ["resolveSafetyAlert", {organizationId: ORG, alertId: "alert-1"}],
  // Meetings, pre-starts, man-hours, emergency information
  ["recordSafetyMeeting", {...site, kind: "weeklyEmployee",
    date: "2026-11-26", topics: "Ladders"}],
  ["completeDailySafetyMeeting", {organizationId: ORG, id: "dsm-1"}],
  ["recordMeetingAttendance", {organizationId: ORG, meetingId: "dsm-1",
    workerId: "worker-1", status: "present"}],
  ["submitPreStartCheck", {...site, answers: {}}],
  ["getSiteCrewPreStartChecks", site],
  ["saveManHours", {...site, month: "2026-11", hours: 100, workers: 5}],
  ["markManHoursReported", {...site, month: "2026-11"}],
  ["getManHoursSuggestion", {...site, month: "2026-11"}],
  ["updateSiteEmergencyInfo", {...site, emergency: {}}],
  // R3 scheduling (Site Managers only)
  ["getSiteScheduleCatalogue", site],
  ["createScheduleWeek", {...site, weekStart: "2030-01-07"}],
  ["issueScheduleWeek", {organizationId: ORG, scheduleId: "s-1"}],
  ["scheduleActivity", {organizationId: ORG, scheduleId: "s-1",
    activityItemId: "act-1", foremanUid: "foreman-1",
    days: ["2030-01-07"]}],
  ["updateScheduledActivity", {organizationId: ORG, scheduleId: "s-1",
    entryId: "e-1", reason: "x"}],
  ["cancelScheduledActivity", {organizationId: ORG, scheduleId: "s-1",
    entryId: "e-1", reason: "x"}],
  ["resequenceSchedule", {organizationId: ORG, scheduleId: "s-1",
    orderedEntryIds: []}],
  ["retryScheduleRebase", site],
  ["listMakeSafeRecords", {organizationId: ORG}],
  ["reviewMakeSafeEntry", {organizationId: ORG, scheduleId: "s-1",
    entryId: "e-1", outcome: "acknowledged", note: "x"}],
  ["getScheduleWeekView", {...site, weekStart: "2030-01-07"}],
  // UPGRADE PHASE 1 — primary crews (Site Manager only).
  ["getSiteCrews", site],
  ["setForemanCrew", {...site, foremanUid: "foreman-1", workerUids: []}],
  ["scheduleWork", {...site, submissionId: "s", days: ["2026-12-01"],
    items: [{name: "SYNTHETIC"}]}],
  ["checkManualActivity", {organizationId: ORG, scheduleId: "s-1",
    entryId: "e-1", controls: "x"}],
  ["getScheduleOverview", {organizationId: ORG, weekStart: "2026-11-30"}],
  ["setPrimaryForeman", {...site, workerUid: "worker-1",
    foremanUid: "foreman-1"}],
  // R4 — worker learning evidence and crew briefings (the Admin manages
  // video CONTENT only; it never sees or records worker evidence).
  ["getMyBriefings", {organizationId: ORG}],
  ["getCrewBriefings", site],
  ["recordVideoPlayback", {organizationId: ORG, videoId: "v", versionId: "x",
    language: "en", segments: [[0, 10]]}],
  ["acknowledgeLearning", {organizationId: ORG, subject: {kind: "video",
    videoId: "v", versionId: "x", language: "en"}, answers: {received: true,
    understoodHazards: true, understoodControls: true,
    hadChanceToAsk: true}}],
  ["recordAssistedLearning", {organizationId: ORG, workerUid: "w",
    workerIdToken: "t", subject: {kind: "video", videoId: "v",
      versionId: "x", language: "en"}, answers: {received: true,
      understoodHazards: true, understoodControls: true,
      hadChanceToAsk: true}}],
  ["recordAlternativeBriefing", {...site, activityItemId: "a",
    workerUids: ["w"], deliveredAt: new Date().toISOString()}],
  ["raiseLearningConcern", {organizationId: ORG, subject: {kind: "video",
    videoId: "v", versionId: "x", language: "en"}, text: "x"}],
  // Daily briefings: the Safety Officer approves, the Site Manager
  // confirms; the Admin has no part in it (D-7).
  ["reviewDailyBriefing", {...site, briefingId: "b-1",
    decision: "publish"}],
  // P1 — the weekly safety review is the Safety Officer's (operational
  // findings answered by the Site Manager). The Admin only answers
  // content-only learning-content issues (tested in
  // safety_review_callable.test.js), never these.
  ["getSafetyReviewQueue", {organizationId: ORG}],
  ["getEntrySafetyReview", {organizationId: ORG, scheduleId: "s-1",
    entryId: "e-1"}],
  ["recordEntrySafetyReview", {organizationId: ORG, scheduleId: "s-1",
    entryId: "e-1", confirmation: {route: "inPersonBriefing",
      reason: "x"}}],
  ["raiseSafetyFinding", {organizationId: ORG, scheduleId: "s-1",
    entryId: "e-1", kind: "operational", category: "other",
    severity: "blocking", text: "x", requestId: "admin-denial-1"}],
  ["respondToSafetyFinding", {organizationId: ORG, scheduleId: "s-1",
    findingId: "f-1", response: "x"}],
  ["closeSafetyFinding", {organizationId: ORG, scheduleId: "s-1",
    findingId: "f-1", note: "x"}],
  // Learning concerns are operational records about workers.
  ["listLearningConcerns", {organizationId: ORG}],
  ["respondToLearningConcern", {organizationId: ORG, concernId: "c-1",
    response: "x"}],
  ["acknowledgeAlternativeBriefing", {organizationId: ORG, briefingId: "b",
    answers: {receivedInPerson: true, understoodHazards: true,
      understoodControls: true, hadChanceToAsk: true}}],
  ["recordAssistedBriefingAcknowledgement", {organizationId: ORG,
    briefingId: "b", workerUid: "w", workerIdToken: "t",
    answers: {receivedInPerson: true, understoodHazards: true,
      understoodControls: true, hadChanceToAsk: true}}],
  // Legacy learning, requirements, quizzes, meeting points
  ["createSafetyMeetingPoint", {organizationId: ORG, title: "P",
    category: "fall"}],
  ["updateSafetyMeetingPoint", {organizationId: ORG, id: "mp-1",
    title: "P2"}],
  ["deactivateSafetyMeetingPoint", {organizationId: ORG, id: "mp-1"}],
];

describe("Admin is refused every operational safety action", () => {
  test("the operational list names only exported callables", () => {
    for (const [name] of OPERATIONAL) {
      expect(typeof fns[name]?.run).toBe("function");
    }
  });

  test.each(OPERATIONAL)("%s refuses the system-only Admin",
    async (name, data) => {
      const before = await snapshotOrganization();
      let error;
      try {
        await fns[name].run(callRequest(ADMIN, data));
      } catch (e) {
        error = e;
      }
      expect(error).toBeDefined();
      expect(error.code).toBe("permission-denied");
      // Historical records untouched.
      expect(await snapshotOrganization()).toEqual(before);
    });
});

describe("Admin keeps system administration", () => {
  test("organization structure: create a project; a new site comes only " +
    "from a published Safety Plan (R2)", async () => {
    const project = await fns.createProject.run(callRequest(ADMIN, {
      organizationId: ORG, name: "Mombasa", code: "MSA"}));
    expect(project.id).toBeTruthy();
    await expect(fns.createSite.run(callRequest(ADMIN, {
      organizationId: ORG, projectId: project.id, name: "Mombasa Block A",
      code: "MSA-A"}))).rejects.toThrow(/publishing an approved Safety Plan/);
  });

  test("people: assign a worker to a site", async () => {
    await db.doc(`${O}/sites/site-2`).set({organizationId: ORG,
      projectId: "project-1", name: "Second", code: "S2", status: "active"});
    await fns.assignWorkerToSite.run(callRequest(ADMIN, {
      organizationId: ORG, uid: "worker-1", siteId: "site-2"}));
    const membership = (await db.doc(`users/worker-1/memberships/${ORG}`)
      .get()).data();
    expect(membership.siteIds).toContain("site-2");
  });

  test("accounts: list organization users", async () => {
    const result = await fns.listOrganizationUsers.run(callRequest(ADMIN, {
      organizationId: ORG}));
    expect(result).toBeTruthy();
  });
});
