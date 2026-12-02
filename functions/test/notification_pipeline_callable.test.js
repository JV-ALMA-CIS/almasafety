/**
 * P2a — notification pipeline infrastructure (`notification_pipeline.ts`,
 * `push_callable.ts`). Events, per-recipient per-channel deliveries, the
 * rebuilt createNotification/sendPush, bounded push retries, the Q9
 * active-account rule, and open/click recording kept apart from read state
 * and from R4 learning evidence. Against the Firestore emulator with a
 * LOCAL push adapter — no message is ever sent to a real provider.
 */

// The concurrency tests (parallel publishes and sweeps) contend on the
// emulator; under a full-suite run they can exceed Jest's 5 s default
// without any wrong result (audited 2026-12-02: every captured failure was
// a timeout; 30 s runs were 3/3 green). A real hang still fails at 30 s.
jest.setTimeout(30000);

const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {getFirestore, Timestamp} = require("firebase-admin/firestore");

const PROJECT_ID = "jva-safety-rules-test";
const ORG = "org-alpha";

let app;
let db;
let push;
let pipeline;
let notifications;
let triggers;
let preStart;

/** A local push adapter: records every send, answers from [script]. */
function fakeAdapter(script) {
  const calls = [];
  let n = 0;
  return {
    calls,
    async send(tokens, content) {
      calls.push({tokens: [...tokens], content: {...content}});
      const answer = typeof script === "function" ? script(n++, tokens) :
        script;
      if (answer instanceof Error) throw answer;
      return tokens.map((t, i) => (Array.isArray(answer) ?
        answer[i] : answer));
    },
  };
}

const ok = (id = "msg-1") => ({success: true, messageId: id});
const fail = (code) => ({success: false, errorCode: code});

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
  triggers = require("../lib/notification_triggers");
  preStart = require("../lib/pre_start_check_callable");
});

afterAll(async () => {
  push.setPushAdapterForTesting(null);
  if (app) await deleteApp(app);
});

async function clearFirestore() {
  const collections = await db.listCollections();
  await Promise.all(collections.map((c) => db.recursiveDelete(c)));
}

async function seedMember(uid, role, siteIds = [], status = "active",
  accountStatus = "active") {
  await db.doc(`users/${uid}`).set({uid, name: uid, accountStatus,
    email: `${uid}@example.com`, phone: "+254700000000"});
  await db.doc(`users/${uid}/memberships/${ORG}`).set({
    organizationId: ORG, role, siteIds, status,
  });
}

async function addDevice(uid, token = `token-${uid}`) {
  await push.registerPushToken.run(call(uid, {token, platform: "android"}));
}

function call(uid, data) {
  return {auth: uid ? {uid, token: {}} : undefined, data, rawRequest: {}};
}

const eventsCol = () =>
  db.collection(`organizations/${ORG}/notification_events`);
const deliveriesCol = () =>
  db.collection(`organizations/${ORG}/notification_deliveries`);

async function eventFor(notificationId) {
  const id = pipeline.notificationEventId(ORG,
    pipeline.notificationDedupeKey(notificationId));
  return (await eventsCol().doc(id).get()).data();
}

async function deliveryFor(notificationId, channel = "push") {
  const id = pipeline.notificationEventId(ORG,
    pipeline.notificationDedupeKey(notificationId));
  return (await deliveriesCol().doc(`${id}_${channel}`).get()).data();
}

const base = (over = {}) => ({
  organizationId: ORG,
  recipientUid: "fred",
  type: "hazard",
  title: "Hazard reported at Italian Embassy",
  message: "Wanjiru: Loose scaffold board",
  relatedEntityType: "hazard",
  relatedEntityId: "h-1",
  ...over,
});

let adapter;

beforeEach(async () => {
  await clearFirestore();
  adapter = fakeAdapter(ok());
  push.setPushAdapterForTesting(adapter);
  await db.doc(`organizations/${ORG}/sites/site-1`).set({
    organizationId: ORG, name: "Italian Embassy",
  });
  await seedMember("eston", "siteManager");
  await seedMember("admin-1", "admin");
  await seedMember("fred", "foreman", ["site-1"]);
  await seedMember("wanjiru", "worker", ["site-1"]);
});

// ---------------------------------------------------------------------------
describe("1. events: creation and dedupe", () => {
  test("one event per notification, with type, source, dedupe key and " +
    "server time — and no contact details", async () => {
    const id = await notifications.createNotification(base());
    const events = await eventsCol().get();
    expect(events.size).toBe(1);
    const e = events.docs[0];
    expect(e.id).toBe(pipeline.notificationEventId(ORG, `notification:${id}`));
    expect(e.data()).toMatchObject({
      organizationId: ORG, type: "hazard", recipientUid: "fred",
      notificationId: id, dedupeKey: `notification:${id}`,
      source: {entityType: "hazard", entityId: "h-1"},
      channels: ["inApp", "push"], urgent: false,
    });
    expect(e.data().createdAt).toBeInstanceOf(Timestamp);
    const text = JSON.stringify(e.data());
    expect(text).not.toMatch(/@example\.com|\+2547|token-/);
  });

  test("a fixed id produces one event however often it is published",
    async () => {
      for (let i = 0; i < 3; i++) {
        await notifications.createNotification(base({id: "reminder-1-fred"}));
      }
      expect((await eventsCol().get()).size).toBe(1);
      expect((await deliveriesCol().get()).size).toBe(2);
    });

  test("the event id is deterministic from organisation and dedupe key",
    () => {
      const a = pipeline.notificationEventId(ORG, "notification:x");
      expect(pipeline.notificationEventId(ORG, "notification:x")).toBe(a);
      expect(pipeline.notificationEventId("org-beta", "notification:x"))
        .not.toBe(a);
      expect(pipeline.notificationEventId(ORG, "notification:y")).not.toBe(a);
    });

  test("invalid identifiers are refused before anything is written",
    async () => {
      await expect(notifications.createNotification(base({
        organizationId: "bad/path"}))).rejects.toThrow();
      await expect(notifications.createNotification(base({
        id: "a/b"}))).rejects.toThrow();
      expect((await db.collectionGroup("notifications").get()).size).toBe(0);
    });
});

