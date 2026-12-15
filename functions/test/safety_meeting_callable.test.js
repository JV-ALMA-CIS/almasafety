/**
 * Business-logic tests for `safety_meeting_callable.ts` — recording the
 * weekly employee and monthly supervisory safety meetings. Run against the
 * Firestore emulator via `npm run test:callables`.
 */

const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");

const PROJECT_ID = "jva-safety-rules-test";
const ORG_A = "org-alpha";

let app;
let db;
let fns;

beforeAll(() => {
  process.env.GCLOUD_PROJECT = PROJECT_ID;
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
  }
  app = getApps()[0] ?? initializeApp({projectId: PROJECT_ID,
    storageBucket: `${PROJECT_ID}.appspot.com`});
  db = getFirestore(app);
  fns = require("../lib/safety_meeting_callable");
});

afterAll(async () => {
  if (app) await deleteApp(app);
});

async function clearFirestore() {
  const collections = await db.listCollections();
  await Promise.all(collections.map((c) => db.recursiveDelete(c)));
}

async function seedPerson(uid, role, siteIds = [], name = "Test User",
  {membershipStatus = "active", organizationId = ORG_A} = {}) {
  await db.doc(`users/${uid}`).set({
    uid,
    name,
    email: `${uid}@example.com`,
    accountStatus: "active",
  });
  await db.doc(`users/${uid}/memberships/${organizationId}`).set({
    organizationId,
    role,
    siteIds,
    status: membershipStatus,
  });
}

function today() {
  return new Date().toISOString().slice(0, 10);
}

function daysAgo(days) {
  return new Date(Date.now() - days * 24 * 60 * 60 * 1000)
    .toISOString().slice(0, 10);
}

function call(uid, data) {
  return {auth: {uid, token: {}}, data: {organizationId: ORG_A, ...data},
    rawRequest: {}};
}

function weekly(overrides = {}) {
  return {
    kind: "weeklyEmployee",
    siteId: "site-1",
    date: today(),
    topics: ["PPE", "Emergency numbers"],
    attendeeUids: ["worker-a"],
    ...overrides,
  };
}

async function getMeeting(id) {
  return (await db.doc(`organizations/${ORG_A}/safety_meetings/${id}`).get())
    .data();
}

beforeEach(async () => {
  await clearFirestore();
  await db.doc(`organizations/${ORG_A}/sites/site-1`).set({
    organizationId: ORG_A, projectId: "project-1", name: "Rosslyn Ridge",
  });
  await db.doc(`organizations/${ORG_A}/sites/site-2`).set({
    organizationId: ORG_A, projectId: "project-1", name: "Other site",
  });
  await seedPerson("manager-a", "siteManager", [], "Eston Gikonyo");
  await seedPerson("safety-officer-a", "safetyOfficer", [], "Sam Officer");
  await seedPerson("foreman-a", "foreman", ["site-1"], "Fred Foreman");
  await seedPerson("worker-a", "worker", ["site-1"], "Wanjiru Worker");
  await seedPerson("worker-b", "worker", ["site-1"], "Suspended Sam",
    {membershipStatus: "suspended"});
  await seedPerson("outsider", "worker", [], "Other Org",
    {organizationId: "org-beta"});
});

