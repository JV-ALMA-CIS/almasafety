/**
 * Phase 1 tests for the Safety Officer role (`safetyOfficer`): role
 * recognition, Admin-only granting, Admin-only role changes
 * (`changeMembershipRole`) with an atomic audit entry, Admin-only
 * suspension/reinstatement, and the empty-`siteIds` invariant.
 *
 * Same shape as `approval_callable.test.js`: each callable's exported
 * handler is invoked via `.run(request)` against the Firestore (and Auth)
 * emulator. Requires `npm run test:callables`.
 */

const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");
const {getAuth} = require("firebase-admin/auth");

const PROJECT_ID = "jva-safety-rules-test";
const JV = "org-jv";
const OTHER = "org-other";

let app;
let db;
let approvePendingAccount;
let addOrganizationMembership;
let suspendMembership;
let reinstateMembership;
let suspendActiveAccount;
let reinstateSuspendedAccount;
let changeMembershipRole;
let setOfficerTitle;
let listOrganizationUsers;
let assignWorkerToSite;
let accountApproval;

beforeAll(() => {
  process.env.GCLOUD_PROJECT = PROJECT_ID;
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
  }

  app = getApps()[0] ?? initializeApp({projectId: PROJECT_ID});
  db = getFirestore(app);

  ({
    approvePendingAccount,
    addOrganizationMembership,
    suspendMembership,
    reinstateMembership,
    suspendActiveAccount,
    reinstateSuspendedAccount,
    changeMembershipRole,
    setOfficerTitle,
    listOrganizationUsers,
  } = require("../lib/approval_callable"));
  ({assignWorkerToSite} = require("../lib/site_assignment_callable"));
  accountApproval = require("../lib/account_approval");
});

afterAll(async () => {
  if (app) await deleteApp(app);
});

async function clearFirestore() {
  const collections = await db.listCollections();
  await Promise.all(collections.map((c) => db.recursiveDelete(c)));
}

async function clearAuthUsers() {
  const {users} = await getAuth(app).listUsers();
  if (users.length > 0) {
    await getAuth(app).deleteUsers(users.map((u) => u.uid));
  }
}

beforeEach(async () => {
  await clearFirestore();
  await clearAuthUsers();
});

async function seedProfile(uid, overrides = {}) {
  await db.doc(`users/${uid}`).set({
    uid,
    name: `Name ${uid}`,
    email: `${uid}@example.com`,
    accountStatus: "active",
    ...overrides,
  });
}

async function seedPending(uid) {
  await seedProfile(uid, {accountStatus: "pending"});
}

async function seedMembership(uid, organizationId, role, overrides = {}) {
  await db.doc(`users/${uid}/memberships/${organizationId}`).set({
    organizationId,
    role,
    workerType: "jva_employee",
    trade: "Safety",
    siteIds: [],
    supervisorUid: "sm-1",
    status: "active",
    approvedAt: new Date("2026-01-01T00:00:00Z"),
    approvedBy: "approver-x",
    createdAt: new Date("2026-01-01T00:00:00Z"),
    updatedAt: new Date("2026-01-01T00:00:00Z"),
    ...overrides,
  });
}

async function seedOrg(id, managedBy = []) {
  await db.doc(`organizations/${id}`).set({
    name: id, code: id, status: "active", managedBy,
  });
}

async function seedSite(organizationId, siteId) {
  await db.doc(`organizations/${organizationId}/sites/${siteId}`).set({
    organizationId, projectId: "project-1", name: siteId, status: "active",
  });
}

function call(uid, data) {
  return {auth: uid ? {uid, token: {}} : undefined, data, rawRequest: {}};
}

async function membership(uid, organizationId) {
  return (await db.doc(`users/${uid}/memberships/${organizationId}`).get())
    .data();
}

async function auditEntries(action) {
  const snapshot = await db.collection("audit_logs")
    .where("action", "==", action).get();
  return snapshot.docs.map((doc) => doc.data());
}

/** A JV org with an Admin, a Site Manager, a Foreman and a Worker. */
async function seedJvStaff() {
  await seedOrg(JV, ["sm-1"]);
  await seedSite(JV, "site-rosslyn");
  await seedSite(JV, "site-embassy");
  await seedProfile("admin-1", {platformRole: "admin"});
  await seedProfile("sm-1");
  await seedMembership("sm-1", JV, "siteManager");
  await seedProfile("fm-1");
  await seedMembership("fm-1", JV, "foreman", {siteIds: ["site-rosslyn"]});
  await seedProfile("wk-1");
  await seedMembership("wk-1", JV, "worker", {siteIds: ["site-rosslyn"]});
}

