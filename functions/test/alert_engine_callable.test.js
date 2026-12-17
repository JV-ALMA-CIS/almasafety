/**
 * UPGRADE PHASE 2 — the alert engine (`alert_model.ts`, `alert_engine.ts`
 * and the alert path of `publishNotification`). FIXTURES ARE SYNTHETIC.
 * Against the Firestore emulator with a LOCAL push adapter: no message is
 * ever sent to a real provider.
 */

jest.setTimeout(30000);

const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");

const PROJECT_ID = "jva-safety-rules-test";
const ORG = "org-alpha";
const O = `organizations/${ORG}`;

let app;
let db;
let push;
let notifications;
let engine;
let triggers;

beforeAll(() => {
  process.env.GCLOUD_PROJECT = PROJECT_ID;
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
  }
  app = getApps()[0] ?? initializeApp({projectId: PROJECT_ID});
  db = getFirestore(app);
  push = require("../lib/push_callable");
  notifications = require("../lib/notification_callable");
  engine = require("../lib/alert_engine");
  triggers = require("../lib/notification_triggers");
  push.setPushAdapterForTesting({
    async send(tokens) {
      return tokens.map(() => ({success: true, messageId: "m"}));
    },
  });
});

afterAll(async () => {
  push.setPushAdapterForTesting(null);
  engine.setEscalationPolicyForTesting({});
  if (app) await deleteApp(app);
});

const call = (uid, data) => ({auth: uid ? {uid, token: {}} : undefined,
  data, rawRequest: {}});

async function member(uid, role, siteIds = [], org = ORG) {
  await db.doc(`users/${uid}`).set({uid, name: `Name ${uid}`,
    accountStatus: "active", ...(role === "admin" ?
      {platformRole: "admin"} : {})});
  if (role !== "admin") {
    await db.doc(`users/${uid}/memberships/${org}`).set({
      organizationId: org, role, siteIds, status: "active"});
  }
}

beforeEach(async () => {
  engine.setEscalationPolicyForTesting({});
  const collections = await db.listCollections();
  await Promise.all(collections.map((c) => db.recursiveDelete(c)));
  await db.doc(O).set({name: "SYNTHETIC JV"});
  await db.doc(`${O}/sites/site-1`).set({organizationId: ORG,
    projectId: "p-1", name: "SYNTHETIC Site", status: "active"});
  await member("sm-1", "siteManager");
  await member("so-1", "safetyOfficer");
  await member("admin-1", "admin");
  await member("foreman-1", "foreman", ["site-1"]);
  await member("worker-1", "worker", ["site-1"]);
  await member("worker-2", "worker", ["site-1"]);
  await member("other-sm", "siteManager", [], "org-other");
});

const inbox = async (uid) => (await db.collection(`${O}/notifications`)
  .where("recipientUid", "==", uid).get()).docs
  .map((d) => ({id: d.id, ...d.data()}));
const history = async () => (await db.collection(`${O}/alert_history`)
  .get()).docs.map((d) => d.data());
const pushes = async () => (await db.collection(
  `${O}/notification_deliveries`).where("channel", "==", "push").get()).size;

/** A category A briefing item, as the daily briefing run sends it. */
const briefing = (uid, key, label, extra = {}) =>
  notifications.createNotification({
    organizationId: ORG, recipientUid: uid, type: "safetyLearning",
    title: `${label} · today's safety briefing`, message: "Review it.",
    relatedEntityType: "dailyBriefing", relatedEntityId: key,
    id: `daily-briefing-${key}-morning-${uid}`,
    alert: {kind: "activityBriefing", siteId: "site-1", group: {
      key: "activityBriefing:2026-12-14:morning",
      item: {key, label},
      title: (n) => n === 1 ? `${label} · today's safety briefing` :
        `${n} activities · today's safety briefings`,
      message: (labels) => `Review each:\n${labels.join("\n")}`,
    }},
    ...extra,
  });