describe("weekly employee meeting", () => {
  test("the Safety Officer records one, with their own structured " +
    "subjects (titles + sub-points)", async () => {
    const {id} = await fns.recordSafetyMeeting.run(call("safety-officer-a",
      weekly({
        subjects: [{title: "Housecleaning",
          points: ["Clear exits", "Stack materials safely"]},
        {title: "PPE", points: []}],
        attendeeUids: ["worker-a", "manager-a"],
        otherAttendees: ["  Visiting electrician  ", ""],
        concerns: ["Extinguisher at gate missing"],
        notes: "Good turnout",
      })));
    const meeting = await getMeeting(id);
    expect(meeting).toMatchObject({
      kind: "weeklyEmployee",
      siteId: "site-1",
      siteName: "Rosslyn Ridge",
      date: today(),
      subjects: [{title: "Housecleaning",
        points: ["Clear exits", "Stack materials safely"]},
      {title: "PPE", points: []}],
      topics: ["Housecleaning", "PPE"],
      attendeeUids: ["worker-a", "manager-a"],
      attendeeNames: {"worker-a": "Wanjiru Worker",
        "manager-a": "Eston Gikonyo"},
      otherAttendees: ["Visiting electrician"],
      attendeeCount: 3,
      concerns: ["Extinguisher at gate missing"],
      notes: "Good turnout",
      facilitatorUid: "safety-officer-a",
      facilitatorName: "Sam Officer",
    });
    expect(meeting.createdAt).toBeDefined();
  });

  test("a Site Manager records none (the Safety Officer records both)",
    async () => {
      await expect(fns.recordSafetyMeeting.run(
        call("manager-a", weekly())
      )).rejects.toThrow(/permission/);
      await expect(fns.recordSafetyMeeting.run(
        call("foreman-a", weekly())
      )).rejects.toThrow(/permission/);
    });

  test("the Safety Officer can record one for any site", async () => {
    const {id} = await fns.recordSafetyMeeting.run(
      call("safety-officer-a", weekly({siteId: "site-2"}))
    );
    expect((await getMeeting(id)).siteName).toBe("Other site");
  });

  test("needs a site", async () => {
    await expect(fns.recordSafetyMeeting.run(
      call("safety-officer-a", weekly({siteId: null}))
    )).rejects.toThrow(/site/);
  });

  test("a Worker cannot record a meeting", async () => {
    await expect(fns.recordSafetyMeeting.run(call("worker-a", weekly())))
      .rejects.toThrow(/permission/);
  });

  test("attachments and signatures uploaded to the meeting folder are " +
    "verified and recorded; an unuploaded one is refused", async () => {
    const {getStorage} = require("firebase-admin/storage");
    const bucket = getStorage().bucket();
    const meetingId = "meeting-attachments-1";
    const prefix = `organizations/${ORG_A}/safety_meetings/${meetingId}/`;
    await bucket.file(`${prefix}signed-sheet.pdf`)
      .save("%PDF-fake", {contentType: "application/pdf"});
    await bucket.file(`${prefix}signature-wanjiru.png`)
      .save("png-bytes", {contentType: "image/png"});
    const {id} = await fns.recordSafetyMeeting.run(call("safety-officer-a",
      weekly({
        meetingId,
        attachments: [
          {fileName: "signed-sheet.pdf",
            path: `${prefix}signed-sheet.pdf`,
            contentType: "application/pdf"},
          {fileName: "signature-wanjiru.png",
            path: `${prefix}signature-wanjiru.png`,
            contentType: "image/png", kind: "signature",
            attendeeName: "Wanjiru Worker", attendeeUid: "worker-a"},
        ],
      })));
    expect(id).toBe(meetingId);
    const meeting = await getMeeting(id);
    expect(meeting.attachments).toHaveLength(2);
    expect(meeting.attachments.map((a) => a.kind))
      .toEqual(["document", "signature"]);
    expect(meeting.signatures).toEqual([{name: "Wanjiru Worker",
      uid: "worker-a", path: `${prefix}signature-wanjiru.png`,
      fileName: "signature-wanjiru.png"}]);
    await expect(fns.recordSafetyMeeting.run(call("safety-officer-a",
      weekly({meetingId: "meeting-attachments-2", attachments: [{
        fileName: "missing.pdf",
        path: "organizations/" + ORG_A + "/safety_meetings/" +
          "meeting-attachments-2/missing.pdf",
        contentType: "application/pdf"}]})))).rejects.toThrow(/not uploaded/);
  });
});

describe("monthly supervisory meeting", () => {
  test("the Safety Officer records one for every site (minutes + " +
    "signature sheet attachments)", async () => {
    const {id} = await fns.recordSafetyMeeting.run(call("safety-officer-a", {
      kind: "monthlySupervisory",
      date: today(),
      subjects: [{title: "Open deficiencies", points: ["Gate extinguisher"]}],
      attendeeUids: ["foreman-a"],
      notes: "Minutes: agreed actions and owners.",
    }));
    const meeting = await getMeeting(id);
    expect(meeting.siteId).toBeNull();
    expect(meeting.siteName).toBeNull();
    expect(meeting.kind).toBe("monthlySupervisory");
    expect(meeting.notes).toMatch(/Minutes/);
  });

  test("a Site Manager or Foreman cannot record one", async () => {
    for (const uid of ["manager-a", "foreman-a"]) {
      await expect(fns.recordSafetyMeeting.run(call(uid, {
        kind: "monthlySupervisory",
        siteId: "site-1",
        date: today(),
        topics: ["Open deficiencies"],
        attendeeUids: ["worker-a"],
      }))).rejects.toThrow(/permission/);
    }
  });
});