// ---------------------------------------------------------------------------
describe("role recognition (TypeScript)", () => {
  test("safetyOfficer is a recognised role; safetyManager is not", () => {
    expect(accountApproval.isAppRole("safetyOfficer")).toBe(true);
    expect(accountApproval.APP_ROLES).toContain("safetyOfficer");
    expect(accountApproval.isAppRole("safetyManager")).toBe(false);
    expect(accountApproval.isAppRole("SafetyOfficer")).toBe(false);
    expect(accountApproval.isAppRole("")).toBe(false);
    expect(accountApproval.isAppRole(undefined)).toBe(false);
  });

  test("only admin may grant safetyOfficer; a Safety Officer grants " +
    "nothing and is not a reviewer", () => {
    const {grantableRoles, canReviewPendingAccounts} = accountApproval;
    expect(grantableRoles("admin")).toEqual(["siteManager", "safetyOfficer"]);
    expect(grantableRoles("siteManager")).toEqual(["foreman"]);
    expect(grantableRoles("foreman")).toEqual(["worker"]);
    expect(grantableRoles("worker")).toEqual([]);
    expect(grantableRoles("safetyOfficer")).toEqual([]);
    expect(canReviewPendingAccounts("safetyOfficer")).toBe(false);
  });

  test("the write layer refuses a safetyOfficer membership with site ids",
    () => {
      const {requireSafetyOfficerSiteIds} = accountApproval;
      expect(() => requireSafetyOfficerSiteIds("safetyOfficer", ["s"]))
        .toThrow();
      expect(() => requireSafetyOfficerSiteIds("safetyOfficer", []))
        .not.toThrow();
      expect(() => requireSafetyOfficerSiteIds("worker", ["s"]))
        .not.toThrow();
    });
});

// ---------------------------------------------------------------------------
describe("granting safetyOfficer (approvePendingAccount)", () => {
  test("Admin approves a pending account as Safety Officer into the JV org " +
    "— active membership, empty siteIds, audited", async () => {
    await seedJvStaff();
    await seedPending("so-1");

    const result = await approvePendingAccount.run(call("admin-1", {
      uid: "so-1", role: "safetyOfficer", organizationId: JV,
      workerType: "jva_employee",
    }));

    expect(result).toMatchObject({role: "safetyOfficer", organizationId: JV});
    const m = await membership("so-1", JV);
    expect(m.role).toBe("safetyOfficer");
    expect(m.status).toBe("active");
    expect(m.siteIds).toEqual([]);
    expect(m.approvedBy).toBe("admin-1");
    const profile = (await db.doc("users/so-1").get()).data();
    expect(profile.accountStatus).toBe("active");
    expect(profile.platformRole).toBeUndefined();
    const audit = await auditEntries("account.approved");
    expect(audit).toHaveLength(1);
    expect(audit[0].metadata.role).toBe("safetyOfficer");
  });

  test.each([
    ["Site Manager", "sm-1"],
    ["Foreman", "fm-1"],
    ["Worker", "wk-1"],
  ])("a %s cannot grant safetyOfficer, even calling directly",
    async (_label, callerUid) => {
      await seedJvStaff();
      await seedPending("so-1");

      await expect(approvePendingAccount.run(call(callerUid, {
        uid: "so-1", role: "safetyOfficer", organizationId: JV,
      }))).rejects.toMatchObject({code: "permission-denied"});

      expect((await db.doc("users/so-1").get()).data().accountStatus)
        .toBe("pending");
      expect(await membership("so-1", JV)).toBeUndefined();
    });

  test("an unauthenticated caller is rejected", async () => {
    await seedJvStaff();
    await seedPending("so-1");
    await expect(approvePendingAccount.run(call(null, {
      uid: "so-1", role: "safetyOfficer", organizationId: JV,
    }))).rejects.toMatchObject({code: "permission-denied"});
  });

  test("Admin must name an organization for a Safety Officer", async () => {
    await seedJvStaff();
    await seedPending("so-1");
    await expect(approvePendingAccount.run(call("admin-1", {
      uid: "so-1", role: "safetyOfficer",
    }))).rejects.toMatchObject({code: "invalid-argument"});
    expect(await membership("so-1", JV)).toBeUndefined();
  });

  test("a nonexistent organization is rejected", async () => {
    await seedJvStaff();
    await seedPending("so-1");
    await expect(approvePendingAccount.run(call("admin-1", {
      uid: "so-1", role: "safetyOfficer", organizationId: "org-missing",
    }))).rejects.toMatchObject({code: "not-found"});
    expect((await db.doc("users/so-1").get()).data().accountStatus)
      .toBe("pending");
  });

  test("assigning site ids to a Safety Officer is rejected, nothing " +
    "written", async () => {
    await seedJvStaff();
    await seedPending("so-1");
    await expect(approvePendingAccount.run(call("admin-1", {
      uid: "so-1", role: "safetyOfficer", organizationId: JV,
      siteIds: ["site-rosslyn"],
    }))).rejects.toMatchObject({code: "invalid-argument"});
    expect(await membership("so-1", JV)).toBeUndefined();
    expect((await db.doc("users/so-1").get()).data().accountStatus)
      .toBe("pending");
  });

  test("a historical safetyManager value is refused, not mapped",
    async () => {
      await seedJvStaff();
      await seedPending("so-1");
      await expect(approvePendingAccount.run(call("admin-1", {
        uid: "so-1", role: "safetyManager", organizationId: JV,
      }))).rejects.toMatchObject({code: "invalid-argument"});
      expect(await membership("so-1", JV)).toBeUndefined();
    });

  test("Admin's existing siteManager grant is unchanged (org optional)",
    async () => {
      await seedJvStaff();
      await seedPending("new-sm");
      const result = await approvePendingAccount.run(call("admin-1", {
        uid: "new-sm", role: "siteManager",
      }));
      expect(result.organizationId).toBeNull();
    });
});