// ---------------------------------------------------------------------------
describe("2–3. deliveries: per recipient, per channel, never duplicated",
  () => {
    test("concurrent publishes of one fixed id send ONE push and write one " +
      "notification", async () => {
      await addDevice("fred");
      await Promise.all(Array.from({length: 5}, () =>
        notifications.createNotification(base({id: "overdue-ca-1-fred"}))));
      expect((await db.collection(`organizations/${ORG}/notifications`)
        .get()).size).toBe(1);
      expect((await deliveriesCol().get()).size).toBe(2);
      expect(adapter.calls).toHaveLength(1);
    });

    test("a hazard creates one inApp and one push delivery per recipient, " +
      "with deterministic ids and no contact details", async () => {
      await triggers.hazardReported(ORG, "h-1", {
        siteId: "site-1", reportedByUid: "wanjiru", kind: "hazard",
        description: "Loose scaffold board",
      });
      const deliveries = (await deliveriesCol().get()).docs;
      const by = deliveries.map((d) =>
        `${d.data().recipientUid}:${d.data().channel}`).sort();
      expect(by).toEqual(["eston:inApp", "eston:push", "fred:inApp",
        "fred:push"]);
      for (const d of deliveries) {
        expect(d.id).toBe(`${d.data().eventId}_${d.data().channel}`);
        expect(JSON.stringify(d.data())).not.toMatch(
          /@example\.com|\+2547|token-|email|phone/);
      }
      const inApp = deliveries.find((d) => d.data().channel === "inApp");
      expect(inApp.data().status).toBe("stored");
    });
  });

// ---------------------------------------------------------------------------
describe("4–5. equivalence with the pre-P2a paths", () => {
  test("the inbox document has exactly the pre-P2a fields and values",
    async () => {
      const id = await notifications.createNotification(base());
      const n = (await db.doc(`organizations/${ORG}/notifications/${id}`)
        .get()).data();
      expect(Object.keys(n).sort()).toEqual([
        "createdAt", "isRead", "message", "organizationId", "readAt",
        "recipientUid", "relatedEntityId", "relatedEntityType", "title",
        "type",
      ]);
      expect(n).toMatchObject({isRead: false, readAt: null,
        relatedEntityType: "hazard", relatedEntityId: "h-1"});
    });

  test("optional relations default to null, as before", async () => {
    const id = await notifications.createNotification({
      organizationId: ORG, recipientUid: "fred", type: "system",
      title: "T", message: "M",
    });
    const n = (await db.doc(`organizations/${ORG}/notifications/${id}`)
      .get()).data();
    expect(n.relatedEntityType).toBeNull();
    expect(n.relatedEntityId).toBeNull();
  });

  test("the push carries the same content, urgency and route — plus the " +
    "notification id for open recording", async () => {
    await addDevice("fred");
    const id = await notifications.createNotification(base({
      type: "stopWork", relatedEntityType: "stopWork", urgent: true,
      title: "STOP WORK", message: "Work stopped"}));
    expect(adapter.calls).toHaveLength(1);
    expect(adapter.calls[0].tokens).toEqual(["token-fred"]);
    expect(adapter.calls[0].content).toMatchObject({
      recipientUid: "fred", title: "STOP WORK", message: "Work stopped",
      relatedEntityType: "stopWork", urgent: true, notificationId: id,
      organizationId: ORG,
    });
    expect((await eventFor(id)).urgent).toBe(true);
  });

  test("the FCM adapter sends the pre-P2a message (channel, icon, route, " +
    "urgency) with the two identifiers added", async () => {
    const messaging = require("firebase-admin/messaging");
    const original = messaging.getMessaging;
    let sent;
    messaging.getMessaging = () => ({
      sendEachForMulticast: async (m) => {
        sent = m;
        return {responses: m.tokens.map(() => ({success: true,
          messageId: "projects/x/messages/1"}))};
      },
    });
    try {
      const out = await push.fcmPushAdapter.send(["t-1"], {
        recipientUid: "fred", title: "T", message: "M",
        relatedEntityType: "hazard", urgent: true,
        notificationId: "n-1", organizationId: ORG,
      });
      expect(out).toEqual([{success: true,
        messageId: "projects/x/messages/1", errorCode: undefined}]);
    } finally {
      messaging.getMessaging = original;
    }
    expect(sent).toMatchObject({
      tokens: ["t-1"],
      notification: {title: "T", body: "M"},
      data: {route: "/hazards", urgent: "1", notificationId: "n-1",
        organizationId: ORG},
      webpush: {fcmOptions: {link: `https://${PROJECT_ID}.web.app/#/hazards`},
        notification: {icon: "/icons/Icon-192.png", badge: "/favicon.png",
          requireInteraction: true}},
      android: {priority: "high", notification: {channelId: "safety_alerts",
        icon: "ic_notification", color: "#0B4F6C"}},
    });
  });

  test("sendPush keeps its signature and returns the accepted count",
    async () => {
      expect(await push.sendPush({recipientUid: "fred", title: "T",
        message: "M"})).toBe(0);
      await addDevice("fred", "t-a");
      await addDevice("fred", "t-b");
      adapter = fakeAdapter([ok("a"), fail("messaging/internal-error")]);
      push.setPushAdapterForTesting(adapter);
      expect(await push.sendPush({recipientUid: "fred", title: "T",
        message: "M"})).toBe(1);
    });
});

