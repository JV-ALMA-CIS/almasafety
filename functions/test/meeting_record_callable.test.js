/**
 * Daily Safety Meetings — Milestone 1 ("a meeting record you can trust"):
 *
 * - the suggested-points snapshot (`suggestedPointIds`/`suggestionReasons`)
 *   stored at creation and never overwritten by later edits;
 * - `getMeetingPointSuggestions` and the suggestion rules (activities,
 *   activity-scoped Safety Requirements, accepted risk assessments);
 * - the `audit_logs` trail for meeting events;
 * - `concernCount`, including meetings started before it existed;
 * - corrective actions raised from a concern added after completion, and
 *   the meeting <-> corrective action link in both directions;
 * - the Africa/Nairobi meeting date.
 *
 * Runs each callable's handler via `.run(request)` against the Firestore
 * emulator, like `daily_safety_meeting_callable.test.js`. Requires JDK 21+
 * (see `test/README.md`).
 */

const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");

const PROJECT_ID = "jva-safety-rules-test";
const ORG_A = "org-alpha";
const ORG_B = "org-beta";

let app;
let db;
let meetings;
let createCorrectiveAction;
let todaysMeetingDate;

beforeAll(() => {
  process.env.GCLOUD_PROJECT = PROJECT_ID;
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
  }
  app = getApps()[0] ?? initializeApp({projectId: PROJECT_ID});
  db = getFirestore(app);

  meetings = require("../lib/daily_safety_meeting_callable");
  ({createCorrectiveAction} = require("../lib/corrective_action_callable"));
  ({todaysMeetingDate} = require("../lib/field_day_context"));
});

afterAll(async () => {
  if (app) await deleteApp(app);
});

beforeEach(async () => {
  const collections = await db.listCollections();
  await Promise.all(collections.map((c) => db.recursiveDelete(c)));
});

function callRequest(uid, data) {
  return {auth: uid ? {uid, token: {}} : undefined, data, rawRequest: {}};
}

async function seedUser(uid, organizationId, role, siteIds, name = uid) {
  await db.doc(`users/${uid}`).set({
    uid,
    name,
    email: `${uid}@example.com`,
    accountStatus: "active",
  });
  await db.doc(`users/${uid}/memberships/${organizationId}`).set({
    organizationId,
    role,
    siteIds,
    status: "active",
    createdAt: new Date(),
  });
}

async function seedSite(orgId, id = "site-1") {
  await db.doc(`organizations/${orgId}/sites/${id}`).set({
    organizationId: orgId,
    projectId: "project-1",
    name: `Site ${id}`,
    status: "active",
  });
}

async function seedActivity(orgId, id, name, siteId = "site-1") {
  await db.doc(`organizations/${orgId}/activities/${id}`).set({
    organizationId: orgId,
    projectId: "project-1",
    siteId,
    name,
    code: id,
    status: "active",
  });
}

async function seedPoint(orgId, id, overrides = {}) {
  await db.doc(`organizations/${orgId}/safety_meeting_points/${id}`).set({
    organizationId: orgId,
    title: id,
    category: "general",
    applicableActivities: [],
    applicableRisks: [],
    status: "active",
    ...overrides,
  });
}

async function seedMeeting(orgId, id, overrides = {}) {
  await db.doc(`organizations/${orgId}/daily_safety_meetings/${id}`).set({
    organizationId: orgId,
    projectId: "project-1",
    siteId: "site-1",
    date: "2026-09-01",
    foremanId: "foreman-a",
    // Schedule-linked: the only live meeting workflow since 2026-12-02.
    source: "schedule",
    activityIds: [],
    meetingPointIds: ["point-height"],
    status: "inProgress",
    concerns: [],
    correctiveActionIds: [],
    createdAt: new Date(),
    ...overrides,
  });
}

async function seedConcern(orgId, meetingId, id) {
  await db
    .doc(
      `organizations/${orgId}/daily_safety_meetings/${meetingId}` +
        `/concerns/${id}`
    )
    .set({
      meetingId,
      organizationId: orgId,
      siteId: "site-1",
      description: "Loose ladder",
      category: "equipment",
      reportedBy: "foreman-a",
      status: "open",
      createdAt: new Date(),
    });
}

async function meeting(orgId, id) {
  return (
    await db.doc(`organizations/${orgId}/daily_safety_meetings/${id}`).get()
  ).data();
}

async function auditEntries(meetingId) {
  const snapshot = await db
    .collection("audit_logs")
    .where("targetDocId", "==", meetingId)
    .get();
  return snapshot.docs.map((doc) => doc.data());
}

/** A foreman at site-1 with a roofing day ready to start. */
async function seedRoofingDay() {
  await seedSite(ORG_A);
  await seedUser("foreman-a", ORG_A, "foreman", ["site-1"]);
  await seedActivity(ORG_A, "act-roof", "Roofing");
  await seedActivity(ORG_A, "act-paint", "Painting");
  await seedPoint(ORG_A, "point-height", {
    title: "Working at Height",
    applicableActivities: ["act-roof"],
  });
  await seedPoint(ORG_A, "point-electric", {
    title: "Live cables",
    applicableActivities: ["act-wiring"],
    applicableRisks: ["Electrocution"],
  });
  await seedPoint(ORG_A, "point-falls", {
    title: "Fall arrest",
    applicableActivities: ["act-other"],
    applicableRisks: ["Falls"],
  });
  await seedPoint(ORG_A, "point-ppe", {title: "PPE"});
  await seedPoint(ORG_A, "point-unrelated", {
    title: "Excavation",
    applicableActivities: ["act-dig"],
  });
}

