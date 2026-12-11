/**
 * CLIENT QUERY SMOKE TEST — replays, against `firestore.rules` in the
 * emulator, the exact Firestore reads the app's Worker and Foreman screens
 * issue (same collection, filters and ordering as the repositories in
 * `lib/features/<feature>/data/`). Each row names the screen that issues
 * the read, so a rules change that would break a screen fails here.
 *
 * LIMIT (measured 2026-12-09): the emulator accepts list queries that
 * production's static rule prover may reject (it passed a
 * `siteIds.hasAny([resource.data.siteId])` list query that a code comment
 * in site_repository.dart records as rejected in production). A pass here
 * proves the rule LOGIC, not production list-query acceptance.
 *
 * PHASE 3 (2026-12-09): Foremen read operational records only at their
 * own sites, and Workers read alerts and AHAs only for their own sites, so
 * those screens issue one `siteId ==` query per site (merged on the
 * client). Site Managers keep organization-wide reads.
 *
 * SYNTHETIC data only.
 */

const fs = require("fs");
const path = require("path");
const {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} = require("@firebase/rules-unit-testing");

const PROJECT_ID = "jva-safety-smoke";
const ORG = "org-a";
const OTHER_ORG = "org-b";
const O = `organizations/${ORG}`;
const DAY = "2026-12-09";
const MONTH = "2026-12";

let testEnv;

function emulatorAddress() {
  const raw = process.env.FIRESTORE_EMULATOR_HOST ?? "127.0.0.1:8080";
  const [host, port] = raw.split(":");
  return {host, port: Number(port)};
}

const at = new Date("2026-12-09T06:00:00Z");

beforeAll(async () => {
  const {host, port} = emulatorAddress();
  testEnv = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: {
      rules: fs.readFileSync(path.resolve(__dirname, "../../firestore.rules"),
        "utf8"),
      host, port,
    },
  });
  await testEnv.clearFirestore();
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    const person = (uid, role, siteIds) => Promise.all([
      db.doc(`users/${uid}`).set({uid, name: uid, email: `${uid}@x.test`,
        accountStatus: "active"}),
      db.doc(`users/${uid}/memberships/${ORG}`).set({organizationId: ORG,
        role, siteIds, status: "active"}),
    ]);
    await person("worker-w", "worker", ["site-1"]);
    await person("foreman-f", "foreman", ["site-1"]);
    await person("manager-m", "siteManager", []);
    await db.doc(O).set({name: "SYNTHETIC Org"});
    await db.doc(`organizations/${OTHER_ORG}`).set({name: "Other"});
    await db.doc(`${O}/projects/project-1`).set({organizationId: ORG});
    await db.doc(`${O}/projects/project-2`).set({organizationId: ORG});
    for (const [site, project] of [["site-1", "project-1"],
      ["site-2", "project-2"]]) {
      const base = {organizationId: ORG, projectId: project, siteId: site,
        createdAt: at};
      await db.doc(`${O}/sites/${site}`).set({organizationId: ORG,
        projectId: project, name: site});
      await db.doc(`${O}/activities/act-${site}`).set(base);
      await db.doc(`${O}/hazards/hz-${site}`).set({...base,
        reportedByUid: site === "site-1" ? "worker-w" : "someone"});
      await db.doc(`${O}/incidents/in-${site}`).set({...base,
        reportedByUid: site === "site-1" ? "worker-w" : "someone"});
      await db.doc(`${O}/corrective_actions/ca-${site}`).set({...base,
        assignedTo: site === "site-1" ? "worker-w" : "someone",
        meetingId: `m-${site}`, status: "open"});
      await db.doc(`${O}/safety_alerts/al-${site}`).set(base);
      await db.doc(`${O}/risk_assessments/ra-${site}`).set(base);
      await db.doc(`${O}/inspections/insp-${site}`).set({...base,
        startedAt: at});
      await db.doc(`${O}/safety_meetings/sm-${site}`).set({...base,
        date: DAY});
      await db.doc(`${O}/man_hours/mh-${site}`).set({...base, month: MONTH});
      await db.doc(`${O}/daily_safety_meetings/m-${site}`).set({...base,
        foremanId: site === "site-1" ? "foreman-f" : "someone",
        date: DAY, status: "completed"});
      await db.doc(`${O}/daily_safety_meetings/m-${site}/attendance/` +
        "worker-w").set({workerId: "worker-w"});
    }
    await db.doc(`${O}/safety_meetings/sm-all`).set({organizationId: ORG,
      siteId: null, date: DAY, createdAt: at});
    await db.doc(`${O}/corrective_actions/ca-foreman-elsewhere`).set({
      organizationId: ORG, siteId: "site-2", assignedTo: "foreman-f",
      status: "open", createdAt: at});
    await db.doc(`${O}/man_hours_reports/${MONTH}`).set({month: MONTH});
    await db.doc(`${O}/inspection_templates/t-1`).set({name: "Daily"});
    await db.doc(`${O}/safety_meeting_points/p-1`).set({status: "active"});
    await db.doc(`${O}/notifications/n-w`).set({recipientUid: "worker-w",
      organizationId: ORG, isRead: false, createdAt: at});
    await db.doc(`${O}/audit_logs/log-1`).set({organizationId: ORG});
    await db.doc(`organizations/${OTHER_ORG}/hazards/x`).set({siteId: "s"});
  });
});