// ---------------------------------------------------------------------------
describe("6. provider outcomes", () => {
  test("accepted → providerAccepted with the provider message ids (not " +
    "confirmed delivery)", async () => {
    await addDevice("fred");
    adapter = fakeAdapter(ok("projects/p/messages/42"));
    push.setPushAdapterForTesting(adapter);
    const id = await notifications.createNotification(base());
    const d = await deliveryFor(id);
    expect(d).toMatchObject({status: "providerAccepted", attempts: 1,
      acceptedCount: 1, providerMessageIds: ["projects/p/messages/42"],
      lastErrorCode: null, leaseId: null});
  });

  test("no device → noDevices; nothing sent, nothing retried", async () => {
    const id = await notifications.createNotification(base());
    expect((await deliveryFor(id)).status).toBe("noDevices");
    expect(adapter.calls).toHaveLength(0);
    expect((await pipeline.runNotificationRetrySweep(Date.now() + 1e9))
      .attempted).toBe(0);
  });

  test("transient → retrying, due after the first backoff", async () => {
    await addDevice("fred");
    adapter = fakeAdapter(fail("messaging/server-unavailable"));
    push.setPushAdapterForTesting(adapter);
    const before = Date.now();
    const id = await notifications.createNotification(base());
    const d = await deliveryFor(id);
    expect(d).toMatchObject({status: "retrying", attempts: 1,
      lastErrorCode: "messaging/server-unavailable"});
    const due = d.nextAttemptAt.toMillis();
    expect(due).toBeGreaterThanOrEqual(before + pipeline.PUSH_BACKOFF_MS[0]);
    expect(due).toBeLessThan(Date.now() + pipeline.PUSH_BACKOFF_MS[0] + 1000);
  });

  test("a whole-send exception is transient", async () => {
    await addDevice("fred");
    push.setPushAdapterForTesting(fakeAdapter(new Error("socket hang up")));
    const id = await notifications.createNotification(base());
    expect(await deliveryFor(id)).toMatchObject({status: "retrying",
      lastErrorCode: "send-exception"});
  });

  test("permanent → failed (terminal); a dead token is still removed",
    async () => {
      await addDevice("fred");
      push.setPushAdapterForTesting(
        fakeAdapter(fail("messaging/registration-token-not-registered")));
      const id = await notifications.createNotification(base());
      expect(await deliveryFor(id)).toMatchObject({status: "failed",
        lastErrorCode: "messaging/registration-token-not-registered"});
      expect((await db.collection("users/fred/push_tokens").get()).size)
        .toBe(0);
    });

  test("one accepted device is enough; failed devices do not cause retries",
    async () => {
      await addDevice("fred", "t-a");
      await addDevice("fred", "t-b");
      push.setPushAdapterForTesting(fakeAdapter([ok("m"),
        fail("messaging/server-unavailable")]));
      const id = await notifications.createNotification(base());
      expect(await deliveryFor(id)).toMatchObject({
        status: "providerAccepted", acceptedCount: 1});
    });

  test("the inbox notification is stored even when every push fails",
    async () => {
      await addDevice("fred");
      push.setPushAdapterForTesting(fakeAdapter(new Error("down")));
      const id = await notifications.createNotification(base());
      expect((await db.doc(`organizations/${ORG}/notifications/${id}`).get())
        .exists).toBe(true);
    });
});

// ---------------------------------------------------------------------------
describe("7–8. bounded retries", () => {
  async function failingDelivery() {
    await db.doc(`organizations/${ORG}`).set({name: "SYNTHETIC org"});
    await addDevice("fred");
    adapter = fakeAdapter(fail("messaging/internal-error"));
    push.setPushAdapterForTesting(adapter);
    return notifications.createNotification(base());
  }

  test("nothing is retried before it is due", async () => {
    const id = await failingDelivery();
    const d = await deliveryFor(id);
    const r = await pipeline.runNotificationRetrySweep(
      d.nextAttemptAt.toMillis() - 1);
    expect(r.attempted).toBe(0);
    expect(adapter.calls).toHaveLength(1);
  });

  test("backoff grows 1 min, 5 min, 30 min, 2 h, then dead-letters after " +
    "the attempt limit", async () => {
    const id = await failingDelivery();
    const gaps = [];
    for (let attempt = 2; attempt <= pipeline.PUSH_MAX_ATTEMPTS; attempt++) {
      const d = await deliveryFor(id);
      expect(d.status).toBe("retrying");
      const due = d.nextAttemptAt.toMillis();
      const r = await pipeline.runNotificationRetrySweep(due);
      expect(r.attempted).toBe(1);
      const after = await deliveryFor(id);
      expect(after.attempts).toBe(attempt);
      if (after.nextAttemptAt) gaps.push(after.nextAttemptAt.toMillis() - due);
    }
    expect(gaps).toEqual(pipeline.PUSH_BACKOFF_MS.slice(1));
    const last = await deliveryFor(id);
    expect(last).toMatchObject({status: "deadLettered",
      attempts: pipeline.PUSH_MAX_ATTEMPTS, lastOutcome: "retriesExhausted",
      lastErrorCode: "messaging/internal-error", nextAttemptAt: null});
    expect(adapter.calls).toHaveLength(pipeline.PUSH_MAX_ATTEMPTS);
    // Terminal: later sweeps never send again.
    expect((await pipeline.runNotificationRetrySweep(Date.now() + 1e10))
      .attempted).toBe(0);
    expect(adapter.calls).toHaveLength(pipeline.PUSH_MAX_ATTEMPTS);
  });

  test("a retry that succeeds ends providerAccepted", async () => {
    const id = await failingDelivery();
    adapter = fakeAdapter(ok("later"));
    push.setPushAdapterForTesting(adapter);
    const d = await deliveryFor(id);
    await pipeline.runNotificationRetrySweep(d.nextAttemptAt.toMillis());
    expect(await deliveryFor(id)).toMatchObject({status: "providerAccepted",
      attempts: 2, providerMessageIds: ["later"]});
  });

  test("concurrent sweeps make ONE attempt (claimed by lease)", async () => {
    const id = await failingDelivery();
    let release;
    const gate = new Promise((r) => (release = r));
    const slow = {calls: [], async send(tokens) {
      this.calls.push(tokens);
      await gate;
      return tokens.map(() => ok("once"));
    }};
    push.setPushAdapterForTesting(slow);
    const due = (await deliveryFor(id)).nextAttemptAt.toMillis();
    const sweeps = Promise.all([1, 2, 3].map(() =>
      pipeline.runNotificationRetrySweep(due)));
    await new Promise((r) => setTimeout(r, 300));
    release();
    const results = await sweeps;
    expect(results.reduce((s, r) => s + r.attempted, 0)).toBe(1);
    expect(slow.calls).toHaveLength(1);
    expect(await deliveryFor(id)).toMatchObject({status: "providerAccepted",
      attempts: 2});
  });

  test("a direct second attempt on a claimed delivery does nothing",
    async () => {
      const id = await failingDelivery();
      const eventId = pipeline.notificationEventId(ORG, `notification:${id}`);
      const due = (await deliveryFor(id)).nextAttemptAt.toMillis();
      // Simulate a worker that claimed the attempt and is still sending.
      await deliveriesCol().doc(`${eventId}_push`).update({
        status: "attempted", leaseId: "other-worker",
        leaseUntil: Timestamp.fromMillis(due + pipeline.PUSH_LEASE_MS),
      });
      expect(await pipeline.attemptPushDelivery(ORG, eventId, due))
        .toBeNull();
      expect(adapter.calls).toHaveLength(1);
      // Once the lease expires (the worker died) the sweep takes it over.
      const r = await pipeline.runNotificationRetrySweep(
        due + pipeline.PUSH_LEASE_MS);
      expect(r.attempted).toBe(1);
      expect((await deliveryFor(id)).attempts).toBe(2);
    });

  test("a pending delivery whose first attempt never ran is picked up",
    async () => {
      await db.doc(`organizations/${ORG}`).set({name: "SYNTHETIC org"});
      await addDevice("fred");
      const id = await notifications.createNotification(base());
      const eventId = pipeline.notificationEventId(ORG, `notification:${id}`);
      await deliveriesCol().doc(`${eventId}_push`).update({
        status: "pending", attempts: 0, nextAttemptAt: Timestamp.now()});
      const r = await pipeline.runNotificationRetrySweep(Date.now() + 1000);
      expect(r.attempted).toBe(1);
      expect((await deliveryFor(id)).status).toBe("providerAccepted");
    });

  test("transient codes are explicit; unknown codes are permanent", () => {
    const c = (codes) => pipeline.classifyPushAttempt({noDevices: false,
      accepted: 0, messageIds: [], errorCodes: codes, sendError: null}).kind;
    expect(c(["messaging/internal-error"])).toBe("transient");
    expect(c(["messaging/invalid-argument"])).toBe("permanent");
    expect(c(["something-new"])).toBe("permanent");
    expect(c(["messaging/invalid-argument", "messaging/server-unavailable"]))
      .toBe("transient");
  });
});

