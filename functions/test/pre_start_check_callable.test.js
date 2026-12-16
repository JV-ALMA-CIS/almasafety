/**
 * Business-logic tests for `pre_start_check_callable.ts`
 * (`getMyPreStartCheck`, `submitPreStartCheck`, `getSiteCrewPreStartChecks`)
 * and the two hooks it adds to `daily_safety_meeting_callable.ts`
 * (STOP checks attached when a meeting starts; the crew result recorded
 * when a meeting completes).
 *
 * Same shape as `daily_safety_meeting_callable.test.js`: each callable's own
 * handler is invoked via `.run(request)` against the Firestore emulator.
 * Run with `npm run test:callables`.
 */

const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");

const PROJECT_ID = "jva-safety-rules-test";
const ORG_A = "org-alpha";
const ORG_B = "org-beta";
// Today in the meeting time zone (Africa/Nairobi), as the callables store it.
const TODAY = require("../lib/field_day_context").todaysMeetingDate();
const MONDAY = require("../lib/schedule_model").mondayOf(TODAY);
/** The deterministic id of foreman-a's schedule-linked meeting today. */
const MEETING_ID = `sched-site-1-${TODAY}-foreman-a`;

let app;
let db;
let getMyPreStartCheck;
let submitPreStartCheck;
let getSiteCrewPreStartChecks;
let startScheduledMeeting;
let completeDailySafetyMeeting;
let STANDARD_QUESTIONS;

beforeAll(() => {
  process.env.GCLOUD_PROJECT = PROJECT_ID;
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
  }
  app = getApps()[0] ?? initializeApp({projectId: PROJECT_ID});
  db = getFirestore(app);

  ({
    getMyPreStartCheck,
    submitPreStartCheck,
    getSiteCrewPreStartChecks,
    STANDARD_QUESTIONS,
  } = require("../lib/pre_start_check_callable"));
  ({completeDailySafetyMeeting} =
    require("../lib/daily_safety_meeting_callable"));
  ({startScheduledMeeting} = require("../lib/field_operations_callable"));
});

afterAll(async () => {
  if (app) await deleteApp(app);
});

async function clearFirestore() {
  const collections = await db.listCollections();
  await Promise.all(collections.map((c) => db.recursiveDelete(c)));
}

async function seedUser(uid, role, siteIds, overrides = {}) {
  const {organizationId = ORG_A, membershipStatus = "active", name} =
    overrides;
  await db.doc(`users/${uid}`).set({
    uid,
    name: name ?? `Name ${uid}`,
    email: `${uid}@example.com`,
    accountStatus: "active",
  });
  await db.doc(`users/${uid}/memberships/${organizationId}`).set({
    organizationId,
    role,
    workerType: null,
    trade: null,
    siteIds,
    supervisorUid: null,
    status: membershipStatus,
    createdAt: new Date(),
    updatedAt: new Date(),
  });
}

async function seedSite(orgId, id = "site-1") {
  await db.doc(`organizations/${orgId}/sites/${id}`).set({
    organizationId: orgId,
    projectId: "project-1",
    name: "Test Site",
    status: "active",
  });
}

/**
 * Today's ISSUED schedule at site-1: one roofing entry run by foreman-a
 * with [crew], carrying the adopted plan's PPE and AHA controls. Since the
 * 2026-12-02 retirement of the manual-activity model, scheduled work is the
 * only source of a worker's Pre-Start context.
 *
 * @param {string[]} crew the crew members.
 */
async function seedSchedule(crew) {
  const week = db.doc(`organizations/${ORG_A}/work_schedules/` +
    `site-1_${MONDAY}`);
  await week.set({organizationId: ORG_A, siteId: "site-1",
    status: "issued", weekStart: MONDAY});
  await week.collection("entries").doc("e-roof").set({
    activityItemId: "act-roof", activityName: "SYNTHETIC Roof sheets",
    kind: "normal", days: [TODAY], sequence: 1, foremanUid: "foreman-a",
    crewUids: crew, baselineVersionId: "v-1", status: "scheduled",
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
  });
}

/**
 * A RETIRED-model learning requirement (kept only to prove it no longer
 * adds questions).
 *
 * @param {string} orgId the organization.
 * @param {string} id the requirement id.
 * @param {object} overrides fields.
 */
