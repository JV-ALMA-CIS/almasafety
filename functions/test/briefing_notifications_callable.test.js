/**
 * Tests for `briefing_notifications.ts` — the new-briefing and
 * video-published notices, and the daily outstanding-briefing and Daily
 * Safety Meeting reminders: who receives them, nobody else, at most once
 * (fixed ids), and that sending one never touches acknowledgement or
 * attendance. Handlers are called directly against the Firestore emulator.
 */

const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");

const PROJECT_ID = "jva-safety-rules-test";
const ORG = "org-alpha";
const SITE = "site-1";
const PLAN = "plan-1";
const BASE = "v2";
// Thursday 3 Dec 2026, 06:00 in Nairobi (UTC+3).
const NOW = new Date("2026-12-03T03:00:00Z");
const TODAY = "2026-12-03";
const WEEK = `${SITE}_2026-11-30`;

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
  fns = require("../lib/briefing_notifications");
});

afterAll(async () => {
  if (app) await deleteApp(app);
});

const org = `organizations/${ORG}`;

async function clearFirestore() {
  const collections = await db.listCollections();
  await Promise.all(collections.map((c) => db.recursiveDelete(c)));
}

async function seedMember(uid, role, siteIds = [SITE], extra = {}) {
  await db.doc(`users/${uid}`).set({uid, accountStatus: "active",
    ...(extra.profile ?? {})});
  await db.doc(`users/${uid}/memberships/${ORG}`).set({
    organizationId: ORG, role, siteIds, status: extra.status ?? "active",
  });
}

async function inbox(uid) {
  const s = await db.collection(`${org}/notifications`)
    .where("recipientUid", "==", uid).get();
  return s.docs.map((d) => d.data());
}

async function allNotifications() {
  const s = await db.collection(`${org}/notifications`).get();
  return s.docs.map((d) => d.data());
}

function requirement(worker, activity = "act-1", extra = {}) {
  return {organizationId: ORG, siteId: SITE, planId: PLAN,
    baselineVersionId: BASE, activityItemId: activity, workerUid: worker,
    reason: "scheduled", status: "required", entryIds: ["e1"], ...extra};
}

async function seedRequirement(worker, activity = "act-1", extra = {}) {
  const id = `${BASE}_${activity}_${worker}`;
  await db.doc(`${org}/briefing_requirements/${id}`)
    .set(requirement(worker, activity, extra));
  return id;
}

async function seedSchedule({status = "issued", days = [TODAY],
  crew = ["wanjiru"], activity = "act-1"} = {}) {
  await db.doc(`${org}/work_schedules/${WEEK}`).set({
    organizationId: ORG, siteId: SITE, weekStart: "2026-11-30", status,
  });
  await db.doc(`${org}/work_schedules/${WEEK}/entries/e1`).set({
    status: "scheduled", activityItemId: activity,
    activityName: "Roof sheet removal", baselineVersionId: BASE,
    foremanUid: "fred", crewUids: crew, days, sequence: 1,
  });
}

beforeEach(async () => {
  await clearFirestore();
  await db.doc(`${org}/sites/${SITE}`).set({organizationId: ORG,
    name: "House 514", activeBaseline: {planId: PLAN, versionId: BASE}});
  await db.doc(`${org}/safety_plans/${PLAN}/versions/${BASE}/items/act-1`)
    .set({type: "activity", fields: {name: "Roof sheet removal"}});
  await seedMember("admin-1", "admin", []);
  await seedMember("eston", "siteManager", []);
  await seedMember("fred", "foreman");
  await seedMember("wanjiru", "worker");
  await seedMember("otieno", "worker");
  await seedMember("gone", "worker", [SITE], {status: "removed"});
});

describe("new briefing requirement", () => {
  test("notifies only that worker, routed to Briefings", async () => {
    const id = await seedRequirement("wanjiru");
    expect(await fns.briefingRequirementCreated(ORG, id,
      requirement("wanjiru"))).toBe(1);
    const all = await allNotifications();
    expect(all).toHaveLength(1);
    const [n] = all;
    expect(n.recipientUid).toBe("wanjiru");
    expect(n.type).toBe("safetyLearning");
    expect(n.relatedEntityType).toBe("briefing");
    expect(n.relatedEntityId).toBe(id);
    expect(n.message).toContain("Roof sheet removal");
    expect(n.isRead).toBe(false);
  });

  test("a repeated trigger does not duplicate it", async () => {
    const id = await seedRequirement("wanjiru");
    await fns.briefingRequirementCreated(ORG, id, requirement("wanjiru"));
    await fns.briefingRequirementCreated(ORG, id, requirement("wanjiru"));
    expect(await inbox("wanjiru")).toHaveLength(1);
  });

  test("nothing for a removed member or a non-required record",
    async () => {
      await fns.briefingRequirementCreated(ORG, "x", requirement("gone"));
      await fns.briefingRequirementCreated(ORG, "y",
        requirement("otieno", "act-1", {status: "satisfied"}));
      expect(await allNotifications()).toHaveLength(0);
    });

  test("never acknowledges the briefing", async () => {
    const id = await seedRequirement("wanjiru");
    await fns.briefingRequirementCreated(ORG, id, requirement("wanjiru"));
    const r = (await db.doc(`${org}/briefing_requirements/${id}`).get())
      .data();
    expect(r.status).toBe("required");
    expect(r.acknowledgedAt).toBeUndefined();
  });
});