// ---------------------------------------------------------------------------
describe("9. fixed-id once-only semantics", () => {
  test("a fixed id that already exists sends nothing again, even after " +
    "the first push failed", async () => {
    await addDevice("fred");
    push.setPushAdapterForTesting(fakeAdapter(new Error("down")));
    await notifications.createNotification(base({id: "due-ca-1-fred"}));
    adapter = fakeAdapter(ok());
    push.setPushAdapterForTesting(adapter);
    await notifications.createNotification(base({id: "due-ca-1-fred"}));
    expect(adapter.calls).toHaveLength(0);
  });

  test("a legacy (pre-P2a) notification with that id blocks the event too",
    async () => {
      await db.doc(`organizations/${ORG}/notifications/legacy-1`).set({
        organizationId: ORG, recipientUid: "fred", type: "system",
        title: "Old", message: "Old", isRead: false, readAt: null,
      });
      expect(await notifications.createNotification(base({id: "legacy-1"})))
        .toBe("legacy-1");
      expect((await eventsCol().get()).size).toBe(0);
      expect((await db.doc(`organizations/${ORG}/notifications/legacy-1`)
        .get()).data().title).toBe("Old");
    });
});

// ---------------------------------------------------------------------------
describe("10–12. recipients: active membership AND active account (Q9)", () => {
  beforeEach(async () => {
    // Stale ACTIVE memberships on accounts that are no longer active.
    await seedMember("sm-suspended", "siteManager", [], "active",
      "suspended");
    await seedMember("sm-rejected", "siteManager", [], "active", "rejected");
    await seedMember("sm-pending", "siteManager", [], "active", "pending");
    await seedMember("fm-suspended", "foreman", ["site-1"], "active",
      "suspended");
    await seedMember("wk-rejected", "worker", ["site-1"], "active",
      "rejected");
    // A membership with no user profile at all.
    await db.doc("users/ghost/memberships/" + ORG).set({
      organizationId: ORG, role: "siteManager", siteIds: [],
      status: "active"});
    // An active account whose membership is suspended.
    await seedMember("sm-member-suspended", "siteManager", [], "suspended");
  });

  test("managersOf, foremen and site members exclude inactive accounts",
    async () => {
      expect((await triggers.managersOf(ORG)).sort()).toEqual(["eston"]);
      expect((await preStart.siteManagersOf(ORG)).sort()).toEqual(["eston"]);
      expect(await preStart.foremenAtSite(ORG, "site-1")).toEqual(["fred"]);
    });

  test("a safety alert reaches only active accounts — never the Admin",
    async () => {
      await triggers.safetyAlertCreated(ORG, "a-1", {
        siteId: "site-1", createdBy: "nobody", title: "Wind",
        message: "High wind", severity: "high",
      });
      const recipients = (await db.collection(
        `organizations/${ORG}/notifications`).get()).docs
        .map((d) => d.data().recipientUid).sort();
      expect(recipients).toEqual(["eston", "fred", "wanjiru"]);
      const evRecipients = (await eventsCol().get()).docs
        .map((d) => d.data().recipientUid).sort();
      expect(evRecipients).toEqual(recipients);
    });

  test("hazards and inspections skip inactive accounts and the Admin",
    async () => {
      await triggers.hazardReported(ORG, "h-1", {
        siteId: "site-1", reportedByUid: "wanjiru", kind: "hazard",
        description: "Loose board",
      });
      await triggers.inspectionChanged(ORG, "in-1", {status: "draft"}, {
        status: "submitted", inspectorUid: "fred", siteId: "site-1",
        type: "dailySiteInspection",
      });
      const recipients = new Set((await db.collection(
        `organizations/${ORG}/notifications`).get()).docs
        .map((d) => d.data().recipientUid));
      for (const uid of ["sm-suspended", "sm-rejected", "sm-pending",
        "fm-suspended", "wk-rejected", "ghost", "sm-member-suspended",
        "admin-1"]) {
        expect(recipients.has(uid)).toBe(false);
      }
      expect(recipients.has("eston")).toBe(true);
    });
});