async function seedRequirement(orgId, id, overrides = {}) {
  await db.doc(`organizations/${orgId}/safety_requirements/${id}`).set({
    organizationId: orgId,
    name: `Requirement ${id}`,
    category: "General",
    risk: "medium",
    requiredLearningIds: [],
    status: "active",
    ...overrides,
  });
}

function callRequest(uid, data) {
  return {auth: {uid, token: {}}, data, rawRequest: {}};
}

/** Answers every question "yes", except the given overrides. */
function answersFor(questions, overrides = {}) {
  return questions.map((q) => ({
    questionId: q.id,
    answer: overrides[q.id]?.answer ?? "yes",
    note: overrides[q.id]?.note ?? null,
  }));
}

async function check(uid) {
  const snapshot = await db
    .doc(`organizations/${ORG_A}/pre_start_checks/${uid}_${TODAY}`)
    .get();
  return snapshot.exists ? snapshot.data() : null;
}

async function notificationsFor(uid) {
  const snapshot = await db
    .collection(`organizations/${ORG_A}/notifications`)
    .where("recipientUid", "==", uid)
    .get();
  return snapshot.docs.map((doc) => doc.data());
}

beforeEach(async () => {
  await clearFirestore();
  await seedSite(ORG_A);
  await seedUser("worker-1", "worker", ["site-1"]);
  await seedUser("foreman-a", "foreman", ["site-1"]);
  await seedSchedule(["worker-1"]);
});

describe("getMyPreStartCheck", () => {
  test("asks only what today's scheduled work needs: the five standard " +
    "questions with its PPE, then its AHA controls; the retired " +
    "learning requirements add nothing", async () => {
    await seedRequirement(ORG_A, "req-roof", {name: "Working at Height",
      risk: "high", activityId: "act-roof"});
    await seedRequirement(ORG_A, "req-fire", {name: "Fire Safety",
      risk: "high", siteId: "site-1"});

    const result = await getMyPreStartCheck.run(
      callRequest("worker-1", {organizationId: ORG_A})
    );

    expect(result.submission).toBeNull();
    expect(result.site).toEqual({id: "site-1", name: "Test Site"});
    const ids = result.questions.map((q) => q.id);
    expect(ids.slice(0, 5)).toEqual(STANDARD_QUESTIONS.map((q) => q.id));
    expect(ids.slice(5)).toEqual(["ctl-e-roof"]);
    expect(result.questions[0]).toMatchObject({items: ["Harness"],
      prompt: expect.stringMatching(/^SYNTHETIC Roof sheets: .*Harness/)});
    expect(result.questions[5].items).toEqual(["Edge protection"]);
    expect(JSON.stringify(result.questions)).not.toMatch(
      /Working at Height|Fire Safety/);
    expect(result.schedule.entries).toHaveLength(1);
  });

  test("with no scheduled work today there is no check (the retired " +
    "manual-activity fallback is gone)", async () => {
    await seedUser("worker-2", "worker", ["site-1"]);
    await expect(getMyPreStartCheck.run(
      callRequest("worker-2", {organizationId: ORG_A})
    )).rejects.toThrow(/no scheduled work today/);
  });

  test("a Foreman is told the check is for workers", async () => {
    await expect(getMyPreStartCheck.run(
      callRequest("foreman-a", {organizationId: ORG_A})
    )).rejects.toThrow(/completed by workers/);
  });

  test("a worker from another organization is refused", async () => {
    await seedUser("worker-b", "worker", ["site-1"],
      {organizationId: ORG_B});
    await expect(getMyPreStartCheck.run(
      callRequest("worker-b", {organizationId: ORG_A})
    )).rejects.toThrow();
  });
});

