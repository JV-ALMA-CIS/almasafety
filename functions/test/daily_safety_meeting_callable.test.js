/**
 * Business-logic tests for `daily_safety_meeting_callable.ts`
 * (`createDailySafetyMeeting`, `recordMeetingAttendance`,
 * `addMeetingConcern`), focused on cross-organization authorization.
 *
 * Mirrors `hazard_callable.test.js`'s shape: these invoke each callable's
 * own exported handler via `.run(request)` — the same code path Cloud
 * Functions itself calls — against a running Firestore emulator, so they
 * exercise the ADMIN-SDK BUSINESS LOGIC that `firestore.rules.test.js`
 * structurally cannot reach (rules are bypassed by the Admin SDK entirely).
 *
 * This suite exists specifically to close the gap identified in the
 * organization-isolation audit: prior to this file, Daily Safety Meetings
 * had zero callable-level tests, so `requireActiveForeman`/
 * `requireSiteMatches`/`requireActivitiesAtSite`/`requireActiveMeetingPoints`
 * and the attendance/concern cross-org checks were verified only by code
 * inspection.
 *
 * Requires the Firestore emulator — see `npm run test:callables`, which
 * wraps this suite in `firebase emulators:exec` exactly like `test:rules`.
 * Requires JDK 21+, per `test/README.md`.
 */

const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");
const {getStorage} = require("firebase-admin/storage");

const PROJECT_ID = "jva-safety-rules-test";
const ORG_A = "org-alpha";
const ORG_B = "org-beta";

let app;
let db;
let completeDailySafetyMeeting;
let updateDailySafetyMeeting;
let recordMeetingAttendance;
let addMeetingConcern;
let updateMeetingConcern;
let removeMeetingConcern;
let setMeetingPointNote;
let removeMeetingPointNote;
let addMeetingEvidence;
let removeMeetingEvidence;

beforeAll(() => {
  process.env.GCLOUD_PROJECT = PROJECT_ID;
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
  }

  app = getApps()[0] ?? initializeApp({projectId: PROJECT_ID,
    storageBucket: `${PROJECT_ID}.appspot.com`});
  db = getFirestore(app);

  ({
    completeDailySafetyMeeting,
    updateDailySafetyMeeting,
    recordMeetingAttendance,
    addMeetingConcern,
    updateMeetingConcern,
    removeMeetingConcern,
    setMeetingPointNote,
    removeMeetingPointNote,
    addMeetingEvidence,
    removeMeetingEvidence,
  } = require("../lib/daily_safety_meeting_callable"));
});

afterAll(async () => {
  if (app) await deleteApp(app);
});

async function clearFirestore() {
  const collections = await db.listCollections();
  await Promise.all(collections.map((c) => db.recursiveDelete(c)));
}

function profile(uid, overrides = {}) {
  return {
    uid,
    name: "Test User",
    email: `${uid}@example.com`,
    accountStatus: "active",
    ...overrides,
  };
}

/**
 * Seeds a `users/{uid}/memberships/{organizationId}` document — the source
 * of truth for organization/role/site membership under the multi-org model.
 */
async function seedMembership(
  uid, organizationId, role, siteIds, overrides = {}
) {
  await db.doc(`users/${uid}/memberships/${organizationId}`).set({
    organizationId,
    role,
    workerType: null,
    trade: null,
    siteIds,
    supervisorUid: null,
    status: "active",
    approvedAt: new Date(),
    approvedBy: "approver-a",
    createdAt: new Date(),
    updatedAt: new Date(),
    ...overrides,
  });
}

async function seedForeman(uid, siteId = "site-1", overrides = {}) {
  const {
    organizationId = ORG_A, membershipStatus, ...profileOverrides
  } = overrides;
  await db.doc(`users/${uid}`).set(profile(uid, profileOverrides));
  await seedMembership(uid, organizationId, "foreman", [siteId],
    membershipStatus ? {status: membershipStatus} : {});
}

async function seedWorker(uid, siteId = "site-1", overrides = {}) {
  const {
    organizationId = ORG_A, membershipStatus, ...profileOverrides
  } = overrides;
  await db.doc(`users/${uid}`).set(profile(uid, profileOverrides));
  await seedMembership(uid, organizationId, "worker", [siteId],
    membershipStatus ? {status: membershipStatus} : {});
}

async function seedSite(orgId, id = "site-1", overrides = {}) {
  await db.doc(`organizations/${orgId}/sites/${id}`).set({
    organizationId: orgId,
    projectId: "project-1",
    name: "Test Site",
    status: "active",
    ...overrides,
  });
}

async function seedActivity(orgId, id, overrides = {}) {
  await db.doc(`organizations/${orgId}/activities/${id}`).set({
    organizationId: orgId,
    projectId: "project-1",
    siteId: "site-1",
    name: "Roofing",
    code: `CODE-${id}`,
    status: "active",
    ...overrides,
  });
}

