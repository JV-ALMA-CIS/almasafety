/**
 * P5 (bounded) — field-day callables on top of the R3 weekly schedule
 * (see `field_operations.ts` for the rules and the record-only scope).
 *
 * A SCHEDULE-LINKED MEETING is an ordinary Daily Safety Meeting
 * (`daily_safety_meetings/{id}`, same read rules, same concerns, points,
 * notes, evidence, attendance and completion callables) with:
 *   source: "schedule"
 *   scheduleLinks[]: {scheduleId, entryId, activityItemId, activityName,
 *     kind, baselineVersionId, crewUids (at linking), ahas[], ppe[]}
 *   scheduleEntryIds[]            // the linked entries
 *   baselineAhaIds[]              // plan AHAs the Foreman covered
 *   supplementaryBriefings[]      // see below
 *   activityIds: []               // no legacy activities
 * Its id is deterministic per site, day and Foreman
 * ([scheduledMeetingId]), so a retried or replayed start never duplicates
 * it; one meeting covers all of that Foreman's scheduled activities there
 * that day (activities can be added while it is in progress).
 *
 * WHO: the entry's own Foreman (an active Foreman assigned to the site)
 * starts and records it — never for another Foreman's entries. The
 * organization's Safety Officer may also record one at any site, over
 * any of the site's entries (company oversight), and so may a
 * subcontractor-type Worker for entries they crew or lead at their own
 * assigned sites — see `requireActiveRecorder` in
 * `daily_safety_meeting_callable.ts`. Site Managers review it through
 * the existing meeting read rules; nobody else gains access.
 *
 * SUPPLEMENTARY BRIEFINGS recorded here are a MEETING RECORD (what was
 * briefed, to which crew members, for which scheduled activity). They are
 * NOT R4 learning evidence: they never satisfy a briefing requirement,
 * never create an acknowledgement or an alternative briefing. The R4
 * in-person briefing route remains the only evidence route.
 */

import {FieldValue, Timestamp, getFirestore} from "firebase-admin/firestore";
import {CallableRequest, HttpsError, onCall} from "firebase-functions/v2/https";
import {
  requireActiveRecorder,
  requireOwnMeeting,
  siteLocalTime,
} from "./daily_safety_meeting_callable";
import {
  TodaysEntry,
  activeStopWork,
  briefingStatus,
  entryStopped,
  loadTodaysEntries,
  openCorrectiveActionCount,
  openHazardCount,
  scheduledEntriesOn,
  scheduledMeetingId,
} from "./field_operations";
import {meetingAuditEntry} from "./meeting_audit";
import {attachPendingPreStartStops} from "./pre_start_check_callable";
import {todaysMeetingDate} from "./field_day_context";

type Data = FirebaseFirestore.DocumentData;

const ID_RE = /^[A-Za-z0-9_-]{1,128}$/;
const CLIENT_ID_RE = /^[A-Za-z0-9_-]{8,64}$/;
export const MAX_SUPPLEMENTARY_BRIEFINGS = 50;

/**
 * The opaque refusal for every authorization failure.
 *
 * @return {HttpsError} the permission-denied error.
 */
function denied(): HttpsError {
  return new HttpsError("permission-denied",
    "You do not have permission to do that.");
}

/**
 * A required identifier argument.
 *
 * @param {CallableRequest} request the request.
 * @param {string} field the argument.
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
 * A bounded text argument.
 *
 * @param {unknown} v the value.
 * @param {string} field the name.
 * @param {number} max the limit.
 * @param {boolean} required whether it must be present.
 * @return {string | null} the trimmed text.
 */
function text(v: unknown, field: string, max: number, required: boolean):
  string | null {
  if (v === undefined || v === null || (typeof v === "string" && !v.trim())) {
    if (required) {
      throw new HttpsError("invalid-argument", `${field} is required.`);
    }
    return null;
  }
  if (typeof v !== "string" || v.trim().length > max) {
    throw new HttpsError("invalid-argument",
      `${field} must be at most ${max} characters.`);
  }
  return v.trim();
}

/**
 * The display names of [uids].
 *
 * @param {string[]} uids the people.
 * @return {Promise<Map<string, string>>} uid → name.
 */
async function namesOf(uids: string[]): Promise<Map<string, string>> {
  const unique = Array.from(new Set(uids)).filter((u) => ID_RE.test(u));
  if (unique.length === 0) return new Map();
  const db = getFirestore();
  const snaps = await db.getAll(...unique.map((u) => db.doc(`users/${u}`)));
  return new Map(snaps.map((s) => [s.id,
    typeof s.data()?.name === "string" ? s.data()?.name : s.id]));
}