// ---------------------------------------------------------------------------
describe("15–17. open / click recording", () => {
  async function published() {
    return notifications.createNotification(base());
  }
  const interact = (uid, data) =>
    pipeline.recordNotificationInteraction.run(call(uid, data));

  test("opened and clicked are recorded once each, server-side, with the " +
    "device time preserved", async () => {
    const id = await published();
    const captured = "2026-11-30T05:01:02.000Z";
    const r = await interact("fred", {organizationId: ORG, notificationId: id,
      kinds: ["opened", "clicked"], source: "push", capturedAt: captured});
    expect(r).toEqual({recorded: true, kinds: ["opened", "clicked"]});
    const e = await eventFor(id);
    expect(e.interactions.opened.capturedAt.toDate().toISOString())
      .toBe(captured);
    expect(e.interactions.opened.at).toBeInstanceOf(Timestamp);
    expect(e.interactions.clicked.source).toBe("push");
  });

  test("an offline replay or retry is idempotent: the first record wins",
    async () => {
      const id = await published();
      await interact("fred", {organizationId: ORG, notificationId: id,
        kinds: ["opened"], capturedAt: "2026-11-30T05:00:00.000Z"});
      const first = (await eventFor(id)).interactions.opened;
      const again = await interact("fred", {organizationId: ORG,
        notificationId: id, kinds: ["opened"],
        capturedAt: "2026-11-30T09:00:00.000Z"});
      expect(again).toEqual({recorded: false, alreadyRecorded: true});
      expect((await eventFor(id)).interactions.opened).toEqual(first);
      // A later click adds the click only.
      const click = await interact("fred", {organizationId: ORG,
        notificationId: id, kinds: ["opened", "clicked"]});
      expect(click).toEqual({recorded: true, kinds: ["clicked"]});
      expect((await eventFor(id)).interactions.opened).toEqual(first);
    });

  test("only the recipient may record; others are refused", async () => {
    const id = await published();
    for (const uid of ["eston", "admin-1", "wanjiru"]) {
      await expect(interact(uid, {organizationId: ORG, notificationId: id,
        kinds: ["opened"]})).rejects.toMatchObject({code: "permission-denied"});
    }
    await expect(interact(null, {organizationId: ORG, notificationId: id,
      kinds: ["opened"]})).rejects.toMatchObject({code: "permission-denied"});
    expect((await eventFor(id)).interactions).toBeUndefined();
  });

  test("validates kinds, source and device time", async () => {
    const id = await published();
    const bad = [
      {kinds: []}, {kinds: ["read"]}, {kinds: ["opened", "opened"]},
      {kinds: "opened"}, {kinds: ["opened"], source: "email"},
      {kinds: ["opened"], capturedAt: "not a date"},
      {kinds: ["opened"], capturedAt: "2099-01-01T00:00:00Z"},
    ];
    for (const extra of bad) {
      await expect(interact("fred", {organizationId: ORG,
        notificationId: id, ...extra}))
        .rejects.toMatchObject({code: "invalid-argument"});
    }
  });

  test("a pre-P2a notification without an event records nothing, " +
    "without error", async () => {
    await db.doc(`organizations/${ORG}/notifications/old-1`).set({
      organizationId: ORG, recipientUid: "fred", type: "system",
      title: "Old", message: "Old", isRead: false, readAt: null});
    expect(await interact("fred", {organizationId: ORG,
      notificationId: "old-1", kinds: ["opened"]}))
      .toEqual({recorded: false, reason: "noEvent"});
  });

  test("an open or click never changes read state", async () => {
    const id = await published();
    await interact("fred", {organizationId: ORG, notificationId: id,
      kinds: ["opened", "clicked"]});
    const n = (await db.doc(`organizations/${ORG}/notifications/${id}`)
      .get()).data();
    expect(n.isRead).toBe(false);
    expect(n.readAt).toBeNull();
    // ...and marking read never records an open.
    await notifications.markNotificationRead.run(call("fred", {
      organizationId: ORG, notificationId: id}));
    const id2 = await notifications.createNotification(base({id: "n-2"}));
    await notifications.markNotificationRead.run(call("fred", {
      organizationId: ORG, notificationId: id2}));
    expect((await eventFor(id2)).interactions).toBeUndefined();
  });

  test("an open or click is never learning evidence: no playback, " +
    "completion, acknowledgement, briefing or satisfaction change",
  async () => {
    const O = `organizations/${ORG}`;
    const evidence = {
      [`${O}/video_playback/p-1`]: {workerUid: "fred", completed: false,
        watchedSeconds: 3},
      [`${O}/learning_acknowledgements/a-1`]: {workerUid: "wanjiru",
        videoVersionId: "v-1"},
      [`${O}/briefing_requirements/b-1`]: {workerUid: "fred",
        satisfied: false},
      [`${O}/briefing_satisfaction/s-1`]: {workerUid: "fred",
        satisfied: false},
      [`${O}/alternative_briefings/ab-1`]: {status: "open"},
      [`${O}/worker_learning_records/w-1`]: {workerUid: "fred",
        acknowledged: false},
    };
    for (const [path, data] of Object.entries(evidence)) {
      await db.doc(path).set(data);
    }
    const id = await notifications.createNotification(base({
      type: "safetyLearning", relatedEntityType: "safetyLearning",
      relatedEntityId: "v-1"}));
    const snapshot = async () => {
      const out = {};
      const walk = async (cols) => {
        for (const c of cols) {
          if (c.id === "notification_events") continue;
          for (const d of (await c.get()).docs) {
            out[d.ref.path] = JSON.stringify(d.data());
            await walk(await d.ref.listCollections());
          }
        }
      };
      await walk(await db.listCollections());
      return out;
    };
    const before = await snapshot();
    await pipeline.recordNotificationInteraction.run(call("fred", {
      organizationId: ORG, notificationId: id, kinds: ["opened", "clicked"],
      source: "inbox"}));
    // Nothing outside the server-only event changed or appeared.
    expect(await snapshot()).toEqual(before);
    for (const [path, data] of Object.entries(evidence)) {
      expect((await db.doc(path).get()).data()).toEqual(data);
    }
  });
});