describe("submitPreStartCheck", () => {
  test("all yes is GO, with no concern and no notification", async () => {
    const {questions} = await getMyPreStartCheck.run(
      callRequest("worker-1", {organizationId: ORG_A})
    );
    const result = await submitPreStartCheck.run(callRequest("worker-1", {
      organizationId: ORG_A,
      answers: answersFor(questions),
    }));

    expect(result.outcome).toBe("go");
    const stored = await check("worker-1");
    expect(stored.outcome).toBe("go");
    expect(stored.siteId).toBe("site-1");
    // Scheduled work carries its activities on the entry, not here.
    expect(stored.activityIds).toEqual([]);
    expect(await notificationsFor("foreman-a")).toEqual([]);
  });

  test("a fixed answer is GO corrected", async () => {
    const {questions} = await getMyPreStartCheck.run(
      callRequest("worker-1", {organizationId: ORG_A})
    );
    const result = await submitPreStartCheck.run(callRequest("worker-1", {
      organizationId: ORG_A,
      answers: answersFor(questions, {
        "std-ppe": {answer: "fixed", note: "Collected a new helmet"},
      }),
    }));
    expect(result.outcome).toBe("goCorrected");
    expect(result.issueCount).toBe(1);
  });

  test("a cannot-fix answer is STOP: it notifies the site's Foreman and " +
    "raises a concern on today's meeting", async () => {
    await db.doc(`organizations/${ORG_A}/daily_safety_meetings/` +
      MEETING_ID).set({
      organizationId: ORG_A,
      projectId: "project-1",
      siteId: "site-1",
      date: TODAY,
      startTime: new Date(),
      foremanId: "foreman-a",
      activityIds: [],
      meetingPointIds: [],
      source: "schedule",
      status: "inProgress",
    });
    const {questions} = await getMyPreStartCheck.run(
      callRequest("worker-1", {organizationId: ORG_A})
    );
    const result = await submitPreStartCheck.run(callRequest("worker-1", {
      organizationId: ORG_A,
      answers: answersFor(questions, {
        "std-tools": {answer: "cannotFix", note: "Grinder guard is broken"},
      }),
    }));

    expect(result.outcome).toBe("stop");
    const stored = await check("worker-1");
    expect(stored.meetingId).toBe(MEETING_ID);
    const concern = (await db.doc(
      `organizations/${ORG_A}/daily_safety_meetings/${MEETING_ID}/` +
        `concerns/${stored.concernId}`
    ).get()).data();
    expect(concern.source).toBe("preStartCheck");
    expect(concern.status).toBe("open");
    expect(concern.description).toContain("Grinder guard is broken");
    const notes = await notificationsFor("foreman-a");
    expect(notes).toHaveLength(1);
    expect(notes[0].title).toContain("Pre-Start STOP");
  });

  test("a STOP before the meeting exists is attached when the Foreman " +
    "starts it", async () => {
    const {questions} = await getMyPreStartCheck.run(
      callRequest("worker-1", {organizationId: ORG_A})
    );
    await submitPreStartCheck.run(callRequest("worker-1", {
      organizationId: ORG_A,
      answers: answersFor(questions, {
        "std-fit": {answer: "cannotFix", note: "Feeling dizzy"},
      }),
    }));
    expect((await check("worker-1")).concernId).toBeNull();

    const meeting = await startScheduledMeeting.run(
      callRequest("foreman-a", {
        organizationId: ORG_A,
        siteId: "site-1",
        entries: [{scheduleId: `site-1_${MONDAY}`, entryId: "e-roof"}],
      })
    );

    const stored = await check("worker-1");
    expect(stored.meetingId).toBe(meeting.id);
    expect(stored.concernId).toEqual(expect.any(String));
  });

  test("a note is required for any No answer", async () => {
    const {questions} = await getMyPreStartCheck.run(
      callRequest("worker-1", {organizationId: ORG_A})
    );
    await expect(submitPreStartCheck.run(callRequest("worker-1", {
      organizationId: ORG_A,
      answers: answersFor(questions, {"std-area": {answer: "fixed"}}),
    }))).rejects.toThrow(/say what you fixed/);
  });

  test("skipping a question is refused", async () => {
    const {questions} = await getMyPreStartCheck.run(
      callRequest("worker-1", {organizationId: ORG_A})
    );
    await expect(submitPreStartCheck.run(callRequest("worker-1", {
      organizationId: ORG_A,
      answers: answersFor(questions).slice(1),
    }))).rejects.toThrow(/questions have changed/);
  });

  test("a second check the same day is refused, and the first is kept",
    async () => {
      const {questions} = await getMyPreStartCheck.run(
        callRequest("worker-1", {organizationId: ORG_A})
      );
      await submitPreStartCheck.run(callRequest("worker-1", {
        organizationId: ORG_A,
        answers: answersFor(questions),
      }));
      await expect(submitPreStartCheck.run(callRequest("worker-1", {
        organizationId: ORG_A,
        answers: answersFor(questions, {
          "std-ppe": {answer: "cannotFix", note: "x"},
        }),
      }))).rejects.toThrow(/already completed/);
      expect((await check("worker-1")).outcome).toBe("go");

      const again = await getMyPreStartCheck.run(
        callRequest("worker-1", {organizationId: ORG_A})
      );
      expect(again.submission.outcome).toBe("go");
      expect(again.questions).toEqual([]);
    });

  test("a check saved offline is accepted on its own day, but not counted " +
    "for a later day", async () => {
    const {date, questions} = await getMyPreStartCheck.run(
      callRequest("worker-1", {organizationId: ORG_A})
    );
    await expect(submitPreStartCheck.run(callRequest("worker-1", {
      organizationId: ORG_A,
      forDate: "2020-01-01",
      answers: answersFor(questions),
    }))).rejects.toThrow(/was for 2020-01-01/);
    expect(await check("worker-1")).toBeNull();

    const result = await submitPreStartCheck.run(callRequest("worker-1", {
      organizationId: ORG_A,
      forDate: date,
      answers: answersFor(questions),
    }));
    expect(result.outcome).toBe("go");
  });
});