describe("taxonomy and grouping", () => {
  test("A items for one person fold into ONE unread alert, with one push",
    async () => {
      const first = await briefing("worker-1", "b-1", "SYNTHETIC formwork");
      const second = await briefing("worker-1", "b-2", "SYNTHETIC rebar");
      expect(second).toBe(first);
      const [n] = await inbox("worker-1");
      expect(n.title).toBe("2 activities · today's safety briefings");
      expect(n.message).toContain("SYNTHETIC rebar");
      expect(n.alert).toMatchObject({category: "A", kind: "activityBriefing",
        count: 2, open: true, acknowledgedAt: null});
      expect(n.alert.items.map((i) => i.key)).toEqual(["b-1", "b-2"]);
      // Several items open the Briefings list, not one briefing.
      expect(n.relatedEntityId).toBeNull();
      expect(await pushes()).toBe(1);
      expect((await history()).map((h) => h.action).sort())
        .toEqual(["created", "grouped"]);
    });

  test("a re-run never adds or resends an item already sent", async () => {
    await briefing("worker-1", "b-1", "SYNTHETIC formwork");
    await briefing("worker-1", "b-2", "SYNTHETIC rebar");
    await briefing("worker-1", "b-2", "SYNTHETIC rebar");
    const [n] = await inbox("worker-1");
    expect(n.alert.count).toBe(2);
    // Read, then the run repeats: nothing is sent again.
    await notifications.markNotificationRead.run(call("worker-1",
      {organizationId: ORG, notificationId: n.id}));
    await briefing("worker-1", "b-1", "SYNTHETIC formwork");
    await briefing("worker-1", "b-2", "SYNTHETIC rebar");
    expect(await inbox("worker-1")).toHaveLength(1);
    expect(await pushes()).toBe(1);
  });

  test("once read, the next item of the group starts a new alert",
    async () => {
      const first = await briefing("worker-1", "b-1", "SYNTHETIC formwork");
      await notifications.markNotificationRead.run(call("worker-1",
        {organizationId: ORG, notificationId: first}));
      const next = await briefing("worker-1", "b-3", "SYNTHETIC roofing");
      expect(next).not.toBe(first);
      expect(await inbox("worker-1")).toHaveLength(2);
      expect(await pushes()).toBe(2);
    });

  test("groups are per person", async () => {
    await briefing("worker-1", "b-1", "SYNTHETIC formwork");
    await briefing("worker-2", "b-1", "SYNTHETIC formwork");
    expect(await inbox("worker-1")).toHaveLength(1);
    expect(await inbox("worker-2")).toHaveLength(1);
  });

  test("B alerts never group: every Stop Work keeps its own alert and push",
    async () => {
      for (const id of ["sw-1", "sw-2"]) {
        await notifications.createNotification({organizationId: ORG,
          recipientUid: "worker-1", type: "stopWork", title: "STOP WORK",
          message: "SYNTHETIC", relatedEntityType: "stopWork",
          relatedEntityId: id, urgent: true,
          alert: {kind: "stopWork", siteId: "site-1", group: {
            key: "ignored", item: {key: id, label: id},
            title: () => "x", message: () => "x"}}});
      }
      const alerts = await inbox("worker-1");
      expect(alerts).toHaveLength(2);
      expect(alerts.every((a) => a.alert.category === "B" &&
        a.alert.count === 0)).toBe(true);
      expect(await pushes()).toBe(2);
    });

  test("a plain workflow notification is unchanged: no alert map",
    async () => {
      await notifications.createNotification({organizationId: ORG,
        recipientUid: "worker-1", type: "correctiveAction",
        title: "Assigned", message: "SYNTHETIC"});
      const [n] = await inbox("worker-1");
      expect(n.alert).toBeUndefined();
      expect(await history()).toHaveLength(0);
    });

  test("the recipient checks still apply to alerts", async () => {
    await db.doc("users/worker-2").update({accountStatus: "suspended"});
    await briefing("worker-2", "b-1", "SYNTHETIC formwork");
    expect(await inbox("worker-2")).toHaveLength(0);
    expect(await history()).toHaveLength(0);
  });

  test("an unknown alert kind is refused", async () => {
    await expect(notifications.createNotification({organizationId: ORG,
      recipientUid: "worker-1", type: "system", title: "x", message: "x",
      alert: {kind: "notAKind"}})).rejects.toThrow(/unknown alert kind/);
  });

  test("hazards, incidents, failed inspections and Safety Alerts are B; a " +
    "clean inspection is not an alert", async () => {
    await triggers.hazardReported(ORG, "h-1", {siteId: "site-1",
      reportedByUid: "worker-1", description: "SYNTHETIC hazard"});
    await triggers.incidentReported(ORG, "i-1", {siteId: "site-1",
      reportedByUid: "worker-1", description: "SYNTHETIC incident"});
    await triggers.inspectionChanged(ORG, "insp-1", {status: "draft"},
      {status: "submitted", notOkCount: 2, siteId: "site-1",
        inspectorUid: "foreman-1"});
    await triggers.inspectionChanged(ORG, "insp-2", {status: "draft"},
      {status: "submitted", notOkCount: 0, inspectorUid: "foreman-1"});
    const sm = await inbox("sm-1");
    const kind = (id) => sm.find((n) => n.relatedEntityId === id)?.alert;
    expect(kind("h-1")).toMatchObject({category: "B",
      kind: "hazardReported", siteId: "site-1"});
    expect(kind("i-1")).toMatchObject({category: "B",
      kind: "incidentReported"});
    expect(kind("insp-1")).toMatchObject({category: "B",
      kind: "inspectionFailed"});
    expect(sm.find((n) => n.relatedEntityId === "insp-2").alert)
      .toBeUndefined();
  });
});

