/**
 * R4/P5 completion (Area D) — review and publication of Daily Safety
 * Meetings, and organisation-wide missing/overdue detection.
 *
 * SUBMISSIONS (immutable history). Every completion of a meeting writes
 * `daily_safety_meetings/{id}/submissions/{n}` (n = 1, 2, …): a snapshot
 * of the meeting as submitted — its fields, attendance, concerns, topics
 * and evidence metadata — with who submitted it and when. Submissions are
 * never updated or deleted (rules deny every client write; no callable
 * changes them). See [snapshotSubmission], called by
 * `completeDailySafetyMeeting`.
 *
 * PUBLICATION (Safety Officer). The JV ALMA Safety Officer reviews a
 * SUBMITTED meeting first: they may edit the recorder's summary/topics
 * and add evidence through the ordinary meeting callables (audited), and
 * then PUBLISH it ([publishDailySafetyMeeting]) — which freezes a
 * `publications/{n}` snapshot of the meeting exactly as published, the
 * permanent evidence copy of record. Publishing is the handoff to the
 * Site Manager; before it, the meeting is still the recorder's (and the
 * Safety Officer's) to correct.
 *
 * RETURN FOR CORRECTION / ACCEPTANCE (Site Manager). A Site Manager may
 * return a PUBLISHED meeting to its recorder with a reason
 * ([returnMeetingForCorrection]). The meeting goes back to `inProgress`
 * with `correction` {reason, returnedBy, returnedAt, submissionNumber};
 * the reason is also appended to the append-only `returns` list. The
 * recorder corrects it with the ordinary meeting callables — every
 * change is audited — and completes it again, which writes the next
 * submission (resubmission). The Safety Officer publishes again, and the
 * Site Manager then accepts ([acceptMeetingReview]). The original
 * submission, each publication, the reviewer, the reason, every change
 * and every resubmission therefore remain on record. Nothing is edited
 * silently, and nothing is ever deleted.
 *
 * WHO. Publication: Safety Officer only. Return/acceptance: Site
 * Manager only, and only once published. The Admin has no operational
 * access; a Foreman cannot review their own meeting (a Safety Officer
 * who recorded the meeting themselves — the foreman-unavailable case —
 * may still publish it).
 *
 * MISSING / OVERDUE ([getMeetingOversight]). Expected meetings come from
 * the R3 schedule: one per site, Foreman and day on which that Foreman has
 * scheduled work (P5's meeting identity). There is no separate working
 * calendar in the platform: the days the Site Manager scheduled ARE the
 * working days. A past day with no meeting is `missing`; a past day whose
 * meeting was never completed is `overdue`; today with none yet is
 * `notStarted`. Shifts and distinct crews under one Foreman are not
 * modelled: D-17 (closed 2026-12-02 for the current scope) approves one
 * routine meeting per site, Foreman and day. Emergency-response meetings
 * are not routine meetings and are not expected here.
 */

import {FieldValue, Timestamp, getFirestore} from "firebase-admin/firestore";
import {CallableRequest, HttpsError, onCall} from "firebase-functions/v2/https";
import {scheduledMeetingId} from "./field_operations";
import {meetingAuditEntry} from "./meeting_audit";
import {addDays} from "./learning_assignments";
import {mondayOf, siteTimeZone, todayInSiteZone} from "./schedule_model";

type Data = FirebaseFirestore.DocumentData;
const ID_RE = /^[A-Za-z0-9_-]{1,160}$/;

/**
 * The opaque refusal.
 *
 * @return {HttpsError} permission-denied.
 */
function denied(): HttpsError {
  return new HttpsError("permission-denied",
    "You do not have permission to do that.");
}

/**
 * A required identifier.
 *
 * @param {CallableRequest} request the request.
 * @param {string} field the field.
 * @return {string} the value.
 */
function idArg(request: CallableRequest, field: string): string {
  const v = (request.data ?? {})[field];
  if (typeof v !== "string" || !ID_RE.test(v)) {
    throw new HttpsError("invalid-argument", `${field} is required.`);
  }
  return v;
}

/**
 * The caller's active role in [organizationId], or a refusal.
 *
 * @param {CallableRequest} request the request.
 * @param {string} organizationId the organization.
 * @param {string[]} roles the roles allowed.
 * @return {Promise<object>} uid and role.
 */