describe("getSiteCrewPreStartChecks", () => {
  test("lists every crew member, with null for one not done yet",
    async () => {
      await seedUser("worker-2", "worker", ["site-1"]);
      await seedSchedule(["worker-1", "worker-2"]);
      const {questions} = await getMyPreStartCheck.run(
        callRequest("worker-1", {organizationId: ORG_A})
      );
      await submitPreStartCheck.run(callRequest("worker-1", {
        organizationId: ORG_A,
        answers: answersFor(questions, {
          "std-ppe": {answer: "fixed", note: "Swapped gloves"},
        }),
      }));

      const result = await getSiteCrewPreStartChecks.run(
        callRequest("foreman-a", {organizationId: ORG_A, siteId: "site-1"})
      );

      expect(result.workers).toEqual([
        {
          workerId: "worker-1",
          workerName: "Name worker-1",
          outcome: "goCorrected",
          issues: [{
            prompt: questions.find((q) => q.id === "std-ppe").prompt,
            answer: "fixed",
            note: "Swapped gloves",
          }],
        },
        {
          workerId: "worker-2",
          workerName: "Name worker-2",
          outcome: null,
          issues: [],
        },
      ]);
    });

  test("a Foreman of another site, and a worker, are refused", async () => {
    await seedUser("foreman-x", "foreman", ["site-9"]);
    await expect(getSiteCrewPreStartChecks.run(
      callRequest("foreman-x", {organizationId: ORG_A, siteId: "site-1"})
    )).rejects.toThrow();
    await expect(getSiteCrewPreStartChecks.run(
      callRequest("worker-1", {organizationId: ORG_A, siteId: "site-1"})
    )).rejects.toThrow();
  });

  test("a Site Manager may view any site", async () => {
    await seedUser("manager-1", "siteManager", []);
    const result = await getSiteCrewPreStartChecks.run(
      callRequest("manager-1", {organizationId: ORG_A, siteId: "site-1"})
    );
    expect(result.workers.map((w) => w.workerId)).toEqual(["worker-1"]);
  });
});