/**
 * The caller's active membership in [organizationId].
 *
 * @param {CallableRequest} request the request.
 * @param {string} organizationId the organization.
 * @return {Promise<object>} uid, role and sites.
 */
async function activeMember(
  request: CallableRequest, organizationId: string
): Promise<{uid: string; role: string; workerType: string | null;
  siteIds: string[]}> {
  const uid = request.auth?.uid;
  if (!uid) throw denied();
  const db = getFirestore();
  const [profile, membership] = await Promise.all([
    db.doc(`users/${uid}`).get(),
    db.doc(`users/${uid}/memberships/${organizationId}`).get(),
  ]);
  const m = membership.data();
  if (profile.data()?.accountStatus !== "active" || m?.status !== "active") {
    throw denied();
  }
  return {uid, role: String(m.role),
    workerType: typeof m.workerType === "string" ? m.workerType : null,
    siteIds: Array.isArray(m.siteIds) ? m.siteIds.filter(
      (s: unknown): s is string => typeof s === "string") : []};
}

/**
 * TODAY'S FIELD DAY from the schedule, for the calling Foreman (their
 * scheduled activities, crews and the crews' statuses) or Worker (the
 * activities they are crew on). Read-only and record-only: statuses are
 * shown, never enforced. Other roles have no field day.
 */
export const getMyFieldDay = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const me = await activeMember(request, organizationId);
  if (me.role !== "foreman" && me.role !== "worker" &&
    me.role !== "safetyOfficer") throw denied();
  const date = todaysMeetingDate();
  const db = getFirestore();
  const isRecorder = me.role === "foreman" || me.role === "safetyOfficer";
  // A Safety Officer records at any site of the organization, so their
  // field day covers every site with work scheduled today; Foremen and
  // (subcontractor) Workers only their assigned sites.
  const siteIds = me.role === "safetyOfficer" ?
    (await db.collection(`organizations/${organizationId}/sites`).get())
      .docs.map((doc) => doc.id) :
    me.siteIds;

  const sites = [];
  for (const siteId of siteIds) {
    const all = await scheduledEntriesOn(organizationId, siteId, date);
    const mine = me.role === "foreman" ?
      all.filter((e) => e.foremanUid === me.uid) :
      me.role === "safetyOfficer" ?
        all :
        all.filter((e) => e.crewUids.includes(me.uid));
    if (mine.length === 0) continue;
    const site = (await db.doc(`organizations/${organizationId}/sites/` +
      siteId).get()).data();
    const stops = await activeStopWork(organizationId, siteId);
    const crewUids = isRecorder ?
      Array.from(new Set(mine.flatMap((e) => e.crewUids))) : [];
    const names = await namesOf([...crewUids,
      ...mine.map((e) => e.foremanUid)]);
    const preStarts = new Map<string, string | null>();
    for (const uid of crewUids) {
      const check = await db.doc(`organizations/${organizationId}/` +
        `pre_start_checks/${uid}_${date}`).get();
      preStarts.set(uid, check.exists ? String(check.data()?.outcome) : null);
    }
    const meetingIds = Array.from(new Set(mine.map((e) =>
      scheduledMeetingId(siteId, date, e.foremanUid))));
    const meetings = await Promise.all(meetingIds.map((id) => db.doc(
      `organizations/${organizationId}/daily_safety_meetings/${id}`).get()));

    sites.push({
      siteId,
      siteName: typeof site?.name === "string" ? site.name : siteId,
      openHazards: await openHazardCount(organizationId, siteId),
      meetings: meetings.filter((m) => m.exists).map((m) => ({
        id: m.id, status: m.data()?.status ?? null,
        foremanUid: m.data()?.foremanId ?? null,
        scheduleEntryIds: m.data()?.scheduleEntryIds ?? []})),
      entries: await Promise.all(mine.map(async (e) => ({
        scheduleId: e.scheduleId, entryId: e.entryId,
        activityItemId: e.activityItemId, activityName: e.activityName,
        kind: e.kind, foremanUid: e.foremanUid,
        foremanName: names.get(e.foremanUid) ?? e.foremanUid,
        stopWorkActive: entryStopped(e, stops),
        ahas: e.ahas, hazards: e.hazards, controls: e.controls, ppe: e.ppe,
        myBriefing: await briefingStatus(organizationId, e, me.uid),
        crew: !isRecorder ? [] : await Promise.all(
          e.crewUids.map(async (uid) => ({
            uid, name: names.get(uid) ?? uid,
            briefing: await briefingStatus(organizationId, e, uid),
            preStartOutcome: preStarts.get(uid) ?? null,
          }))),
      }))),
    });
  }
  return {
    date, role: me.role, sites,
    myOpenCorrectiveActions:
      await openCorrectiveActionCount(organizationId, me.uid),
  };
});

