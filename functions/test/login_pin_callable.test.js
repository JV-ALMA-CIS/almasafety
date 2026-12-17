/**
 * @jest-environment node
 *
 * 4-digit PIN sign-in: only on a device that person signed in to with
 * their password, with wrong tries counted and the PIN never stored.
 */
const {deleteApp, initializeApp} = require("firebase-admin/app");
const {getAuth} = require("firebase-admin/auth");
const {getFirestore} = require("firebase-admin/firestore");

const PROJECT_ID = "jva-safety-rules-test";
let app;
let db;
let pins;

beforeAll(() => {
  process.env.GCLOUD_PROJECT = PROJECT_ID;
  app = initializeApp({projectId: PROJECT_ID});
  db = getFirestore(app);
  pins = require("../lib/login_pin_callable");
});

afterAll(async () => {
  if (app) await deleteApp(app);
});

beforeEach(async () => {
  const collections = await db.listCollections();
  await Promise.all(collections.map((c) => db.recursiveDelete(c)));
  const {users} = await getAuth(app).listUsers();
  if (users.length) await getAuth(app).deleteUsers(users.map((u) => u.uid));
  await seedUser("wk-1");
});

async function seedUser(uid, accountStatus = "active") {
  await getAuth(app).createUser({uid, email: `${uid}@example.com`,
    password: "password-1"});
  await db.doc(`users/${uid}`).set({uid, name: uid, accountStatus});
}

function call(uid, data, {provider = "password", ageSeconds = 5} = {}) {
  return {
    auth: uid ? {uid, token: {
      auth_time: Math.floor(Date.now() / 1000) - ageSeconds,
      firebase: {sign_in_provider: provider},
    }} : undefined,
    data, rawRequest: {},
  };
}

async function setUp(uid = "wk-1", pin = "1987") {
  const device = await pins.setLoginPin.run(call(uid, {pin}));
  return {uid, ...device};
}

const signIn = (device, pin) =>
  pins.signInWithPin.run(call(null, {...device, pin}));

async function wrongTries(device, count) {
  for (let i = 0; i < count; i++) {
    await signIn(device, "5555").catch(() => null);
  }
}

describe("choosing a PIN", () => {
  test("stores no PIN and no device secret in readable form", async () => {
    const device = await setUp();
    const stored = (await db.doc("login_pins/wk-1").get()).data();
    const trusted = (await db.doc(
      `login_pins/wk-1/devices/${device.deviceId}`).get()).data();
    expect(JSON.stringify(stored)).not.toContain("1987");
    expect(JSON.stringify(trusted)).not.toContain(device.deviceSecret);
    const audit = await db.collection("audit_logs").get();
    expect(audit.docs.map((d) => d.data().action)).toEqual(["loginPin.set"]);
  });

  test.each(["0000", "7777", "1234", "4321", "7890", "0987"])(
    "refuses the obvious PIN %s", async (pin) => {
      await expect(setUp("wk-1", pin)).rejects
        .toMatchObject({code: "invalid-argument"});
    });

  test.each(["198", "19875", "19a7", 1987, null])(
    "refuses %p, which is not four digits", async (pin) => {
      await expect(setUp("wk-1", pin)).rejects
        .toMatchObject({code: "invalid-argument"});
    });

  test.each([
    ["an old sign-in", {ageSeconds: 3600}],
    ["a PIN sign-in", {provider: "custom"}],
  ])("%s is not enough: the password is needed", async (_, token) => {
    await expect(pins.setLoginPin.run(call("wk-1", {pin: "1987"}, token)))
      .rejects.toMatchObject({code: "failed-precondition"});
    await expect(pins.trustPinDevice.run(call("wk-1", {}, token)))
      .rejects.toMatchObject({code: "failed-precondition"});
  });

  test("needs a sign-in and a usable account", async () => {
    await expect(pins.setLoginPin.run(call(null, {pin: "1987"})))
      .rejects.toMatchObject({code: "unauthenticated"});
    await seedUser("gone", "suspended");
    await expect(setUp("gone")).rejects
      .toMatchObject({code: "permission-denied"});
  });

  test("someone waiting for approval may choose one at registration",
    async () => {
      await seedUser("new-1", "pending");
      const device = await setUp("new-1");
      expect((await signIn(device, "1987")).token).toBeTruthy();
    });
});