async function seedMeetingPoint(orgId, id, overrides = {}) {
  await db.doc(`organizations/${orgId}/safety_meeting_points/${id}`).set({
    organizationId: orgId,
    title: "Working at Height",
    category: "height",
    applicableActivities: [],
    applicableRisks: [],
    status: "active",
    ...overrides,
  });
}

async function seedSafetyLearning(orgId, id, overrides = {}) {
  await db.doc(`organizations/${orgId}/safety_learning/${id}`).set({
    organizationId: orgId,
    title: `Learning ${id}`,
    type: "document",
    contentReference: `ref-${id}`,
    status: "active",
    createdAt: new Date(),
    updatedAt: new Date(),
    ...overrides,
  });
}

async function seedSafetyRequirement(orgId, id, overrides = {}) {
  await db.doc(`organizations/${orgId}/safety_requirements/${id}`).set({
    organizationId: orgId,
    name: `Requirement ${id}`,
    category: "General",
    risk: "medium",
    requiredLearningIds: [],
    status: "active",
    createdAt: new Date(),
    updatedAt: new Date(),
    ...overrides,
  });
}

async function seedWorkerLearningRecord(orgId, workerUid, learningId, status) {
  await db
    .doc(
      `organizations/${orgId}/worker_learning_records/` +
        `${workerUid}_${learningId}`
    )
    .set({
      workerUid,
      organizationId: orgId,
      learningId,
      status,
      assignedAt: new Date(),
      ...(status === "completed" ? {completedAt: new Date()} : {}),
    });
}

async function seedMeeting(orgId, id, overrides = {}) {
  await db.doc(`organizations/${orgId}/daily_safety_meetings/${id}`).set({
    organizationId: orgId,
    projectId: "project-1",
    siteId: "site-1",
    date: "2026-09-01",
    startTime: new Date(),
    endTime: null,
    foremanId: "foreman-a",
    activityIds: [],
    meetingPointIds: [],
    status: "inProgress",
    concerns: [],
    correctiveActionIds: [],
    createdAt: new Date(),
    completedAt: null,
    ...overrides,
  });
}

function callRequest(uid, data) {
  return {
    auth: {uid, token: {}},
    data,
    rawRequest: {},
  };
}

async function getMeeting(orgId, id) {
  const snapshot = await db.doc(
    `organizations/${orgId}/daily_safety_meetings/${id}`
  ).get();
  return snapshot.data();
}

async function getPointNote(orgId, meetingId, meetingPointId) {
  const snapshot = await db.doc(
    `organizations/${orgId}/daily_safety_meetings/${meetingId}` +
      `/point_notes/${meetingPointId}`
  ).get();
  return snapshot.exists ? snapshot.data() : null;
}

async function getEvidence(orgId, meetingId, evidenceId) {
  const snapshot = await db.doc(
    `organizations/${orgId}/daily_safety_meetings/${meetingId}` +
      `/evidence/${evidenceId}`
  ).get();
  return snapshot.exists ? snapshot.data() : null;
}

beforeEach(async () => {
  await clearFirestore();
  await seedSite(ORG_A);
  await seedForeman("foreman-a");
});

describe("recordMeetingAttendance", () => {
  test("the meeting's own foreman can record a worker's attendance",
    async () => {
      await seedMeeting(ORG_A, "meeting-1");
      await seedWorker("worker-a", "site-1");

      const result = await recordMeetingAttendance.run(
        callRequest("foreman-a", {
          organizationId: ORG_A,
          meetingId: "meeting-1",
          workerId: "worker-a",
          status: "present",
        })
      );

      expect(result.status).toBe("present");
    });

  test("a worker from another organization cannot be marked attendant, " +
    "even with the same literal uid pattern", async () => {
    await seedMeeting(ORG_A, "meeting-1");
    await seedWorker("worker-b", "site-1", {organizationId: ORG_B});

    await expect(
      recordMeetingAttendance.run(
        callRequest("foreman-a", {
          organizationId: ORG_A,
          meetingId: "meeting-1",
          workerId: "worker-b",
          status: "present",
        })
      )
    ).rejects.toThrow(/does not belong to the given organization/);
  });

  test("a foreman from another organization cannot record attendance on " +
    "an Org A meeting by naming Org A's organizationId", async () => {
    await seedMeeting(ORG_A, "meeting-1");
    await seedForeman("foreman-b", "site-1", {organizationId: ORG_B});
    await seedWorker("worker-a", "site-1");

    await expect(
      recordMeetingAttendance.run(
        callRequest("foreman-b", {
          organizationId: ORG_A,
          meetingId: "meeting-1",
          workerId: "worker-a",
          status: "present",
        })
      )
    ).rejects.toThrow();
  });

  test("a meeting id that only exists in another organization is refused",
    async () => {
      await seedSite(ORG_B, "site-b");
      await seedMeeting(ORG_B, "meeting-1", {siteId: "site-b"});
      await seedWorker("worker-a", "site-1");

      await expect(
        recordMeetingAttendance.run(
          callRequest("foreman-a", {
            organizationId: ORG_A,
            meetingId: "meeting-1",
            workerId: "worker-a",
            status: "present",
          })
        )
      ).rejects.toThrow();
    });
});