async function requireRole(request: CallableRequest, organizationId: string,
  roles: string[]): Promise<{uid: string; role: string}> {
  const uid = request.auth?.uid;
  if (!uid) throw denied();
  const db = getFirestore();
  const [profile, membership] = await Promise.all([
    db.doc(`users/${uid}`).get(),
    db.doc(`users/${uid}/memberships/${organizationId}`).get(),
  ]);
  const m = membership.data();
  if (profile.data()?.accountStatus !== "active" || m?.status !== "active" ||
    !roles.includes(String(m.role))) {
    throw denied();
  }
  return {uid, role: String(m.role)};
}

/**
 * Reads everything a submission snapshot holds. Call BEFORE writing.
 *
 * @param {string} organizationId the organization.
 * @param {string} meetingId the meeting.
 * @return {Promise<object>} the subcollection contents.
 */
export async function readSubmissionParts(organizationId: string,
  meetingId: string): Promise<Record<string, Data[]>> {
  const base = getFirestore().doc(
    `organizations/${organizationId}/daily_safety_meetings/${meetingId}`);
  const parts: Record<string, Data[]> = {};
  for (const name of ["attendance", "concerns", "foreman_points",
    "point_notes", "evidence"]) {
    parts[name] = (await base.collection(name).get()).docs
      .map((d) => ({id: d.id, ...d.data()}));
  }
  return parts;
}

/** Meeting fields copied into a submission. */
const SNAPSHOT_FIELDS = ["siteId", "projectId", "date", "foremanId",
  "startedLocalTime", "summary", "activityIds", "meetingPointIds",
  "ahaIds", "baselineAhaIds", "scheduleEntryIds", "scheduleLinks",
  "supplementaryBriefings", "concernCount", "foremanPointCount", "source",
  "safetyOfficerName"];

/**
 * Adds the next submission snapshot, and the meeting's review state, to
 * [batch]. Called by `completeDailySafetyMeeting`.
 *
 * @param {FirebaseFirestore.WriteBatch} batch the completion batch.
 * @param {object} args what to snapshot.
 * @param {string} args.organizationId the organization.
 * @param {string} args.meetingId the meeting.
 * @param {Data} args.meeting the meeting as stored before completion.
 * @param {object} args.completion the completion's own fields.
 * @param {object} args.parts from [readSubmissionParts].
 * @param {string} args.submittedBy the Foreman.
 * @return {object} the meeting fields to set, and the submission number.
 */
export function snapshotSubmission(batch: FirebaseFirestore.WriteBatch,
  args: {organizationId: string; meetingId: string; meeting: Data;
    completion: Data; parts: Record<string, Data[]>; submittedBy: string}):
  {update: Data; submissionNumber: number; resubmission: boolean} {
  const previous = typeof args.meeting.submissionCount === "number" ?
    args.meeting.submissionCount : 0;
  const n = previous + 1;
  const fields: Data = {};
  for (const f of SNAPSHOT_FIELDS) {
    if (args.meeting[f] !== undefined) fields[f] = args.meeting[f];
  }
  const ref = getFirestore().doc(`organizations/${args.organizationId}/` +
    `daily_safety_meetings/${args.meetingId}/submissions/${n}`);
  batch.create(ref, {
    submissionNumber: n,
    submittedBy: args.submittedBy,
    submittedAt: FieldValue.serverTimestamp(),
    // The correction this submission answers (null for the first).
    answersCorrection: args.meeting.correction ?? null,
    meeting: {...fields, ...args.completion},
    ...args.parts,
  });
  return {
    submissionNumber: n,
    resubmission: n > 1,
    update: {
      submissionCount: n,
      correction: null,
      review: {state: "submitted", submissionNumber: n, by: null, at: null},
    },
  };
}

/**
 * Safety Officer: publishes a SUBMITTED meeting to the Site Manager.
 *
 * Freezes a `publications/{submissionNumber}` snapshot of the meeting
 * exactly as published (the Safety Officer's edits and added evidence
 * included) — the evidence copy kept if the meeting is ever disputed —
 * and moves the review state to `published`. From this moment the
 * recorder can no longer edit the meeting (see `assertMeetingEditable`
 * in `daily_safety_meeting_callable.ts`); evidence may still be added.
 * A Safety Officer who recorded the meeting themself (the foreman is
 * unavailable case) may publish their own: publication is a safety
 * attestation, not a peer review.
 */