describe("acknowledgement — seen only", () => {
  const stopWorkAlert = async (uid = "worker-1") =>
    notifications.createNotification({organizationId: ORG,
      recipientUid: uid, type: "stopWork", title: "STOP WORK — site",
      message: "SYNTHETIC", relatedEntityType: "stopWork",
      relatedEntityId: "sw-1", urgent: true,
      alert: {kind: "stopWork", siteId: "site-1"}});

  test("the recipient acknowledges; it is recorded, audited and changes " +
    "no safety record", async () => {
    await db.doc(`${O}/stop_work_events/sw-1`).set({status: "stopped",
      siteId: "site-1"});
    await db.doc(`${O}/hazards/h-1`).set({status: "reported"});
    await db.doc(`${O}/corrective_actions/ca-1`).set({status: "open"});
    const id = await stopWorkAlert();
    const result = await engine.acknowledgeAlert.run(call("worker-1",
      {organizationId: ORG, notificationId: id}));
    expect(result.already).toBe(false);
    const n = (await db.doc(`${O}/notifications/${id}`).get()).data();
    expect(n.alert.acknowledgedAt).not.toBeNull();
    expect(n.alert.open).toBe(false);
    expect(n.isRead).toBe(true);
    expect((await history()).map((h) => h.action))
      .toEqual(expect.arrayContaining(["created", "acknowledged"]));
    const audit = (await db.collection("audit_logs")
      .where("action", "==", "alert.acknowledged").get()).docs[0].data();
    expect(audit).toMatchObject({actorUid: "worker-1",
      metadata: {kind: "stopWork", category: "B", meaning: "seen"}});
    // Acknowledging never resumes work, controls a hazard or completes an
    // action.
    expect((await db.doc(`${O}/stop_work_events/sw-1`).get()).data())
      .toEqual({status: "stopped", siteId: "site-1"});
    expect((await db.doc(`${O}/hazards/h-1`).get()).data().status)
      .toBe("reported");
    expect((await db.doc(`${O}/corrective_actions/ca-1`).get()).data()
      .status).toBe("open");
    // Twice is harmless.
    expect((await engine.acknowledgeAlert.run(call("worker-1",
      {organizationId: ORG, notificationId: id}))).already).toBe(true);
  });

  test("nobody else acknowledges it, and a non-alert cannot be",
    async () => {
      const id = await stopWorkAlert();
      for (const uid of ["worker-2", "sm-1", "so-1", "admin-1"]) {
        await expect(engine.acknowledgeAlert.run(call(uid,
          {organizationId: ORG, notificationId: id})))
          .rejects.toThrow(/permission/);
      }
      await expect(engine.acknowledgeAlert.run(call(null,
        {organizationId: ORG, notificationId: id})))
        .rejects.toThrow(/permission/);
      const plain = await notifications.createNotification({
        organizationId: ORG, recipientUid: "worker-1",
        type: "correctiveAction", title: "x", message: "x"});
      await expect(engine.acknowledgeAlert.run(call("worker-1",
        {organizationId: ORG, notificationId: plain})))
        .rejects.toThrow(/not an alert/);
      await expect(engine.acknowledgeAlert.run(call("worker-1",
        {organizationId: ORG, notificationId: "a/b"})))
        .rejects.toThrow(/not a valid id/);
    });

  test("acknowledging a grouped alert closes the group", async () => {
    const first = await briefing("worker-1", "b-1", "SYNTHETIC formwork");
    await engine.acknowledgeAlert.run(call("worker-1",
      {organizationId: ORG, notificationId: first}));
    const next = await briefing("worker-1", "b-2", "SYNTHETIC rebar");
    expect(next).not.toBe(first);
  });

  test("Site Managers and Safety Officers see who acknowledged a B alert; " +
    "nobody else does", async () => {
    const a = await stopWorkAlert("worker-1");
    await stopWorkAlert("worker-2");
    await engine.acknowledgeAlert.run(call("worker-1",
      {organizationId: ORG, notificationId: a}));
    const args = {organizationId: ORG, relatedEntityType: "stopWork",
      relatedEntityId: "sw-1"};
    for (const uid of ["sm-1", "so-1"]) {
      const view = await engine.getAlertAcknowledgements.run(call(uid, args));
      expect(view).toMatchObject({alerted: 2, acknowledged: 1});
      expect(view.recipients.map((r) => [r.uid, r.acknowledgedAt !== null]))
        .toEqual([["worker-1", true], ["worker-2", false]]);
    }
    for (const uid of ["foreman-1", "worker-1", "admin-1", "other-sm"]) {
      await expect(engine.getAlertAcknowledgements.run(call(uid, args)))
        .rejects.toThrow(/permission/);
    }
    await expect(engine.getAlertAcknowledgements.run(call("sm-1",
      {...args, relatedEntityType: "correctiveAction"})))
      .rejects.toThrow(/no alert acknowledgements/);
  });
});