describe("recordMeetingAttendance (D7: legacy learning gate removed)", () => {
  test("still allows marking that same worker absent", async () => {
    await seedActivity(ORG_A, "activity-1", {siteId: "site-1"});
    await seedSafetyLearning(ORG_A, "l1");
    await seedSafetyRequirement(ORG_A, "r1", {
      requiredLearningIds: ["l1"],
      activityId: "activity-1",
    });
    await seedMeeting(ORG_A, "meeting-1", {activityIds: ["activity-1"]});
    await seedWorker("worker-a", "site-1");

    const result = await recordMeetingAttendance.run(
      callRequest("foreman-a", {
        organizationId: ORG_A,
        meetingId: "meeting-1",
        workerId: "worker-a",
        status: "absent",
      })
    );

    expect(result.status).toBe("absent");
  });

  test("succeeds marking present once the worker has completed the " +
    "required learning", async () => {
    await seedActivity(ORG_A, "activity-1", {siteId: "site-1"});
    await seedSafetyLearning(ORG_A, "l1");
    await seedSafetyRequirement(ORG_A, "r1", {
      requiredLearningIds: ["l1"],
      activityId: "activity-1",
    });
    await seedWorkerLearningRecord(ORG_A, "worker-a", "l1", "completed");
    await seedMeeting(ORG_A, "meeting-1", {activityIds: ["activity-1"]});
    await seedWorker("worker-a", "site-1");

    const result = await recordMeetingAttendance.run(
      callRequest("foreman-a", {
        organizationId: ORG_A,
        meetingId: "meeting-1",
        workerId: "worker-a",
        status: "present",
      })
    );

    expect(result.status).toBe("present");
  });
});

describe("D7 — gatesAttendance no longer gates (worker Present, via " +
  "recordMeetingAttendance)", () => {
  test("gatesAttendance: false allows marking Present even with " +
    "incomplete learning", async () => {
    await seedActivity(ORG_A, "activity-1", {siteId: "site-1"});
    await seedSafetyLearning(ORG_A, "l1");
    await seedSafetyRequirement(ORG_A, "r1", {
      requiredLearningIds: ["l1"],
      activityId: "activity-1",
      gatesAttendance: false,
    });
    await seedMeeting(ORG_A, "meeting-1", {activityIds: ["activity-1"]});
    await seedWorker("worker-a", "site-1");

    const result = await recordMeetingAttendance.run(
      callRequest("foreman-a", {
        organizationId: ORG_A,
        meetingId: "meeting-1",
        workerId: "worker-a",
        status: "present",
      })
    );

    expect(result.status).toBe("present");
  });

  test("gatesAttendance: false still allows marking Absent (unaffected — " +
    "Absent was never gated by either kind of requirement)", async () => {
    await seedActivity(ORG_A, "activity-1", {siteId: "site-1"});
    await seedSafetyLearning(ORG_A, "l1");
    await seedSafetyRequirement(ORG_A, "r1", {
      requiredLearningIds: ["l1"],
      activityId: "activity-1",
      gatesAttendance: true,
    });
    await seedMeeting(ORG_A, "meeting-1", {activityIds: ["activity-1"]});
    await seedWorker("worker-a", "site-1");

    const result = await recordMeetingAttendance.run(
      callRequest("foreman-a", {
        organizationId: ORG_A,
        meetingId: "meeting-1",
        workerId: "worker-a",
        status: "absent",
      })
    );

    expect(result.status).toBe("absent");
  });

  test("when every applicable requirement is non-gating, incomplete " +
    "learning never blocks Present", async () => {
    await seedActivity(ORG_A, "activity-1", {siteId: "site-1"});
    await seedSafetyLearning(ORG_A, "l1");
    await seedSafetyLearning(ORG_A, "l2");
    await seedSafetyRequirement(ORG_A, "r1", {
      requiredLearningIds: ["l1"],
      activityId: "activity-1",
      gatesAttendance: false,
    });
    await seedSafetyRequirement(ORG_A, "r2", {
      requiredLearningIds: ["l2"],
      activityId: "activity-1",
      gatesAttendance: false,
    });
    await seedMeeting(ORG_A, "meeting-1", {activityIds: ["activity-1"]});
    await seedWorker("worker-a", "site-1");

    const result = await recordMeetingAttendance.run(
      callRequest("foreman-a", {
        organizationId: ORG_A,
        meetingId: "meeting-1",
        workerId: "worker-a",
        status: "present",
      })
    );

    expect(result.status).toBe("present");
  });

  test("SITE SCOPE: a site-scoped non-gating requirement does not block " +
    "Present", async () => {
    await seedActivity(ORG_A, "activity-1", {siteId: "site-1"});
    await seedSafetyLearning(ORG_A, "l1");
    await seedSafetyRequirement(ORG_A, "r1", {
      requiredLearningIds: ["l1"],
      siteId: "site-1",
      gatesAttendance: false,
    });
    await seedMeeting(ORG_A, "meeting-1", {activityIds: ["activity-1"]});
    await seedWorker("worker-a", "site-1");

    const result = await recordMeetingAttendance.run(
      callRequest("foreman-a", {
        organizationId: ORG_A,
        meetingId: "meeting-1",
        workerId: "worker-a",
        status: "present",
      })
    );

    expect(result.status).toBe("present");
  });
});