// ---------------------------------------------------------------------------
describe("Safety Officer titles (SSHO / Site Engineer)", () => {
  test("the Admin picks the title when approving; it is a name only",
    async () => {
      await seedJvStaff();
      await seedPending("so-1");
      await approvePendingAccount.run(call("admin-1", {
        uid: "so-1", role: "safetyOfficer", organizationId: JV,
        workerType: "jva_employee", officerTitle: "siteEngineer",
      }));
      const m = await membership("so-1", JV);
      expect(m).toMatchObject({role: "safetyOfficer",
        officerTitle: "siteEngineer"});
    });

  test.each([
    ["foreman", "ssho"], ["safetyOfficer", "boss"],
  ])("a %s cannot be approved with the title %s", async (role, title) => {
    await seedJvStaff();
    await seedPending("so-1");
    await expect(approvePendingAccount.run(call(
      role === "foreman" ? "sm-1" : "admin-1", {
        uid: "so-1", role, organizationId: JV, siteIds: ["site-rosslyn"],
        workerType: "jva_employee", officerTitle: title,
      }))).rejects.toMatchObject({code: "invalid-argument"});
    expect(await membership("so-1", JV)).toBeUndefined();
  });

  test("the Admin changes the title later, audited; it shows in the list",
    async () => {
      await seedJvStaff();
      await seedProfile("so-1");
      await seedMembership("so-1", JV, "safetyOfficer");
      await setOfficerTitle.run(call("admin-1",
        {uid: "so-1", organizationId: JV, officerTitle: "ssho"}));
      expect((await membership("so-1", JV)).officerTitle).toBe("ssho");
      const audit = await auditEntries("membership.officerTitleSet");
      expect(audit).toHaveLength(1);
      expect(audit[0].metadata.officerTitle).toBe("ssho");
      const list = await listOrganizationUsers.run(call("admin-1",
        {organizationId: JV, status: "active"}));
      const row = list.users.find((user) => user.uid === "so-1");
      expect(row.officerTitle).toBe("ssho");
    });

  test.each([["sm-1"], ["so-1"], ["fm-1"], [null]])(
    "%s cannot set a title", async (uid) => {
      await seedJvStaff();
      await seedProfile("so-1");
      await seedMembership("so-1", JV, "safetyOfficer");
      await expect(setOfficerTitle.run(call(uid,
        {uid: "so-1", organizationId: JV, officerTitle: "ssho"})))
        .rejects.toBeDefined();
      expect((await membership("so-1", JV)).officerTitle).toBeUndefined();
    });

  test("only a Safety Officer can have one", async () => {
    await seedJvStaff();
    await expect(setOfficerTitle.run(call("admin-1",
      {uid: "fm-1", organizationId: JV, officerTitle: "ssho"})))
      .rejects.toMatchObject({code: "failed-precondition"});
  });
});