describe("escalation", () => {
  const minutes = (m) => new Date(Date.now() + m * 60000);

  test("no policy has been decided: nothing escalates", async () => {
    await notifications.createNotification({organizationId: ORG,
      recipientUid: "worker-1", type: "stopWork", title: "STOP WORK",
      message: "x", relatedEntityType: "stopWork", relatedEntityId: "sw-1",
      alert: {kind: "stopWork", siteId: "site-1"}});
    expect(await engine.escalateOrganization(ORG, minutes(10000))).toBe(0);
    expect(await inbox("sm-1")).toHaveLength(0);
  });

  test("with a policy, each step re-alerts its roles once; an " +
    "acknowledged alert never escalates", async () => {
    engine.setEscalationPolicyForTesting({stopWork: [
      {afterMinutes: 30, notify: ["siteManager"]},
      {afterMinutes: 60, notify: ["safetyOfficer", "siteForemen"]},
    ]});
    await db.doc(`${O}/stop_work_events/sw-1`).set({status: "stopped"});
    const pending = await notifications.createNotification({
      organizationId: ORG, recipientUid: "worker-1", type: "stopWork",
      title: "STOP WORK — site", message: "x", relatedEntityType: "stopWork",
      relatedEntityId: "sw-1", alert: {kind: "stopWork", siteId: "site-1"}});
    const seen = await notifications.createNotification({
      organizationId: ORG, recipientUid: "worker-2", type: "stopWork",
      title: "STOP WORK — site", message: "x", relatedEntityType: "stopWork",
      relatedEntityId: "sw-1", alert: {kind: "stopWork", siteId: "site-1"}});
    await engine.acknowledgeAlert.run(call("worker-2",
      {organizationId: ORG, notificationId: seen}));

    expect(await engine.escalateOrganization(ORG, minutes(10))).toBe(0);
    expect(await engine.escalateOrganization(ORG, minutes(31))).toBe(1);
    expect(await engine.escalateOrganization(ORG, minutes(45))).toBe(0);
    const [esc] = await inbox("sm-1");
    expect(esc.title).toBe("Not yet acknowledged: STOP WORK — site");
    expect(esc.message).toContain("Name worker-1");
    expect(esc.alert).toMatchObject({kind: "alertEscalated", category: "B",
      escalatedFrom: pending});
    expect(await engine.escalateOrganization(ORG, minutes(61))).toBe(2);
    expect(await inbox("so-1")).toHaveLength(1);
    expect(await inbox("foreman-1")).toHaveLength(1);
    expect((await db.doc(`${O}/notifications/${pending}`).get()).data()
      .alert.escalationLevel).toBe(2);
    expect((await history()).filter((h) => h.action === "escalated")
      .map((h) => h.level)).toEqual(expect.arrayContaining([1, 2]));
    // worker-2 acknowledged: nobody was told about them.
    expect((await inbox("sm-1")).every((n) =>
      n.alert.escalatedFrom === pending)).toBe(true);
    // Escalation is a reminder: the Stop Work itself is untouched.
    expect((await db.doc(`${O}/stop_work_events/sw-1`).get()).data())
      .toEqual({status: "stopped"});
  });
});