describe("D7 — requiredBeforeWork never changes attendance", () => {
  test("pre-work-only (non-gating) learning does NOT block Present",
    async () => {
      await seedWorker("worker-a");
      await seedActivity(ORG_A, "activity-1");
      await seedSafetyLearning(ORG_A, "l1");
      await seedSafetyRequirement(ORG_A, "r1", {
        requiredLearningIds: ["l1"],
        requiredBeforeWork: true,
        gatesAttendance: false,
      });
      await seedMeeting(ORG_A, "meeting-1", {activityIds: ["activity-1"]});

      const result = await recordMeetingAttendance.run(
        callRequest("foreman-a", {
          organizationId: ORG_A,
          meetingId: "meeting-1",
          workerId: "worker-a",
          status: "present",
        })
      );

      expect(result.status).toBe("present");
    });
});

describe("addMeetingConcern", () => {
  test("the meeting's own foreman can add a concern", async () => {
    await seedMeeting(ORG_A, "meeting-1");

    const result = await addMeetingConcern.run(
      callRequest("foreman-a", {
        organizationId: ORG_A,
        meetingId: "meeting-1",
        description: "Loose scaffolding",
        category: "safety",
      })
    );

    expect(result.meetingId).toBe("meeting-1");
  });

  test("a foreman from another organization cannot add a concern to an " +
    "Org A meeting", async () => {
    await seedMeeting(ORG_A, "meeting-1");
    await seedForeman("foreman-b", "site-1", {organizationId: ORG_B});

    await expect(
      addMeetingConcern.run(
        callRequest("foreman-b", {
          organizationId: ORG_A,
          meetingId: "meeting-1",
          description: "Should be refused",
          category: "safety",
        })
      )
    ).rejects.toThrow();
  });

  test("a meeting id that only exists in another organization is refused",
    async () => {
      await seedSite(ORG_B, "site-b");
      await seedMeeting(ORG_B, "meeting-1", {siteId: "site-b"});

      await expect(
        addMeetingConcern.run(
          callRequest("foreman-a", {
            organizationId: ORG_A,
            meetingId: "meeting-1",
            description: "Should be refused",
            category: "safety",
          })
        )
      ).rejects.toThrow();
    });

  test("a concern CAN still be added once the meeting is completed — " +
    "deliberate exception, unlike update/remove", async () => {
    await seedMeeting(ORG_A, "meeting-1", {status: "completed"});

    const result = await addMeetingConcern.run(
      callRequest("foreman-a", {
        organizationId: ORG_A,
        meetingId: "meeting-1",
        description: "Remembered this the next day",
        category: "safety",
      })
    );

    expect(result.meetingId).toBe("meeting-1");
  });

  test("updateMeetingConcern still refuses once the meeting is completed",
    async () => {
      await seedMeeting(ORG_A, "meeting-1");
      const added = await addMeetingConcern.run(
        callRequest("foreman-a", {
          organizationId: ORG_A,
          meetingId: "meeting-1",
          description: "Original",
          category: "safety",
        })
      );
      await db.doc(`organizations/${ORG_A}/daily_safety_meetings/meeting-1`)
        .update({status: "completed"});

      await expect(
        updateMeetingConcern.run(
          callRequest("foreman-a", {
            organizationId: ORG_A,
            meetingId: "meeting-1",
            concernId: added.id,
            description: "Edited after completion",
          })
        )
      ).rejects.toThrow();
    });

  test("removeMeetingConcern still refuses once the meeting is completed",
    async () => {
      await seedMeeting(ORG_A, "meeting-1");
      const added = await addMeetingConcern.run(
        callRequest("foreman-a", {
          organizationId: ORG_A,
          meetingId: "meeting-1",
          description: "Original",
          category: "safety",
        })
      );
      await db.doc(`organizations/${ORG_A}/daily_safety_meetings/meeting-1`)
        .update({status: "completed"});

      await expect(
        removeMeetingConcern.run(
          callRequest("foreman-a", {
            organizationId: ORG_A,
            meetingId: "meeting-1",
            concernId: added.id,
          })
        )
      ).rejects.toThrow();
    });
});