// ---------------------------------------------------------------------------
describe("18–19. existing paths through the pipeline", () => {
  test("daily reminders: once a day, one event per reminder", async () => {
    const now = new Date("2026-10-15T03:00:00Z");
    await db.doc(`organizations/${ORG}/corrective_actions/ca-1`).set({
      title: "Fit guardrail", assignedTo: "fred", status: "open",
      dueDate: Timestamp.fromDate(new Date(now.getTime() - 2 * 86400000)),
    });
    await triggers.remindOrganization(ORG, now);
    await triggers.remindOrganization(ORG, now);
    const events = (await eventsCol().get()).docs.map((d) => d.data());
    expect(events).toHaveLength(1);
    expect(events[0]).toMatchObject({type: "correctiveAction",
      recipientUid: "fred"});
    expect(events[0].dedupeKey).toMatch(/^notification:/);
  });

  test("corrective-action assignment notifies the assignee through the " +
    "pipeline (direct recipient unchanged)", async () => {
    await triggers.correctiveActionChanged(ORG, "ca-1", undefined, {
      title: "Fit guardrail", assignedTo: "fred", assignedBy: "eston",
      assignedToName: "Fred", assignedByName: "Eston", status: "open",
    });
    const events = (await eventsCol().get()).docs.map((d) => d.data());
    expect(events.map((e) => e.recipientUid)).toEqual(["fred"]);
    expect(events[0].source).toEqual({entityType: "correctiveAction",
      entityId: "ca-1"});
  });

  test("the email and SMS adapters are inactive stubs; no delivery is " +
    "ever created for them", async () => {
    expect(pipeline.CHANNEL_ADAPTERS.email.active).toBe(false);
    expect(pipeline.CHANNEL_ADAPTERS.sms.active).toBe(false);
    await expect(pipeline.sendViaInactiveChannel("email")).rejects.toThrow();
    await notifications.createNotification(base());
    const channels = (await deliveriesCol().get()).docs
      .map((d) => d.data().channel).sort();
    expect(channels).toEqual(["inApp", "push"]);
  });
});

// ===========================================================================
// P2a acceptance corrections
// ===========================================================================

describe("H1. Q9 for directly named recipients (corrective actions)", () => {
  // Each candidate is named DIRECTLY by a record (never via a helper).
  const variants = {
    "active member, active account": {receives: true, setup: (uid) =>
      seedMember(uid, "foreman", ["site-1"])},
    "suspended account, active membership": {setup: (uid) =>
      seedMember(uid, "foreman", ["site-1"], "active", "suspended")},
    "rejected account, active membership": {setup: (uid) =>
      seedMember(uid, "foreman", ["site-1"], "active", "rejected")},
    "pending account, active membership": {setup: (uid) =>
      seedMember(uid, "foreman", ["site-1"], "active", "pending")},
    "missing user profile": {setup: (uid) =>
      db.doc(`users/${uid}/memberships/${ORG}`).set({organizationId: ORG,
        role: "foreman", siteIds: ["site-1"], status: "active"})},
    "missing membership": {setup: (uid) =>
      db.doc(`users/${uid}`).set({uid, accountStatus: "active"})},
    "inactive membership": {setup: (uid) =>
      seedMember(uid, "foreman", ["site-1"], "suspended")},
    "admin membership": {setup: (uid) => seedMember(uid, "admin")},
    "Admin profile (platformRole admin)": {setup: async (uid) => {
      await seedMember(uid, "siteManager");
      await db.doc(`users/${uid}`).update({platformRole: "admin"});
    }},
  };

  const inboxOf = async (uid) => (await db.collection(
    `organizations/${ORG}/notifications`)
    .where("recipientUid", "==", uid).get()).docs.map((d) => d.data());

  const transitions = {
    "created → assignee": (uid) => triggers.correctiveActionChanged(
      ORG, "ca-1", undefined, {title: "Fit guardrail", assignedTo: uid,
        assignedBy: "eston", status: "open"}),
    "submitted → assigner": (uid) => triggers.correctiveActionChanged(
      ORG, "ca-1", {status: "inProgress"}, {title: "Fit guardrail",
        assignedTo: "fred", assignedBy: uid, status: "submittedForReview"}),
    "approved → assignee": (uid) => triggers.correctiveActionChanged(
      ORG, "ca-1", {status: "submittedForReview"}, {title: "Fit guardrail",
        assignedTo: uid, assignedBy: "eston", completedBy: "eston",
        status: "completed"}),
    "sent back → assignee": (uid) => triggers.correctiveActionChanged(
      ORG, "ca-1", {status: "submittedForReview"}, {title: "Fit guardrail",
        assignedTo: uid, assignedBy: "eston", status: "open"}),
    "daily overdue reminder → assignee": async (uid) => {
      const now = new Date("2026-10-15T03:00:00Z");
      await db.doc(`organizations/${ORG}/corrective_actions/ca-r`).set({
        title: "Fit guardrail", assignedTo: uid, status: "open",
        dueDate: Timestamp.fromDate(new Date(now.getTime() - 2 * 86400000)),
      });
      return triggers.remindOrganization(ORG, now);
    },
  };

  for (const [transition, run] of Object.entries(transitions)) {
    for (const [variant, {receives, setup}] of Object.entries(variants)) {
      test(`${transition}: ${variant} ${receives ? "IS" : "is NOT"} ` +
        "notified", async () => {
        await setup("cand");
        await run("cand");
        const got = await inboxOf("cand");
        expect(got).toHaveLength(receives ? 1 : 0);
        if (!receives) {
          // No event and no delivery either.
          const events = (await eventsCol().get()).docs
            .filter((d) => d.data().recipientUid === "cand");
          expect(events).toHaveLength(0);
        }
      });
    }
  }

  test("a legacy record whose assignedBy is the Admin never notifies the " +
    "Admin", async () => {
    // admin-1 holds a legacy `admin` membership (seeded above).
    await triggers.correctiveActionChanged(ORG, "ca-legacy",
      {status: "inProgress"}, {title: "Old action", assignedTo: "fred",
        assignedBy: "admin-1", status: "submittedForReview"});
    expect(await inboxOf("admin-1")).toHaveLength(0);
    // A system Admin profile with no membership at all — likewise.
    await db.doc("users/sys-admin").set({uid: "sys-admin",
      accountStatus: "active", platformRole: "admin"});
    await triggers.correctiveActionChanged(ORG, "ca-legacy-2",
      {status: "inProgress"}, {title: "Old action", assignedTo: "fred",
        assignedBy: "sys-admin", status: "submittedForReview"});
    expect(await inboxOf("sys-admin")).toHaveLength(0);
  });

  test("eligible recipients get exactly the same notification as before",
    async () => {
      await triggers.correctiveActionChanged(ORG, "ca-1", undefined, {
        title: "Fit guardrail", assignedTo: "fred", assignedBy: "eston",
        assignedByName: "Eston", status: "open"});
      const [n] = await inboxOf("fred");
      expect(n).toMatchObject({type: "correctiveAction",
        title: "New corrective action for you",
        message: "Eston: Fit guardrail.",
        relatedEntityType: "correctiveAction", relatedEntityId: "ca-1"});
    });

  test("the helper narrows only, keeps order and drops junk", async () => {
    await seedMember("sm-b", "siteManager");
    expect(await pipeline.eligibleRecipients(ORG,
      ["fred", "eston", "fred", "", null, 7, "bad/uid", "nobody", "sm-b"]))
      .toEqual(["fred", "eston", "sm-b"]);
    expect(await pipeline.eligibleRecipients("org-beta", ["fred"]))
      .toEqual([]);
  });

  test("the shared helpers also leave out a system Admin profile",
    async () => {
      await seedMember("sm-admin", "siteManager");
      await db.doc("users/sm-admin").update({platformRole: "admin"});
      expect(await triggers.managersOf(ORG)).toEqual(["eston"]);
      expect(await preStart.siteManagersOf(ORG)).toEqual(["eston"]);
    });
});