describe("signing in", () => {
  test("the right PIN on a trusted device gives a token for that person",
    async () => {
      const device = await setUp();
      const {token} = await signIn(device, "1987");
      const payload = JSON.parse(
        Buffer.from(token.split(".")[1], "base64url").toString());
      expect(payload.uid).toBe("wk-1");
    });

  test("a PIN without the trusted device never works", async () => {
    const device = await setUp();
    await seedUser("wk-2");
    const other = await setUp("wk-2", "1990");
    for (const bad of [
      {uid: "wk-1", deviceId: "guess", deviceSecret: "guess"},
      {...device, deviceSecret: "guess"},
      {...device, deviceSecret: undefined},
      {...other, uid: "wk-1"},
      {...device, uid: "nobody"},
      {...device, uid: "a/b"},
    ]) {
      await expect(signIn(bad, "1987")).rejects
        .toMatchObject({code: "failed-precondition"});
    }
    // And guessing from outside does not lock the person out.
    expect((await signIn(device, "1987")).token).toBeTruthy();
  });

  test("5 wrong PINs lock this device only; after the wait it works again",
    async () => {
      const device = await setUp();
      const second = {uid: "wk-1",
        ...await pins.trustPinDevice.run(call("wk-1", {}))};
      await wrongTries(device, 4);
      await expect(signIn(device, "5555")).rejects
        .toMatchObject({code: "resource-exhausted"});
      await expect(signIn(device, "1987")).rejects
        .toMatchObject({code: "resource-exhausted"});
      expect((await signIn(second, "1987")).token).toBeTruthy();

      await db.doc(`login_pins/wk-1/devices/${device.deviceId}`)
        .update({lockedUntil: new Date(Date.now() - 1000)});
      expect((await signIn(device, "1987")).token).toBeTruthy();
    });

  test("10 wrong PINs need the password again", async () => {
    const device = await setUp();
    await wrongTries(device, 5);
    await db.doc(`login_pins/wk-1/devices/${device.deviceId}`)
      .update({lockedUntil: null});
    await wrongTries(device, 5);
    await expect(signIn(device, "1987")).rejects
      .toMatchObject({code: "failed-precondition"});
    const again = {uid: "wk-1",
      ...await pins.trustPinDevice.run(call("wk-1", {}))};
    expect((await signIn(again, "1987")).token).toBeTruthy();
  });

  test("wrong PINs sent together are all counted", async () => {
    const device = await setUp();
    await Promise.all(Array.from({length: 4},
      () => signIn(device, "5555").catch(() => null)));
    const stored = (await db.doc(
      `login_pins/wk-1/devices/${device.deviceId}`).get()).data();
    expect(stored.failedAttempts).toBe(4);
  });

  test("a suspended or disabled person cannot sign in", async () => {
    const device = await setUp();
    await db.doc("users/wk-1").update({accountStatus: "suspended"});
    await expect(signIn(device, "1987")).rejects
      .toMatchObject({code: "failed-precondition"});
    await db.doc("users/wk-1").update({accountStatus: "active"});
    await getAuth(app).updateUser("wk-1", {disabled: true});
    await expect(signIn(device, "1987")).rejects
      .toMatchObject({code: "failed-precondition"});
  });

  test("a changed password ends PIN sign-in until the password is used",
    async () => {
      const device = await setUp();
      await new Promise((resolve) => setTimeout(resolve, 1100));
      await getAuth(app).revokeRefreshTokens("wk-1");
      await expect(signIn(device, "1987")).rejects
        .toMatchObject({code: "failed-precondition"});
    });

  test("a new PIN replaces the old one", async () => {
    const device = await setUp();
    await setUp("wk-1", "2001");
    await expect(signIn(device, "1987")).rejects
      .toMatchObject({code: "permission-denied"});
    expect((await signIn(device, "2001")).token).toBeTruthy();
  });
});

describe("another device", () => {
  test("someone without a PIN gets nothing stored", async () => {
    expect(await pins.trustPinDevice.run(call("wk-1", {})))
      .toEqual({hasPin: false});
    expect((await db.collection("login_pins").get()).size).toBe(0);
  });

  test("only the 10 newest devices stay trusted", async () => {
    const first = await setUp();
    for (let i = 0; i < 10; i++) {
      await pins.trustPinDevice.run(call("wk-1", {}));
    }
    const devices = await db.collection("login_pins/wk-1/devices").get();
    expect(devices.size).toBe(10);
    await expect(signIn(first, "1987")).rejects
      .toMatchObject({code: "failed-precondition"});
  });
});