/**
 * The link snapshot stored on a meeting for [e].
 *
 * @param {TodaysEntry} e the entry.
 * @return {Data} the link.
 */
function linkOf(e: TodaysEntry): Data {
  return {scheduleId: e.scheduleId, entryId: e.entryId,
    activityItemId: e.activityItemId, activityName: e.activityName,
    kind: e.kind, baselineVersionId: e.baselineVersionId,
    crewUids: e.crewUids, ahas: e.ahas, ppe: e.ppe};
}

/**
 * STARTS (or extends) the calling Foreman's schedule-linked meeting for
 * today at [siteId], covering the given scheduled entries — each must be
 * the caller's own, at that site, in an issued week, scheduled today.
 * Idempotent: the same request returns the same meeting; new entries are
 * added while it is in progress.
 */
export const startScheduledMeeting = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const siteId = idArg(request, "siteId");
  const raw = (request.data ?? {}).entries;
  if (!Array.isArray(raw) || raw.length === 0 || raw.length > 20) {
    throw new HttpsError("invalid-argument",
      "entries must list 1 to 20 scheduled activities.");
  }
  const refs = raw.map((r) => {
    const x = (r ?? {}) as Data;
    if (typeof x.scheduleId !== "string" || !ID_RE.test(x.scheduleId) ||
      typeof x.entryId !== "string" || !ID_RE.test(x.entryId)) {
      throw new HttpsError("invalid-argument",
        "Each entry needs a scheduleId and an entryId.");
    }
    return {scheduleId: x.scheduleId, entryId: x.entryId};
  });
  const recorder = await requireActiveRecorder(request, organizationId,
    siteId);
  const foremanId = recorder.uid;
  const date = todaysMeetingDate();
  // Offline-safe: the app says which day it started the meeting on. A
  // start saved offline and replayed on a LATER day is refused explicitly
  // — never silently turned into a meeting for the wrong day.
  const forDate = (request.data ?? {}).forDate;
  if (forDate !== undefined && forDate !== null) {
    if (typeof forDate !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(forDate)) {
      throw new HttpsError("invalid-argument", "forDate must be yyyy-MM-dd.");
    }
    if (forDate !== date) {
      throw new HttpsError("failed-precondition",
        `This meeting was started on ${forDate} without signal and only ` +
          `reached the server on ${date}. It was not recorded: record ` +
          "that day's meeting on paper evidence, or start today's meeting.");
    }
  }
  let entries: TodaysEntry[];
  try {
    entries = await loadTodaysEntries(organizationId, siteId, date, refs);
  } catch (e) {
    throw new HttpsError("failed-precondition", (e as Error).message);
  }
  // Which entries this recorder may run the meeting over: a Foreman only
  // their own; the Safety Officer any at the site; a subcontractor Worker
  // the ones they lead or crew on.
  const mayRecord = (e: TodaysEntry): boolean =>
    recorder.role === "safetyOfficer" ? true :
      recorder.role === "foreman" ? e.foremanUid === foremanId :
        e.foremanUid === foremanId || e.crewUids.includes(foremanId);
  if (entries.some((e) => !mayRecord(e))) throw denied();

  const db = getFirestore();
  const site = (await db.doc(`organizations/${organizationId}/sites/` +
    siteId).get()).data();
  if (!site) {
    throw new HttpsError("failed-precondition", "That site does not exist.");
  }
  // D7: no learning gate on starting a meeting.

  const id = scheduledMeetingId(siteId, date, foremanId);
  const ref = db.doc(`organizations/${organizationId}/daily_safety_meetings/` +
    id);
  const result = await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const existing = snap.data();
    if (existing) {
      const linked = new Set<string>(existing.scheduleEntryIds ?? []);
      const added = entries.filter((e) => !linked.has(e.entryId));
      if (added.length === 0) {
        return {created: false, added: 0, status: existing.status};
      }
      if (existing.status !== "inProgress") {
        throw new HttpsError("failed-precondition",
          "Today's meeting is already completed.");
      }
      tx.update(ref, {
        scheduleLinks: [...(existing.scheduleLinks ?? []),
          ...added.map(linkOf)],
        scheduleEntryIds: [...linked, ...added.map((e) => e.entryId)],
      });
      const audit = meetingAuditEntry({organizationId, meetingId: id,
        actorUid: foremanId, action: "meeting.scheduleLinksAdded",
        metadata: {entryIds: added.map((e) => e.entryId)}});
      tx.set(audit.ref, audit.data);
      return {created: false, added: added.length, status: existing.status};
    }
    tx.create(ref, {
      organizationId,
      projectId: site.projectId ?? null,
      siteId,
      date,
      startTime: FieldValue.serverTimestamp(),
      startedLocalTime: siteLocalTime(site),
      summary: null,
      endTime: null,
      foremanId,
      recorderDesignation: recorder.designation,
      activityIds: [],
      meetingPointIds: [],
      suggestedPointIds: [],
      suggestionReasons: {},
      status: "inProgress",
      concerns: [],
      concernCount: 0,
      correctiveActionIds: [],
      createdAt: FieldValue.serverTimestamp(),
      completedAt: null,
      source: "schedule",
      scheduleLinks: entries.map(linkOf),
      scheduleEntryIds: entries.map((e) => e.entryId),
      baselineAhaIds: [],
      supplementaryBriefings: [],
    });
    const audit = meetingAuditEntry({organizationId, meetingId: id,
      actorUid: foremanId, action: "meeting.created",
      metadata: {source: "schedule", siteId, date,
        designation: recorder.designation,
        entryIds: entries.map((e) => e.entryId)}});
    tx.set(audit.ref, audit.data);
    return {created: true, added: entries.length, status: "inProgress"};
  });

  if (result.created) {
    // A crew member's earlier Pre-Start STOP becomes a concern here.
    await attachPendingPreStartStops(organizationId, siteId, date, id,
      new Set(entries.flatMap((e) => e.crewUids)));
  }
  return {id, organizationId, siteId, ...result};
});