describe("setMeetingPointNote", () => {
  test("the meeting's own foreman can set a note on a covered point",
    async () => {
      await seedMeetingPoint(ORG_A, "point-1");
      await seedMeeting(ORG_A, "meeting-1", {meetingPointIds: ["point-1"]});

      await setMeetingPointNote.run(
        callRequest("foreman-a", {
          organizationId: ORG_A,
          meetingId: "meeting-1",
          meetingPointId: "point-1",
          note: "Reminded workers to maintain three points of contact.",
        })
      );

      const note = await getPointNote(ORG_A, "meeting-1", "point-1");
      expect(note).not.toBeNull();
      expect(note.note).toBe(
        "Reminded workers to maintain three points of contact."
      );
      expect(note.recordedBy).toBe("foreman-a");
    });

  test("setting a note again overwrites the previous one (deterministic " +
    "id, one note per point)", async () => {
    await seedMeetingPoint(ORG_A, "point-1");
    await seedMeeting(ORG_A, "meeting-1", {meetingPointIds: ["point-1"]});

    await setMeetingPointNote.run(
      callRequest("foreman-a", {
        organizationId: ORG_A,
        meetingId: "meeting-1",
        meetingPointId: "point-1",
        note: "First note.",
      })
    );
    await setMeetingPointNote.run(
      callRequest("foreman-a", {
        organizationId: ORG_A,
        meetingId: "meeting-1",
        meetingPointId: "point-1",
        note: "Corrected note.",
      })
    );

    const note = await getPointNote(ORG_A, "meeting-1", "point-1");
    expect(note.note).toBe("Corrected note.");
  });

  test("a note is refused for a point NOT currently on the meeting",
    async () => {
      await seedMeetingPoint(ORG_A, "point-1");
      await seedMeeting(ORG_A, "meeting-1", {meetingPointIds: []});

      await expect(
        setMeetingPointNote.run(
          callRequest("foreman-a", {
            organizationId: ORG_A,
            meetingId: "meeting-1",
            meetingPointId: "point-1",
            note: "Should be refused.",
          })
        )
      ).rejects.toThrow();
    });

  test("a foreman from another organization cannot set a note on an " +
    "Org A meeting", async () => {
    await seedMeetingPoint(ORG_A, "point-1");
    await seedMeeting(ORG_A, "meeting-1", {meetingPointIds: ["point-1"]});
    await seedForeman("foreman-b", "site-1", {organizationId: ORG_B});

    await expect(
      setMeetingPointNote.run(
        callRequest("foreman-b", {
          organizationId: ORG_A,
          meetingId: "meeting-1",
          meetingPointId: "point-1",
          note: "Should be refused.",
        })
      )
    ).rejects.toThrow();
  });

  test("a note CAN still be set once the meeting is completed — " +
    "deliberate exception, matching addMeetingConcern/addMeetingEvidence",
  async () => {
    await seedMeetingPoint(ORG_A, "point-1");
    await seedMeeting(ORG_A, "meeting-1", {
      meetingPointIds: ["point-1"],
      status: "completed",
    });

    await setMeetingPointNote.run(
      callRequest("foreman-a", {
        organizationId: ORG_A,
        meetingId: "meeting-1",
        meetingPointId: "point-1",
        note: "Remembered this detail afterward.",
      })
    );

    const note = await getPointNote(ORG_A, "meeting-1", "point-1");
    expect(note.note).toBe("Remembered this detail afterward.");
  });
});

describe("removeMeetingPointNote", () => {
  test("the meeting's own foreman can remove a previously set note",
    async () => {
      await seedMeetingPoint(ORG_A, "point-1");
      await seedMeeting(ORG_A, "meeting-1", {meetingPointIds: ["point-1"]});
      await setMeetingPointNote.run(
        callRequest("foreman-a", {
          organizationId: ORG_A,
          meetingId: "meeting-1",
          meetingPointId: "point-1",
          note: "Will be removed.",
        })
      );

      await removeMeetingPointNote.run(
        callRequest("foreman-a", {
          organizationId: ORG_A,
          meetingId: "meeting-1",
          meetingPointId: "point-1",
        })
      );

      const note = await getPointNote(ORG_A, "meeting-1", "point-1");
      expect(note).toBeNull();
    });

  test("removing a note succeeds even if the point is no longer on " +
    "meetingPointIds — this is how the client cleans up a note when the " +
    "point itself is removed from the meeting", async () => {
    await seedMeetingPoint(ORG_A, "point-1");
    await seedMeeting(ORG_A, "meeting-1", {meetingPointIds: ["point-1"]});
    await setMeetingPointNote.run(
      callRequest("foreman-a", {
        organizationId: ORG_A,
        meetingId: "meeting-1",
        meetingPointId: "point-1",
        note: "Will be removed.",
      })
    );

    // Simulates updateDailySafetyMeeting removing the point from the
    // meeting's own meetingPointIds, as the client does before/alongside
    // calling removeMeetingPointNote.
    await db.doc(`organizations/${ORG_A}/daily_safety_meetings/meeting-1`)
      .update({meetingPointIds: []});

    await removeMeetingPointNote.run(
      callRequest("foreman-a", {
        organizationId: ORG_A,
        meetingId: "meeting-1",
        meetingPointId: "point-1",
      })
    );

    const note = await getPointNote(ORG_A, "meeting-1", "point-1");
    expect(note).toBeNull();
  });

  test("a foreman from another organization cannot remove a note from " +
    "an Org A meeting", async () => {
    await seedMeetingPoint(ORG_A, "point-1");
    await seedMeeting(ORG_A, "meeting-1", {meetingPointIds: ["point-1"]});
    await setMeetingPointNote.run(
      callRequest("foreman-a", {
        organizationId: ORG_A,
        meetingId: "meeting-1",
        meetingPointId: "point-1",
        note: "Should survive.",
      })
    );
    await seedForeman("foreman-b", "site-1", {organizationId: ORG_B});

    await expect(
      removeMeetingPointNote.run(
        callRequest("foreman-b", {
          organizationId: ORG_A,
          meetingId: "meeting-1",
          meetingPointId: "point-1",
        })
      )
    ).rejects.toThrow();

    const note = await getPointNote(ORG_A, "meeting-1", "point-1");
    expect(note).not.toBeNull();
  });

  test("removal is refused once the meeting is completed", async () => {
    await seedMeetingPoint(ORG_A, "point-1");
    await seedMeeting(ORG_A, "meeting-1", {meetingPointIds: ["point-1"]});
    await setMeetingPointNote.run(
      callRequest("foreman-a", {
        organizationId: ORG_A,
        meetingId: "meeting-1",
        meetingPointId: "point-1",
        note: "Frozen once completed.",
      })
    );
    await db.doc(`organizations/${ORG_A}/daily_safety_meetings/meeting-1`)
      .update({status: "completed"});

    await expect(
      removeMeetingPointNote.run(
        callRequest("foreman-a", {
          organizationId: ORG_A,
          meetingId: "meeting-1",
          meetingPointId: "point-1",
        })
      )
    ).rejects.toThrow();
  });
});