describe("category C — activity-specific reminders", () => {
  const entry = (id, name, people, extra = {}) => ({
    organizationId: ORG, siteId: "site-1", activityName: name,
    status: "scheduled", kind: "normal", days: ["2026-12-15"],
    foremanUid: people[0], crewUids: people.slice(1),
    requirements: {
      ppe: ["Helmet", "Harness"],
      hazards: [{description: "SYNTHETIC fall from height"}],
      controls: [{description: "Harness"},
        {description: "SYNTHETIC guardrail"}],
    },
    ...extra,
  });

  async function seedWeek(status) {
    const w = `${O}/work_schedules/site-1_2026-12-14`;
    await db.doc(w).set({organizationId: ORG, siteId: "site-1",
      weekStart: "2026-12-14", status});
    await db.doc(`${w}/entries/e-1`).set(entry("e-1", "SYNTHETIC roofing",
      ["foreman-1", "worker-1"]));
    await db.doc(`${w}/entries/e-2`).set(entry("e-2", "SYNTHETIC scaffold",
      ["foreman-1", "worker-1", "worker-2"]));
    await db.doc(`${w}/entries/e-3`).set(entry("e-3", "SYNTHETIC cancelled",
      ["foreman-1", "worker-1"], {status: "cancelled"}));
  }

  test("a published week sends each person one grouped reminder; one " +
    "activity alone quotes its PPE, hazards and controls", async () => {
    await seedWeek("issued");
    await engine.sendActivityReminders(ORG, "site-1_2026-12-14");
    const [w1] = await inbox("worker-1");
    expect(await inbox("worker-1")).toHaveLength(1);
    expect(w1.title).toBe("2 activity safety reminders this week");
    expect(w1.alert).toMatchObject({category: "C",
      kind: "activityReminder", count: 2});
    expect(w1.message).toBe("• SYNTHETIC roofing\n• SYNTHETIC scaffold" +
      "\n\nRead the crew briefing for each one before you start.");
    expect(w1.message).not.toContain("SYNTHETIC cancelled");
    const [w2] = await inbox("worker-2");
    expect(w2.title).toBe("Safety reminder: SYNTHETIC scaffold");
    expect(w2.message).toBe("Wear:\n• Helmet\n• Harness\n\n" +
      "Watch out for:\n• SYNTHETIC fall from height\n\n" +
      "Do this:\n• SYNTHETIC guardrail\n\n" +
      "If anything is unsafe, stop and tell your Foreman.");
    expect(await inbox("foreman-1")).toHaveLength(1);
    expect(await inbox("sm-1")).toHaveLength(0);
    // Sending again (a retried trigger) changes nothing.
    await engine.sendActivityReminders(ORG, "site-1_2026-12-14");
    expect((await inbox("worker-1"))[0].alert.count).toBe(2);
    expect(await pushes()).toBe(3);
  });

  test("crews never read the plan's own paperwork, and no safety line is " +
    "lost or repeated", () => {
    const control = (description) => ({description});
    const text = engine.activityReminderText({requirements: {
      ppe: ["PPE must be confirmed. Baseline: safety helmet."],
      hazards: ["4. General controls", "Roles and responsibilities",
        "SYNTHETIC slips", "SYNTHETIC slips"].map(control),
      controls: [
        "Admin: Uploads Safety Plan and Gantt; reviews Gemini proposals.",
        "Adopt eligible proposals. (Responsible role: Admin)",
        "Publish verified package. (Responsible role: Site Manager)",
        "Site Manager: publishes the verified package.",
        "Safety verification: Review hazards, controls, risk ratings.",
        "Weather: Stop when conditions are unsafe.",
        "Inspect the scaffold weekly. (Responsible role: Safety Officer)",
        "Review the lifting plan with the crane operator.",
        "Publish the exclusion zone on the notice board.",
      ].map(control)}});
    expect(text).toBe("Wear:\n• PPE must be confirmed.\n" +
      "• Baseline: safety helmet.\n\nWatch out for:\n• SYNTHETIC slips" +
      "\n\nDo this:\n• Weather: Stop when conditions are unsafe.\n" +
      "• Inspect the scaffold weekly. (Responsible role: Safety Officer)\n" +
      "• Review the lifting plan with the crane operator.\n" +
      "• Publish the exclusion zone on the notice board.\n\n" +
      "If anything is unsafe, stop and tell your Foreman.");
  });

  test("nothing is sent for a draft week", async () => {
    await seedWeek("draft");
    expect(await engine.sendActivityReminders(ORG, "site-1_2026-12-14"))
      .toBe(0);
  });

  test("someone added to a published activity is reminded of it alone",
    async () => {
      await seedWeek("issued");
      await db.doc(`${O}/work_schedules/site-1_2026-12-14/entries/e-1`)
        .update({crewUids: ["worker-1", "worker-2"]});
      await engine.sendActivityReminders(ORG, "site-1_2026-12-14",
        {entryId: "e-1", people: ["worker-2"]});
      // Someone named but not assigned to the activity is never reminded.
      await engine.sendActivityReminders(ORG, "site-1_2026-12-14",
        {entryId: "e-1", people: ["sm-1"]});
      expect(await inbox("sm-1")).toHaveLength(0);
      expect(await inbox("worker-1")).toHaveLength(0);
      const [w2] = await inbox("worker-2");
      expect(w2.title).toBe("Safety reminder: SYNTHETIC roofing");
    });
});