// ---------------------------------------------------------------------------
describe("M1. aggregate device counts of the latest attempt", () => {
  async function devices(n) {
    for (let i = 0; i < n; i++) await addDevice("fred", `t-${i}`);
  }
  const use = (script) => {
    adapter = fakeAdapter(script);
    push.setPushAdapterForTesting(adapter);
  };

  test("counts are null until an attempt records them; no device → 0 / 0",
    async () => {
      await devices(1);
      let during;
      push.setPushAdapterForTesting({async send(tokens, content) {
        const eventId = pipeline.notificationEventId(ORG,
          `notification:${content.notificationId}`);
        during = (await deliveriesCol().doc(`${eventId}_push`).get()).data();
        return tokens.map(() => ok());
      }});
      await notifications.createNotification(base());
      expect(during).toMatchObject({status: "attempted", deviceCount: null,
        failedCount: null});
      const id = await notifications.createNotification(base({
        recipientUid: "eston"}));
      expect(await deliveryFor(id)).toMatchObject({status: "noDevices",
        deviceCount: 0, failedCount: 0, acceptedCount: 0});
    });

  test("one device accepted → 1 / 0", async () => {
    await devices(1);
    const id = await notifications.createNotification(base());
    expect(await deliveryFor(id)).toMatchObject({status: "providerAccepted",
      deviceCount: 1, failedCount: 0, acceptedCount: 1});
  });

  test("all devices accepted → 3 / 0", async () => {
    await devices(3);
    use([ok("a"), ok("b"), ok("c")]);
    const id = await notifications.createNotification(base());
    expect(await deliveryFor(id)).toMatchObject({status: "providerAccepted",
      deviceCount: 3, failedCount: 0, acceptedCount: 3,
      providerMessageIds: ["a", "b", "c"]});
  });

  test("all devices fail → counts all failed; permanent stays failed",
    async () => {
      await devices(2);
      use(fail("messaging/invalid-argument"));
      const id = await notifications.createNotification(base());
      expect(await deliveryFor(id)).toMatchObject({status: "failed",
        deviceCount: 2, failedCount: 2, acceptedCount: 0});
    });

  test("partial success stays providerAccepted, with the failed devices " +
    "counted and NOT retried", async () => {
    await devices(3);
    use([ok("a"), fail("messaging/server-unavailable"), ok("c")]);
    const id = await notifications.createNotification(base());
    expect(await deliveryFor(id)).toMatchObject({status: "providerAccepted",
      deviceCount: 3, failedCount: 1, acceptedCount: 2,
      providerMessageIds: ["a", "c"], nextAttemptAt: null});
    expect((await pipeline.runNotificationRetrySweep(Date.now() + 1e10))
      .attempted).toBe(0);
  });

  test("a retry after an all-failed attempt overwrites the counts",
    async () => {
      await db.doc(`organizations/${ORG}`).set({name: "SYNTHETIC"});
      await devices(2);
      use(fail("messaging/server-unavailable"));
      const id = await notifications.createNotification(base());
      const first = await deliveryFor(id);
      expect(first).toMatchObject({status: "retrying", deviceCount: 2,
        failedCount: 2, acceptedCount: 0});
      use([ok("late"), fail("messaging/server-unavailable")]);
      await pipeline.runNotificationRetrySweep(
        first.nextAttemptAt.toMillis());
      expect(await deliveryFor(id)).toMatchObject({
        status: "providerAccepted", attempts: 2, deviceCount: 2,
        failedCount: 1, acceptedCount: 1, providerMessageIds: ["late"]});
    });

  test("a whole-send failure counts every device as failed", async () => {
    await devices(2);
    use(new Error("socket hang up"));
    const id = await notifications.createNotification(base());
    expect(await deliveryFor(id)).toMatchObject({status: "retrying",
      deviceCount: 2, failedCount: 2, acceptedCount: 0});
  });
});