function evidencePath(orgId, meetingId, evidenceId) {
  return `organizations/${orgId}/daily_safety_meetings/${meetingId}` +
    `/evidence/${evidenceId}`;
}

/** Puts the file where the client uploads it before calling. */
async function uploadEvidence(path, size = 10) {
  await getStorage().bucket().file(path).save(Buffer.alloc(size, 1),
    {contentType: "image/jpeg"});
}

beforeEach(() => uploadEvidence(
  evidencePath(ORG_A, "meeting-1", "evidence-1")));

describe("addMeetingEvidence by the Safety Officer (D2)", () => {
  const audio = (overrides = {}) => ({
    organizationId: ORG_A, meetingId: "meeting-1", evidenceId: "evidence-1",
    storagePath: evidencePath(ORG_A, "meeting-1", "evidence-1"),
    downloadUrl: "https://example.com/a.m4a", fileType: "audio/mp4",
    evidenceType: "document", ...overrides,
  });

  async function seedSent(role = "safetyOfficer") {
    await seedMeeting(ORG_A, "meeting-1",
      {status: "completed", review: {state: "submitted"}});
    await db.doc("users/so-1").set(profile("so-1"));
    await db.doc(`users/so-1/memberships/${ORG_A}`).set(
      {organizationId: ORG_A, role, siteIds: [], status: "active"});
  }

  test("adds audio to the Foreman's sent meeting, and can take it off again",
    async () => {
      await seedSent();
      await addMeetingEvidence.run(callRequest("so-1", audio()));
      expect(await getEvidence(ORG_A, "meeting-1", "evidence-1"))
        .toMatchObject({fileType: "audio/mp4", uploadedBy: "so-1",
          sizeBytes: 10});
      await removeMeetingEvidence.run(callRequest("so-1", audio()));
      expect(await getEvidence(ORG_A, "meeting-1", "evidence-1")).toBeNull();
    });

  test("the Site Manager and others cannot", async () => {
    await seedSent("siteManager");
    await expect(addMeetingEvidence.run(callRequest("so-1", audio())))
      .rejects.toMatchObject({code: "permission-denied"});
  });

  test("a file that was never uploaded, or of another kind, is refused",
    async () => {
      await seedSent();
      await expect(addMeetingEvidence.run(callRequest("so-1", audio({
        evidenceId: "evidence-2",
        storagePath: evidencePath(ORG_A, "meeting-1", "evidence-2"),
      })))).rejects.toMatchObject({code: "failed-precondition"});
      await expect(addMeetingEvidence.run(callRequest("so-1",
        audio({fileType: "text/html"}))))
        .rejects.toMatchObject({code: "invalid-argument"});
      expect(await getEvidence(ORG_A, "meeting-1", "evidence-2")).toBeNull();
    });
});