export const publishDailySafetyMeeting = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const meetingId = idArg(request, "meetingId");
  const {uid} = await requireRole(request, organizationId,
    ["safetyOfficer"]);
  const db = getFirestore();
  const ref = db.doc(`organizations/${organizationId}/` +
    `daily_safety_meetings/${meetingId}`);
  const parts = await readSubmissionParts(organizationId, meetingId);
  await db.runTransaction(async (tx) => {
    const m = (await tx.get(ref)).data();
    if (!m) throw new HttpsError("not-found", "That meeting does not exist.");
    if (m.status !== "completed" || m.review?.state !== "submitted") {
      throw new HttpsError("failed-precondition",
        "Only a submitted meeting awaiting Safety Officer review can be " +
        "published.");
    }
    const submissionNumber = m.review.submissionNumber ??
      m.submissionCount ?? 1;
    const at = Timestamp.now();
    const fields: Data = {};
    for (const f of SNAPSHOT_FIELDS) {
      if (m[f] !== undefined) fields[f] = m[f];
    }
    tx.create(ref.collection("publications").doc(String(submissionNumber)), {
      publicationNumber: submissionNumber,
      submissionNumber,
      publishedBy: uid,
      publishedAt: at,
      meeting: {...fields, status: m.status,
        summary: m.summary ?? null},
      ...parts,
    });
    tx.update(ref, {review: {state: "published", submissionNumber,
      by: uid, at, publishedBy: uid, publishedAt: at}});
    const audit = meetingAuditEntry({organizationId, meetingId,
      actorUid: uid, action: "meeting.published",
      metadata: {submissionNumber}});
    tx.set(audit.ref, audit.data);
  });
  return {meetingId, review: "published"};
});

/**
 * Site Manager: returns a PUBLISHED meeting to its recorder for
 * correction.
 */
export const returnMeetingForCorrection = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const meetingId = idArg(request, "meetingId");
  const raw = (request.data ?? {}).reason;
  if (typeof raw !== "string" || !raw.trim() || raw.trim().length > 1000) {
    throw new HttpsError("invalid-argument",
      "reason is required (at most 1000 characters).");
  }
  const reason = raw.trim();
  const {uid} = await requireRole(request, organizationId, ["siteManager"]);
  const db = getFirestore();
  const ref = db.doc(`organizations/${organizationId}/` +
    `daily_safety_meetings/${meetingId}`);
  await db.runTransaction(async (tx) => {
    const m = (await tx.get(ref)).data();
    if (!m) throw new HttpsError("not-found", "That meeting does not exist.");
    if (m.foremanId === uid) throw denied();
    if (m.status !== "completed" || m.review?.state !== "published") {
      throw new HttpsError("failed-precondition",
        "Only a published meeting awaiting Site Manager review can be " +
        "returned.");
    }
    const at = Timestamp.now();
    const correction = {reason, returnedBy: uid, returnedAt: at,
      submissionNumber: m.submissionCount ?? 1};
    tx.update(ref, {
      status: "inProgress",
      correction,
      returns: FieldValue.arrayUnion(correction),
      review: {state: "returned", submissionNumber: m.submissionCount ?? 1,
        by: uid, at},
    });
    const audit = meetingAuditEntry({organizationId, meetingId,
      actorUid: uid, action: "meeting.returnedForCorrection",
      metadata: {reason, submissionNumber: m.submissionCount ?? 1}});
    tx.set(audit.ref, audit.data);
  });
  return {meetingId, status: "inProgress", review: "returned"};
});

/**
 * Site Manager: accepts a PUBLISHED meeting after review. Acceptance is
 * the final freeze of the record (evidence may still be added).
 */
export const acceptMeetingReview = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const meetingId = idArg(request, "meetingId");
  const {uid} = await requireRole(request, organizationId, ["siteManager"]);
  const db = getFirestore();
  const ref = db.doc(`organizations/${organizationId}/` +
    `daily_safety_meetings/${meetingId}`);
  await db.runTransaction(async (tx) => {
    const m = (await tx.get(ref)).data();
    if (!m) throw new HttpsError("not-found", "That meeting does not exist.");
    if (m.foremanId === uid) throw denied();
    if (m.status !== "completed" || m.review?.state !== "published") {
      throw new HttpsError("failed-precondition",
        "Only a published meeting awaiting Site Manager review can be " +
        "accepted.");
    }
    tx.update(ref, {review: {state: "accepted",
      submissionNumber: m.review.submissionNumber, by: uid,
      at: Timestamp.now(),
      publishedBy: m.review.publishedBy ?? null,
      publishedAt: m.review.publishedAt ?? null}});
    const audit = meetingAuditEntry({organizationId, meetingId,
      actorUid: uid, action: "meeting.reviewAccepted",
      metadata: {submissionNumber: m.review.submissionNumber}});
    tx.set(audit.ref, audit.data);
  });
  return {meetingId, review: "accepted"};
});