describe("completeDailySafetyMeeting (crew result)", () => {
  async function seedCompletableMeeting() {
    await db.doc(`organizations/${ORG_A}/daily_safety_meetings/m-1`).set({
      organizationId: ORG_A,
      projectId: "project-1",
      siteId: "site-1",
      date: TODAY,
      startTime: new Date(),
      foremanId: "foreman-a",
      activityIds: [],
      meetingPointIds: ["point-1"],
      source: "schedule",
      scheduleLinks: [{scheduleId: `site-1_${MONDAY}`, entryId: "e-roof",
        activityName: "SYNTHETIC Roof sheets", crewUids: ["worker-1"],
        ahas: []}],
      scheduleEntryIds: ["e-roof"],
      baselineAhaIds: [],
      status: "inProgress",
    });
  }

  test("records the crew result and note", async () => {
    await seedCompletableMeeting();
    await completeDailySafetyMeeting.run(callRequest("foreman-a", {
      organizationId: ORG_A,
      id: "m-1",
      crewOutcome: "goCorrected",
      crewOutcomeNote: "Barricade moved before work",
    }));
    const meeting = (await db
      .doc(`organizations/${ORG_A}/daily_safety_meetings/m-1`).get()).data();
    expect(meeting.status).toBe("completed");
    expect(meeting.crewOutcome).toBe("goCorrected");
    expect(meeting.crewOutcomeNote).toBe("Barricade moved before work");
  });

  test("a crew STOP notifies every Site Manager", async () => {
    await seedCompletableMeeting();
    await seedUser("manager-1", "siteManager", []);
    await completeDailySafetyMeeting.run(callRequest("foreman-a", {
      organizationId: ORG_A,
      id: "m-1",
      crewOutcome: "stop",
      crewOutcomeNote: "Scaffold failed inspection",
    }));
    const notes = await notificationsFor("manager-1");
    expect(notes).toHaveLength(1);
    expect(notes[0].message).toContain("Scaffold failed inspection");
  });

  test("a non-GO result without a note is refused", async () => {
    await seedCompletableMeeting();
    await expect(completeDailySafetyMeeting.run(callRequest("foreman-a", {
      organizationId: ORG_A,
      id: "m-1",
      crewOutcome: "stop",
    }))).rejects.toThrow(/add a note/);
  });

  test("an unknown result is refused", async () => {
    await seedCompletableMeeting();
    await expect(completeDailySafetyMeeting.run(callRequest("foreman-a", {
      organizationId: ORG_A,
      id: "m-1",
      crewOutcome: "maybe",
    }))).rejects.toThrow(/crewOutcome must be/);
  });
});

describe("the Safety Plan's daily worker checks", () => {
  test("the tools question covers cords, hand/power tools and machinery",
    () => {
      const tools = STANDARD_QUESTIONS.find((q) => q.id === "std-tools");
      expect(tools.prompt).toMatch(/electrical cords/);
      expect(tools.prompt).toMatch(/hand and power tools/);
      expect(tools.prompt).toMatch(/machinery/);
    });

  test("only what the day's activities need is asked", () => {
    const {questionsForWork} = require("../lib/pre_start_check_callable");
    const work = (activityName, ppe) => ({entryId: activityName,
      activityName, ppe, controls: []});
    const find = (questions, id) => questions.find((q) => q.id === id);
    // Painting: no harness, boots, cords or machinery.
    const painting = questionsForWork([work("Painting", ["Gloves", "Mask"])]);
    expect(painting).toHaveLength(5);
    expect(find(painting, "std-ppe").items).toEqual(["Gloves", "Mask"]);
    expect(find(painting, "std-tools").items).toEqual(["hand tools"]);
    expect(JSON.stringify(painting))
      .not.toMatch(/harness|boots|cords|machinery/i);
    // Electrical work is asked about its cords and power tools.
    const wiring = questionsForWork([work("Electrical wiring", ["Gloves"])]);
    expect(find(wiring, "std-tools").prompt).toContain("cords");
    // Two activities: one PPE question, each item once.
    const both = questionsForWork([work("Painting", ["Gloves", "Mask"]),
      work("Excavation", ["gloves", "Boots"])]);
    expect(both.filter((q) => q.id === "std-ppe")).toHaveLength(1);
    expect(find(both, "std-ppe").items).toHaveLength(3);
    expect(find(both, "std-tools").prompt).toContain("machinery");
    // The plan lists no PPE: nothing is invented.
    expect(find(questionsForWork([work("Cleaning", [])]), "std-ppe"))
      .toMatchObject({items: [],
        prompt: "Cleaning: I am wearing the right PPE for this work."});
  });

  test("still only five standard questions", () => {
    expect(STANDARD_QUESTIONS).toHaveLength(5);
  });
});