describe("addMeetingEvidence", () => {
  test("the meeting's own foreman can add evidence to an in-progress " +
    "meeting", async () => {
    await seedMeeting(ORG_A, "meeting-1");

    await addMeetingEvidence.run(
      callRequest("foreman-a", {
        organizationId: ORG_A,
        meetingId: "meeting-1",
        evidenceId: "evidence-1",
        storagePath: evidencePath(ORG_A, "meeting-1", "evidence-1"),
        downloadUrl: "https://example.com/evidence-1.jpg",
        fileType: "image/jpeg",
        evidenceType: "handwrittenNotes",
        description: "Page 14 of the site safety book",
      })
    );

    const evidence = await getEvidence(ORG_A, "meeting-1", "evidence-1");
    expect(evidence).not.toBeNull();
    expect(evidence.evidenceType).toBe("handwrittenNotes");
    expect(evidence.description).toBe("Page 14 of the site safety book");
    expect(evidence.uploadedBy).toBe("foreman-a");
  });

  test("evidence is accepted even on a COMPLETED meeting — deliberate " +
    "exception, unlike every other write on this meeting", async () => {
    await seedMeeting(ORG_A, "meeting-1", {status: "completed"});

    await addMeetingEvidence.run(
      callRequest("foreman-a", {
        organizationId: ORG_A,
        meetingId: "meeting-1",
        evidenceId: "evidence-1",
        storagePath: evidencePath(ORG_A, "meeting-1", "evidence-1"),
        downloadUrl: "https://example.com/evidence-1.jpg",
        fileType: "image/jpeg",
        evidenceType: "signInSheet",
      })
    );

    const evidence = await getEvidence(ORG_A, "meeting-1", "evidence-1");
    expect(evidence).not.toBeNull();
  });

  test("an invalid evidenceType is refused", async () => {
    await seedMeeting(ORG_A, "meeting-1");

    await expect(
      addMeetingEvidence.run(
        callRequest("foreman-a", {
          organizationId: ORG_A,
          meetingId: "meeting-1",
          evidenceId: "evidence-1",
          storagePath: evidencePath(ORG_A, "meeting-1", "evidence-1"),
          downloadUrl: "https://example.com/evidence-1.jpg",
          fileType: "image/jpeg",
          evidenceType: "not-a-real-type",
        })
      )
    ).rejects.toThrow();
  });

  test("a storagePath outside this meeting's own path is refused",
    async () => {
      await seedMeeting(ORG_A, "meeting-1");

      await expect(
        addMeetingEvidence.run(
          callRequest("foreman-a", {
            organizationId: ORG_A,
            meetingId: "meeting-1",
            evidenceId: "evidence-1",
            storagePath: evidencePath(ORG_A, "meeting-2", "evidence-1"),
            downloadUrl: "https://example.com/evidence-1.jpg",
            fileType: "image/jpeg",
            evidenceType: "document",
          })
        )
      ).rejects.toThrow();
    });

  test("reusing an evidenceId that already has metadata is refused",
    async () => {
      await seedMeeting(ORG_A, "meeting-1");
      await addMeetingEvidence.run(
        callRequest("foreman-a", {
          organizationId: ORG_A,
          meetingId: "meeting-1",
          evidenceId: "evidence-1",
          storagePath: evidencePath(ORG_A, "meeting-1", "evidence-1"),
          downloadUrl: "https://example.com/evidence-1.jpg",
          fileType: "image/jpeg",
          evidenceType: "document",
        })
      );

      await expect(
        addMeetingEvidence.run(
          callRequest("foreman-a", {
            organizationId: ORG_A,
            meetingId: "meeting-1",
            evidenceId: "evidence-1",
            storagePath: evidencePath(ORG_A, "meeting-1", "evidence-1"),
            downloadUrl: "https://example.com/other.jpg",
            fileType: "image/jpeg",
            evidenceType: "other",
          })
        )
      ).rejects.toThrow();
    });

  test("a foreman from another organization cannot add evidence to an " +
    "Org A meeting", async () => {
    await seedMeeting(ORG_A, "meeting-1");
    await seedForeman("foreman-b", "site-1", {organizationId: ORG_B});

    await expect(
      addMeetingEvidence.run(
        callRequest("foreman-b", {
          organizationId: ORG_A,
          meetingId: "meeting-1",
          evidenceId: "evidence-1",
          storagePath: evidencePath(ORG_A, "meeting-1", "evidence-1"),
          downloadUrl: "https://example.com/evidence-1.jpg",
          fileType: "image/jpeg",
          evidenceType: "document",
        })
      )
    ).rejects.toThrow();
  });
});