describe("validation", () => {
  test("needs at least one subject", async () => {
    await expect(fns.recordSafetyMeeting.run(
      call("safety-officer-a", weekly({topics: ["  "]}))
    )).rejects.toThrow(/subject/);
  });

  test("needs at least one attendee", async () => {
    await expect(fns.recordSafetyMeeting.run(
      call("safety-officer-a", weekly({attendeeUids: [], otherAttendees: []}))
    )).rejects.toThrow(/attended/);
  });

  test("someone without an account alone is enough", async () => {
    const {id} = await fns.recordSafetyMeeting.run(call("safety-officer-a",
      weekly({attendeeUids: [], otherAttendees: ["Site visitor"]})));
    expect((await getMeeting(id)).attendeeCount).toBe(1);
  });

  test("attendees must be active members of the organization", async () => {
    for (const uid of ["worker-b", "outsider", "nobody"]) {
      await expect(fns.recordSafetyMeeting.run(
        call("safety-officer-a", weekly({attendeeUids: [uid]}))
      )).rejects.toThrow(/attendees/);
    }
  });

  test("rejects an unknown kind", async () => {
    await expect(fns.recordSafetyMeeting.run(
      call("safety-officer-a", weekly({kind: "daily"}))
    )).rejects.toThrow(/kind/);
  });

  test("dates: not in the future, not too old, real dates only", async () => {
    const future = new Date(Date.now() + 3 * 24 * 60 * 60 * 1000)
      .toISOString().slice(0, 10);
    for (const date of [future, daysAgo(40), "2026-02-30", "13/10/2026"]) {
      await expect(fns.recordSafetyMeeting.run(
        call("safety-officer-a", weekly({date}))
      )).rejects.toThrow();
    }
    const {id} = await fns.recordSafetyMeeting.run(
      call("safety-officer-a", weekly({date: daysAgo(6)}))
    );
    expect((await getMeeting(id)).date).toBe(daysAgo(6));
  });

  test("an unknown site is refused", async () => {
    await expect(fns.recordSafetyMeeting.run(
      call("safety-officer-a", weekly({siteId: "site-x"}))
    )).rejects.toThrow(/site/);
  });
});

describe("monthly structured minutes", () => {
  const minutes = {
    items: [{title: "Scaffold ties", discussed: "Missing ties",
      decision: "Replace before loading"}],
    actions: [{text: "Replace ties", ownerUid: "manager-a",
      dueDate: "2099-01-15"}],
    mattersArising: "Crane hire delayed",
    nextMeetingDate: "2099-02-01",
  };

  test("stored on the monthly meeting, owner name filled from " +
    "the attendee", async () => {
    const {id} = await fns.recordSafetyMeeting.run(
      call("safety-officer-a", weekly({
        kind: "monthlySupervisory",
        siteId: "site-1",
        attendeeUids: ["manager-a", "foreman-a"],
        minutes,
      })));
    const meeting = await getMeeting(id);
    expect(meeting.minutes).toMatchObject({
      items: [{title: "Scaffold ties", discussed: "Missing ties",
        decision: "Replace before loading"}],
      actions: [{text: "Replace ties", ownerUid: "manager-a",
        ownerName: "Eston Gikonyo", dueDate: "2099-01-15"}],
      mattersArising: "Crane hire delayed",
      nextMeetingDate: "2099-02-01",
    });
  });

  test("weekly meetings refuse minutes", async () => {
    await expect(fns.recordSafetyMeeting.run(
      call("safety-officer-a", weekly({minutes}))
    )).rejects.toThrow(/monthly/);
  });

  test("an action owner must have attended", async () => {
    await expect(fns.recordSafetyMeeting.run(
      call("safety-officer-a", weekly({
        kind: "monthlySupervisory",
        siteId: "site-1",
        attendeeUids: ["manager-a"],
        minutes: {actions: [{text: "Do it", ownerUid: "foreman-a"}]},
      }))
    )).rejects.toThrow(/attended/);
  });
});
