/**
 * Business-logic tests for `notification_triggers.ts` — who is notified of
 * what, never the person who caused it, and the daily reminders sent at
 * most once a day. The handlers are called directly, against the Firestore
 * emulator (`npm run test:callables`).
 */

const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {FieldValue, getFirestore, Timestamp} =
  require("firebase-admin/firestore");

const PROJECT_ID = "jva-safety-rules-test";
const ORG = "org-alpha";
const DAY = 24 * 60 * 60 * 1000;

let app;
let db;
let fns;

beforeAll(() => {
  process.env.GCLOUD_PROJECT = PROJECT_ID;
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
  }
  app = getApps()[0] ?? initializeApp({projectId: PROJECT_ID});
  db = getFirestore(app);
  fns = require("../lib/notification_triggers");
});

afterAll(async () => {
  if (app) await deleteApp(app);
});

async function clearFirestore() {
  const collections = await db.listCollections();
  await Promise.all(collections.map((c) => db.recursiveDelete(c)));
}

const NAMES = {wanjiru: "Wanjiru Kamau", fred: "Fred Otieno"};

async function seedMember(uid, role, siteIds = [], status = "active") {
  await db.doc(`users/${uid}`).set({
    uid, name: NAMES[uid] ?? uid, accountStatus: "active",
  });
  await db.doc(`users/${uid}/memberships/${ORG}`).set({
    organizationId: ORG, role, siteIds, status,
  });
}

async function inbox(uid) {
  const snapshot = await db.collection(`organizations/${ORG}/notifications`)
    .where("recipientUid", "==", uid).get();
  // Each document's id with its data: tests open a notification by id.
  return snapshot.docs.map((d) => ({id: d.id, ...d.data()}));
}

async function allRecipients() {
  const snapshot = await db.collection(`organizations/${ORG}/notifications`)
    .get();
  return snapshot.docs.map((d) => d.data().recipientUid).sort();
}

beforeEach(async () => {
  await clearFirestore();
  await db.doc(`organizations/${ORG}/sites/site-1`).set({
    organizationId: ORG, name: "Italian Embassy",
  });
  await seedMember("eston", "siteManager");
  // R1: a legacy "admin"-role membership receives no operational safety
  // notification — every expectation below leaves "admin-1" out.
  await seedMember("admin-1", "admin");
  await seedMember("mary", "siteManager");
  await seedMember("old-manager", "siteManager", [], "suspended");
  await seedMember("fred", "foreman", ["site-1"]);
  await seedMember("other-foreman", "foreman", ["site-2"]);
  await seedMember("wanjiru", "worker", ["site-1"]);
});

test("the hand-over tells the Safety Officer how many advisory notes wait",
  async () => {
    await seedMember("ssho", "safetyOfficer");
    await seedMember("site-engineer", "safetyOfficer");
    const ref = db.doc(`organizations/${ORG}/safety_plans/plan-n/versions/v-n`);
    await ref.parent.parent.set({siteId: "site-1"});
    await ref.collection("ai_extraction_runs").doc("r-1")
      .set({status: "completed"});
    for (const [id, status] of [["n-1", "proposed"], ["n-2", "proposed"],
      ["n-3", "decided"]]) {
      await ref.collection("ai_proposals").doc(id).set({kind: "finding",
        runId: "r-1", status, description: `SYNTHETIC ${id}`});
    }
    await ref.set({status: "draft"});
    const before = await ref.get();
    await ref.update({status: "inReview", submittedForReviewBy: "admin-1"});
    await fns.onSafetyPlanVersionTransition.run({id: "notes-event",
      data: {before, after: await ref.get()},
      params: {orgId: ORG, planId: "plan-n", versionId: "v-n"}});
    for (const uid of ["ssho", "site-engineer"]) {
      const [n] = await inbox(uid);
      expect(n.title).toBe("Action required: 2 advisory notes to decide");
      expect(n.message).toMatch(/decision on each advisory note first/);
    }
  });

test("Safety Plan transitions notify the next role once", async () => {
  await seedMember("safety-officer", "safetyOfficer");
  const planRef = db.doc(`organizations/${ORG}/safety_plans/plan-1`);
  const versionRef = planRef.collection("versions").doc("version-1");
  await planRef.set({siteId: "site-1", title: "Synthetic plan"});
  await versionRef.set({status: "draft", createdBy: "admin-1"});
  const before = await versionRef.get();
  await versionRef.update({status: "inReview",
    submittedForReviewBy: "admin-1"});
  const after = await versionRef.get();
  const event = {id: "synthetic-handoff-event", data: {before, after},
    params: {orgId: ORG, planId: "plan-1", versionId: "version-1"}};
  await fns.onSafetyPlanVersionTransition.run(event);
  await fns.onSafetyPlanVersionTransition.run(event);
  const officerNotifications = await inbox("safety-officer");
  expect(officerNotifications).toHaveLength(1);
  expect(officerNotifications[0]).toMatchObject({
    title: "Action required: verify safety extracts",
    relatedEntityType: "safetyPlan", relatedEntityId: "plan-1",
    route: `/safety-plans/version?org=${ORG}&plan=plan-1&version=version-1`,
  });
  const eventCollection = db.collection(
    `organizations/${ORG}/notification_events`);
  const officerEvent = await eventCollection
    .where("notificationId", "==", officerNotifications[0].id).get();
  expect(officerEvent.docs[0].data().urgent).toBe(true);

  // A first publication has no siteId until the Site Manager publishes.
  // The handover notice must still be sent for this valid reviewed package.
  await planRef.update({siteId: FieldValue.delete()});
  await versionRef.update({status: "reviewed", review: {by: "safety-officer"}});
  const reviewed = await versionRef.get();
  await fns.onSafetyPlanVersionTransition.run({
    id: "synthetic-reviewed-event",
    data: {before: after, after: reviewed}, params: event.params,
  });
  const managerNotification = (await inbox("eston")).find((n) =>
    n.title === "Ready for publication");
  expect(managerNotification).toBeDefined();
  const managerEvent = await eventCollection
    .where("notificationId", "==", managerNotification.id).get();
  expect(managerEvent.docs[0].data().urgent).toBe(true);
});