describe("Safety Officer sends an alert now", () => {
  test("the Safety Officer alerts the site's Foreman and crew; " +
    "the Site Manager and crew cannot send", async () => {
    const result = await engine.sendSafetyAlert.run(call("so-1", {
      organizationId: ORG, siteId: "site-1",
      title: "Harness check today",
      message: "Scaffolding at level 3: clip on before leaving the deck.",
    }));
    // Foreman + two workers on site-1 (the sender is excluded).
    expect(result.sent).toBe(3);
    for (const uid of ["foreman-1", "worker-1", "worker-2"]) {
      const [n] = await inbox(uid);
      expect(n.type).toBe("safetyAlert");
      expect(n.title).toBe("Harness check today");
      expect(n.alert).toMatchObject({kind: "safetyAlert",
        siteId: "site-1"});
    }
    expect(await inbox("so-1")).toHaveLength(0);
    await expect(engine.sendSafetyAlert.run(call("sm-1", {
      organizationId: ORG, siteId: "site-1", title: "Nope",
      message: "Nope.",
    }))).rejects.toThrow(/permission/);
    await expect(engine.sendSafetyAlert.run(call("worker-1", {
      organizationId: ORG, siteId: "site-1", title: "Nope",
      message: "Nope.",
    }))).rejects.toThrow(/permission/);
    await expect(engine.sendSafetyAlert.run(call("so-1", {
      organizationId: ORG, siteId: "site-1", title: "", message: "x",
    }))).rejects.toThrow(/title/);
  });
});