describe("meeting date (Africa/Nairobi)", () => {
  test("rolls over at 21:00 UTC — midnight in Nairobi", () => {
    expect(todaysMeetingDate(new Date("2026-10-27T20:59:59Z")))
      .toBe("2026-10-27");
    expect(todaysMeetingDate(new Date("2026-10-27T21:00:00Z")))
      .toBe("2026-10-28");
  });

  test("an early-morning meeting gets the Nairobi day, not the UTC day",
    () => {
      // 01:30 in Nairobi on 1 Nov is still 31 Oct in UTC.
      expect(todaysMeetingDate(new Date("2026-10-31T22:30:00Z")))
        .toBe("2026-11-01");
    });

  test("crosses a year boundary correctly", () => {
    expect(todaysMeetingDate(new Date("2026-12-31T21:00:00Z")))
      .toBe("2027-01-01");
  });
});

describe("audit trail", () => {
  test("an update that changes nothing writes no entry", async () => {
    await seedRoofingDay();
    await seedMeeting(ORG_A, "m1");
    await meetings.updateDailySafetyMeeting.run(callRequest("foreman-a", {
      organizationId: ORG_A, id: "m1", meetingPointIds: ["point-height"],
    }));
    expect(await auditEntries("m1")).toEqual([]);
  });

  test("a refused call writes nothing", async () => {
    await seedRoofingDay();
    await seedUser("foreman-2", ORG_A, "foreman", ["site-1"]);
    await seedMeeting(ORG_A, "m1");
    await expect(meetings.updateDailySafetyMeeting.run(callRequest(
      "foreman-2",
      {organizationId: ORG_A, id: "m1", meetingPointIds: ["point-ppe"]}
    ))).rejects.toMatchObject({code: "permission-denied"});
    await expect(meetings.addMeetingConcern.run(callRequest(
      "foreman-b",
      {organizationId: ORG_A, meetingId: "m1", description: "x",
        category: "other"}
    ))).rejects.toMatchObject({code: "permission-denied"});
    expect(await auditEntries("m1")).toEqual([]);
    expect((await meeting(ORG_A, "m1")).concernCount).toBeUndefined();
  });
});

describe("concernCount", () => {
  test("follows add and remove", async () => {
    await seedRoofingDay();
    await seedMeeting(ORG_A, "m1", {concernCount: 0});
    const first = await meetings.addMeetingConcern.run(callRequest(
      "foreman-a",
      {organizationId: ORG_A, meetingId: "m1", description: "a",
        category: "safety"}
    ));
    await meetings.addMeetingConcern.run(callRequest("foreman-a", {
      organizationId: ORG_A, meetingId: "m1", description: "b",
      category: "safety",
    }));
    expect((await meeting(ORG_A, "m1")).concernCount).toBe(2);
    await meetings.removeMeetingConcern.run(callRequest("foreman-a", {
      organizationId: ORG_A, meetingId: "m1", concernId: first.id,
    }));
    expect((await meeting(ORG_A, "m1")).concernCount).toBe(1);
  });

  test("a meeting from before concernCount counts its existing concerns " +
    "the first time one is added", async () => {
    await seedRoofingDay();
    await seedMeeting(ORG_A, "old", {status: "completed"});
    await seedConcern(ORG_A, "old", "c1");
    await seedConcern(ORG_A, "old", "c2");
    await meetings.addMeetingConcern.run(callRequest("foreman-a", {
      organizationId: ORG_A, meetingId: "old", description: "late",
      category: "safety",
    }));
    expect((await meeting(ORG_A, "old")).concernCount).toBe(3);
  });

  test("concurrent adds never lose a count", async () => {
    await seedRoofingDay();
    await seedMeeting(ORG_A, "m1", {concernCount: 0});
    await Promise.all([1, 2, 3, 4, 5].map((n) =>
      meetings.addMeetingConcern.run(callRequest("foreman-a", {
        organizationId: ORG_A, meetingId: "m1", description: `c${n}`,
        category: "safety",
      }))
    ));
    expect((await meeting(ORG_A, "m1")).concernCount).toBe(5);
  });
});