describe("removeMeetingEvidence", () => {
  test("the meeting's own foreman can remove evidence from an " +
    "in-progress meeting", async () => {
    await seedMeeting(ORG_A, "meeting-1");
    await addMeetingEvidence.run(
      callRequest("foreman-a", {
        organizationId: ORG_A,
        meetingId: "meeting-1",
        evidenceId: "evidence-1",
        storagePath: evidencePath(ORG_A, "meeting-1", "evidence-1"),
        downloadUrl: "https://example.com/evidence-1.jpg",
        fileType: "image/jpeg",
        evidenceType: "document",
      })
    );

    await removeMeetingEvidence.run(
      callRequest("foreman-a", {
        organizationId: ORG_A,
        meetingId: "meeting-1",
        evidenceId: "evidence-1",
      })
    );

    const evidence = await getEvidence(ORG_A, "meeting-1", "evidence-1");
    expect(evidence).toBeNull();
  });

  test("removal is refused once the meeting is accepted — evidence may " +
    "be added afterward but, once accepted, never removed", async () => {
    await seedMeeting(ORG_A, "meeting-1");
    await addMeetingEvidence.run(
      callRequest("foreman-a", {
        organizationId: ORG_A,
        meetingId: "meeting-1",
        evidenceId: "evidence-1",
        storagePath: evidencePath(ORG_A, "meeting-1", "evidence-1"),
        downloadUrl: "https://example.com/evidence-1.jpg",
        fileType: "image/jpeg",
        evidenceType: "document",
      })
    );
    await db.doc(`organizations/${ORG_A}/daily_safety_meetings/meeting-1`)
      .update({status: "completed", review: {state: "accepted"}});

    await expect(
      removeMeetingEvidence.run(
        callRequest("foreman-a", {
          organizationId: ORG_A,
          meetingId: "meeting-1",
          evidenceId: "evidence-1",
        })
      )
    ).rejects.toThrow();

    const evidence = await getEvidence(ORG_A, "meeting-1", "evidence-1");
    expect(evidence).not.toBeNull();
  });

  test("a submitted (not yet accepted) meeting still allows removal",
    async () => {
      await seedMeeting(ORG_A, "meeting-1");
      await addMeetingEvidence.run(
        callRequest("foreman-a", {
          organizationId: ORG_A,
          meetingId: "meeting-1",
          evidenceId: "evidence-1",
          storagePath: evidencePath(ORG_A, "meeting-1", "evidence-1"),
          downloadUrl: "https://example.com/evidence-1.jpg",
          fileType: "image/jpeg",
          evidenceType: "document",
        })
      );
      await db.doc(`organizations/${ORG_A}/daily_safety_meetings/meeting-1`)
        .update({status: "completed", review: {state: "submitted"}});

      await removeMeetingEvidence.run(
        callRequest("foreman-a", {
          organizationId: ORG_A,
          meetingId: "meeting-1",
          evidenceId: "evidence-1",
        })
      );

      const evidence = await getEvidence(ORG_A, "meeting-1", "evidence-1");
      expect(evidence).toBeNull();
    });

  test("removing an evidence id that does not exist is refused",
    async () => {
      await seedMeeting(ORG_A, "meeting-1");

      await expect(
        removeMeetingEvidence.run(
          callRequest("foreman-a", {
            organizationId: ORG_A,
            meetingId: "meeting-1",
            evidenceId: "nonexistent",
          })
        )
      ).rejects.toThrow();
    });

  test("a foreman from another organization cannot remove evidence from " +
    "an Org A meeting", async () => {
    await seedMeeting(ORG_A, "meeting-1");
    await addMeetingEvidence.run(
      callRequest("foreman-a", {
        organizationId: ORG_A,
        meetingId: "meeting-1",
        evidenceId: "evidence-1",
        storagePath: evidencePath(ORG_A, "meeting-1", "evidence-1"),
        downloadUrl: "https://example.com/evidence-1.jpg",
        fileType: "image/jpeg",
        evidenceType: "document",
      })
    );
    await seedForeman("foreman-b", "site-1", {organizationId: ORG_B});

    await expect(
      removeMeetingEvidence.run(
        callRequest("foreman-b", {
          organizationId: ORG_A,
          meetingId: "meeting-1",
          evidenceId: "evidence-1",
        })
      )
    ).rejects.toThrow();

    const evidence = await getEvidence(ORG_A, "meeting-1", "evidence-1");
    expect(evidence).not.toBeNull();
  });
});

// ============================================== D7 transition (R4/P5)

// ============================== retired manual-activity workflow (2026-12-02)
describe("legacy manual-activity meetings are read-only records", () => {
  test("cannot be completed, nor have activities or risk assessments " +
    "edited; their history stays readable", async () => {
    await seedMeetingPoint(ORG_A, "point-1");
    await seedMeeting(ORG_A, "meeting-1", {activityIds: ["activity-1"],
      meetingPointIds: ["point-1"]});
    await expect(completeDailySafetyMeeting.run(callRequest("foreman-a",
      {organizationId: ORG_A, id: "meeting-1"}))).rejects.toThrow(
      /retired manual-activity workflow/);
    await expect(updateDailySafetyMeeting.run(callRequest("foreman-a",
      {organizationId: ORG_A, id: "meeting-1", activityIds: []})))
      .rejects.toThrow(/retired manual-activity workflow/);
    const meeting = await getMeeting(ORG_A, "meeting-1");
    expect(meeting).toMatchObject({status: "inProgress",
      activityIds: ["activity-1"]});
  });

  test("legacy creation, readiness and learning previews are gone", () => {
    const m = require("../lib/daily_safety_meeting_callable");
    for (const name of ["createDailySafetyMeeting", "getSiteCrewReadiness",
      "getMeetingAttendeeLearningStatus", "getMyMeetingLearningGate",
      "getMeetingPointSuggestions", "requireForemanLearningComplete"]) {
      expect(m[name]).toBeUndefined();
    }
  });
});