describe("daily run: short safety reminders and occupant prompt", () => {
  const entry = (id, name, people, requirements) => ({
    organizationId: ORG, siteId: "site-1", activityName: name,
    status: "scheduled", kind: "normal", days: ["2026-12-15"],
    foremanUid: people[0], crewUids: people.slice(1), requirements,
  });
  const heightReq = {
    ppe: ["Helmet", "Harness"],
    hazards: [{description: "SYNTHETIC fall from height"}],
    controls: [{description: "Harness"}],
  };
  const groundReq = {
    ppe: ["Helmet"],
    hazards: [{description: "SYNTHETIC paint fumes"}],
    controls: [{description: "SYNTHETIC ventilation"}],
  };
  const NOW = new Date("2026-12-15T05:00:00Z"); // 08:00 in Nairobi.

  async function seedToday(entries) {
    const w = `${O}/work_schedules/site-1_2026-12-14`;
    await db.doc(w).set({organizationId: ORG, siteId: "site-1",
      weekStart: "2026-12-14", status: "issued"});
    for (const [id, e] of Object.entries(entries)) {
      await db.doc(`${w}/entries/${id}`).set(e);
    }
  }

  test("one short reminder per person for today's work, and the Safety " +
    "Officer digest prompts the occupant/visitor check", async () => {
    await seedToday({
      "e-roof": {...entry("e-roof", "SYNTHETIC roofing",
        ["foreman-1", "worker-1"], heightReq), urgent: true},
      "e-paint": entry("e-paint", "SYNTHETIC painting",
        ["foreman-1", "worker-2"], groundReq),
      "e-later": {...entry("e-later", "SYNTHETIC later work",
        ["foreman-1", "worker-2"], groundReq), days: ["2026-12-16"]},
    });
    await engine.runDailyActivityReminders(NOW);
    const [roofer, ...more] = await inbox("worker-1");
    expect(more).toHaveLength(0);
    expect(roofer.title).toBe("URGENT work today: SYNTHETIC roofing");
    expect(roofer.message).toContain("Wear: Helmet, Harness");
    expect(roofer.message).toContain("check your harness and clip on");
    expect(roofer.message).toContain("hat and sunscreen");
    expect(roofer.message).toContain("Read your crew briefing");
    // The detail stays in the briefing.
    expect(roofer.message).not.toContain("SYNTHETIC fall from height");
    const [painter] = await inbox("worker-2");
    expect(painter.title).toBe("Stay safe today: SYNTHETIC painting");
    expect(painter.message).not.toContain("harness");
    // The Foreman has both: still one reminder, each PPE item once.
    const foreman = await inbox("foreman-1");
    expect(foreman).toHaveLength(1);
    expect(foreman[0].title).toBe("URGENT work today: 2 activities");
    expect(foreman[0].message).toContain("SYNTHETIC roofing (urgent)");
    expect(foreman[0].message).toContain("Wear: Helmet, Harness\n");
    const [digest] = await inbox("so-1");
    expect(digest.title).toMatch(/^Today on site: 2 activities$/);
    expect(digest.message).toContain("SYNTHETIC roofing");
    expect(digest.message).toContain("SYNTHETIC painting");
    expect(digest.message).toContain("check occupants, visitors");
    // A re-run of the same day sends nothing twice.
    await engine.runDailyActivityReminders(NOW);
    expect(await inbox("worker-1")).toHaveLength(1);
    expect(await inbox("so-1")).toHaveLength(1);
  });

  test("the evening run is about tomorrow's work, and says what to do " +
    "when sick", async () => {
    await seedToday({
      "e-paint": entry("e-paint", "SYNTHETIC painting",
        ["foreman-1", "worker-1"], groundReq),
      "e-later": {...entry("e-later", "SYNTHETIC later work",
        ["foreman-1", "worker-2"], groundReq), days: ["2026-12-16"]},
    });
    const evening = new Date("2026-12-15T16:00:00Z");
    await engine.runDailyActivityReminders(evening, "evening");
    expect(await inbox("worker-1")).toHaveLength(0);
    const [n] = await inbox("worker-2");
    expect(n.title).toBe("Get ready for tomorrow: SYNTHETIC later work");
    expect(n.message).toContain("go to a clinic");
    expect((await inbox("so-1"))[0].title).toBe("Tomorrow on site: 1 activity");
    // The next morning's reminder is a separate message.
    await engine.runDailyActivityReminders(new Date("2026-12-16T04:00:00Z"));
    const titles = (await inbox("worker-2")).map((m) => m.title);
    expect(titles).toContain("Stay safe today: SYNTHETIC later work");
    expect(titles).toHaveLength(2);
  });

  test("a storm warns the people at work today once, and only where one " +
    "is forecast", async () => {
    const weather = require("../lib/weather");
    await seedToday({
      "e-paint": entry("e-paint", "SYNTHETIC painting",
        ["foreman-1", "worker-1"], groundReq),
    });
    await db.doc(`${O}/sites/site-1`).set(
      {location: "SYNTHETIC Lane, Nairobi"}, {merge: true});
    const storms = async (uid) => (await inbox(uid))
      .filter((n) => n.title.startsWith("Storm may be coming"));
    const at = new Date("2026-12-15T09:00:00Z");
    const answer = (hour) => weather.setWeatherFetchForTesting(
      async () => ({forecastHours: [hour]}));
    try {
      answer({thunderstormProbability: 20});
      await engine.runStormWatch(at);
      expect(await storms("worker-1")).toHaveLength(0);
      answer({thunderstormProbability: 75});
      await engine.runStormWatch(at);
      await engine.runStormWatch(new Date("2026-12-15T10:00:00Z"));
      expect(await storms("worker-1")).toHaveLength(1);
      expect(await storms("foreman-1")).toHaveLength(1);
      expect(await storms("so-1")).toHaveLength(1);
      expect(await storms("worker-2")).toHaveLength(0);
      expect(weather.stormIn({forecastHours: [
        {weatherCondition: {type: "HAIL_SHOWERS"}}]})).toBe(true);
      weather.setWeatherFetchForTesting(async () => {
        throw new Error("SYNTHETIC outage");
      });
      await engine.runStormWatch(new Date("2026-12-16T09:00:00Z"));
    } finally {
      weather.setWeatherFetchForTesting(null);
    }
  });

  test("the reminder uses the town's weather", async () => {
    const weather = require("../lib/weather");
    weather.setWeatherFetchForTesting(async () => ({forecastHours: [{
      interval: {startTime: "2026-12-15T09:00:00Z"},
      temperature: {degrees: 29}, cloudCover: 5, uvIndex: 11,
      wind: {speed: {value: 7}}, thunderstormProbability: 0,
      precipitation: {qpf: {quantity: 0}}}]}));
    try {
      await db.doc(`${O}/sites/site-1`).set(
        {location: "SYNTHETIC Lane, Nairobi"}, {merge: true});
      await seedToday({"e-paint": entry("e-paint", "SYNTHETIC painting",
        ["foreman-1", "worker-2"], groundReq)});
      await engine.runDailyActivityReminders(NOW);
      const [n] = await inbox("worker-2");
      expect(n.message).toContain(
        "Today in Nairobi: sunny (weather: Google Maps)");
      expect(n.message).not.toContain("If it rains");
    } finally {
      weather.setWeatherFetchForTesting(null);
    }
  });

  test("ground work only: no harness tip and no occupant prompt",
    async () => {
      await seedToday({
        "e-paint": entry("e-paint", "SYNTHETIC painting",
          ["foreman-1", "worker-2"], groundReq),
      });
      await engine.runDailyActivityReminders(NOW);
      const [digest] = await inbox("so-1");
      expect(digest.message).toContain("SYNTHETIC painting");
      expect(digest.message).not.toContain("check occupants");
      expect(await inbox("worker-2")).toHaveLength(1);
      expect((await inbox("worker-2"))[0].message).not.toContain("harness");
      expect(await inbox("worker-1")).toHaveLength(0);
    });
});