describe("corrective actions", () => {
  const action = {
    title: "Fit guardrail",
    assignedTo: "fred",
    assignedBy: "eston",
    assignedToName: "Fred",
    assignedByName: "Eston",
    status: "open",
    dueDate: Timestamp.fromDate(new Date("2026-10-16T09:00:00Z")),
  };

  test("assigned → the assignee", async () => {
    await fns.correctiveActionChanged(ORG, "ca-1", undefined, action);
    const [n] = await inbox("fred");
    expect(n).toMatchObject({
      type: "correctiveAction",
      title: "New corrective action for you",
      relatedEntityType: "correctiveAction",
      relatedEntityId: "ca-1",
      isRead: false,
    });
    expect(n.message).toMatch(/^Eston: Fit guardrail — due Fri 16 Oct/);
    expect(await allRecipients()).toEqual(["fred"]);
  });

  test("assigning yourself sends nothing", async () => {
    await fns.correctiveActionChanged(ORG, "ca-1", undefined,
      {...action, assignedTo: "eston"});
    expect(await allRecipients()).toEqual([]);
  });

  test("submitted → whoever assigned it; approved / sent back → assignee",
    async () => {
      await fns.correctiveActionChanged(ORG, "ca-1", action,
        {...action, status: "submittedForReview"});
      expect((await inbox("eston"))[0].title)
        .toBe("Evidence submitted for your review");

      await fns.correctiveActionChanged(ORG, "ca-1",
        {...action, status: "submittedForReview"},
        {...action, status: "open", reviewFeedback: "Photo is blurry"});
      expect((await inbox("fred"))[0].message).toMatch(/Photo is blurry/);

      await fns.correctiveActionChanged(ORG, "ca-1",
        {...action, status: "submittedForReview"},
        {...action, status: "completed", completedBy: "eston"});
      expect((await inbox("fred")).map((n) => n.title))
        .toContain("Corrective action approved");
    });

  test("other edits send nothing", async () => {
    await fns.correctiveActionChanged(ORG, "ca-1", action,
      {...action, title: "Renamed"});
    expect(await allRecipients()).toEqual([]);
  });
});

describe("reports", () => {
  test("a hazard → active managers and the site's Foremen, not the reporter",
    async () => {
      await fns.hazardReported(ORG, "h-1", {
        siteId: "site-1", reportedByUid: "wanjiru", kind: "hazard",
        description: "Loose scaffold board",
      });
      expect(await allRecipients()).toEqual(["eston", "fred", "mary"]);
      const [n] = await inbox("fred");
      expect(n.title).toBe("Hazard reported at Italian Embassy");
      // Who it is from, then what they wrote — like a chat message.
      expect(n.message).toBe("Wanjiru Kamau: Loose scaffold board");
    });

  test("a Foreman reporting is not notified of their own report",
    async () => {
      await fns.hazardReported(ORG, "h-1", {
        siteId: "site-1", reportedByUid: "fred", kind: "nearMiss",
        description: "Hammer fell",
      });
      expect(await allRecipients()).toEqual(["eston", "mary"]);
      expect((await inbox("eston"))[0].title).toMatch(/Near-miss/);
    });

  test("an incident asks for the COR and the reporting level", async () => {
    await fns.incidentReported(ORG, "i-1", {
      siteId: "site-1", reportedByUid: "wanjiru",
      description: "Fell from a ladder",
    });
    const [n] = await inbox("eston");
    expect(n.title).toBe("INCIDENT reported at Italian Embassy");
    expect(n.message).toMatch(/reporting level/);
    expect(n.type).toBe("incident");
  });
});