/**
 * Records which of the linked activities' plan AHAs the Foreman covered
 * with the crew (replaces the set). Own schedule-linked meeting, in
 * progress. Idempotent.
 */
export const setScheduledMeetingAhaCoverage = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const meetingId = idArg(request, "meetingId");
  const raw = (request.data ?? {}).ahaItemIds;
  if (!Array.isArray(raw) || raw.length > 100 ||
    !raw.every((a) => typeof a === "string" && ID_RE.test(a))) {
    throw new HttpsError("invalid-argument",
      "ahaItemIds must be a list of AHA ids.");
  }
  const uid = request.auth?.uid;
  if (!uid) throw denied();
  const meeting = await requireOwnMeeting(organizationId, meetingId, uid);
  if (meeting.source !== "schedule") {
    throw new HttpsError("failed-precondition",
      "This meeting is not linked to the schedule.");
  }
  if (meeting.status !== "inProgress") {
    throw new HttpsError("failed-precondition",
      "That meeting has already been completed.");
  }
  const known = new Set<string>((meeting.scheduleLinks ?? []).flatMap(
    (l: Data) => (l.ahas ?? []).map((a: Data) => a.id)));
  const ids = Array.from(new Set(raw as string[]));
  if (ids.some((a) => !known.has(a))) {
    throw new HttpsError("invalid-argument",
      "Only the AHAs of the meeting's scheduled activities can be covered.");
  }
  const db = getFirestore();
  const ref = db.doc(`organizations/${organizationId}/daily_safety_meetings/` +
    meetingId);
  const audit = meetingAuditEntry({organizationId, meetingId,
    actorUid: uid, action: "meeting.baselineAhasCovered",
    metadata: {before: meeting.baselineAhaIds ?? [], after: ids}});
  const batch = db.batch();
  batch.update(ref, {baselineAhaIds: ids});
  batch.set(audit.ref, audit.data);
  await batch.commit();
  return {meetingId, baselineAhaIds: ids};
});

/**
 * Records a SUPPLEMENTARY BRIEFING given at the meeting for one linked
 * scheduled activity to named crew members. A meeting record only — never
 * R4 learning evidence (see the header). Own schedule-linked meeting; also
 * accepted after completion (like concerns and evidence), so an offline
 * replay still lands. Idempotent by the client's `briefingId`.
 */
