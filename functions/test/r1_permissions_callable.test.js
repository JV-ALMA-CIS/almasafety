/**
 * R1 role, capability and conflict-of-interest foundation:
 *  - `permissions.ts` (pure): role capabilities, distinct operational and
 *    oversight scopes, content permissions kept apart from verification,
 *    conflict-of-interest rules;
 *  - `setMembershipContentPermissions` (Admin-only, audited);
 *  - Site Manager cross-project scope through membership alone, and the
 *    read-only `managedBy` removal-readiness check;
 *  - corrective-action verification refusing anyone who did the work.
 *
 * Requires `npm run test:callables` (Firestore emulator).
 */

const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");

const PROJECT_ID = "jva-safety-rules-test";
const JV = "org-jv";

let app;
let db;
let permissions;
let organizationCallable;
let legacy;
let updateCorrectiveActionStatus;

beforeAll(() => {
  process.env.GCLOUD_PROJECT = PROJECT_ID;
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
  }
  app = getApps()[0] ?? initializeApp({projectId: PROJECT_ID});
  db = getFirestore(app);
  permissions = require("../lib/permissions");
  organizationCallable = require("../lib/organization_callable");
  legacy = require("../lib/legacy_managed_by");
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

beforeEach(clearFirestore);

function callRequest(uid, data) {
  return {auth: {uid, token: {}}, data, rawRequest: {}};
}

async function seedPerson(uid, membership, profile = {}) {
  await db.doc(`users/${uid}`).set({
    uid, name: `Name ${uid}`, accountStatus: "active", ...profile,
  });
  if (membership) {
    await db.doc(`users/${uid}/memberships/${JV}`).set({
      organizationId: JV, siteIds: [], status: "active", ...membership,
    });
  }
}

const active = (role, extra = {}) => ({role, status: "active", siteIds: [],
  ...extra});

describe("permissions.ts — role capabilities", () => {
  test("admin is system-only and holds no role capability", () => {
    expect(permissions.ROLE_CAPABILITIES.admin).toEqual([]);
    for (const capability of permissions.ROLE_CAPABILITY_IDS) {
      expect(permissions.hasRoleCapability(active("admin"), capability))
        .toBe(false);
    }
  });

  test("Stop Work is recorded by a Foreman or Safety Officer only", () => {
    const records = (role) => permissions.hasRoleCapability(active(role),
      "stopWork.record");
    expect(records("foreman")).toBe(true);
    expect(records("safetyOfficer")).toBe(true);
    expect(records("worker")).toBe(false);
    expect(records("siteManager")).toBe(false);
  });

  test("only the Safety Officer authorises resumption, verifies site " +
    "safety or determines amendment impact", () => {
    for (const role of ["worker", "foreman", "siteManager", "safetyOfficer"]) {
      const isSO = role === "safetyOfficer";
      expect(permissions.hasRoleCapability(active(role),
        "stopWork.authorizeResumption")).toBe(isSO);
      expect(permissions.hasRoleCapability(active(role),
        "verification.siteSafety")).toBe(isSO);
      expect(permissions.hasRoleCapability(active(role),
        "safetyPlan.determineAmendmentImpact")).toBe(isSO);
    }
  });

  test("Foreman, Site Manager and Safety Officer link blocking actions; " +
    "a Worker does not", () => {
    const links = (role) => permissions.hasRoleCapability(active(role),
      "stopWork.linkBlockingAction");
    expect(links("foreman")).toBe(true);
    expect(links("siteManager")).toBe(true);
    expect(links("safetyOfficer")).toBe(true);
    expect(links("worker")).toBe(false);
  });

  test("inactive or malformed memberships hold nothing", () => {
    expect(permissions.hasRoleCapability(
      active("safetyOfficer", {status: "suspended"}),
      "stopWork.record")).toBe(false);
    expect(permissions.hasRoleCapability(
      active("safetyOfficer", {siteIds: ["site-1"]}),
      "stopWork.authorizeResumption")).toBe(false);
    expect(permissions.hasRoleCapability(undefined,
      "stopWork.record")).toBe(false);
  });
});

describe("permissions.ts — distinct scopes", () => {
  test("Site Manager: organization-wide OPERATIONAL scope, no oversight",
    () => {
      const sm = active("siteManager");
      expect(permissions.operationalScope(sm)).toEqual({kind: "organization"});
      expect(permissions.oversightScope(sm)).toBeNull();
      expect(permissions.coversSite(sm, "any-site")).toBe(true);
    });

  test("Safety Officer: OVERSIGHT scope, no operational scope", () => {
    const so = active("safetyOfficer");
    expect(permissions.oversightScope(so)).toEqual({kind: "oversight"});
    expect(permissions.operationalScope(so)).toBeNull();
    expect(permissions.coversSite(so, "any-site")).toBe(true);
  });

  test("Foreman and Worker: their own sites only", () => {
    const foreman = active("foreman", {siteIds: ["site-1"]});
    expect(permissions.operationalScope(foreman))
      .toEqual({kind: "sites", siteIds: ["site-1"]});
    expect(permissions.coversSite(foreman, "site-1")).toBe(true);
    expect(permissions.coversSite(foreman, "site-2")).toBe(false);
  });
});

describe("permissions.ts — conflict of interest", () => {
  test("nobody verifies their own work", () => {
    expect(() => permissions.assertIndependentVerifier("u1", ["u1", "u2"]))
      .toThrow(/another reviewer/);
    expect(() => permissions.assertIndependentVerifier("u1", [null, "u2"]))
      .not.toThrow();
  });
});

describe("exactly five roles; no approval roles or permission systems", () => {
  test("the role set is exactly the five agreed roles", () => {
    expect(Object.keys(permissions.ROLE_CAPABILITIES).sort()).toEqual(
      ["admin", "foreman", "safetyOfficer", "siteManager", "worker"]);
  });

  test("the withdrawn approval permission systems are gone", () => {
    for (const removed of ["CONTENT_PERMISSIONS", "contentPermissionsOf",
      "hasContentPermission", "ADMIN_BACKUP_PERMISSIONS",
      "canApproveVideoAsAdminBackup", "videoApprovalOutcome",
      "VIDEO_PRIMARY_CAPACITIES", "canApproveVideoInCapacity",
      "contentApprovalOutcome", "safetyPlanApprovalOutcome"]) {
      expect(permissions[removed]).toBeUndefined();
    }
    const index = require("fs").readFileSync(
      require("path").resolve(__dirname, "../src/index.ts"), "utf8");
    expect(index).not.toMatch(/setMembershipContentPermissions/);
    expect(index).not.toMatch(/setAdminBackupApprovalPermissions/);
    expect(index).not.toMatch(/content_permissions_callable/);
  });

  test("no membership role gains content governance from a stored grant",
    () => {
      for (const role of ["worker", "foreman", "siteManager",
        "safetyOfficer"]) {
        const member = {uid: role, accountStatus: "active",
          contentPermissions: ["approveVideoAsQualityAnalyst",
            "submitSafetyPlan"],
          backupApprovalPermissions: ["approveVideoBackup"]};
        expect(permissions.isContentGovernanceAdmin(member)).toBe(false);
      }
    });
});

describe("content governance belongs to the existing Admin role", () => {
  test("every active Admin may upload plans and approve videos — no " +
    "extra grant or narrower variant", () => {
    expect(permissions.isContentGovernanceAdmin({accountStatus: "active",
      platformRole: "admin"})).toBe(true);
    expect(() => permissions.requireContentGovernanceAdmin({
      accountStatus: "active", platformRole: "admin"})).not.toThrow();
  });

  test("a suspended Admin, or anyone else, is refused", () => {
    for (const profile of [
      {accountStatus: "suspended", platformRole: "admin"},
      {accountStatus: "active", platformRole: "siteManager"},
      {accountStatus: "active"},
      undefined,
    ]) {
      expect(() => permissions.requireContentGovernanceAdmin(profile))
        .toThrow(/Only an Admin/);
    }
  });

  test("Admin still holds no operational role capability", () => {
    expect(permissions.ROLE_CAPABILITIES.admin).toEqual([]);
  });
});

describe("video decisions — Admin records them after an in-person review",
  () => {
    const now = new Date("2026-11-26T09:00:00Z");
    const review = {reviewerName: "A. Mwangi",
      capacity: "ceoOrProjectManager", reviewedAt: "2026-11-25T14:30:00+03:00"};
    const approval = (overrides = {}) => ({
      videoId: "video-roof-removal", versionId: "v-3f9a", versionNumber: 3,
      decision: "approved", inPersonReview: review, ...overrides,
    });
    const rejection = (overrides = {}) => approval({decision: "rejected",
      rejectionReason: "Harness shown without a lanyard check",
      ...overrides});
    const validate = (value) =>
      permissions.validateVideoApprovalDecision(value, now);

    test("an approval records the exact version and the in-person review",
      () => {
        expect(validate(approval())).toEqual({videoId: "video-roof-removal",
          versionId: "v-3f9a", versionNumber: 3, decision: "approved",
          inPersonReview: {reviewerName: "A. Mwangi",
            capacity: "ceoOrProjectManager",
            reviewedAt: "2026-11-25T11:30:00.000Z"},
          rejectionReason: null, note: null});
      });

    test("a rejection records the exact version, the in-person review and " +
      "its reason", () => {
      const result = validate(rejection());
      expect(result.decision).toBe("rejected");
      expect(result.versionId).toBe("v-3f9a");
      expect(result.inPersonReview.reviewerName).toBe("A. Mwangi");
      expect(result.rejectionReason)
        .toBe("Harness shown without a lanyard check");
    });

    test.each(["approved", "rejected"])(
      "a %s decision without the in-person review is refused", (decision) => {
        const base = decision === "approved" ? approval : rejection;
        for (const inPersonReview of [undefined, null, "A. Mwangi"]) {
          expect(() => validate(base({inPersonReview})))
            .toThrow(/in-person review/);
        }
      });

    test.each(["approved", "rejected"])(
      "a %s decision needs reviewer identity, capacity and date-time",
      (decision) => {
        const base = decision === "approved" ? approval : rejection;
        const withReview = (changes) =>
          base({inPersonReview: {...review, ...changes}});
        expect(() => validate(withReview({reviewerName: " "})))
          .toThrow(/reviewerName/);
        expect(() => validate(withReview({capacity: "safetyOfficer"})))
          .toThrow(/capacity/);
        expect(() => validate(withReview({capacity: undefined})))
          .toThrow(/capacity/);
        expect(() => validate(withReview({reviewedAt: undefined})))
          .toThrow(/reviewedAt/);
        // A date alone, or a time without a timezone, is not enough.
        expect(() => validate(withReview({reviewedAt: "2026-11-25"})))
          .toThrow(/date-time with a timezone/);
        expect(() => validate(withReview({reviewedAt: "2026-11-25T14:30"})))
          .toThrow(/date-time with a timezone/);
        expect(() => validate(withReview({
          reviewedAt: "2026-11-27T09:00:00Z"}))).toThrow(/future/);
      });

    test("EITHER the CEO/PM OR the Quality Analyst review suffices", () => {
      expect(validate(approval({inPersonReview: {...review,
        reviewerName: "B. Otieno", capacity: "qualityAnalyst"}}))
        .inPersonReview.capacity).toBe("qualityAnalyst");
    });

    test("a rejection needs a reason; an approval takes none", () => {
      expect(() => validate(rejection({rejectionReason: undefined})))
        .toThrow(/rejectionReason/);
      expect(() => validate(rejection({rejectionReason: "  "})))
        .toThrow(/rejectionReason/);
      expect(() => validate(approval({rejectionReason: "n/a"})))
        .toThrow(/does not take a rejectionReason/);
    });

    test("the exact version is required", () => {
      expect(() => validate(approval({versionId: " "})))
        .toThrow(/versionId/);
      expect(() => validate(approval({videoId: undefined})))
        .toThrow(/videoId/);
      expect(() => validate(approval({versionNumber: 0})))
        .toThrow(/versionNumber/);
      expect(() => validate(approval({versionNumber: 2.5})))
        .toThrow(/versionNumber/);
      expect(() => validate(approval({decision: "approvedWithChanges"})))
        .toThrow(/decision/);
    });

    test("the Admin identity and decision time are never taken from the " +
      "request", () => {
      for (const base of [approval, rejection]) {
        const result = validate(base({decidedBy: "someone-else",
          decidedByName: "Forged", decidedAt: "2020-01-01T00:00:00Z"}));
        expect(result.decidedBy).toBeUndefined();
        expect(result.decidedByName).toBeUndefined();
        expect(result.decidedAt).toBeUndefined();
      }
    });

    test("the Admin who initiated generation or uploaded the plan may " +
      "still decide — the in-person review stays mandatory", () => {
      const admin = {uid: "admin-1", accountStatus: "active",
        platformRole: "admin"};
      // The decision carries no uploader/initiator restriction at all.
      const result = validate(approval({generationInitiatedBy: "admin-1",
        safetyPlanUploadedBy: "admin-1"}));
      expect(result.decision).toBe("approved");
      expect(() => permissions.requireContentGovernanceAdmin(admin))
        .not.toThrow();
      expect(() => validate(approval({generationInitiatedBy: "admin-1",
        inPersonReview: null}))).toThrow(/in-person review/);
    });
  });

describe("Safety Plan — external joint CEO/PM + QA approval evidence", () => {
  const now = new Date("2026-11-26T09:00:00Z");
  const pm = {name: "A. Mwangi", capacity: "ceoOrProjectManager",
    approvedOn: "2026-11-02"};
  const qa = {name: "B. Otieno", capacity: "qualityAnalyst",
    approvedOn: "2026-11-03"};
  const evidence = (overrides = {}) => ({kind: "original",
    approvers: [pm, qa], reference: "JVA-SP-ROSSLYN-REV3 signed sheet",
    ...overrides});
  const validate = (value) =>
    permissions.validateExternalApprovalEvidence(value, now);

  test("records joint CEO/PM and QA approval of an original plan", () => {
    const result = validate(evidence());
    expect(result.approvers.map((a) => a.capacity).sort())
      .toEqual(["ceoOrProjectManager", "qualityAnalyst"]);
  });

  test("substantive amendments need the same joint evidence", () => {
    expect(validate(evidence({kind: "substantiveAmendment"})).kind)
      .toBe("substantiveAmendment");
    expect(() => validate(evidence({kind: "substantiveAmendment",
      approvers: [pm]}))).toThrow(/exactly two/);
  });

  test("both capacities are required, from different people", () => {
    expect(() => validate(evidence({approvers: [pm, {...pm,
      name: "C. Njeri"}]}))).toThrow(/AND the Quality Analyst/);
    expect(() => validate(evidence({approvers: [pm, {...qa,
      name: "a. mwangi"}]}))).toThrow(/different people/);
    expect(() => validate(evidence({approvers: [pm, {...qa,
      capacity: "siteManager"}]}))).toThrow(/capacity/);
    expect(() => validate(evidence({approvers: [pm, qa, qa]})))
      .toThrow(/exactly two/);
  });

  test("rejects a missing reference, bad or future dates, unknown kind",
    () => {
      expect(() => validate(evidence({reference: " "})))
        .toThrow(/reference/);
      expect(() => validate(evidence({kind: "minorEdit"}))).toThrow(/kind/);
      expect(() => validate(evidence({approvers: [pm,
        {...qa, approvedOn: "2026-12-01"}]}))).toThrow(/future/);
      expect(() => validate(evidence({approvers: [pm,
        {...qa, approvedOn: "03/11/2026"}]}))).toThrow(/yyyy-MM-dd/);
      expect(() => validate(null)).toThrow(/required/);
    });
});

describe("amendment impact — the Safety Officer decides, AI only flags", () => {
  test("only an active Safety Officer may record the determination", () => {
    expect(() => permissions.requireAmendmentImpactDeterminer(
      active("safetyOfficer"))).not.toThrow();
    for (const membership of [active("siteManager"), active("foreman"),
      active("worker"), active("admin"),
      active("safetyOfficer", {status: "suspended"}),
      active("safetyOfficer", {siteIds: ["site-1"]}), undefined]) {
      expect(() => permissions.requireAmendmentImpactDeterminer(membership))
        .toThrow(/Only a Safety Officer/);
    }
  });

  test("AI flags never decide: the amendment stays undetermined", () => {
    const status = permissions.amendmentImpactStatus({
      aiFlaggedAreas: ["hazards", "controls", "requiredLearning"]});
    expect(status).toEqual({determined: false,
      materiallyAffectsSafety: null, affectedAreas: [],
      aiFlaggedAreas: ["hazards", "controls", "requiredLearning"]});
  });

  test("the Safety Officer's finding is the result, even against the AI " +
    "flags", () => {
    const notMaterial = permissions.amendmentImpactStatus({
      aiFlaggedAreas: ["hazards"],
      determination: {materiallyAffectsSafety: false, affectedAreas: []}});
    expect(notMaterial.determined).toBe(true);
    expect(notMaterial.materiallyAffectsSafety).toBe(false);
    expect(notMaterial.aiFlaggedAreas).toEqual(["hazards"]);

    const material = permissions.amendmentImpactStatus({
      aiFlaggedAreas: [],
      determination: {materiallyAffectsSafety: true,
        affectedAreas: ["activities", "safetyRequirements"]}});
    expect(material.affectedAreas)
      .toEqual(["safetyRequirements", "activities"]);
  });

  describe("activation", () => {
    const now = new Date("2026-11-26T09:00:00Z");
    const pm = {name: "A. Mwangi", capacity: "ceoOrProjectManager",
      approvedOn: "2026-11-20"};
    const qa = {name: "B. Otieno", capacity: "qualityAnalyst",
      approvedOn: "2026-11-21"};
    const evidence = (kind = "substantiveAmendment") => ({kind,
      approvers: [pm, qa], reference: "JVA-SP-ROSSLYN-REV4 signed sheet"});
    const activation = (determination, approvalEvidence, aiFlaggedAreas) =>
      permissions.amendmentActivation({
        impact: permissions.amendmentImpactStatus({aiFlaggedAreas,
          determination}),
        approvalEvidence, now});
    const material = {materiallyAffectsSafety: true,
      affectedAreas: ["hazards"]};

    test("an undetermined amendment cannot be activated, whatever AI " +
      "flags — even with approval evidence", () => {
      const result = activation(null, evidence(), ["hazards", "controls"]);
      expect(result.canActivate).toBe(false);
      expect(result.reason).toMatch(/Safety Officer must first determine/);
    });

    test("a SUBSTANTIVE amendment needs external joint approval before " +
      "activation", () => {
      const blocked = activation(material);
      expect(blocked).toEqual(expect.objectContaining({canActivate: false,
        substantive: true}));
      expect(blocked.reason).toMatch(/external joint approval/);
      expect(activation(material, evidence()))
        .toEqual({canActivate: true, substantive: true, reason: null});
    });

    test("evidence for the original plan does not activate an amendment",
      () => {
        expect(activation(material, evidence("original")).canActivate)
          .toBe(false);
      });

    test("incomplete joint evidence is refused", () => {
      expect(() => activation(material, {...evidence(), approvers: [pm]}))
        .toThrow(/exactly two/);
      expect(() => activation(material, {...evidence(),
        approvers: [pm, {...pm, name: "C. Njeri"}]}))
        .toThrow(/AND the Quality Analyst/);
    });

    test("a non-material amendment needs no external approval", () => {
      expect(activation({materiallyAffectsSafety: false}, undefined,
        ["hazards"])).toEqual({canActivate: true, substantive: false,
        reason: null});
    });
  });

  test("a determination must be consistent and use known areas", () => {
    const status = (determination) =>
      permissions.amendmentImpactStatus({determination});
    expect(() => status({materiallyAffectsSafety: "yes"}))
      .toThrow(/true or false/);
    expect(() => status({materiallyAffectsSafety: true, affectedAreas: []}))
      .toThrow(/at least one/);
    expect(() => status({materiallyAffectsSafety: false,
      affectedAreas: ["hazards"]})).toThrow(/no affected areas/);
    expect(() => status({materiallyAffectsSafety: true,
      affectedAreas: ["budget"]})).toThrow(/must be a list/);
  });
});


describe("Site Manager cross-project scope through membership alone", () => {
  beforeEach(async () => {
    // No `managedBy` entry for sm-1: membership is the only grant.
    await db.doc(`organizations/${JV}`).set({name: "JV", managedBy: []});
    await seedPerson("sm-1", {role: "siteManager"});
    await seedPerson("so-1", {role: "safetyOfficer"});
    await seedPerson("legacy-sm", null, {platformRole: "siteManager"});
  });

  test("an active siteManager membership authorizes management", async () => {
    await expect(organizationCallable.requireOrganizationScopedManager(
      callRequest("sm-1", {}), JV)).resolves.toBe("sm-1");
    await expect(organizationCallable.requireOrganizationScopedManagerOrForeman(
      callRequest("sm-1", {}), JV))
      .resolves.toEqual({uid: "sm-1", isManager: true, siteIds: []});
  });

  test("a Safety Officer gets no operational management scope", async () => {
    await expect(organizationCallable.requireOrganizationScopedManager(
      callRequest("so-1", {}), JV)).rejects.toThrow(/permission/);
  });

  test("a suspended membership loses it", async () => {
    await db.doc(`users/sm-1/memberships/${JV}`).update({status: "suspended"});
    await expect(organizationCallable.requireOrganizationScopedManagerOrForeman(
      callRequest("sm-1", {}), JV)).rejects.toThrow(/permission/);
  });

  test("the legacy managedBy path still works (not yet removed) and the " +
    "readiness check reports it as a gap", async () => {
    await db.doc(`organizations/${JV}`).update({managedBy: ["legacy-sm",
      "sm-1"]});
    await expect(organizationCallable.requireOrganizationScopedManager(
      callRequest("legacy-sm", {}), JV)).resolves.toBe("legacy-sm");
    const gaps = await legacy.findManagedByWithoutActiveMembership();
    expect(gaps).toEqual([{organizationId: JV, uid: "legacy-sm",
      membershipRole: null, membershipStatus: null}]);
  });

  test("readiness passes once every managedBy entry has a membership",
    async () => {
      await db.doc(`organizations/${JV}`).update({managedBy: ["sm-1"]});
      expect(await legacy.findManagedByWithoutActiveMembership()).toEqual([]);
    });
});

describe("corrective-action verification conflict of interest", () => {
  beforeEach(async () => {
    await seedPerson("sm-1", {role: "siteManager"});
    await seedPerson("sm-2", {role: "siteManager"});
    await seedPerson("worker-1", {role: "worker", siteIds: ["site-1"]});
  });

  async function seedAction(fields) {
    await db.doc(`organizations/${JV}/corrective_actions/ca-1`).set({
      organizationId: JV, siteId: "site-1", status: "submittedForReview",
      assignedTo: "worker-1", submittedBy: "worker-1", ...fields,
    });
  }

  const complete = (uid) => updateCorrectiveActionStatus.run(callRequest(uid,
    {organizationId: JV, actionId: "ca-1", status: "completed"}));

  test("whoever submitted the work cannot verify it", async () => {
    await seedAction({submittedBy: "sm-1"});
    await expect(complete("sm-1")).rejects.toThrow(/another reviewer/);
    await complete("sm-2");
  });

  test("the assignee cannot verify it", async () => {
    await seedAction({assignedTo: "sm-1", submittedBy: "sm-1"});
    await expect(complete("sm-1")).rejects.toThrow(/another reviewer/);
  });
});