// ---------------------------------------------------------------------------
describe("granting safetyOfficer (addOrganizationMembership)", () => {
  test("Admin places an already-active person into the JV org as Safety " +
    "Officer", async () => {
    await seedJvStaff();
    await seedProfile("so-1");
    await addOrganizationMembership.run(call("admin-1", {
      uid: "so-1", role: "safetyOfficer", organizationId: JV,
    }));
    const m = await membership("so-1", JV);
    expect(m.role).toBe("safetyOfficer");
    expect(m.siteIds).toEqual([]);
  });

  test("a Site Manager cannot place anyone as Safety Officer", async () => {
    await seedJvStaff();
    await seedProfile("so-1");
    await expect(addOrganizationMembership.run(call("sm-1", {
      uid: "so-1", role: "safetyOfficer", organizationId: JV,
    }))).rejects.toMatchObject({code: "permission-denied"});
    expect(await membership("so-1", JV)).toBeUndefined();
  });

  test("site ids are rejected for a Safety Officer placement", async () => {
    await seedJvStaff();
    await seedProfile("so-1");
    await expect(addOrganizationMembership.run(call("admin-1", {
      uid: "so-1", role: "safetyOfficer", organizationId: JV,
      siteIds: ["site-embassy"],
    }))).rejects.toMatchObject({code: "invalid-argument"});
    expect(await membership("so-1", JV)).toBeUndefined();
  });

  test("a person listed in the org's managedBy cannot become a Safety " +
    "Officer (would keep Site Manager authority)", async () => {
    await seedJvStaff();
    await seedProfile("so-1");
    await seedOrg(JV, ["sm-1", "so-1"]);
    await expect(addOrganizationMembership.run(call("admin-1", {
      uid: "so-1", role: "safetyOfficer", organizationId: JV,
    }))).rejects.toMatchObject({code: "failed-precondition"});
    expect(await membership("so-1", JV)).toBeUndefined();
  });

  test("a person with a provisional siteManager platformRole cannot " +
    "become a Safety Officer", async () => {
    await seedJvStaff();
    await seedProfile("so-1", {platformRole: "siteManager"});
    await expect(addOrganizationMembership.run(call("admin-1", {
      uid: "so-1", role: "safetyOfficer", organizationId: JV,
    }))).rejects.toMatchObject({code: "failed-precondition"});
  });
});