export const recordSupplementaryBriefing = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const meetingId = idArg(request, "meetingId");
  const data = (request.data ?? {}) as Data;
  const briefingId = data.briefingId;
  if (typeof briefingId !== "string" || !CLIENT_ID_RE.test(briefingId)) {
    throw new HttpsError("invalid-argument",
      "briefingId must be 8-64 letters, digits, '-' or '_'.");
  }
  const entryId = idArg(request, "entryId");
  const topic = text(data.topic, "topic", 200, true) as string;
  const note = text(data.note, "note", 1000, false);
  // A briefing for people who arrived LATE (marked "late"): linked to
  // their attendance records, so the record shows what they missed was
  // covered. Still a meeting record, never R4 learning evidence.
  const lateArrival = data.lateArrival === true;
  const workerUids = data.workerUids;
  if (!Array.isArray(workerUids) || workerUids.length === 0 ||
    workerUids.length > 100 ||
    !workerUids.every((u) => typeof u === "string" && ID_RE.test(u))) {
    throw new HttpsError("invalid-argument",
      "workerUids must list the crew members briefed.");
  }
  let capturedAt: Timestamp | null = null;
  if (data.capturedAt !== undefined && data.capturedAt !== null) {
    const ms = typeof data.capturedAt === "string" ?
      Date.parse(data.capturedAt) : NaN;
    if (!Number.isFinite(ms) || ms > Date.now() + 24 * 3600 * 1000) {
      throw new HttpsError("invalid-argument", "capturedAt is not valid.");
    }
    capturedAt = Timestamp.fromMillis(ms);
  }
  const uid = request.auth?.uid;
  if (!uid) throw denied();
  await requireOwnMeeting(organizationId, meetingId, uid);

  const db = getFirestore();
  const ref = db.doc(`organizations/${organizationId}/daily_safety_meetings/` +
    meetingId);
  return db.runTransaction(async (tx) => {
    const meeting = (await tx.get(ref)).data() as Data;
    if (meeting.source !== "schedule") {
      throw new HttpsError("failed-precondition",
        "This meeting is not linked to the schedule.");
    }
    const link = (meeting.scheduleLinks ?? []).find(
      (l: Data) => l.entryId === entryId);
    if (!link) {
      throw new HttpsError("invalid-argument",
        "That activity is not part of this meeting.");
    }
    // The crew: as linked, or as the entry stands now.
    const current = (await tx.get(db.doc(`organizations/${organizationId}/` +
      `work_schedules/${link.scheduleId}/entries/${entryId}`))).data();
    const crew = new Set<string>([...(link.crewUids ?? []),
      ...(Array.isArray(current?.crewUids) ? current.crewUids : [])]);
    const workers = Array.from(new Set(workerUids as string[]));
    if (workers.some((w) => !crew.has(w))) {
      throw new HttpsError("invalid-argument",
        "Only that activity's crew can be recorded as briefed.");
    }
    const attendanceRefs = workers.map((w) => db.doc(
      `organizations/${organizationId}/daily_safety_meetings/${meetingId}` +
      `/attendance/${w}`));
    const attendance = lateArrival ?
      await Promise.all(attendanceRefs.map((r) => tx.get(r))) : [];
    const list = (meeting.supplementaryBriefings ?? []) as Data[];
    const same = list.find((b) => b.id === briefingId);
    if (same) {
      if (same.entryId === entryId && same.topic === topic &&
        (same.lateArrival === true) === lateArrival &&
        JSON.stringify(same.workerUids) === JSON.stringify(workers)) {
        return {meetingId, briefingId, alreadyRecorded: true};
      }
      throw new HttpsError("already-exists",
        "That briefing was already recorded with different details.");
    }
    if (list.length >= MAX_SUPPLEMENTARY_BRIEFINGS) {
      throw new HttpsError("failed-precondition",
        "Too many supplementary briefings on one meeting.");
    }
    if (lateArrival && attendance.some((a) => a.data()?.status !== "late")) {
      throw new HttpsError("failed-precondition",
        "Mark these people as late first: a late-arrival briefing is " +
          "linked to their late attendance.");
    }
    tx.update(ref, {supplementaryBriefings: [...list, {
      id: briefingId, entryId, activityName: link.activityName, topic,
      note, workerUids: workers, recordedBy: uid,
      recordedAt: Timestamp.now(), capturedAt, lateArrival,
      afterCompletion: meeting.status !== "inProgress",
    }]});
    attendanceRefs.forEach((r, i) => {
      if (lateArrival && attendance[i]) {
        tx.update(r, {supplementaryBriefingIds:
          FieldValue.arrayUnion(briefingId)});
      }
    });
    const audit = meetingAuditEntry({organizationId, meetingId,
      actorUid: uid, action: "meeting.supplementaryBriefingRecorded",
      metadata: {briefingId, entryId, workerCount: workers.length,
        lateArrival, afterCompletion: meeting.status !== "inProgress"}});
    tx.set(audit.ref, audit.data);
    return {meetingId, briefingId, alreadyRecorded: false};
  });
});