afterAll(async () => {
  if (testEnv) await testEnv.cleanup();
});

const as = (uid) => testEnv.authenticatedContext(uid,
  {email: `${uid}@x.test`, email_verified: true}).firestore();
const col = (db, name) => db.collection(`${O}/${name}`);

/** [screen, read, expected] for one role. */
const WORKER = [
  ["Session: own profile", (db) => db.doc("users/worker-w").get(), true],
  ["Session: own memberships",
    (db) => db.collection("users/worker-w/memberships").get(), true],
  ["Session: organization", (db) => db.doc(O).get(), true],
  ["Projects list", (db) => col(db, "projects").get(), true],
  ["Own site", (db) => db.doc(`${O}/sites/site-1`).get(), true],
  ["Another project's site", (db) => db.doc(`${O}/sites/site-2`).get(),
    false],
  ["Own-site activity", (db) => db.doc(`${O}/activities/act-site-1`).get(),
    true],
  ["My Hazards / dashboard", (db) => col(db, "hazards")
    .where("reportedByUid", "==", "worker-w").orderBy("createdAt", "desc")
    .get(), true],
  ["My Incident Reports", (db) => col(db, "incidents")
    .where("reportedByUid", "==", "worker-w").orderBy("createdAt", "desc")
    .get(), true],
  ["My Corrective Actions", (db) => col(db, "corrective_actions")
    .where("assignedTo", "==", "worker-w").get(), true],
  ["Notifications inbox", (db) => col(db, "notifications")
    .where("recipientUid", "==", "worker-w").orderBy("createdAt", "desc")
    .get(), true],
  ["Unread badge", (db) => col(db, "notifications")
    .where("recipientUid", "==", "worker-w").where("isRead", "==", false)
    .get(), true],
  ["Today's meeting card", (db) => col(db, "daily_safety_meetings")
    .where("siteId", "==", "site-1").where("date", "==", DAY).get(), true],
  ["Own attendance", (db) => db.doc(`${O}/daily_safety_meetings/m-site-1/` +
    "attendance/worker-w").get(), true],
  ["Safety Alerts (own site)", (db) => col(db, "safety_alerts")
    .where("siteId", "==", "site-1").get(), true],
  ["Risk Assessments (own site)", (db) => col(db, "risk_assessments")
    .where("siteId", "==", "site-1").get(), true],
  ["Meeting points", (db) => col(db, "safety_meeting_points")
    .where("status", "==", "active").get(), true],
  // Must stay closed.
  ["(denied) every hazard", (db) => col(db, "hazards").get(), false],
  ["(denied) another project's hazard",
    (db) => db.doc(`${O}/hazards/hz-site-2`).get(), false],
  ["(denied) every corrective action",
    (db) => col(db, "corrective_actions").get(), false],
  ["(denied) every incident", (db) => col(db, "incidents").get(), false],
  ["(denied) every alert", (db) => col(db, "safety_alerts").get(), false],
  ["(denied) another site's alert",
    (db) => db.doc(`${O}/safety_alerts/al-site-2`).get(), false],
  ["(denied) every AHA", (db) => col(db, "risk_assessments").get(), false],
  ["(denied) another site's AHA",
    (db) => db.doc(`${O}/risk_assessments/ra-site-2`).get(), false],
  ["(denied) man-hours", (db) => col(db, "man_hours")
    .where("month", "==", MONTH).get(), false],
  ["(denied) inspections", (db) => col(db, "inspections").get(), false],
  ["(denied) org audit log", (db) => col(db, "audit_logs").get(), false],
  ["(denied) another organization",
    (db) => db.collection(`organizations/${OTHER_ORG}/hazards`).get(),
    false],
];

