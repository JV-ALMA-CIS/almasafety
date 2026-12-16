/**
 * Business-logic tests for `updateCorrectiveActionStatus`
 * (`src/corrective_action_callable.ts`).
 *
 * Unlike `firestore.rules.test.js` (which proves clients cannot write these
 * collections directly), these tests invoke the callable's own exported
 * handler via its `.run(request)` method — the same code path Cloud
 * Functions itself calls — against a running Firestore emulator, so they
 * exercise the ADMIN-SDK BUSINESS LOGIC that rules tests structurally
 * cannot reach (rules are bypassed by the Admin SDK entirely).
 *
 * This is the regression suite for the "completed corrective action can be
 * reopened" bug: `completed` must be a terminal status, and `completedAt`
 * must never be cleared or overwritten once set.
 *
 * Requires the Firestore emulator — see `npm run test:callables`, which
 * wraps this suite in `firebase emulators:exec` exactly like
 * `test:rules`. Requires JDK 21+, per `test/README.md`.
 */

const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {
  getFirestore,
  FieldValue,
  Timestamp,
} = require("firebase-admin/firestore");

const PROJECT_ID = "jva-safety-rules-test";
const ORG_A = "org-alpha";
const ORG_B = "org-beta";

let app;
let db;
let updateCorrectiveActionStatus;
let submitCorrectiveActionForReview;
let createCorrectiveAction;