// ---------------------------------------------------------------------------
describe("M3. fair, bounded retry sweep", () => {
  const T0 = Date.parse("2026-11-30T00:00:00Z");

  /**
   * Seeds due push deliveries directly (no event/notification: an attempt
   * on one records `failed` / content-missing — enough to see ORDER).
   */
  async function seedDue(org, items) {
    let batch = db.batch();
    let n = 0;
    for (const it of items) {
      const ref = db.doc(
        `organizations/${org}/notification_deliveries/${it.id}_push`);
      batch.set(ref, {
        organizationId: org, eventId: it.id, notificationId: it.id,
        recipientUid: "fred", channel: "push",
        status: it.status ?? "retrying", attempts: 1,
        nextAttemptAt: it.status === "attempted" ? null :
          Timestamp.fromMillis(it.dueMs),
        leaseUntil: it.status === "attempted" ?
          Timestamp.fromMillis(it.dueMs) : null,
        leaseId: it.status === "attempted" ? "dead-worker" : null,
      });
      if (++n % 400 === 0) {
        await batch.commit();
        batch = db.batch();
      }
    }
    await batch.commit();
  }
  const statusOf = async (org, id) => (await db.doc(
    `organizations/${org}/notification_deliveries/${id}_push`).get()).data();

  test("more than 100 due: the 100 OLDEST are attempted, oldest first, " +
    "not by document id", async () => {
    // Ids in REVERSE of due order, so id order would pick the newest.
    const items = Array.from({length: 105}, (_, i) => ({
      id: `d${String(200 - i).padStart(3, "0")}`, dueMs: T0 + i * 1000,
    }));
    await seedDue(ORG, items);
    const r = await pipeline.runNotificationRetrySweep(T0 + 1e9);
    expect(r.attempted).toBe(100);
    expect(r.order).toEqual(items.slice(0, 100)
      .map((it) => `${ORG}/${it.id}_push`));
    for (const it of items.slice(100)) {
      expect(await statusOf(ORG, it.id)).toMatchObject({
        status: "retrying", attempts: 1, leaseId: null});
    }
  }, 120000);

  test("equal due times are ordered by delivery id, deterministically",
    async () => {
      await seedDue(ORG, ["c", "a", "b"].map((id) => ({id, dueMs: T0})));
      const one = await pipeline.dueDeliveriesOf(ORG, T0);
      const two = await pipeline.dueDeliveriesOf(ORG, T0);
      expect(one.map((d) => d.deliveryId))
        .toEqual(["a_push", "b_push", "c_push"]);
      expect(two).toEqual(one);
    });

  test("expired leases are included by their lease expiry, in order",
    async () => {
      await seedDue(ORG, [
        {id: "late", dueMs: T0 + 5000},
        {id: "stuck", dueMs: T0 + 1000, status: "attempted"},
        {id: "live", dueMs: T0 + 1e9, status: "attempted"},
      ]);
      const due = await pipeline.dueDeliveriesOf(ORG, T0 + 10000);
      expect(due.map((d) => d.deliveryId)).toEqual(["stuck_push",
        "late_push"]);
      const r = await pipeline.runNotificationRetrySweep(T0 + 10000);
      expect(r.attempted).toBe(2);
      expect((await statusOf(ORG, "stuck")).attempts).toBe(2);
      // A live lease is never taken over.
      expect(await statusOf(ORG, "live")).toMatchObject({
        status: "attempted", attempts: 1, leaseId: "dead-worker"});
    });

  test("a large backlog in one organisation cannot starve another",
    async () => {
      await seedDue("org-big", Array.from({length: 40}, (_, i) =>
        ({id: `b${String(i).padStart(2, "0")}`, dueMs: T0 + i})));
      await seedDue("org-small", [
        {id: "s1", dueMs: T0 + 5000}, {id: "s2", dueMs: T0 + 6000},
      ]);
      const r = await pipeline.runNotificationRetrySweep(T0 + 1e9,
        {runLimit: 6});
      expect(r.order).toEqual([
        "org-big/b00_push", "org-small/s1_push",
        "org-big/b01_push", "org-small/s2_push",
        "org-big/b02_push", "org-big/b03_push",
      ]);
    });

  test("successive runs work through a backlog oldest first", async () => {
    const items = Array.from({length: 12}, (_, i) =>
      ({id: `q${String(i).padStart(2, "0")}`, dueMs: T0 + i}));
    await seedDue(ORG, items);
    const seen = [];
    for (let run = 0; run < 3; run++) {
      const r = await pipeline.runNotificationRetrySweep(T0 + 1e9,
        {perOrgLimit: 4});
      seen.push(...r.order);
    }
    expect(seen).toEqual(items.map((it) => `${ORG}/${it.id}_push`));
  });

  test("the time budget stops the run cleanly; the rest is untouched",
    async () => {
      const items = Array.from({length: 8}, (_, i) =>
        ({id: `t${i}`, dueMs: T0 + i}));
      await seedDue(ORG, items);
      let tick = 0;
      const r = await pipeline.runNotificationRetrySweep(T0 + 1e9,
        {timeBudgetMs: 3500, clock: () => (tick++) * 1000});
      expect(r.stoppedByBudget).toBe(true);
      expect(r.attempted).toBe(3);
      for (const it of items.slice(3)) {
        expect(await statusOf(ORG, it.id)).toMatchObject({
          status: "retrying", attempts: 1, leaseId: null, leaseUntil: null});
      }
      // The next run continues with the oldest remaining.
      const next = await pipeline.runNotificationRetrySweep(T0 + 1e9);
      expect(next.order[0]).toBe(`${ORG}/t3_push`);
    });

  test("concurrent sweeps over many deliveries attempt each exactly once",
    async () => {
      await seedDue(ORG, Array.from({length: 15}, (_, i) =>
        ({id: `c${String(i).padStart(2, "0")}`, dueMs: T0 + i})));
      const runs = await Promise.all([1, 2, 3].map(() =>
        pipeline.runNotificationRetrySweep(T0 + 1e9)));
      expect(runs.reduce((s, r) => s + r.attempted, 0)).toBe(15);
      const all = (await deliveriesCol().get()).docs.map((d) => d.data());
      expect(all.every((d) => d.attempts === 2)).toBe(true);
    });

  test("a stale worker whose lease was taken over cannot overwrite the " +
    "newer attempt", async () => {
    await db.doc(`organizations/${ORG}`).set({name: "SYNTHETIC"});
    await addDevice("fred");
    use(fail("messaging/internal-error"));
    const id = await notifications.createNotification(base());
    const eventId = pipeline.notificationEventId(ORG, `notification:${id}`);
    const ref = deliveriesCol().doc(`${eventId}_push`);
    const due = (await deliveryFor(id)).nextAttemptAt.toMillis();
    // While the old worker is sending, its lease expires and a newer
    // worker claims the delivery.
    push.setPushAdapterForTesting({async send(tokens) {
      await ref.update({leaseId: "newer-worker", attempts: 3,
        leaseUntil: Timestamp.fromMillis(due + 10 * 60 * 1000)});
      return tokens.map(() => ok("old-worker-message"));
    }});
    expect(await pipeline.attemptPushDelivery(ORG, eventId, due)).toBeNull();
    expect((await ref.get()).data()).toMatchObject({status: "attempted",
      leaseId: "newer-worker", attempts: 3, providerMessageIds: []});
  });

  test("interleaving is pure and deterministic", () => {
    const q = (org, n, start) => Array.from({length: n}, (_, i) =>
      ({organizationId: org, eventId: `${org}${i}`,
        deliveryId: `${org}${i}_push`, dueMs: start + i}));
    const plan = pipeline.interleaveDue(
      [q("b", 3, 10), q("a", 2, 10), q("c", 1, 0)], 2, 10);
    expect(plan.map((d) => d.deliveryId)).toEqual([
      "c0_push", "a0_push", "b0_push", "a1_push", "b1_push",
    ]);
    expect(pipeline.interleaveDue(
      [q("b", 3, 10), q("a", 2, 10), q("c", 1, 0)], 2, 10)).toEqual(plan);
  });

  const use = (script) => {
    adapter = fakeAdapter(script);
    push.setPushAdapterForTesting(adapter);
  };
});
