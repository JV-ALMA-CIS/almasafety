/**
 * Business-logic tests for `push_callable.ts` — registering this device's
 * push token on the caller's own account, removing it, and a push failure
 * never stopping the in-app notification. Run against the Firestore
 * emulator (`npm run test:callables`); no real messages are sent.
 */

const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");

const PROJECT_ID = "jva-safety-rules-test";

let app;
let db;
let fns;
let notifications;

beforeAll(() => {
  process.env.GCLOUD_PROJECT = PROJECT_ID;
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
  }
  app = getApps()[0] ?? initializeApp({projectId: PROJECT_ID});
  db = getFirestore(app);
  fns = require("../lib/push_callable");
  notifications = require("../lib/notification_callable");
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

async function tokens(uid) {
  const snapshot = await db.collection(`users/${uid}/push_tokens`).get();
  return snapshot.docs.map((d) => d.data());
}

beforeEach(clearFirestore);

test("actionable safety notifications route to their workspaces", () => {
  expect(fns.pushRoute("dailyBriefing", "day_entry_hash"))
    .toBe("/briefings?dailyBriefing=day_entry_hash");
  expect(fns.pushRoute("safetyPlan", "plan-1")).toBe("/safety-plans");
  expect(fns.pushRoute("safetyPlan", "plan-1",
    "/safety-plans/version?org=org-1&plan=plan-1&version=v-1"))
    .toBe("/safety-plans/version?org=org-1&plan=plan-1&version=v-1");
  expect(fns.pushRoute("dailyBriefing", "../bad")).toBe("/briefings");
});

test("a device registers on the caller's own account, once", async () => {
  await fns.registerPushToken.run(
    call("fred", {token: "token-abc", platform: "web"})
  );
  await fns.registerPushToken.run(
    call("fred", {token: "token-abc", platform: "web"})
  );
  const saved = await tokens("fred");
  expect(saved).toHaveLength(1);
  expect(saved[0]).toMatchObject({token: "token-abc", platform: "web"});
});

test("a shared device belongs only to the person who signed in last",
  async () => {
    // Fred signed out without signal: his sign-out never reached the
    // server, so the device is still on his account…
    await fns.registerPushToken.run(call("fred", {token: "tablet-1"}));
    await fns.registerPushToken.run(call("fred", {token: "fred-phone"}));
    // …then Wanjiru signs in on the same device.
    await fns.registerPushToken.run(call("wanjiru", {token: "tablet-1"}));

    expect((await tokens("wanjiru")).map((t) => t.token)).toEqual([
      "tablet-1",
    ]);
    // Fred keeps his own phone, but no longer the shared device.
    expect((await tokens("fred")).map((t) => t.token)).toEqual([
      "fred-phone",
    ]);
  });

test("a token that stopped working is not saved: the app gets a new one",
  async () => {
    await fns.registerPushToken.run(call("fred", {token: "old"}));
    fns.setPushAdapterForTesting({isLive: async (t) => t !== "old"});
    try {
      expect(await fns.registerPushToken.run(call("fred", {token: "old"})))
        .toEqual({registered: false, renew: true});
      expect(await tokens("fred")).toHaveLength(0);
      expect(await fns.registerPushToken.run(call("fred", {token: "new"})))
        .toEqual({registered: true});
    } finally {
      fns.setPushAdapterForTesting(null);
    }
  });

test("a message the service refuses never removes the devices", async () => {
  await fns.registerPushToken.run(call("fred", {token: "phone"}));
  const refuse = (errorCode) => fns.setPushAdapterForTesting({
    send: async (all) => all.map(() => ({success: false, errorCode}))});
  const send = () => fns.sendPush({recipientUid: "fred", title: "T",
    message: "M"});
  try {
    refuse("messaging/invalid-argument");
    await send();
    expect(await tokens("fred")).toHaveLength(1);
    refuse("messaging/registration-token-not-registered");
    await send();
    expect(await tokens("fred")).toHaveLength(0);
  } finally {
    fns.setPushAdapterForTesting(null);
  }
});

test("a pop-up carries the start of a long message", () => {
  expect(fns.pushBody("Wear:\n• Helmet\n\nDo this:\n• Clip on"))
    .toBe("Wear:\n• Helmet\nDo this:\n• Clip on");
  const short = fns.pushBody("word ".repeat(2000));
  expect(short.length).toBeLessThanOrEqual(fns.MAX_PUSH_BODY + 1);
  expect(short.endsWith("word…")).toBe(true);
});

test("signing out removes the device", async () => {
  await fns.registerPushToken.run(call("fred", {token: "token-abc"}));
  await fns.unregisterPushToken.run(call("fred", {token: "token-abc"}));
  expect(await tokens("fred")).toEqual([]);
});

test("signed-out callers and empty tokens are refused", async () => {
  await expect(fns.registerPushToken.run(call(null, {token: "t"})))
    .rejects.toThrow(/sign in/);
  await expect(fns.registerPushToken.run(call("fred", {token: " "})))
    .rejects.toThrow(/token/);
});

test("no devices: nothing is pushed", async () => {
  expect(await fns.sendPush({
    recipientUid: "nobody", title: "t", message: "m",
  })).toBe(0);
});

test("a push that cannot be sent never stops the inbox notification",
  async () => {
    // PHASE 2: every recipient must be an active member of the organization.
    await db.doc("users/fred").set({uid: "fred", accountStatus: "active"});
    await db.doc("users/fred/memberships/org").set({organizationId: "org",
      role: "foreman", siteIds: [], status: "active"});
    await fns.registerPushToken.run(call("fred", {token: "not-a-real-token"}));
    const id = await notifications.createNotification({
      organizationId: "org",
      recipientUid: "fred",
      type: "incident",
      title: "INCIDENT reported",
      message: "Fell from a ladder",
      relatedEntityType: "incident",
      relatedEntityId: "i-1",
    });
    const saved = (await db.doc(`organizations/org/notifications/${id}`)
      .get()).data();
    expect(saved).toMatchObject({recipientUid: "fred", isRead: false});
  });