beforeAll(() => {
  process.env.GCLOUD_PROJECT = PROJECT_ID;
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
  }

  app = getApps()[0] ?? initializeApp({projectId: PROJECT_ID});
  db = getFirestore(app);

  // Imported after the emulator env vars are set, so the Admin SDK the
  // callable module resolves via getFirestore() talks to the emulator.
  ({
    updateCorrectiveActionStatus,
    submitCorrectiveActionForReview,
    createCorrectiveAction,
  } = require("../lib/corrective_action_callable"));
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

async function seedReviewer(
  uid, platformRole = "siteManager", organizationId = ORG_A
) {
  await db.doc(`users/${uid}`).set(profile(uid));
  await seedMembership(uid, organizationId, platformRole, []);
}

async function seedAction(id, overrides = {}) {
  const now = Timestamp.now();
  await db.doc(`organizations/${ORG_A}/corrective_actions/${id}`).set({
    organizationId: ORG_A,
    projectId: "project-1",
    siteId: "site-1",
    meetingId: "meeting-1",
    concernId: null,
    title: "Fix loose scaffolding",
    description: "Level 3 scaffolding needs tightening",
    assignedTo: "worker-1",
    assignedBy: "foreman-1",
    dueDate: now,
    status: "open",
    evidenceRequired: false,
    createdAt: now,
    updatedAt: now,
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

async function callUpdateStatus(uid, actionId, status) {
  return updateCorrectiveActionStatus.run(
    callRequest(uid, {organizationId: ORG_A, actionId, status})
  );
}

async function callSubmitForReview(uid, actionId) {
  return submitCorrectiveActionForReview.run(
    callRequest(uid, {organizationId: ORG_A, actionId})
  );
}

async function getAction(id) {
  const snapshot = await db.doc(
    `organizations/${ORG_A}/corrective_actions/${id}`
  ).get();
  return snapshot.data();
}

async function seedHazard(id, overrides = {}) {
  const now = Timestamp.now();
  await db.doc(`organizations/${ORG_A}/hazards/${id}`).set({
    organizationId: ORG_A,
    projectId: "project-1",
    siteId: "site-1",
    reportedByUid: "worker-1",
    category: "electrical",
    description: "Exposed wiring",
    location: null,
    photoUrl: null,
    status: "correctiveActionCreated",
    correctiveActionId: null,
    acknowledgedBy: null,
    acknowledgedAt: null,
    closedBy: null,
    closedAt: null,
    createdAt: now,
    updatedAt: now,
    createdBy: "worker-1",
    updatedBy: "worker-1",
    ...overrides,
  });
}

async function getHazard(id) {
  const snapshot = await db.doc(`organizations/${ORG_A}/hazards/${id}`).get();
  return snapshot.data();
}

beforeEach(async () => {
  await clearFirestore();
  await seedReviewer("reviewer-a");
});

describe("updateCorrectiveActionStatus", () => {
  test("1. open -> inProgress succeeds", async () => {
    await seedAction("action-1", {status: "open"});

    const result =
      await callUpdateStatus("reviewer-a", "action-1", "inProgress");

    expect(result.status).toBe("inProgress");
    const action = await getAction("action-1");
    expect(action.status).toBe("inProgress");
    expect(action.completedAt).toBeNull();
  });

  test("2. submittedForReview -> completed succeeds and sets completedAt",
    async () => {
      await seedAction("action-2", {status: "submittedForReview"});

      const result =
        await callUpdateStatus("reviewer-a", "action-2", "completed");

      expect(result.status).toBe("completed");
      const action = await getAction("action-2");
      expect(action.status).toBe("completed");
      expect(action.completedAt).not.toBeNull();
    });

  test("3. open -> completed is rejected: completion must go through " +
    "submittedForReview first", async () => {
    await seedAction("action-3", {status: "open"});

    await expect(
      callUpdateStatus("reviewer-a", "action-3", "completed")
    ).rejects.toThrow(/submitted for review/);

    const action = await getAction("action-3");
    expect(action.status).toBe("open");
    expect(action.completedAt).toBeNull();
  });

  test("3b. inProgress -> completed is rejected for the same reason",
    async () => {
      await seedAction("action-3b", {status: "inProgress"});

      await expect(
        callUpdateStatus("reviewer-a", "action-3b", "completed")
      ).rejects.toThrow(/submitted for review/);

      const action = await getAction("action-3b");
      expect(action.status).toBe("inProgress");
    });

  test("3c. a reviewer may send a submittedForReview action back to " +
    "inProgress instead of completing it — this IS the rejection path",
  async () => {
    await seedAction("action-3c", {status: "submittedForReview"});

    const result =
      await callUpdateStatus("reviewer-a", "action-3c", "inProgress");

    expect(result.status).toBe("inProgress");
    const action = await getAction("action-3c");
    expect(action.status).toBe("inProgress");
    expect(action.completedAt).toBeNull();
  });

  test("4. completed -> open is rejected", async () => {
    await seedAction("action-4", {
      status: "completed",
      completedAt: Timestamp.now(),
    });

    await expect(
      callUpdateStatus("reviewer-a", "action-4", "open")
    ).rejects.toThrow(/already been completed/);

    const action = await getAction("action-4");
    expect(action.status).toBe("completed");
  });

  test("5. completed -> inProgress is rejected", async () => {
    await seedAction("action-5", {
      status: "completed",
      completedAt: Timestamp.now(),
    });

    await expect(
      callUpdateStatus("reviewer-a", "action-5", "inProgress")
    ).rejects.toThrow(/already been completed/);

    const action = await getAction("action-5");
    expect(action.status).toBe("completed");
  });

  test("6. completed -> completed is rejected, matching the callable's " +
    "existing refusal semantics", async () => {
    await seedAction("action-6", {
      status: "completed",
      completedAt: Timestamp.now(),
    });

    await expect(
      callUpdateStatus("reviewer-a", "action-6", "completed")
    ).rejects.toThrow(/already been completed/);
  });

  test("7. completedAt is unchanged after every rejected transition",
    async () => {
      const originalCompletedAt = Timestamp.fromDate(new Date("2026-01-01"));
      await seedAction("action-7", {
        status: "completed",
        completedAt: originalCompletedAt,
      });

      for (const status of ["open", "inProgress", "completed"]) {
        await expect(
          callUpdateStatus("reviewer-a", "action-7", status)
        ).rejects.toThrow();
      }

      const action = await getAction("action-7");
      expect(action.completedAt.isEqual(originalCompletedAt)).toBe(true);
    });

  // A foreman IS an authorized reviewer for status updates under the new
  // model (corrective_action_callable.ts's own doc comment: "A foreman may
  // update the status of a corrective action on their own site"), unlike
  // the old model where only org-scoped roles above foreman could review.
  // `worker` is the real non-reviewer case now.
  test("preserves authorization: a non-reviewer role is refused", async () => {
    await seedReviewer("worker-x", "worker");
    await seedAction("action-8", {status: "open"});

    await expect(
      callUpdateStatus("worker-x", "action-8", "inProgress")
    ).rejects.toThrow();

    const action = await getAction("action-8");
    expect(action.status).toBe("open");
  });

  test("a foreman IS an authorized reviewer, at their own sites only",
    async () => {
      await seedReviewer("foreman-a", "foreman");
      await seedAction("action-8b", {status: "open"});
      await seedMembership("foreman-a", ORG_A, "foreman", ["site-2"]);
      await expect(callUpdateStatus("foreman-a", "action-8b", "inProgress"))
        .rejects.toMatchObject({code: "permission-denied"});
      await seedMembership("foreman-a", ORG_A, "foreman", ["site-1"]);

      await callUpdateStatus("foreman-a", "action-8b", "inProgress");

      const action = await getAction("action-8b");
      expect(action.status).toBe("inProgress");
    });

  test("preserves organization isolation: a reviewer from another " +
    "organization is refused", async () => {
    await seedReviewer("reviewer-b", "siteManager", ORG_B);
    await seedAction("action-9", {status: "open"});

    await expect(
      callUpdateStatus("reviewer-b", "action-9", "inProgress")
    ).rejects.toThrow();

    const action = await getAction("action-9");
    expect(action.status).toBe("open");
  });

  describe("completing a hazard-originated action closes the linked hazard",
    () => {
      test("completing the action atomically closes its hazard", async () => {
        await seedHazard("hazard-1", {correctiveActionId: "action-10"});
        await seedAction("action-10", {
          status: "submittedForReview",
          hazardId: "hazard-1",
          meetingId: null,
        });

        await callUpdateStatus("reviewer-a", "action-10", "completed");

        const action = await getAction("action-10");
        expect(action.status).toBe("completed");
        const hazard = await getHazard("hazard-1");
        expect(hazard.status).toBe("closed");
        expect(hazard.closedAt).not.toBeNull();
        expect(hazard.closedBy).toBe("reviewer-a");
      });

      test("completing a meeting-originated action never touches a hazard " +
        "(hazardId is null)", async () => {
        await seedAction("action-11", {status: "submittedForReview"});

        await callUpdateStatus("reviewer-a", "action-11", "completed");

        const action = await getAction("action-11");
        expect(action.status).toBe("completed");
      });

      test("does not fail the action's own completion if the hazard is " +
        "already closed for some other reason", async () => {
        await seedHazard("hazard-2", {
          status: "closed",
          correctiveActionId: "action-12",
        });
        await seedAction("action-12", {
          status: "submittedForReview",
          hazardId: "hazard-2",
          meetingId: null,
        });

        const result =
          await callUpdateStatus("reviewer-a", "action-12", "completed");

        expect(result.status).toBe("completed");
        const action = await getAction("action-12");
        expect(action.status).toBe("completed");
      });
    });
});

describe("submitCorrectiveActionForReview", () => {
  // Submitting now requires the assignee to STILL be eligible (active
  // account, active membership, an allowlisted role), so the assignee these
  // tests act as is seeded as an ordinary active worker.
  beforeEach(async () => {
    await db.doc("users/worker-1").set(profile("worker-1"));
    await seedMembership("worker-1", ORG_A, "worker", ["site-1"]);
  });

  const folder = `organizations/${ORG_A}/corrective_actions/`;
  const photo = (actionId) => ({
    storagePath: `${folder}${actionId}/after.jpg`,
    downloadUrl: "https://example.com/after.jpg",
  });

  function submitWith(actionId, data) {
    return submitCorrectiveActionForReview.run(
      callRequest("worker-1", {organizationId: ORG_A, actionId, ...data})
    );
  }

  test("photo evidence is required when the action asks for a photo",
    async () => {
      await seedAction("ev-1", {
        evidenceRequired: true,
        evidenceKinds: ["photo"],
      });

      await expect(submitWith("ev-1", {completionNote: "Done"}))
        .rejects.toThrow(/at least one photo/);

      await submitWith("ev-1", {evidencePhotos: [photo("ev-1")]});
      const action = await getAction("ev-1");
      expect(action.status).toBe("submittedForReview");
      expect(action.evidencePhotos).toEqual([photo("ev-1")]);
      expect(action.submittedBy).toBe("worker-1");
      expect(action.submittedAt).not.toBeNull();
    });

  test("a written confirmation is required when the action asks for one",
    async () => {
      await seedAction("ev-2", {
        evidenceRequired: true,
        evidenceKinds: ["confirmation"],
      });

      await expect(submitWith("ev-2", {completionNote: "   "}))
        .rejects.toThrow(/written confirmation/);

      await submitWith("ev-2", {
        completionNote: "Guard rail fitted and inspected",
      });
      expect((await getAction("ev-2")).completionNote)
        .toBe("Guard rail fitted and inspected");
    });

  test("an older action with only evidenceRequired: true needs a photo",
    async () => {
      await seedAction("ev-3", {evidenceRequired: true});
      await expect(submitWith("ev-3", {}))
        .rejects.toThrow(/at least one photo/);
    });

  test("a photo outside this action's own folder is refused", async () => {
    await seedAction("ev-4", {evidenceKinds: ["photo"]});
    await expect(
      submitWith("ev-4", {evidencePhotos: [photo("someone-elses-action")]})
    ).rejects.toThrow(/own folder/);
  });

  test("no evidence is needed when none was required", async () => {
    await seedAction("ev-5");
    await submitWith("ev-5", {});
    expect((await getAction("ev-5")).status).toBe("submittedForReview");
  });

  test("sending submitted work back records the reason, and resubmitting " +
    "clears it", async () => {
    await seedAction("ev-6", {status: "submittedForReview"});
    await seedReviewer("reviewer-a");

    await updateCorrectiveActionStatus.run(
      callRequest("reviewer-a", {
        organizationId: ORG_A,
        actionId: "ev-6",
        status: "inProgress",
        reviewFeedback: "Photo is blurry — please retake",
      })
    );
    let action = await getAction("ev-6");
    expect(action.status).toBe("inProgress");
    expect(action.reviewFeedback).toBe("Photo is blurry — please retake");

    await submitWith("ev-6", {});
    action = await getAction("ev-6");
    expect(action.reviewFeedback).toBeNull();
  });

  test("a reviewer cannot approve work assigned to themselves", async () => {
    await seedAction("ev-8", {
      status: "submittedForReview",
      assignedTo: "reviewer-a",
    });
    await seedReviewer("reviewer-a");
    await expect(callUpdateStatus("reviewer-a", "ev-8", "completed"))
      .rejects.toThrow(/another reviewer/);
    expect((await getAction("ev-8")).status).toBe("submittedForReview");
  });

  test("completing records who verified it", async () => {
    await seedAction("ev-7", {status: "submittedForReview"});
    await seedReviewer("reviewer-a");
    await callUpdateStatus("reviewer-a", "ev-7", "completed");
    const action = await getAction("ev-7");
    expect(action.completedBy).toBe("reviewer-a");
    expect(action.completedByName).toBe("Test User");
  });

  test("the assignee may submit their own open work for review",
    async () => {
      await seedAction("action-20", {
        status: "open",
        assignedTo: "worker-1",
      });

      const result =
        await callSubmitForReview("worker-1", "action-20");

      expect(result.status).toBe("submittedForReview");
      const action = await getAction("action-20");
      expect(action.status).toBe("submittedForReview");
    });

  test("the assignee may submit their own inProgress work for review",
    async () => {
      await seedAction("action-21", {
        status: "inProgress",
        assignedTo: "worker-1",
      });

      await callSubmitForReview("worker-1", "action-21");

      const action = await getAction("action-21");
      expect(action.status).toBe("submittedForReview");
    });

  test("a reviewer role (not the assignee) is refused — this is an " +
    "assignee-only callable", async () => {
    await seedAction("action-22", {
      status: "open",
      assignedTo: "worker-1",
    });

    await expect(
      callSubmitForReview("reviewer-a", "action-22")
    ).rejects.toThrow();

    const action = await getAction("action-22");
    expect(action.status).toBe("open");
  });

  test("someone other than the assignee is refused", async () => {
    await seedAction("action-23", {
      status: "open",
      assignedTo: "worker-1",
    });

    await expect(
      callSubmitForReview("worker-2", "action-23")
    ).rejects.toThrow();

    const action = await getAction("action-23");
    expect(action.status).toBe("open");
  });

  test("cannot resubmit work already submittedForReview", async () => {
    await seedAction("action-24", {
      status: "submittedForReview",
      assignedTo: "worker-1",
    });

    await expect(
      callSubmitForReview("worker-1", "action-24")
    ).rejects.toThrow(/open or in progress/);
  });

  test("cannot submit already-completed work", async () => {
    await seedAction("action-25", {
      status: "completed",
      assignedTo: "worker-1",
      completedAt: Timestamp.now(),
    });

    await expect(
      callSubmitForReview("worker-1", "action-25")
    ).rejects.toThrow(/open or in progress/);
  });

  test("cannot submit out of overdue directly — a reviewer must move it " +
    "back to open/inProgress first", async () => {
    await seedAction("action-26", {
      status: "overdue",
      assignedTo: "worker-1",
    });

    await expect(
      callSubmitForReview("worker-1", "action-26")
    ).rejects.toThrow(/open or in progress/);
  });
});

describe("assignee eligibility — Safety Officer and membership status", () => {
  const dueDate = new Date(Date.now() + 7 * 86400000).toISOString();

  function assign(assignedTo, extra = {}) {
    return createCorrectiveAction.run(callRequest("reviewer-a", {
      organizationId: ORG_A,
      hazardId: "hz-1",
      title: "Isolate the cable",
      description: "Exposed cable at the east stair",
      assignedTo,
      dueDate,
      ...extra,
    }));
  }

  /**
   * An active profile plus (unless [membership] is null) a membership with
   * the given overrides. `removeStatus` deletes the membership's `status`.
   */
  async function seedPerson(
    uid, role, membership = {}, account = {}, removeStatus = false
  ) {
    await db.doc(`users/${uid}`).set(profile(uid, account));
    if (membership === null) return;
    await seedMembership(uid, ORG_A, role, [], membership);
    if (removeStatus) {
      await db.doc(`users/${uid}/memberships/${ORG_A}`)
        .update({status: FieldValue.delete()});
    }
  }

  async function actionCount() {
    return (await db.collection(`organizations/${ORG_A}/corrective_actions`)
      .get()).size;
  }

  beforeEach(async () => {
    await seedHazard("hz-1", {status: "acknowledged"});
  });

  // ---- assignment --------------------------------------------------------

  test("an active, eligible member can be assigned", async () => {
    await seedPerson("worker-2", "worker");
    const result = await assign("worker-2");
    expect((await getAction(result.id)).assignedTo).toBe("worker-2");
  });

  test.each([
    ["an active Safety Officer", "safetyOfficer", {}, {}, false],
    ["a suspended membership", "worker", {status: "suspended"}, {}, false],
    ["a membership with any other status", "worker", {status: "disabled"},
      {}, false],
    ["a membership with NO status field", "worker", {}, {}, true],
    ["an inactive account", "worker", {}, {accountStatus: "suspended"},
      false],
  ])("%s cannot be assigned",
    async (_label, role, membership, account, removeStatus) => {
      await seedPerson("candidate", role, membership, account, removeStatus);
      await expect(assign("candidate"))
        .rejects.toMatchObject({code: "failed-precondition"});
      expect(await actionCount()).toBe(0);
      expect((await getHazard("hz-1")).correctiveActionId).toBeNull();
    });

  test("a person with no membership in the organization cannot be " +
    "assigned", async () => {
    await seedPerson("outsider", "worker", null);
    await expect(assign("outsider"))
      .rejects.toMatchObject({code: "failed-precondition"});
    expect(await actionCount()).toBe(0);
  });

  test("client-supplied role/status values cannot bypass the check",
    async () => {
      await seedPerson("so-1", "safetyOfficer");
      await expect(assign("so-1", {
        assigneeRole: "worker",
        role: "worker",
        status: "active",
        membershipStatus: "active",
        assignedToRole: "worker",
      })).rejects.toMatchObject({code: "failed-precondition"});
      expect(await actionCount()).toBe(0);
    });

  test("the refusal does not reveal which membership condition failed",
    async () => {
      await seedPerson("so-1", "safetyOfficer");
      await seedPerson("susp", "worker", {status: "suspended"});
      const messages = [];
      for (const uid of ["so-1", "susp"]) {
        try {
          await assign(uid);
        } catch (error) {
          messages.push(error.message);
        }
      }
      expect(messages).toHaveLength(2);
      expect(messages[0]).toBe(messages[1]);
      expect(messages[0]).not.toMatch(/safety|officer|suspend/i);
    });

  // ---- evidence submission -----------------------------------------------

  function submitAs(uid, actionId, extra = {}) {
    return submitCorrectiveActionForReview.run(
      callRequest(uid, {organizationId: ORG_A, actionId, ...extra})
    );
  }

  test("an active, eligible assignee can submit evidence", async () => {
    await seedPerson("worker-2", "worker");
    await seedAction("sub-ok", {assignedTo: "worker-2"});
    await submitAs("worker-2", "sub-ok");
    expect((await getAction("sub-ok")).status).toBe("submittedForReview");
  });

  test.each([
    ["a Safety Officer named on a legacy record", "safetyOfficer", {}, {}],
    ["a suspended assignee", "worker", {status: "suspended"}, {}],
    ["an assignee whose account is inactive", "worker", {},
      {accountStatus: "suspended"}],
  ])("%s cannot submit evidence",
    async (_label, role, membership, account) => {
      await seedPerson("named", role, membership, account);
      // Written directly, as a legacy or manually created record would be.
      await seedAction("legacy", {assignedTo: "named"});
      await expect(submitAs("named", "legacy", {completionNote: "Done"}))
        .rejects.toMatchObject({code: "permission-denied"});
      const action = await getAction("legacy");
      expect(action.status).toBe("open");
      expect(action.submittedBy).toBeUndefined();
    });

  test("an assignee with no membership any more cannot submit evidence",
    async () => {
      await seedPerson("gone", "worker", null);
      await seedAction("gone-1", {assignedTo: "gone"});
      await expect(submitAs("gone", "gone-1"))
        .rejects.toMatchObject({code: "permission-denied"});
      expect((await getAction("gone-1")).status).toBe("open");
    });

  test("client-supplied role/status values cannot bypass submission",
    async () => {
      await seedPerson("so-1", "safetyOfficer");
      await seedAction("so-legacy", {assignedTo: "so-1"});
      await expect(submitAs("so-1", "so-legacy", {
        role: "worker",
        status: "active",
        membershipStatus: "active",
      })).rejects.toMatchObject({code: "permission-denied"});
      expect((await getAction("so-legacy")).status).toBe("open");
    });

  test("someone who is not the current assignee still cannot submit",
    async () => {
      await seedPerson("worker-2", "worker");
      await seedPerson("worker-3", "worker");
      await seedAction("other", {assignedTo: "worker-2"});
      await expect(submitAs("worker-3", "other"))
        .rejects.toMatchObject({code: "permission-denied"});
      expect((await getAction("other")).status).toBe("open");
    });

  test("self-verification is still refused", async () => {
    await seedAction("self", {
      status: "submittedForReview",
      assignedTo: "reviewer-a",
    });
    await expect(callUpdateStatus("reviewer-a", "self", "completed"))
      .rejects.toThrow(/another reviewer/);
    expect((await getAction("self")).status).toBe("submittedForReview");
  });
});

describe("assignee eligibility — explicit role allowlist", () => {
  const dueDate = new Date(Date.now() + 7 * 86400000).toISOString();
  const MISSING = Symbol("missing role field");

  // Every role value that must NOT be able to hold remediation work.
  const INELIGIBLE_ROLES = [
    ["a missing role field", MISSING],
    ["a null role", null],
    ["an empty role", ""],
    ["the legacy safetyManager role", "safetyManager"],
    ["the admin role", "admin"],
    ["a misspelled role", "Worker"],
    ["an unrecognised role", "wroker"],
    ["the safetyOfficer role", "safetyOfficer"],
  ];
  const ELIGIBLE_ROLES = ["siteManager", "foreman", "worker"];

  /** Active profile + ACTIVE membership whose stored role is [role]. */
  async function seedWithRole(uid, role) {
    await db.doc(`users/${uid}`).set(profile(uid));
    await seedMembership(uid, ORG_A, role === MISSING ? "worker" : role,
      ["site-1"]);
    if (role === MISSING) {
      await db.doc(`users/${uid}/memberships/${ORG_A}`)
        .update({role: FieldValue.delete()});
    }
  }

  function assign(assignedTo, extra = {}) {
    return createCorrectiveAction.run(callRequest("reviewer-a", {
      organizationId: ORG_A,
      hazardId: "hz-1",
      title: "Isolate the cable",
      description: "Exposed cable at the east stair",
      assignedTo,
      dueDate,
      ...extra,
    }));
  }

  function submitAs(uid, actionId, extra = {}) {
    return submitCorrectiveActionForReview.run(
      callRequest(uid, {organizationId: ORG_A, actionId, ...extra})
    );
  }

  async function actionCount() {
    return (await db.collection(`organizations/${ORG_A}/corrective_actions`)
      .get()).size;
  }

  beforeEach(async () => {
    await seedHazard("hz-1", {status: "acknowledged"});
  });

  test.each(INELIGIBLE_ROLES)("%s cannot be assigned", async (_label, role) => {
    await seedWithRole("candidate", role);
    await expect(assign("candidate"))
      .rejects.toMatchObject({code: "failed-precondition"});
    expect(await actionCount()).toBe(0);
    expect((await getHazard("hz-1")).correctiveActionId).toBeNull();
  });

  test.each(INELIGIBLE_ROLES)("%s cannot submit evidence on a legacy record",
    async (_label, role) => {
      await seedWithRole("named", role);
      await seedAction("legacy", {assignedTo: "named"});
      await expect(submitAs("named", "legacy", {completionNote: "Done"}))
        .rejects.toMatchObject({code: "permission-denied"});
      const action = await getAction("legacy");
      expect(action.status).toBe("open");
      expect(action.submittedBy).toBeUndefined();
    });

  test.each(ELIGIBLE_ROLES)("an active %s can be assigned", async (role) => {
    await seedWithRole("candidate", role);
    const result = await assign("candidate");
    expect((await getAction(result.id)).assignedTo).toBe("candidate");
  });

  test.each(ELIGIBLE_ROLES)("an active %s assignee can submit evidence",
    async (role) => {
      await seedWithRole("named", role);
      await seedAction("ok", {assignedTo: "named"});
      await submitAs("named", "ok");
      expect((await getAction("ok")).status).toBe("submittedForReview");
    });

  test.each(ELIGIBLE_ROLES)(
    "an allowlisted %s still needs an active account and active membership",
    async (role) => {
      await seedWithRole("acct", role);
      await db.doc("users/acct").update({accountStatus: "suspended"});
      await seedWithRole("memb", role);
      await db.doc(`users/memb/memberships/${ORG_A}`)
        .update({status: "suspended"});
      for (const uid of ["acct", "memb"]) {
        await expect(assign(uid))
          .rejects.toMatchObject({code: "failed-precondition"});
        await seedAction(`a-${uid}`, {assignedTo: uid});
        await expect(submitAs(uid, `a-${uid}`))
          .rejects.toMatchObject({code: "permission-denied"});
        expect((await getAction(`a-${uid}`)).status).toBe("open");
      }
      expect(await actionCount()).toBe(2); // only the seeded records
    });

  test("a client-supplied allowlisted role cannot override a stored " +
    "ineligible role", async () => {
    await seedWithRole("adm", "admin");
    await seedWithRole("legacy-sm", "safetyManager");
    const spoof = {
      role: "worker",
      assigneeRole: "worker",
      membershipRole: "worker",
      status: "active",
      membershipStatus: "active",
      accountStatus: "active",
    };
    for (const uid of ["adm", "legacy-sm"]) {
      await expect(assign(uid, spoof))
        .rejects.toMatchObject({code: "failed-precondition"});
      await seedAction(`s-${uid}`, {assignedTo: uid});
      await expect(submitAs(uid, `s-${uid}`, spoof))
        .rejects.toMatchObject({code: "permission-denied"});
      expect((await getAction(`s-${uid}`)).status).toBe("open");
    }
  });

  test("every role refusal uses the same opaque message", async () => {
    const messages = new Set();
    for (const [index, [, role]] of INELIGIBLE_ROLES.entries()) {
      await seedWithRole(`r-${index}`, role);
      try {
        await assign(`r-${index}`);
      } catch (error) {
        messages.add(error.message);
      }
    }
    expect(messages.size).toBe(1);
    expect([...messages][0]).not.toMatch(/role|safety|admin|officer/i);
  });
});

describe("submittedForReview is entered only by assignee submission", () => {
  const folder = `organizations/${ORG_A}/corrective_actions/`;
  const photo = (actionId) => ({
    storagePath: `${folder}${actionId}/after.jpg`,
    downloadUrl: "https://example.com/after.jpg",
  });

  beforeEach(async () => {
    // worker-1 is the default assignee: an active, allowlisted Worker.
    await db.doc("users/worker-1").set(profile("worker-1"));
    await seedMembership("worker-1", ORG_A, "worker", ["site-1"]);
  });

  function reviewerSets(uid, actionId, status, extra = {}) {
    return updateCorrectiveActionStatus.run(
      callRequest(uid, {organizationId: ORG_A, actionId, status, ...extra})
    );
  }

  function assigneeSubmits(uid, actionId, extra = {}) {
    return submitCorrectiveActionForReview.run(
      callRequest(uid, {organizationId: ORG_A, actionId, ...extra})
    );
  }

  async function expectUntouched(actionId, status) {
    const action = await getAction(actionId);
    expect(action.status).toBe(status);
    expect(action.submittedAt).toBeUndefined();
    expect(action.submittedBy).toBeUndefined();
    expect(action.completedAt).toBeNull();
  }

  test.each(["open", "inProgress", "overdue"])(
    "a reviewer cannot move a %s action directly to submittedForReview",
    async (from) => {
      await seedAction("direct", {status: from});
      await expect(reviewerSets("reviewer-a", "direct", "submittedForReview"))
        .rejects.toMatchObject({code: "failed-precondition"});
      await expectUntouched("direct", from);
    });

  test("the refusal names no internal detail", async () => {
    await seedAction("msg", {status: "open"});
    const error = await reviewerSets("reviewer-a", "msg", "submittedForReview")
      .catch((e) => e);
    expect(error.code).toBe("failed-precondition");
    expect(error.message).not.toMatch(/callable|assigneeEligibility|uid/i);
  });

  test("a reviewer cannot bypass the evidence requirement: no fake " +
    "submission, so no completion either", async () => {
    await seedAction("needs-photo", {
      status: "open",
      evidenceRequired: true,
      evidenceKinds: ["photo", "confirmation"],
    });
    await expect(
      reviewerSets("reviewer-a", "needs-photo", "submittedForReview")
    ).rejects.toMatchObject({code: "failed-precondition"});
    // A second reviewer cannot complete it either — it was never submitted.
    await seedReviewer("reviewer-b");
    await expect(reviewerSets("reviewer-b", "needs-photo", "completed"))
      .rejects.toThrow(/submitted for review/);
    await expectUntouched("needs-photo", "open");
    expect((await getAction("needs-photo")).evidencePhotos).toBeUndefined();
  });

  test("a reviewer cannot use it on their OWN action to skip the " +
    "assignee checks", async () => {
    await seedAction("own", {status: "open", assignedTo: "reviewer-a"});
    await expect(reviewerSets("reviewer-a", "own", "submittedForReview"))
      .rejects.toMatchObject({code: "failed-precondition"});
    await expectUntouched("own", "open");
  });

  test("a reviewer cannot submit on behalf of an assignee who is no longer " +
    "eligible, and the assignee's own submission is still refused",
  async () => {
    await db.doc(`users/worker-1/memberships/${ORG_A}`)
      .update({status: "suspended"});
    await seedAction("susp", {status: "open"});
    await expect(reviewerSets("reviewer-a", "susp", "submittedForReview"))
      .rejects.toMatchObject({code: "failed-precondition"});
    await expect(assigneeSubmits("worker-1", "susp", {completionNote: "Done"}))
      .rejects.toMatchObject({code: "permission-denied"});
    await expectUntouched("susp", "open");
  });

  test("a non-reviewer is still refused with permission-denied first",
    async () => {
      await seedAction("nr", {status: "open"});
      await expect(reviewerSets("worker-1", "nr", "submittedForReview"))
        .rejects.toMatchObject({code: "permission-denied"});
      await expectUntouched("nr", "open");
    });

  test("the legitimate path still works end to end: the assignee submits " +
    "with evidence, a reviewer completes it", async () => {
    await seedAction("legit", {
      status: "inProgress",
      evidenceRequired: true,
      evidenceKinds: ["photo"],
    });
    await assigneeSubmits("worker-1", "legit", {
      completionNote: "Rail fitted",
      evidencePhotos: [photo("legit")],
    });
    let action = await getAction("legit");
    expect(action.status).toBe("submittedForReview");
    expect(action.submittedBy).toBe("worker-1");
    expect(action.evidencePhotos).toHaveLength(1);

    await reviewerSets("reviewer-a", "legit", "completed");
    action = await getAction("legit");
    expect(action.status).toBe("completed");
    expect(action.completedBy).toBe("reviewer-a");
  });

  test("a reviewer can still send submitted work back with feedback, and " +
    "the assignee can resubmit", async () => {
    await seedAction("back", {status: "open"});
    await assigneeSubmits("worker-1", "back", {completionNote: "First try"});
    await reviewerSets("reviewer-a", "back", "inProgress", {
      reviewFeedback: "Show the bolts",
    });
    let action = await getAction("back");
    expect(action.status).toBe("inProgress");
    expect(action.reviewFeedback).toBe("Show the bolts");

    await assigneeSubmits("worker-1", "back", {completionNote: "Bolts shown"});
    action = await getAction("back");
    expect(action.status).toBe("submittedForReview");
    expect(action.reviewFeedback).toBeNull();
  });

  test("ordinary reviewer moves are unaffected", async () => {
    await seedAction("moves", {status: "open"});
    await reviewerSets("reviewer-a", "moves", "inProgress");
    await reviewerSets("reviewer-a", "moves", "overdue");
    await reviewerSets("reviewer-a", "moves", "open");
    expect((await getAction("moves")).status).toBe("open");
  });

  test("self-verification is still refused on genuinely submitted work",
    async () => {
      await seedReviewer("sm-2");
      await seedAction("self-2", {status: "open", assignedTo: "sm-2"});
      await assigneeSubmits("sm-2", "self-2", {completionNote: "Done"});
      await expect(reviewerSets("sm-2", "self-2", "completed"))
        .rejects.toThrow(/another reviewer/);
      expect((await getAction("self-2")).status).toBe("submittedForReview");
    });

  test("completed actions stay terminal", async () => {
    await seedAction("done", {
      status: "completed",
      completedAt: Timestamp.now(),
    });
    for (const status of ["submittedForReview", "open", "inProgress"]) {
      await expect(reviewerSets("reviewer-a", "done", status))
        .rejects.toMatchObject({code: "failed-precondition"});
    }
    expect((await getAction("done")).status).toBe("completed");
  });
});