describe("video version published", () => {
  beforeEach(async () => {
    await db.doc(`${org}/learning_videos/vid-1`).set({
      title: "Working at height", activityItemIds: ["act-1"],
    });
  });

  const version = {status: "published", activityItemIds: ["act-1"],
    briefBaselineVersionId: BASE, coveredBaselineVersionIds: [BASE]};

  test("notifies workers still needing the covered briefing", async () => {
    await seedRequirement("wanjiru");
    await seedRequirement("otieno", "act-2");
    await seedRequirement("fred", "act-1", {status: "satisfied"});
    await db.doc(`${org}/briefing_requirements/v1_act-1_gone`)
      .set(requirement("gone", "act-1", {baselineVersionId: "v1"}));
    expect(await fns.videoVersionPublished(ORG, "vid-1", "ver-1", version))
      .toBe(1);
    const all = await allNotifications();
    expect(all.map((n) => n.recipientUid)).toEqual(["wanjiru"]);
    expect(all[0].message).toContain("Working at height");
    expect(all[0].relatedEntityType).toBe("briefing");
  });

  test("once per version and worker", async () => {
    await seedRequirement("wanjiru");
    await fns.videoVersionPublished(ORG, "vid-1", "ver-1", version);
    await fns.videoVersionPublished(ORG, "vid-1", "ver-1", version);
    expect(await inbox("wanjiru")).toHaveLength(1);
  });

  test("never to the Admin", async () => {
    await seedRequirement("admin-1");
    expect(await fns.videoVersionPublished(ORG, "vid-1", "ver-1", version))
      .toBe(0);
  });
});

describe("daily reminders", () => {
  test("outstanding briefing → the scheduled worker, once a day",
    async () => {
      await seedSchedule();
      await seedRequirement("wanjiru");
      await seedRequirement("otieno"); // not scheduled any more
      await fns.remindBriefingsAndMeetings(ORG, NOW);
      await fns.remindBriefingsAndMeetings(ORG, NOW);
      const mine = (await inbox("wanjiru"))
        .filter((n) => n.relatedEntityType === "briefing");
      expect(mine).toHaveLength(1);
      expect(mine[0].title).toBe("Safety briefing still to do");
      expect(await inbox("otieno")).toHaveLength(0);
    });

  test("no briefing reminder for a superseded baseline", async () => {
    await seedSchedule();
    await db.doc(`${org}/briefing_requirements/v1_act-1_wanjiru`)
      .set(requirement("wanjiru", "act-1", {baselineVersionId: "v1"}));
    await fns.remindBriefingsAndMeetings(ORG, NOW);
    expect((await inbox("wanjiru"))
      .filter((n) => n.relatedEntityType === "briefing")).toHaveLength(0);
  });

  test("today's meeting → the Foreman, once, until completed", async () => {
    await seedSchedule();
    await fns.remindBriefingsAndMeetings(ORG, NOW);
    await fns.remindBriefingsAndMeetings(ORG, NOW);
    const meeting = (await inbox("fred"))
      .filter((n) => n.type === "safetyMeeting");
    expect(meeting).toHaveLength(1);
    expect(meeting[0].relatedEntityType).toBe("dailySafetyMeeting");
    expect(meeting[0].relatedEntityId)
      .toBe(`sched-${SITE}-${TODAY}-fred`);
    // Workers are not sent the Foreman's meeting reminder.
    expect((await inbox("wanjiru"))
      .filter((n) => n.type === "safetyMeeting")).toHaveLength(0);
  });

  test("no meeting reminder once completed, or without issued work",
    async () => {
      await seedSchedule();
      await db.doc(`${org}/daily_safety_meetings/sched-${SITE}-${TODAY}-fred`)
        .set({status: "completed"});
      await fns.remindBriefingsAndMeetings(ORG, NOW);
      expect((await inbox("fred"))
        .filter((n) => n.type === "safetyMeeting")).toHaveLength(0);

      await clearFirestore();
      await db.doc(`${org}/sites/${SITE}`).set({name: "House 514"});
      await seedMember("fred", "foreman");
      await seedSchedule({status: "draft"});
      await fns.remindBriefingsAndMeetings(ORG, NOW);
      expect(await inbox("fred")).toHaveLength(0);
    });

  test("a reminder never records attendance", async () => {
    await seedSchedule();
    await fns.remindBriefingsAndMeetings(ORG, NOW);
    const m = await db.doc(
      `${org}/daily_safety_meetings/sched-${SITE}-${TODAY}-fred`).get();
    expect(m.exists).toBe(false);
  });
});