/** One expected meeting and what happened to it. */
export interface OversightRow {
  siteId: string;
  siteName: string;
  date: string;
  foremanUid: string;
  foremanName: string;
  meetingId: string;
  activityNames: string[];
  /** missing | overdue | notStarted | inProgress | returned | submitted |
   * published | accepted */
  state: string;
  submissionCount: number;
  correctionReason: string | null;
  /** The summary of a submitted meeting, read before publishing it. */
  summary: string | null;
}

/**
 * Site Manager or Safety Officer: expected schedule-linked meetings for the
 * last [days] days (today included) across every site, with their state,
 * worst first. Read-only.
 */
export const getMeetingOversight = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const raw = (request.data ?? {}).days;
  const days = raw === undefined ? 7 : Number(raw);
  if (!Number.isInteger(days) || days < 1 || days > 28) {
    throw new HttpsError("invalid-argument", "days must be 1 to 28.");
  }
  await requireRole(request, organizationId,
    ["siteManager", "safetyOfficer"]);
  const db = getFirestore();
  const org = `organizations/${organizationId}`;
  const rows: OversightRow[] = [];
  const people = new Set<string>();
  for (const siteDoc of (await db.collection(`${org}/sites`).get()).docs) {
    const site = siteDoc.data();
    const today = todayInSiteZone(new Date(), siteTimeZone(site));
    const from = addDays(today, -(days - 1));
    const expected = new Map<string, {date: string; foremanUid: string;
      activityNames: Set<string>}>();
    const weeks = new Set<string>();
    for (let d = from; d <= today; d = addDays(d, 1)) weeks.add(mondayOf(d));
    for (const week of weeks) {
      const weekRef = db.doc(`${org}/work_schedules/${siteDoc.id}_${week}`);
      const weekDoc = (await weekRef.get()).data();
      // Only an ISSUED week is the plan Foremen work to.
      if (!weekDoc || weekDoc.status !== "issued") continue;
      for (const e of (await weekRef.collection("entries").get()).docs) {
        const x = e.data();
        if (x.status === "cancelled" || typeof x.foremanUid !== "string") {
          continue;
        }
        for (const d of (Array.isArray(x.days) ? x.days : [])) {
          if (typeof d !== "string" || d < from || d > today) continue;
          const key = `${d}|${x.foremanUid}`;
          const g = expected.get(key) ?? {date: d, foremanUid: x.foremanUid,
            activityNames: new Set<string>()};
          g.activityNames.add(String(x.activityName ?? ""));
          expected.set(key, g);
        }
      }
    }
    const list = Array.from(expected.values());
    const ids = list.map((g) => scheduledMeetingId(siteDoc.id, g.date,
      g.foremanUid));
    const meetings = ids.length === 0 ? [] : await db.getAll(
      ...ids.map((id) => db.doc(`${org}/daily_safety_meetings/${id}`)));
    list.forEach((g, i) => {
      const m = meetings[i].data();
      let state: string;
      if (!m) {
        state = g.date < today ? "missing" : "notStarted";
      } else if (m.status === "inProgress") {
        state = m.correction ? "returned" :
          g.date < today ? "overdue" : "inProgress";
      } else {
        state = m.review?.state === "accepted" ? "accepted" :
          m.review?.state === "published" ? "published" : "submitted";
      }
      people.add(g.foremanUid);
      rows.push({siteId: siteDoc.id, siteName: String(site.name ?? ""),
        date: g.date, foremanUid: g.foremanUid, foremanName: "",
        meetingId: ids[i], activityNames: Array.from(g.activityNames).sort(),
        state, submissionCount: Number(m?.submissionCount ?? 0),
        correctionReason: m?.correction?.reason ?? null,
        summary: m?.status === "completed" &&
          typeof m.summary === "string" ? m.summary : null});
    });
  }
  const names = new Map<string, string>();
  if (people.size > 0) {
    const snaps = await db.getAll(...Array.from(people).map((u) =>
      db.doc(`users/${u}`)));
    snaps.forEach((s) => names.set(s.id, String(s.data()?.name ?? s.id)));
  }
  rows.forEach((r) => r.foremanName = names.get(r.foremanUid) ?? r.foremanUid);
  const rank = ["missing", "overdue", "returned", "notStarted", "inProgress",
    "submitted", "published", "accepted"];
  rows.sort((a, b) => rank.indexOf(a.state) - rank.indexOf(b.state) ||
    b.date.localeCompare(a.date) || a.siteName.localeCompare(b.siteName));
  const counts: Record<string, number> = {};
  for (const r of rows) counts[r.state] = (counts[r.state] ?? 0) + 1;
  return {days, rows, counts};
});
