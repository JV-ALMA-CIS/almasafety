/**
 * PHASE 2 SECURITY — the last-line recipient check on EVERY notification
 * and the demo boundary (`demo_isolation.ts`). SYNTHETIC data, against the
 * Firestore emulator with a LOCAL push adapter: nothing reaches FCM.
 */

jest.setTimeout(30000);

const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");

const PROJECT_ID = "jva-safety-rules-test";
const ORG = "org-real";
const DEMO = "org-demo";

let app;
let db;
let push;
let pipeline;
let notifications;
let approval;
let organizations;
let demo;

/** A local push adapter answering from [script] per call. */
function fakeAdapter(script) {
  const calls = [];
  let n = 0;
  return {
    calls,
    async send(tokens, content) {
      calls.push({tokens: [...tokens], content: {...content}});
      const answer = script(n++);
      return tokens.map(() => answer);
    },
  };
}

beforeAll(() => {
  process.env.GCLOUD_PROJECT = PROJECT_ID;
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
  }
  app = getApps()[0] ?? initializeApp({projectId: PROJECT_ID});
  db = getFirestore(app);
  push = require("../lib/push_callable");
  pipeline = require("../lib/notification_pipeline");
  notifications = require("../lib/notification_callable");
  approval = require("../lib/account_approval");
  organizations = require("../lib/organization_callable");
  demo = require("../lib/demo_isolation");
});

afterAll(async () => {
  push.setPushAdapterForTesting(null);
  if (app) await deleteApp(app);
});

async function clearFirestore() {
  const collections = await db.listCollections();
  await Promise.all(collections.map((c) => db.recursiveDelete(c)));
}

function call(uid, data) {
  return {auth: uid ? {uid, token: {}} : undefined, data, rawRequest: {}};
}

async function profile(uid, extra = {}) {
  await db.doc(`users/${uid}`).set({uid, name: uid, accountStatus: "active",
    email: `${uid}@example.com`, phone: "+254700000000", ...extra});
}

async function member(uid, org, role = "worker", status = "active") {
  await db.doc(`users/${uid}/memberships/${org}`).set({
    organizationId: org, role, siteIds: ["site-1"], status});
}

const note = (org, recipientUid, id) => ({organizationId: org, recipientUid,
  type: "hazard", title: "SYNTHETIC hazard", message: "SYNTHETIC",
  relatedEntityType: "hazard", relatedEntityId: "h-1", id});

const inbox = (org, id) =>
  db.doc(`organizations/${org}/notifications/${id}`).get();

async function suppressions() {
  return (await db.collection("audit_logs")
    .where("action", "==", "notification.suppressed").get()).docs
    .map((d) => d.data());
}

let adapter;

beforeEach(async () => {
  await clearFirestore();
  adapter = fakeAdapter(() => ({success: true, messageId: "m-1"}));
  push.setPushAdapterForTesting(adapter);
  await db.doc(`organizations/${ORG}`).set({name: "SYNTHETIC Real"});
  await db.doc(`organizations/${DEMO}`).set({name: "SYNTHETIC Demo",
    isDemo: true});
  await profile("real-worker");
  await member("real-worker", ORG);
  await profile("demo-worker", {demoAccount: true});
  await member("demo-worker", DEMO);
  await profile("sysadmin", {platformRole: "admin"});
});

