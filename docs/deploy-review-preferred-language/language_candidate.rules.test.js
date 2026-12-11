/**
 * preferredLanguage deployment review — focused validation of a candidate
 * ruleset (RULES_FILE). Temporary: copied to
 * docs/deploy-review-preferred-language/ for the record.
 */
const fs = require("fs");
const path = require("path");
const {
  initializeTestEnvironment, assertFails, assertSucceeds,
} = require("@firebase/rules-unit-testing");
const {serverTimestamp} = require("firebase/firestore");

const RULES = path.resolve(process.env.RULES_FILE);
const ORG = "org-alpha";
let testEnv;

const profile = (uid, accountStatus, extra = {}) => ({
  uid, name: "N", email: `${uid}@example.com`, phone: "+254700000000",
  accountStatus, organizationId: ORG, platformRole: null,
  approvedAt: new Date("2026-01-01"), approvedBy: "approver",
  createdAt: new Date("2026-01-01"), updatedAt: new Date("2026-01-01"),
  ...extra,
});
const membership = (role, siteIds) => ({
  organizationId: ORG, role, workerType: null, trade: null, siteIds,
  supervisorUid: null, status: "active", approvedAt: new Date("2026-01-01"),
  approvedBy: "approver", createdAt: new Date("2026-01-01"),
  updatedAt: new Date("2026-01-01"),
});
const as = (uid) => testEnv
  .authenticatedContext(uid, {email: `${uid}@example.com`,
    email_verified: true}).firestore();
const lang = (code, extra = {}) =>
  ({preferredLanguage: code, updatedAt: serverTimestamp(), ...extra});

const USERS = [
  ["u-admin", null], ["u-sm", "siteManager"], ["u-so", "safetyOfficer"],
  ["u-fm", "foreman"], ["u-wk", "worker"],
];

beforeAll(async () => {
  const [host, port] = process.env.FIRESTORE_EMULATOR_HOST.split(":");
  testEnv = await initializeTestEnvironment({
    projectId: "jva-safety-lang-review",
    firestore: {rules: fs.readFileSync(RULES, "utf8"), host,
      port: Number(port)},
  });
});
afterAll(async () => testEnv && testEnv.cleanup());
beforeEach(async () => {
  await testEnv.clearFirestore();
  await testEnv.withSecurityRulesDisabled(async (c) => {
    const db = c.firestore();
    for (const [uid, role] of USERS) {
      await db.doc(`users/${uid}`).set(profile(uid, "active",
        role === null ? {platformRole: "admin", organizationId: null} : {}));
      if (role) {
        await db.doc(`users/${uid}/memberships/${ORG}`).set(membership(role,
          role === "safetyOfficer" ? [] : ["site-1"]));
      }
    }
    await db.doc("users/u-pending").set(profile("u-pending", "pending",
      {organizationId: null, approvedAt: null, approvedBy: null}));
    await db.doc("users/u-suspended").set(profile("u-suspended",
      "suspended"));
  });
});

test("all five roles (and pending/suspended) may set their own language " +
  "to en and sw", async () => {
  for (const uid of [...USERS.map((u) => u[0]), "u-pending",
    "u-suspended"]) {
    for (const code of ["sw", "en"]) {
      await assertSucceeds(as(uid).doc(`users/${uid}`).update(lang(code)));
    }
  }
});

test("name and phone edits still work, with and without a language", async () => {
  await assertSucceeds(as("u-wk").doc("users/u-wk")
    .update({name: "New", phone: "+254711111111",
      updatedAt: serverTimestamp()}));
  await assertSucceeds(as("u-wk").doc("users/u-wk")
    .update(lang("sw", {name: "Newer"})));
});

test("any other language value is refused", async () => {
  for (const bad of ["fr", "", "SW", "En", "en-US", "sw ", 1, true, null,
    ["en"], {code: "en"}]) {
    await assertFails(as("u-wk").doc("users/u-wk").update(lang(bad)));
  }
});

test("nobody may set another user's language", async () => {
  for (const [uid] of USERS) {
    const target = uid === "u-wk" ? "u-fm" : "u-wk";
    await assertFails(as(uid).doc(`users/${target}`).update(lang("sw")));
  }
  await assertFails(testEnv.unauthenticatedContext().firestore()
    .doc("users/u-wk").update(lang("sw")));
});

test("a language change can never carry a protected field", async () => {
  const protectedChanges = {
    accountStatus: "suspended", approvedAt: new Date(), approvedBy: "u-wk",
    uid: "someone-else", email: "x@example.com",
    createdAt: new Date("2020-01-01"), platformRole: "admin",
    organizationId: "org-beta", role: "siteManager", siteIds: ["site-9"],
    workerType: "contractor", status: "active",
  };
  for (const [field, value] of Object.entries(protectedChanges)) {
    try {
      await assertFails(as("u-wk").doc("users/u-wk")
        .update(lang("sw", {[field]: value})));
    } catch (e) {
      throw new Error(`protected field allowed: ${field}`);
    }
  }
  // Writing a protected field's CURRENT value is a no-op the rules see as
  // no change at all — allowed, and harmless. Recorded, not hidden:
  await assertSucceeds(as("u-wk").doc("users/u-wk")
    .update(lang("sw", {accountStatus: "active"})));
  await assertFails(as("u-pending").doc("users/u-pending")
    .update(lang("sw", {accountStatus: "active"})));
  await assertFails(as("u-suspended").doc("users/u-suspended")
    .update(lang("sw", {accountStatus: "active"})));
  // updatedAt must still be the server's time.
  await assertFails(as("u-wk").doc("users/u-wk").update(
    {preferredLanguage: "sw", updatedAt: new Date("2020-01-01")}));
});

test("memberships (role, sites, status) stay server-only", async () => {
  for (const [uid, role] of USERS) {
    if (!role) continue;
    await assertFails(as(uid).doc(`users/${uid}/memberships/${ORG}`)
      .update({role: "siteManager", preferredLanguage: "sw"}));
    await assertFails(as(uid).doc(`users/${uid}/memberships/${ORG}`)
      .update({siteIds: ["site-1", "site-2"]}));
  }
});

test("a profile can't be deleted, or created with a language for " +
  "someone else", async () => {
  await assertFails(as("u-wk").doc("users/u-wk").delete());
  await assertFails(as("u-wk").doc("users/u-new").set({
    uid: "u-new", preferredLanguage: "sw"}));
});