const FOREMAN = [
  ["Session: own memberships",
    (db) => db.collection("users/foreman-f/memberships").get(), true],
  ["Own site", (db) => db.doc(`${O}/sites/site-1`).get(), true],
  ["Hazards (per own site)", (db) => col(db, "hazards")
    .where("siteId", "==", "site-1").orderBy("createdAt", "desc").get(),
  true],
  ["Corrective actions (per own site)", (db) => col(db, "corrective_actions")
    .where("siteId", "==", "site-1").get(), true],
  ["Corrective actions assigned to me (any site)",
    (db) => col(db, "corrective_actions")
      .where("assignedTo", "==", "foreman-f").get(), true],
  ["Meeting: its actions (with site)", (db) => col(db, "corrective_actions")
    .where("meetingId", "==", "m-site-1").where("siteId", "==", "site-1")
    .get(), true],
  ["Incidents (per own site)", (db) => col(db, "incidents")
    .where("siteId", "==", "site-1").get(), true],
  ["Incident: its actions (with site)", (db) => col(db, "corrective_actions")
    .where("incidentId", "==", "in-site-1").where("siteId", "==", "site-1")
    .get(), true],
  ["Inspections (per own site)", (db) => col(db, "inspections")
    .where("siteId", "==", "site-1").get(), true],
  ["Inspection templates (org library)",
    (db) => col(db, "inspection_templates").get(), true],
  ["Weekly meetings (per own site)", (db) => col(db, "safety_meetings")
    .where("siteId", "==", "site-1").get(), true],
  ["Monthly all-sites meetings", (db) => col(db, "safety_meetings")
    .where("siteId", "==", null).get(), true],
  ["What's due: man-hours (per own site)", (db) => col(db, "man_hours")
    .where("siteId", "==", "site-1").where("month", "==", MONTH).get(), true],
  ["What's due: man-hours report",
    (db) => db.doc(`${O}/man_hours_reports/${MONTH}`).get(), true],
  ["Today's meeting (own)", (db) => col(db, "daily_safety_meetings")
    .where("foremanId", "==", "foreman-f").where("siteId", "==", "site-1")
    .where("date", "==", DAY).get(), true],
  ["Meeting history (own)", (db) => col(db, "daily_safety_meetings")
    .where("foremanId", "==", "foreman-f").orderBy("date", "desc").get(),
  true],
  ["Own meeting attendance", (db) => db.collection(
    `${O}/daily_safety_meetings/m-site-1/attendance`).get(), true],
  ["Safety Alerts (own site)", (db) => col(db, "safety_alerts")
    .where("siteId", "==", "site-1").get(), true],
  ["Risk Assessments (own site)", (db) => col(db, "risk_assessments")
    .where("siteId", "==", "site-1").get(), true],
  // Must stay closed: other sites and organization-wide listings.
  ["(denied) every hazard", (db) => col(db, "hazards")
    .orderBy("createdAt", "desc").get(), false],
  ["(denied) another site's hazard",
    (db) => db.doc(`${O}/hazards/hz-site-2`).get(), false],
  ["(denied) every corrective action",
    (db) => col(db, "corrective_actions").get(), false],
  ["(denied) a meeting's actions without site",
    (db) => col(db, "corrective_actions")
      .where("meetingId", "==", "m-site-1").get(), false],
  ["(denied) every incident", (db) => col(db, "incidents")
    .orderBy("createdAt", "desc").get(), false],
  ["(denied) another site's incident",
    (db) => db.doc(`${O}/incidents/in-site-2`).get(), false],
  ["(denied) every inspection", (db) => col(db, "inspections")
    .orderBy("startedAt", "desc").get(), false],
  ["(denied) every weekly meeting", (db) => col(db, "safety_meetings")
    .orderBy("date", "desc").get(), false],
  ["(denied) another site's man-hours",
    (db) => db.doc(`${O}/man_hours/mh-site-2`).get(), false],
  ["(denied) every month's man-hours", (db) => col(db, "man_hours")
    .where("month", "==", MONTH).get(), false],
  ["(denied) every alert", (db) => col(db, "safety_alerts").get(), false],
  ["(denied) every AHA", (db) => col(db, "risk_assessments").get(), false],
  ["(denied) another Foreman's meeting",
    (db) => db.doc(`${O}/daily_safety_meetings/m-site-2`).get(), false],
  ["(denied) org audit log", (db) => col(db, "audit_logs").get(), false],
  ["(denied) another organization",
    (db) => db.collection(`organizations/${OTHER_ORG}/hazards`).get(),
    false],
];

// Site Managers keep organization-wide reads (unchanged by Phase 3).
const SITE_MANAGER = [
  ["Hazards (org-wide)", (db) => col(db, "hazards")
    .orderBy("createdAt", "desc").get(), true],
  ["Corrective actions (org-wide)",
    (db) => col(db, "corrective_actions").get(), true],
  ["Incidents (org-wide)", (db) => col(db, "incidents")
    .orderBy("createdAt", "desc").get(), true],
  ["Inspections (org-wide)", (db) => col(db, "inspections")
    .orderBy("startedAt", "desc").get(), true],
  ["Meetings (org-wide)", (db) => col(db, "safety_meetings")
    .orderBy("date", "desc").get(), true],
  ["Man-hours (org-wide)", (db) => col(db, "man_hours")
    .where("month", "==", MONTH).get(), true],
  ["Alerts (org-wide)", (db) => col(db, "safety_alerts").get(), true],
  ["AHAs (org-wide)", (db) => col(db, "risk_assessments").get(), true],
];

for (const [role, uid, rows] of [["Worker", "worker-w", WORKER],
  ["Foreman", "foreman-f", FOREMAN],
  ["Site Manager", "manager-m", SITE_MANAGER]]) {
  describe(`${role} screens`, () => {
    for (const [screen, read, allowed] of rows) {
      test(`${allowed ? "allows" : "denies"}: ${screen}`, () =>
        (allowed ? assertSucceeds : assertFails)(read(as(uid))));
    }
  });
}