describe("every notification re-checks its recipient", () => {
  test("a member is notified; a non-member, a suspended member and an " +
    "inactive account are not — and each suppression is audited",
  async () => {
    // Both have a device, so a push would be visible if one were sent.
    await profile("outsider");
    await member("outsider", "org-other");
    for (const uid of ["real-worker", "outsider"]) {
      await push.registerPushToken.run(call(uid,
        {token: `token-${uid}`, platform: "android"}));
    }
    await notifications.createNotification(note(ORG, "real-worker", "n-ok"));
    expect((await inbox(ORG, "n-ok")).exists).toBe(true);

    // Not a member of this organization at all.
    await notifications.createNotification(note(ORG, "outsider", "n-out"));
    // Suspended membership.
    await profile("paused");
    await member("paused", ORG, "worker", "suspended");
    await notifications.createNotification(note(ORG, "paused", "n-paused"));
    // Inactive account.
    await profile("gone", {accountStatus: "suspended"});
    await member("gone", ORG);
    await notifications.createNotification(note(ORG, "gone", "n-gone"));

    for (const id of ["n-out", "n-paused", "n-gone"]) {
      expect((await inbox(ORG, id)).exists).toBe(false);
    }
    const reasons = (await suppressions()).map((s) => s.metadata.reason)
      .sort();
    expect(reasons).toEqual(["inactiveAccount", "notAMember", "notAMember"]);
    // Nothing was pushed to any suppressed recipient.
    const pushed = adapter.calls.map((c) => c.content.notificationId);
    expect(pushed).toEqual(["n-ok"]);
  });

  test("the platform Admin (no membership) still receives governance " +
    "notices", async () => {
    await notifications.createNotification(note(ORG, "sysadmin", "n-admin"));
    expect((await inbox(ORG, "n-admin")).exists).toBe(true);
  });

  test("a push retry hours later is not sent to a recipient who has " +
    "since been suspended", async () => {
    const transient = [...pipeline.TRANSIENT_PUSH_CODES][0];
    adapter = fakeAdapter(() => ({success: false, errorCode: transient}));
    push.setPushAdapterForTesting(adapter);
    await push.registerPushToken.run(call("real-worker",
      {token: "token-real", platform: "android"}));
    await notifications.createNotification(note(ORG, "real-worker", "n-r"));
    const eventId = pipeline.notificationEventId(ORG,
      pipeline.notificationDedupeKey("n-r"));
    const deliveryRef = db.doc(`organizations/${ORG}/` +
      `notification_deliveries/${eventId}_push`);
    expect((await deliveryRef.get()).data().status).toBe("retrying");
    const sendsBefore = adapter.calls.length;

    await member("real-worker", ORG, "worker", "suspended");
    await pipeline.attemptPushDelivery(ORG, eventId,
      Date.now() + 3 * 60 * 60 * 1000);
    const delivery = (await deliveryRef.get()).data();
    expect(delivery.status).toBe("failed");
    expect(delivery.lastErrorCode).toBe("recipient-ineligible");
    expect(adapter.calls.length).toBe(sendsBefore);
  });
});

describe("the demo boundary", () => {
  test("a demo organization never notifies a real account, and a real " +
    "organization never notifies a demo account", async () => {
    // Even if a real user somehow held a demo membership.
    await member("real-worker", DEMO);
    await notifications.createNotification(note(DEMO, "real-worker", "d-1"));
    await member("demo-worker", ORG);
    await notifications.createNotification(note(ORG, "demo-worker", "d-2"));
    expect((await inbox(DEMO, "d-1")).exists).toBe(false);
    expect((await inbox(ORG, "d-2")).exists).toBe(false);
    expect((await suppressions()).map((s) => s.metadata.reason))
      .toEqual(["demoBoundary", "demoBoundary"]);

    // Demo to demo is delivered.
    await notifications.createNotification(note(DEMO, "demo-worker", "d-3"));
    expect((await inbox(DEMO, "d-3")).exists).toBe(true);
  });

  test("a real account cannot be approved into a demo organization",
    async () => {
      await profile("applicant", {accountStatus: "pending"});
      await expect(approval.approveAccount({uid: "applicant",
        organizationId: DEMO, role: "worker", workerType: null,
        approvedBy: "sysadmin"})).rejects.toThrow(/real account/);
      expect((await db.doc(`users/applicant/memberships/${DEMO}`).get())
        .exists).toBe(false);
      expect((await db.doc("users/applicant").get()).data().accountStatus)
        .toBe("pending");
    });

  test("a demo account cannot be added to a real organization, nor a real " +
    "account to a demo one", async () => {
    await expect(approval.addMembership({uid: "demo-worker",
      organizationId: ORG, role: "worker", workerType: null,
      approvedBy: "sysadmin"})).rejects.toThrow(/demo account/);
    await expect(approval.addMembership({uid: "real-worker",
      organizationId: DEMO, role: "worker", workerType: null,
      approvedBy: "sysadmin"})).rejects.toThrow(/real account/);
    expect((await db.doc(`users/demo-worker/memberships/${ORG}`).get())
      .exists).toBe(false);
  });

  test("a demo Site Manager cannot create a real organization", async () => {
    await profile("demo-sm", {demoAccount: true,
      platformRole: "siteManager"});
    await expect(organizations.createOrganization.run(call("demo-sm",
      {name: "SYNTHETIC", code: "SYN"}))).rejects.toMatchObject(
      {code: "failed-precondition"});
    const orgs = await db.collection("organizations").get();
    expect(orgs.size).toBe(2);
  });

  test("the markers are explicit: absent or non-true never means demo",
    () => {
      expect(demo.isDemoOrganization({isDemo: "true"})).toBe(false);
      expect(demo.isDemoAccount({})).toBe(false);
      expect(demo.demoBoundaryViolation({platformRole: "admin"},
        {isDemo: true})).toBeNull();
    });
});