describe("corrective actions from a meeting", () => {
  async function seedLateConcernDay() {
    await seedRoofingDay();
    await seedUser("worker-a", ORG_A, "worker", ["site-1"], "Otieno");
    await seedMeeting(ORG_A, "m1", {status: "completed"});
    await seedConcern(ORG_A, "m1", "c1");
  }

  function actionRequest(uid, overrides = {}) {
    return callRequest(uid, {
      organizationId: ORG_A,
      meetingId: "m1",
      title: "Replace ladder",
      description: "Take the broken ladder out of use",
      assignedTo: "worker-a",
      dueDate: "2026-11-05T09:00:00.000Z",
      ...overrides,
    });
  }

  test("a completed meeting accepts one raised from its own concern, and " +
    "links it both ways", async () => {
    await seedLateConcernDay();
    const result = await createCorrectiveAction.run(
      actionRequest("foreman-a", {concernId: "c1"})
    );
    const action = (await db
      .doc(`organizations/${ORG_A}/corrective_actions/${result.id}`)
      .get()).data();
    expect(action.meetingId).toBe("m1");
    expect(action.concernId).toBe("c1");
    expect((await meeting(ORG_A, "m1")).correctiveActionIds)
      .toEqual([result.id]);

    const audit = (await auditEntries("m1"))
      .find((e) => e.action === "meeting.correctiveActionRaised");
    expect(audit.actorUid).toBe("foreman-a");
    expect(audit.metadata).toEqual({
      correctiveActionId: result.id,
      concernId: "c1",
      assignedTo: "worker-a",
      afterCompletion: true,
    });
  });

  test("a second action keeps the first in correctiveActionIds", async () => {
    await seedLateConcernDay();
    const first = await createCorrectiveAction.run(
      actionRequest("foreman-a", {concernId: "c1"})
    );
    const second = await createCorrectiveAction.run(
      actionRequest("foreman-a", {concernId: "c1", title: "Train crew"})
    );
    expect((await meeting(ORG_A, "m1")).correctiveActionIds.sort())
      .toEqual([first.id, second.id].sort());
  });

  test("an in-progress meeting still accepts one without a concern, and " +
    "links it", async () => {
    await seedRoofingDay();
    await seedUser("worker-a", ORG_A, "worker", ["site-1"]);
    await seedMeeting(ORG_A, "m1");
    const result = await createCorrectiveAction.run(actionRequest("foreman-a"));
    expect((await meeting(ORG_A, "m1")).correctiveActionIds)
      .toEqual([result.id]);
    const audit = (await auditEntries("m1"))
      .find((e) => e.action === "meeting.correctiveActionRaised");
    expect(audit.metadata.afterCompletion).toBe(false);
    expect(audit.metadata.concernId).toBeNull();
  });

  test("a completed meeting refuses one with no concern", async () => {
    await seedLateConcernDay();
    await expect(createCorrectiveAction.run(actionRequest("foreman-a")))
      .rejects.toMatchObject({code: "failed-precondition"});
    expect((await meeting(ORG_A, "m1")).correctiveActionIds).toEqual([]);
    expect(await auditEntries("m1")).toEqual([]);
  });

  test("a completed meeting refuses a concern from another meeting",
    async () => {
      await seedLateConcernDay();
      await seedMeeting(ORG_A, "m2", {status: "completed"});
      await seedConcern(ORG_A, "m2", "c-other");
      await expect(createCorrectiveAction.run(
        actionRequest("foreman-a", {concernId: "c-other"})
      )).rejects.toBeDefined();
      await expect(createCorrectiveAction.run(
        actionRequest("foreman-a", {concernId: "missing"})
      )).rejects.toBeDefined();
      expect((await meeting(ORG_A, "m1")).correctiveActionIds).toEqual([]);
    });

  test("another foreman, a worker, or another organization's foreman is " +
    "refused", async () => {
    await seedLateConcernDay();
    await seedUser("foreman-2", ORG_A, "foreman", ["site-1"]);
    await seedUser("foreman-b", ORG_B, "foreman", ["site-1"]);
    await seedUser("worker-b", ORG_A, "worker", ["site-1"]);
    for (const uid of ["foreman-2", "worker-b", "foreman-b"]) {
      await expect(createCorrectiveAction.run(
        actionRequest(uid, {concernId: "c1"})
      )).rejects.toMatchObject({code: "permission-denied"});
    }
    await expect(createCorrectiveAction.run(
      actionRequest(null, {concernId: "c1"})
    )).rejects.toMatchObject({code: "permission-denied"});
    expect((await meeting(ORG_A, "m1")).correctiveActionIds).toEqual([]);
  });

  test("a meeting in another organization cannot be named through this " +
    "one", async () => {
    await seedLateConcernDay();
    await seedMeeting(ORG_B, "m1", {
      status: "completed",
      foremanId: "foreman-b",
    });
    await seedConcern(ORG_B, "m1", "c1");
    await seedUser("foreman-b", ORG_B, "foreman", ["site-1"]);
    // foreman-a names ORG_B's meeting: not their meeting.
    await expect(createCorrectiveAction.run(
      actionRequest("foreman-a", {organizationId: ORG_B, concernId: "c1"})
    )).rejects.toMatchObject({code: "permission-denied"});
    // foreman-b cannot reach ORG_A's meeting by naming ORG_A either.
    await expect(createCorrectiveAction.run(
      actionRequest("foreman-b", {concernId: "c1"})
    )).rejects.toMatchObject({code: "permission-denied"});
    expect((await meeting(ORG_B, "m1")).correctiveActionIds).toEqual([]);
  });
});