// ---------------------------------------------------------------------------
describe("changeMembershipRole", () => {
  test("Admin changes a Foreman into a Safety Officer — siteIds cleared, " +
    "unrelated fields preserved, one audit entry", async () => {
    await seedJvStaff();
    const before = await membership("fm-1", JV);

    const result = await changeMembershipRole.run(call("admin-1", {
      uid: "fm-1", organizationId: JV, role: "safetyOfficer",
    }));

    expect(result).toMatchObject({
      uid: "fm-1", organizationId: JV,
      previousRole: "foreman", role: "safetyOfficer",
    });
    const after = await membership("fm-1", JV);
    expect(after.role).toBe("safetyOfficer");
    expect(after.siteIds).toEqual([]);
    expect(after.roleChangedBy).toBe("admin-1");
    expect(after.roleChangedAt).toBeDefined();
    // Unrelated fields untouched.
    for (const field of [
      "organizationId", "workerType", "trade", "supervisorUid", "status",
      "approvedBy",
    ]) {
      expect(after[field]).toEqual(before[field]);
    }
    expect(after.approvedAt.isEqual(before.approvedAt)).toBe(true);
    expect(after.createdAt.isEqual(before.createdAt)).toBe(true);

    const audit = await auditEntries("membership.roleChanged");
    expect(audit).toHaveLength(1);
    expect(audit[0]).toMatchObject({
      organizationId: JV,
      actorUid: "admin-1",
      targetCollection: "users",
      targetDocId: "fm-1",
      metadata: {
        organizationId: JV,
        targetUid: "fm-1",
        previousRole: "foreman",
        newRole: "safetyOfficer",
        previousSiteIds: ["site-rosslyn"],
        newSiteIds: [],
        actorName: "Name admin-1",
        actorEmail: "admin-1@example.com",
      },
    });
    expect(audit[0].createdAt).toBeDefined();
    expect(result.auditLogId).toBeDefined();
  });

  test("Admin changes a Safety Officer back to another role", async () => {
    await seedJvStaff();
    await seedProfile("so-1");
    await seedMembership("so-1", JV, "safetyOfficer");

    await changeMembershipRole.run(call("admin-1", {
      uid: "so-1", organizationId: JV, role: "foreman",
    }));

    const after = await membership("so-1", JV);
    expect(after.role).toBe("foreman");
    expect(after.siteIds).toEqual([]);
    const audit = await auditEntries("membership.roleChanged");
    expect(audit).toHaveLength(1);
    expect(audit[0].metadata).toMatchObject({
      previousRole: "safetyOfficer", newRole: "foreman",
    });
  });

  test.each([
    ["Site Manager", "sm-1"],
    ["Foreman", "fm-1"],
    ["Worker", "wk-1"],
  ])("a %s caller is rejected", async (_label, callerUid) => {
    await seedJvStaff();
    await seedProfile("target");
    await seedMembership("target", JV, "worker");
    await expect(changeMembershipRole.run(call(callerUid, {
      uid: "target", organizationId: JV, role: "safetyOfficer",
    }))).rejects.toMatchObject({code: "permission-denied"});
    expect((await membership("target", JV)).role).toBe("worker");
    expect(await auditEntries("membership.roleChanged")).toHaveLength(0);
  });

  test("a Safety Officer caller is rejected", async () => {
    await seedJvStaff();
    await seedProfile("so-1");
    await seedMembership("so-1", JV, "safetyOfficer");
    await expect(changeMembershipRole.run(call("so-1", {
      uid: "wk-1", organizationId: JV, role: "safetyOfficer",
    }))).rejects.toMatchObject({code: "permission-denied"});
  });

  test("an unauthenticated caller is rejected", async () => {
    await seedJvStaff();
    await expect(changeMembershipRole.run(call(null, {
      uid: "wk-1", organizationId: JV, role: "safetyOfficer",
    }))).rejects.toMatchObject({code: "permission-denied"});
  });

  test("a suspended Admin account is rejected", async () => {
    await seedJvStaff();
    await seedProfile("admin-2", {
      platformRole: "admin", accountStatus: "suspended",
    });
    await expect(changeMembershipRole.run(call("admin-2", {
      uid: "wk-1", organizationId: JV, role: "safetyOfficer",
    }))).rejects.toMatchObject({code: "permission-denied"});
  });

  test.each([
    ["an unknown role", "supervisor"],
    ["the historical safetyManager value", "safetyManager"],
    ["admin", "admin"],
    ["a missing role", undefined],
  ])("%s is rejected", async (_label, role) => {
    await seedJvStaff();
    await expect(changeMembershipRole.run(call("admin-1", {
      uid: "wk-1", organizationId: JV, role,
    }))).rejects.toMatchObject({code: "invalid-argument"});
    expect((await membership("wk-1", JV)).role).toBe("worker");
  });

  test("a transition not involving Safety Officer is refused (no general " +
    "promotion path)", async () => {
    await seedJvStaff();
    await expect(changeMembershipRole.run(call("admin-1", {
      uid: "wk-1", organizationId: JV, role: "foreman",
    }))).rejects.toMatchObject({code: "invalid-argument"});
    expect((await membership("wk-1", JV)).role).toBe("worker");
  });

  test("site ids in the request are rejected", async () => {
    await seedJvStaff();
    await expect(changeMembershipRole.run(call("admin-1", {
      uid: "wk-1", organizationId: JV, role: "safetyOfficer",
      siteIds: ["site-embassy"],
    }))).rejects.toMatchObject({code: "invalid-argument"});
    expect((await membership("wk-1", JV)).role).toBe("worker");
  });

  test("an invalid / missing organization id is rejected", async () => {
    await seedJvStaff();
    await expect(changeMembershipRole.run(call("admin-1", {
      uid: "wk-1", role: "safetyOfficer",
    }))).rejects.toMatchObject({code: "invalid-argument"});
    await expect(changeMembershipRole.run(call("admin-1", {
      uid: "wk-1", organizationId: "org-missing", role: "safetyOfficer",
    }))).rejects.toMatchObject({code: "not-found"});
  });

  test("a nonexistent membership is rejected (never created or moved)",
    async () => {
      await seedJvStaff();
      await seedOrg(OTHER);
      await expect(changeMembershipRole.run(call("admin-1", {
        uid: "wk-1", organizationId: OTHER, role: "safetyOfficer",
      }))).rejects.toMatchObject({code: "not-found"});
      expect(await membership("wk-1", OTHER)).toBeUndefined();
    });

  test("changing to the same role is refused", async () => {
    await seedJvStaff();
    await seedProfile("so-1");
    await seedMembership("so-1", JV, "safetyOfficer");
    await expect(changeMembershipRole.run(call("admin-1", {
      uid: "so-1", organizationId: JV, role: "safetyOfficer",
    }))).rejects.toMatchObject({code: "failed-precondition"});
  });

  test("a Site Manager still in managedBy cannot be changed into a Safety " +
    "Officer", async () => {
    await seedJvStaff();
    await expect(changeMembershipRole.run(call("admin-1", {
      uid: "sm-1", organizationId: JV, role: "safetyOfficer",
    }))).rejects.toMatchObject({code: "failed-precondition"});
    expect((await membership("sm-1", JV)).role).toBe("siteManager");
  });

  test("Admin cannot change their own membership", async () => {
    await seedJvStaff();
    await seedMembership("admin-1", JV, "worker");
    await expect(changeMembershipRole.run(call("admin-1", {
      uid: "admin-1", organizationId: JV, role: "safetyOfficer",
    }))).rejects.toMatchObject({code: "failed-precondition"});
  });

  test("no failed attempt leaves an audit record claiming success",
    async () => {
      await seedJvStaff();
      const attempts = [
        call("sm-1", {uid: "wk-1", organizationId: JV, role: "safetyOfficer"}),
        call("admin-1", {uid: "wk-1", organizationId: JV, role: "bogus"}),
        call("admin-1", {uid: "nobody", organizationId: JV,
          role: "safetyOfficer"}),
        call("admin-1", {uid: "sm-1", organizationId: JV,
          role: "safetyOfficer"}),
      ];
      for (const request of attempts) {
        await expect(changeMembershipRole.run(request)).rejects.toBeDefined();
      }
      expect(await auditEntries("membership.roleChanged")).toHaveLength(0);
    });
});