describe("a Safety Officer's report reaches the crew", () => {
  beforeEach(() => seedMember("olivia", "safetyOfficer"));

  test("a hazard also goes to the site's Workers; an inspection " +
    "deficiency does not", async () => {
    await fns.hazardReported(ORG, "h-1", {siteId: "site-1",
      reportedByUid: "olivia", kind: "hazard", description: "Open edge"});
    expect(await allRecipients())
      .toEqual(["eston", "fred", "mary", "wanjiru"]);
    expect((await inbox("wanjiru"))[0].message).toMatch(/Open edge/);

    await fns.hazardReported(ORG, "h-2", {siteId: "site-1",
      reportedByUid: "olivia", kind: "hazard", description: "Deficiency",
      inspectionId: "ins-1"});
    expect(await inbox("wanjiru")).toHaveLength(1);
  });

  test("an incident alerts Workers without saying who was hurt",
    async () => {
      await fns.incidentReported(ORG, "i-1", {siteId: "site-1",
        reportedByUid: "olivia", description: "SYNTHETIC John fell",
        injuredPersonName: "SYNTHETIC John"});
      const [alert, ...others] = await inbox("wanjiru");
      expect(others).toEqual([]);
      expect(alert).toMatchObject({type: "safetyAlert",
        title: "SAFETY ALERT at Italian Embassy"});
      expect(JSON.stringify(alert)).not.toMatch(/John/);
      expect((await inbox("fred"))[0].type).toBe("incident");
    });

  test("a submitted inspection goes to the Safety Officer too", async () => {
    await fns.inspectionChanged(ORG, "ins-1", {status: "inProgress"},
      {status: "submitted", inspectorUid: "eston", inspectorName: "Eston",
        templateName: "Daily", siteName: "Embassy", notOkCount: 0});
    expect(await allRecipients()).toEqual(["mary", "olivia"]);
  });
});

describe("inspections and AHAs", () => {
  test("submitted inspection → managers but not the inspector", async () => {
    await fns.inspectionChanged(ORG, "ins-1",
      {status: "inProgress"},
      {status: "submitted", inspectorUid: "eston", inspectorName: "Eston",
        templateName: "Daily site inspection", siteName: "Embassy",
        notOkCount: 2});
    expect(await allRecipients()).toEqual(["mary"]);
    expect((await inbox("mary"))[0].message).toMatch(/2 deficiencies/);
  });

  test("a new AHA draft → the other managers", async () => {
    await fns.riskAssessmentCreated(ORG, "a-1", {
      status: "draft", preparedByUid: "eston", featureOfWork: "Painting",
    });
    expect(await allRecipients()).toEqual(["mary"]);
  });
});

describe("safety alerts", () => {
  test("→ everyone at the site and every manager, not the creator",
    async () => {
      await seedMember("other-worker", "worker", ["site-2"]);
      await seedMember("gone-worker", "worker", ["site-1"], "suspended");
      await fns.safetyAlertCreated(ORG, "sa-1", {
        siteId: "site-1", createdBy: "fred", severity: "critical",
        title: "Crane lift over walkway", description: "Keep clear 10-12.",
      });
      expect(await allRecipients()).toEqual(["eston", "mary", "wanjiru"]);
      const [n] = await inbox("wanjiru");
      expect(n.title).toBe(
        "CRITICAL SAFETY ALERT at Italian Embassy: Crane lift over walkway");
      expect(n.message).toBe("Fred Otieno: Keep clear 10-12.");
      expect(n.type).toBe("safetyAlert");
      expect(n.relatedEntityType).toBe("safetyAlert");
      expect(n.relatedEntityId).toBe("sa-1");
    });

  test("a manager's alert reaches the site's Foreman and Workers",
    async () => {
      await fns.safetyAlertCreated(ORG, "sa-2", {
        siteId: "site-1", createdBy: "eston", severity: "low",
        title: "Wet floor", description: "Ground floor lobby.",
      });
      expect(await allRecipients()).toEqual(["fred", "mary", "wanjiru"]);
      expect((await inbox("fred"))[0].title).toMatch(/^Safety notice/);
    });
});

describe("daily reminders", () => {
  const now = new Date("2026-10-15T03:00:00Z");

  beforeEach(async () => {
    const add = (id, due, status = "open") =>
      db.doc(`organizations/${ORG}/corrective_actions/${id}`).set({
        title: id, assignedTo: "fred", status,
        dueDate: Timestamp.fromDate(new Date(now.getTime() + due)),
      });
    await add("due-tomorrow", DAY);
    await add("overdue", -2 * DAY);
    await add("next-week", 7 * DAY);
    await add("done", -DAY, "completed");
    await db.doc(`organizations/${ORG}/incidents/i-1`).set({
      status: "underInvestigation", description: "Fell",
      reportingLevel: "lostTime",
      reportingSteps: [{
        id: "notify24h", label: "24-hour notification",
        dueAt: Timestamp.fromDate(new Date(now.getTime() - DAY)), doneAt: null,
      }],
    });
  });

  test("due soon / overdue actions and overdue reporting, once a day",
    async () => {
      await fns.remindOrganization(ORG, now);
      const fred = (await inbox("fred")).map((n) => n.title).sort();
      expect(fred).toEqual([
        "Corrective action OVERDUE", "Corrective action due soon",
      ]);
      expect((await inbox("eston")).map((n) => n.title))
        .toEqual(["Incident reporting OVERDUE"]);

      // Running again the same day sends nothing new.
      const before = (await allRecipients()).length;
      await fns.remindOrganization(ORG, now);
      expect((await allRecipients()).length).toBe(before);
    });
});