// ---------------------------------------------------------------------------
describe("suspension / reinstatement of a Safety Officer", () => {
  async function seedSafetyOfficer() {
    await seedJvStaff();
    await seedProfile("so-1");
    await seedMembership("so-1", JV, "safetyOfficer");
  }

  test("Admin suspends and reinstates a Safety Officer membership — " +
    "a suspended membership is not active, both actions audited",
  async () => {
    await seedSafetyOfficer();

    await suspendMembership.run(call("admin-1", {
      uid: "so-1", organizationId: JV,
    }));
    expect((await membership("so-1", JV)).status).toBe("suspended");

    await reinstateMembership.run(call("admin-1", {
      uid: "so-1", organizationId: JV,
    }));
    expect((await membership("so-1", JV)).status).toBe("active");

    expect(await auditEntries("membership.suspended")).toHaveLength(1);
    expect(await auditEntries("membership.active")).toHaveLength(1);
  });

  test("Admin must name the organization", async () => {
    await seedSafetyOfficer();
    await expect(suspendMembership.run(call("admin-1", {uid: "so-1"})))
      .rejects.toMatchObject({code: "invalid-argument"});
  });

  test("Admin's membership-suspension path is limited to Safety Officers " +
    "— a Foreman membership is still refused for Admin, as before",
  async () => {
    await seedSafetyOfficer();
    await expect(suspendMembership.run(call("admin-1", {
      uid: "fm-1", organizationId: JV,
    }))).rejects.toMatchObject({code: "permission-denied"});
    expect((await membership("fm-1", JV)).status).toBe("active");
  });

  test.each([
    ["Site Manager", "sm-1"],
    ["Foreman", "fm-1"],
  ])("a %s cannot suspend a Safety Officer's membership",
    async (_label, callerUid) => {
      await seedSafetyOfficer();
      await expect(suspendMembership.run(call(callerUid, {
        uid: "so-1", organizationId: JV,
      }))).rejects.toMatchObject({code: "permission-denied"});
      expect((await membership("so-1", JV)).status).toBe("active");
    });

  test("a Site Manager cannot reinstate a suspended Safety Officer",
    async () => {
      await seedSafetyOfficer();
      await seedMembership("so-1", JV, "safetyOfficer", {status: "suspended"});
      await expect(reinstateMembership.run(call("sm-1", {
        uid: "so-1", organizationId: JV,
      }))).rejects.toMatchObject({code: "permission-denied"});
      expect((await membership("so-1", JV)).status).toBe("suspended");
    });

  test("a Site Manager cannot suspend or reinstate a Safety Officer's " +
    "whole ACCOUNT", async () => {
    await seedSafetyOfficer();
    await expect(suspendActiveAccount.run(call("sm-1", {
      uid: "so-1", organizationId: JV,
    }))).rejects.toMatchObject({code: "permission-denied"});
    expect((await db.doc("users/so-1").get()).data().accountStatus)
      .toBe("active");

    await seedProfile("so-1", {accountStatus: "suspended"});
    await expect(reinstateSuspendedAccount.run(call("sm-1", {
      uid: "so-1", organizationId: JV,
    }))).rejects.toMatchObject({code: "permission-denied"});
  });

  test("a Site Manager in ANOTHER org where she is a worker still cannot " +
    "suspend her account", async () => {
    await seedSafetyOfficer();
    await seedOrg(OTHER, ["sm-2"]);
    await seedProfile("sm-2");
    await seedMembership("sm-2", OTHER, "siteManager");
    await seedMembership("so-1", OTHER, "worker");
    await expect(suspendActiveAccount.run(call("sm-2", {
      uid: "so-1", organizationId: OTHER,
    }))).rejects.toMatchObject({code: "permission-denied"});
  });

  test("a Safety Officer cannot suspend anyone", async () => {
    await seedSafetyOfficer();
    await expect(suspendMembership.run(call("so-1", {
      uid: "wk-1", organizationId: JV,
    }))).rejects.toMatchObject({code: "permission-denied"});
    await expect(suspendActiveAccount.run(call("so-1", {
      uid: "wk-1", organizationId: JV,
    }))).rejects.toMatchObject({code: "permission-denied"});
  });

  test("existing behaviour kept: a Site Manager still suspends a Foreman",
    async () => {
      await seedSafetyOfficer();
      await suspendMembership.run(call("sm-1", {
        uid: "fm-1", organizationId: JV,
      }));
      expect((await membership("fm-1", JV)).status).toBe("suspended");
    });
});

// ---------------------------------------------------------------------------
describe("empty siteIds invariant on site assignment", () => {
  test.each([
    ["Admin", "admin-1"],
    ["Site Manager", "sm-1"],
  ])("%s cannot assign a Safety Officer to a site", async (_l, callerUid) => {
    await seedJvStaff();
    await seedProfile("so-1");
    await seedMembership("so-1", JV, "safetyOfficer");
    await expect(assignWorkerToSite.run(call(callerUid, {
      organizationId: JV, uid: "so-1", siteId: "site-embassy",
    }))).rejects.toMatchObject({code: "failed-precondition"});
    expect((await membership("so-1", JV)).siteIds).toEqual([]);
  });

  test("existing behaviour kept: a Site Manager still assigns a worker",
    async () => {
      await seedJvStaff();
      await assignWorkerToSite.run(call("sm-1", {
        organizationId: JV, uid: "wk-1", siteId: "site-embassy",
      }));
      expect((await membership("wk-1", JV)).siteIds)
        .toEqual(["site-rosslyn", "site-embassy"]);
    });

  test("a Safety Officer cannot assign anyone to a site", async () => {
    await seedJvStaff();
    await seedProfile("so-1");
    await seedMembership("so-1", JV, "safetyOfficer");
    await expect(assignWorkerToSite.run(call("so-1", {
      organizationId: JV, uid: "wk-1", siteId: "site-embassy",
    }))).rejects.toMatchObject({code: "permission-denied"});
  });
});
