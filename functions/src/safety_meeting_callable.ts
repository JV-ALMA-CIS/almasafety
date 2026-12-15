/**
 * Weekly employee and monthly supervisory safety meetings for JV ALMA
 * C.I.S. — the Safety Plan's Sections 4 and 6: a weekly employee safety
 * meeting (Thursday 08:00) and a monthly supervisory safety meeting
 * (Thursday 08:30), each documented with the facilitator, the attendees,
 * the date and the subjects covered.
 *
 * Deliberately SEPARATE from the Foreman's daily safety meeting
 * (`daily_safety_meeting_callable.ts`): that one is one Foreman, one site,
 * one day, with the learning gate, the crew GO/STOP result and "today's
 * meeting" for workers. These are recorded once, after the meeting, as a
 * single closed record.
 *
 * `organizations/{orgId}/safety_meetings/{id}`, written only by
 * `recordSafetyMeeting`. The SAFETY OFFICER records these meetings —
 * the knowledgeable role — for both kinds:
 *
 * - `weeklyEmployee`: for one site (the Safety Officer covers every
 *   site of their organization).
 * - `monthlySupervisory`: for one site, or for every site
 *   (`siteId` null).
 *
 * Subjects are the recorder's own: structured `{title, points}`
 * entries (a subject such as "Housecleaning" with its sub-points),
 * stored alongside the flat title list `topics` for older readers.
 * A meeting may carry attachments (PDF/images — a signed paper
 * attendance form, a photo) and in-app attendee signatures, uploaded
 * by the recorder to this meeting's Storage folder and verified
 * server-side against the bucket before they are recorded.
 *
 * A record is permanent after recording: there is no update or delete
 * callable, and `firestore.rules` denies every client write. Reads
 * are for the same roles that run meetings (Admin/Site Manager/
 * Foreman) and the Safety Officer (organization-wide).
 */

import {FieldValue, getFirestore} from "firebase-admin/firestore";
import {CallableRequest, HttpsError, onCall} from "firebase-functions/v2/https";
import {getStorage} from "firebase-admin/storage";

export const SAFETY_MEETING_KINDS = [
  "weeklyEmployee",
  "monthlySupervisory",
] as const;
type SafetyMeetingKind = typeof SAFETY_MEETING_KINDS[number];

const MAX_TOPICS = 40;
const MAX_TOPIC_LENGTH = 200;
const MAX_SUBJECT_TITLE_LENGTH = 120;
const MAX_POINTS_PER_SUBJECT = 20;
const MAX_POINT_LENGTH = 300;
const MAX_ATTENDEES = 300;
const MAX_OTHER_ATTENDEES = 50;
const MAX_CONCERNS = 20;
const MAX_CONCERN_LENGTH = 500;
const MAX_NOTES_LENGTH = 2000;
const MAX_ATTACHMENTS = 10;
const MAX_ATTACHMENT_BYTES = 10 * 1024 * 1024;
const ALLOWED_ATTACHMENT_TYPES = new Set([
  "application/pdf",
  "image/jpeg",
  "image/png",
]);

/** How far back a meeting may be recorded, in days. */
const MAX_DAYS_BACK = 31;

/**
 * The single refusal returned for every authorization failure.
 *
 * @return {HttpsError} the opaque permission-denied error.
 */
function denied(): HttpsError {
  return new HttpsError(
    "permission-denied",
    "You do not have permission to do that."
  );
}

/**
 * Reads and validates a required non-empty string argument.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @param {string} field the argument name.
 * @return {string} the trimmed value.
 */
function requireString(request: CallableRequest, field: string): string {
  const value = (request.data ?? {})[field];
  if (typeof value !== "string" || !value.trim()) {
    throw new HttpsError("invalid-argument", `${field} is required.`);
  }
  return value.trim();
}

/**
 * Reads an optional list of short strings: trimmed, blanks dropped,
 * duplicates removed, at most [maxCount] entries of at most [maxLength]
 * characters each.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @param {string} field the argument name.
 * @param {number} maxCount the most entries allowed.
 * @param {number} maxLength the longest entry allowed.
 * @param {string} what how an entry is named in error messages.
 * @return {string[]} the clean list.
 */
function stringList(
  request: CallableRequest,
  field: string,
  maxCount: number,
  maxLength: number,
  what: string
): string[] {
  const raw = (request.data ?? {})[field];
  if (raw === undefined || raw === null) return [];
  if (!Array.isArray(raw)) {
    throw new HttpsError("invalid-argument", `${field} must be a list.`);
  }
  const values: string[] = [];
  for (const entry of raw) {
    if (typeof entry !== "string") {
      throw new HttpsError("invalid-argument", `${field} must be text.`);
    }
    const value = entry.trim();
    if (!value || values.includes(value)) continue;
    if (value.length > maxLength) {
      throw new HttpsError(
        "invalid-argument",
        `Each ${what} must be ${maxLength} characters or fewer.`
      );
    }
    values.push(value);
  }
  if (values.length > maxCount) {
    throw new HttpsError(
      "invalid-argument",
      `A meeting can have at most ${maxCount} ${what}s.`
    );
  }
  return values;
}

/**
 * The meeting's subjects as the recorder entered them: each a title
 * with its sub-points. Accepts the structured `subjects` argument;
 * falls back to the legacy flat `topics` list (each becomes a title
 * with no points) so older clients keep working.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @return {Array<{title: string, points: string[]}>} the subjects.
 */
function parseSubjects(
  request: CallableRequest
): Array<{title: string; points: string[]}> {
  const raw = (request.data ?? {}).subjects;
  if (raw === undefined || raw === null) {
    const topics = stringList(
      request, "topics", MAX_TOPICS, MAX_TOPIC_LENGTH, "subject"
    );
    return topics.map((title) => ({title, points: []}));
  }
  if (!Array.isArray(raw)) {
    throw new HttpsError("invalid-argument", "subjects must be a list.");
  }
  if (raw.length > MAX_TOPICS) {
    throw new HttpsError(
      "invalid-argument",
      `A meeting can have at most ${MAX_TOPICS} subjects.`
    );
  }
  const subjects: Array<{title: string; points: string[]}> = [];
  for (const entry of raw) {
    if (!entry || typeof entry !== "object" || Array.isArray(entry)) {
      throw new HttpsError("invalid-argument", "Each subject must be text.");
    }
    const value = entry as Record<string, unknown>;
    const title =
      typeof value.title === "string" ? value.title.trim() : "";
    if (!title || title.length > MAX_SUBJECT_TITLE_LENGTH) {
      throw new HttpsError(
        "invalid-argument",
        "Each subject needs a title of " +
          `${MAX_SUBJECT_TITLE_LENGTH} characters or fewer.`
      );
    }
    const rawPoints = value.points ?? [];
    if (!Array.isArray(rawPoints)) {
      throw new HttpsError(
        "invalid-argument", "A subject's points must be a list."
      );
    }
    if (rawPoints.length > MAX_POINTS_PER_SUBJECT) {
      throw new HttpsError(
        "invalid-argument",
        "A subject can have at most " +
          `${MAX_POINTS_PER_SUBJECT} sub-points.`
      );
    }
    const points: string[] = [];
    for (const p of rawPoints) {
      if (typeof p !== "string") {
        throw new HttpsError("invalid-argument", "Each point must be text.");
      }
      const point = p.trim();
      if (!point || points.includes(point)) continue;
      if (point.length > MAX_POINT_LENGTH) {
        throw new HttpsError(
          "invalid-argument",
          `Each point must be ${MAX_POINT_LENGTH} characters or fewer.`
        );
      }
      points.push(point);
    }
    subjects.push({title, points});
  }
  return subjects;
}

/** One verified attachment (or attendee signature) of a meeting. */
interface MeetingAttachment {
  fileName: string;
  path: string;
  contentType: string;
  sizeBytes: number;
  kind: "document" | "signature";
  attendeeName?: string;
  attendeeUid?: string;
}

/**
 * Validates and verifies the meeting's attachments: each must already
 * exist in Storage under this meeting's own folder, be a PDF or image
 * of at most [MAX_ATTACHMENT_BYTES], and — for a signature — name an
 * attendee who was recorded. The stored size/type are the bucket's.
 *
 * @param {string} organizationId the organization.
 * @param {string} meetingId the (pre-allocated) meeting id.
 * @param {CallableRequest} request the incoming callable request.
 * @param {string[]} attendeeUids the recorded attendees' uids.
 * @return {Promise<MeetingAttachment[]>} the verified attachments.
 */
async function requireAttachments(
  organizationId: string,
  meetingId: string,
  request: CallableRequest,
  attendeeUids: string[]
): Promise<MeetingAttachment[]> {
  const raw = (request.data ?? {}).attachments;
  if (raw === undefined || raw === null) return [];
  if (!Array.isArray(raw)) {
    throw new HttpsError("invalid-argument", "attachments must be a list.");
  }
  if (raw.length > MAX_ATTACHMENTS) {
    throw new HttpsError(
      "invalid-argument",
      `A meeting can have at most ${MAX_ATTACHMENTS} attachments.`
    );
  }
  const prefix =
    `organizations/${organizationId}/safety_meetings/${meetingId}/`;
  const bucket = getStorage().bucket();
  const attachments: MeetingAttachment[] = [];
  for (const entry of raw) {
    if (!entry || typeof entry !== "object" || Array.isArray(entry)) {
      throw new HttpsError(
        "invalid-argument", "Each attachment must be an object."
      );
    }
    const value = entry as Record<string, unknown>;
    const fileName =
      typeof value.fileName === "string" ? value.fileName.trim() : "";
    const path = typeof value.path === "string" ? value.path.trim() : "";
    const contentType =
      typeof value.contentType === "string" ? value.contentType.trim() : "";
    if (!fileName || fileName.includes("/") || fileName.includes("\\")) {
      throw new HttpsError(
        "invalid-argument", "Each attachment needs a file name."
      );
    }
    if (!path.startsWith(prefix) || !path.endsWith(fileName)) {
      throw new HttpsError(
        "invalid-argument",
        "Each attachment must be uploaded to this meeting's folder."
      );
    }
    if (!ALLOWED_ATTACHMENT_TYPES.has(contentType)) {
      throw new HttpsError(
        "invalid-argument",
        "Attachments must be PDF or image files."
      );
    }
    const kind = value.kind === "signature" ? "signature" : "document";
    const attendeeName =
      typeof value.attendeeName === "string" ?
        value.attendeeName.trim() : "";
    const attendeeUid =
      typeof value.attendeeUid === "string" ?
        value.attendeeUid.trim() : "";
    if (kind === "signature") {
      if (!attendeeName || attendeeName.length > 100) {
        throw new HttpsError(
          "invalid-argument",
          "A signature must name the attendee who signed."
        );
      }
      if (attendeeUid && !attendeeUids.includes(attendeeUid)) {
        throw new HttpsError(
          "invalid-argument",
          "A signature's attendee must be recorded as attending."
        );
      }
    }
    const file = bucket.file(path);
    const [exists, metaResponse] = await Promise.all([
      file.exists(),
      file.getMetadata().catch(() => null),
    ]);
    const metadata = metaResponse?.[0] ?? null;
    if (!exists[0] || !metadata) {
      throw new HttpsError(
        "invalid-argument",
        `Attachment ${fileName} was not uploaded.`
      );
    }
    const sizeBytes = Number(metadata.size ?? 0);
    if (!sizeBytes || sizeBytes > MAX_ATTACHMENT_BYTES) {
      throw new HttpsError(
        "invalid-argument",
        `Attachment ${fileName} is too large.`
      );
    }
    const storedType =
      typeof metadata.contentType === "string" ?
        metadata.contentType : contentType;
    if (!ALLOWED_ATTACHMENT_TYPES.has(storedType)) {
      throw new HttpsError(
        "invalid-argument",
        "Attachments must be PDF or image files."
      );
    }
    const attachment: MeetingAttachment = {
      fileName, path, contentType: storedType, sizeBytes, kind,
    };
    if (kind === "signature") {
      attachment.attendeeName = attendeeName;
      if (attendeeUid) attachment.attendeeUid = attendeeUid;
    }
    attachments.push(attachment);
  }
  return attachments;
}

/**
 * Validates the meeting date: `yyyy-MM-dd`, a real calendar date, not in
 * the future (one day of slack for time zones — the app sends the
 * facilitator's local date) and at most [MAX_DAYS_BACK] days ago.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @return {string} the date.
 */
function requireMeetingDate(request: CallableRequest): string {
  const date = requireString(request, "date");
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(date);
  const parsed = match ?
    new Date(Date.UTC(+match[1], +match[2] - 1, +match[3])) :
    null;
  if (!parsed || parsed.toISOString().slice(0, 10) !== date) {
    throw new HttpsError("invalid-argument", "date must be yyyy-MM-dd.");
  }
  const dayMs = 24 * 60 * 60 * 1000;
  const now = Date.now();
  if (parsed.getTime() > now + dayMs) {
    throw new HttpsError(
      "invalid-argument",
      "A meeting cannot be recorded for a future date."
    );
  }
  if (parsed.getTime() < now - (MAX_DAYS_BACK + 1) * dayMs) {
    throw new HttpsError(
      "invalid-argument",
      `A meeting can be recorded up to ${MAX_DAYS_BACK} days afterwards.`
    );
  }
  return date;
}

/**
 * The caller's uid, name, role in [organizationId] and assigned sites.
 * Refuses inactive callers and non-members. The System Administrator acts
 * as an Admin.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @param {string} organizationId the organization.
 * @return {Promise<object>} the caller.
 */
async function requireCaller(
  request: CallableRequest,
  organizationId: string
): Promise<{
  uid: string;
  role: string | null;
  siteIds: string[];
  name: string | null;
}> {
  const uid = request.auth?.uid;
  if (!uid) throw denied();
  const profile = (await getFirestore().doc(`users/${uid}`).get()).data();
  if (!profile || profile.accountStatus !== "active") throw denied();
  const name =
    typeof profile.name === "string" && profile.name.trim() ?
      profile.name.trim() :
      null;
  // The system-only Admin performs no operational safety action.
  if (profile.platformRole === "admin") throw denied();
  const membership = (
    await getFirestore().doc(`users/${uid}/memberships/${organizationId}`).get()
  ).data();
  if (!membership || membership.status !== "active") throw denied();
  const siteIds = Array.isArray(membership.siteIds) ?
    (membership.siteIds as unknown[]).filter(
      (id): id is string => typeof id === "string"
    ) :
    [];
  return {
    uid,
    role: typeof membership.role === "string" ? membership.role : null,
    siteIds,
    name,
  };
}

/**
 * Names of the organization's ACTIVE members among [uids]. Refuses the
 * whole request if any uid is not one — an attendance record must only
 * name real people of this organization.
 *
 * @param {string} organizationId the organization.
 * @param {string[]} uids the attendees' uids.
 * @return {Promise<Record<string, string>>} uid → name (blank names are
 * left out).
 */
async function requireAttendees(
  organizationId: string,
  uids: string[]
): Promise<Record<string, string>> {
  const db = getFirestore();
  const names: Record<string, string> = {};
  await Promise.all(uids.map(async (uid) => {
    const [profileSnap, membershipSnap] = await Promise.all([
      db.doc(`users/${uid}`).get(),
      db.doc(`users/${uid}/memberships/${organizationId}`).get(),
    ]);
    const profile = profileSnap.data();
    const membership = membershipSnap.data();
    if (
      !profile || profile.accountStatus !== "active" ||
      !membership || membership.status !== "active"
    ) {
      throw new HttpsError(
        "invalid-argument",
        "One of the attendees is not an active member of this organization."
      );
    }
    if (typeof profile.name === "string" && profile.name.trim()) {
      names[uid] = profile.name.trim();
    }
  }));
  return names;
}

/**
 * The structured minutes of a MONTHLY meeting (the secretary's record
 * shared after the meeting): agenda items with what was discussed and
 * decided, actions with an owner and due date, matters arising and
 * the next meeting's date. Weekly meetings carry no minutes — sending
 * any is refused, so the two kinds can never be confused. Absent
 * minutes stay absent (older clients), stored as null.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @param {string} kind the meeting kind.
 * @param {string[]} attendeeUids the recorded attendees.
 * @param {Record<string, string>} attendeeNames attendee uid → name.
 * @param {string[]} otherAttendees attendees without accounts.
 * @return {object|null} the validated minutes, or null.
 */
function parseMinutes(
  request: CallableRequest,
  kind: string,
  attendeeUids: string[],
  attendeeNames: Record<string, string>,
  otherAttendees: string[]
): object | null {
  const raw = (request.data ?? {}).minutes;
  if (raw === undefined || raw === null) return null;
  if (kind !== "monthlySupervisory") {
    throw new HttpsError("invalid-argument",
      "Structured minutes belong to the monthly meeting only.");
  }
  if (typeof raw !== "object" || Array.isArray(raw)) {
    throw new HttpsError("invalid-argument", "minutes must be an object.");
  }
  const value = raw as Record<string, unknown>;
  const text = (v: unknown, field: string, max: number): string => {
    const s = typeof v === "string" ? v.trim() : "";
    if (s.length > max) {
      throw new HttpsError("invalid-argument",
        `${field} must be ${max} characters or fewer.`);
    }
    return s;
  };
  const parseDay = (v: unknown, field: string): string | null => {
    if (v === undefined || v === null || v === "") return null;
    const s = text(v, field, 10);
    const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(s);
    const parsed = m ?
      new Date(Date.UTC(+m[1], +m[2] - 1, +m[3])) : null;
    if (!parsed || parsed.toISOString().slice(0, 10) !== s) {
      throw new HttpsError("invalid-argument",
        `${field} must be a yyyy-MM-dd date.`);
    }
    return s;
  };
  const rawItems = value.items ?? [];
  const rawActions = value.actions ?? [];
  if (!Array.isArray(rawItems) || rawItems.length > 30) {
    throw new HttpsError("invalid-argument",
      "A monthly meeting can have at most 30 agenda items.");
  }
  if (!Array.isArray(rawActions) || rawActions.length > 50) {
    throw new HttpsError("invalid-argument",
      "A monthly meeting can have at most 50 actions.");
  }
  const items = rawItems.map((entry, i) => {
    if (!entry || typeof entry !== "object" || Array.isArray(entry)) {
      throw new HttpsError("invalid-argument",
        "Each agenda item must be an object.");
    }
    const e = entry as Record<string, unknown>;
    const title = text(e.title, `Agenda item ${i + 1} title`, 120);
    const discussed = text(e.discussed, `Agenda item ${i + 1} discussed`, 1000);
    const decision = text(e.decision, `Agenda item ${i + 1} decision`, 1000);
    if (!title && !discussed && !decision) {
      throw new HttpsError("invalid-argument",
        "Each agenda item needs a title, discussion or decision.");
    }
    return {title, discussed: discussed || null,
      decision: decision || null};
  }).filter((item) => item.title || item.discussed || item.decision);
  const otherSet = new Set(otherAttendees);
  const actions = rawActions.map((entry, i) => {
    if (!entry || typeof entry !== "object" || Array.isArray(entry)) {
      throw new HttpsError("invalid-argument",
        "Each action must be an object.");
    }
    const e = entry as Record<string, unknown>;
    const actionText = text(e.text, `Action ${i + 1}`, 500);
    if (!actionText) {
      throw new HttpsError("invalid-argument",
        "Each action needs what must be done.");
    }
    const ownerUid = typeof e.ownerUid === "string" ? e.ownerUid.trim() : "";
    let ownerName = text(e.ownerName, `Action ${i + 1} owner`, 120);
    if (ownerUid) {
      if (!attendeeUids.includes(ownerUid)) {
        throw new HttpsError("invalid-argument",
          "An action's owner must be someone who attended.");
      }
      ownerName = attendeeNames[ownerUid] ?? ownerName;
    } else if (ownerName && !otherSet.has(ownerName)) {
      // A free-text owner name is allowed only for people without
      // accounts who are recorded as other attendees.
      throw new HttpsError("invalid-argument",
        "Name the action's owner from the people who attended.");
    }
    if (!ownerUid && !ownerName) {
      throw new HttpsError("invalid-argument",
        "Each action needs an owner.");
    }
    return {text: actionText, ownerUid: ownerUid || null,
      ownerName: ownerName || null,
      dueDate: parseDay(e.dueDate, `Action ${i + 1} due date`)};
  });
  const mattersArising =
    text(value.mattersArising, "Matters arising", 2000) || null;
  return {
    items,
    actions,
    mattersArising,
    nextMeetingDate: parseDay(value.nextMeetingDate, "Next meeting date"),
  };
}

/**
 * Records a weekly employee or monthly supervisory safety meeting that has
 * taken place, by the organization's Safety Officer: the date, site (or
 * every site, for a monthly supervisory meeting), the subjects covered
 * as the recorder entered them, who attended (members picked from the
 * organization, plus anyone without an account by name), notes (the
 * minutes), any concerns raised, and any verified attachments and
 * attendee signatures. The caller is the facilitator.
 */
export const recordSafetyMeeting = onCall(async (request) => {
  const organizationId = requireString(request, "organizationId");
  const kindRaw = (request.data ?? {}).kind;
  if (!(SAFETY_MEETING_KINDS as readonly unknown[]).includes(kindRaw)) {
    throw new HttpsError(
      "invalid-argument",
      "kind must be one of: " + SAFETY_MEETING_KINDS.join(", ")
    );
  }
  const kind = kindRaw as SafetyMeetingKind;
  const rawSiteId = (request.data ?? {}).siteId;
  const siteId =
    typeof rawSiteId === "string" && rawSiteId.trim() ?
      rawSiteId.trim() :
      null;

  const caller = await requireCaller(request, organizationId);
  // The Safety Officer records weekly and monthly meetings; Site
  // Managers and Foremen attend them but do not record them.
  if (caller.role !== "safetyOfficer") throw denied();
  if (kind === "weeklyEmployee" && !siteId) {
    throw new HttpsError(
      "invalid-argument",
      "Choose the site the weekly meeting was held for."
    );
  }

  const date = requireMeetingDate(request);
  const subjects = parseSubjects(request);
  if (subjects.length === 0) {
    throw new HttpsError(
      "invalid-argument",
      "Add at least one subject that was covered."
    );
  }
  const attendeeUids = stringList(
    request, "attendeeUids", MAX_ATTENDEES, 128, "attendee"
  );
  const otherAttendees = stringList(
    request, "otherAttendees", MAX_OTHER_ATTENDEES, 100, "other attendee"
  );
  if (attendeeUids.length + otherAttendees.length === 0) {
    throw new HttpsError(
      "invalid-argument",
      "Record at least one person who attended."
    );
  }
  const concerns = stringList(
    request, "concerns", MAX_CONCERNS, MAX_CONCERN_LENGTH, "concern"
  );
  const notesRaw = (request.data ?? {}).notes;
  const notes =
    typeof notesRaw === "string" && notesRaw.trim() ? notesRaw.trim() : null;
  if (notes && notes.length > MAX_NOTES_LENGTH) {
    throw new HttpsError(
      "invalid-argument",
      `Notes must be ${MAX_NOTES_LENGTH} characters or fewer.`
    );
  }

  const db = getFirestore();
  let siteName: string | null = null;
  if (siteId) {
    const site = (
      await db.doc(`organizations/${organizationId}/sites/${siteId}`).get()
    ).data();
    if (!site) {
      throw new HttpsError("not-found", "That site could not be found.");
    }
    siteName = typeof site.name === "string" ? site.name : null;
  }
  const attendeeNames = await requireAttendees(organizationId, attendeeUids);
  const minutes = parseMinutes(request, kind, attendeeUids, attendeeNames,
    otherAttendees);

  // The recorder may pre-allocate the meeting id so attachments and
  // signatures can be uploaded into its folder BEFORE recording; the
  // files are verified against the bucket here, never trusted.
  const meetings = db.collection(
    `organizations/${organizationId}/safety_meetings`
  );
  const rawMeetingId = (request.data ?? {}).meetingId;
  let ref = meetings.doc();
  if (typeof rawMeetingId === "string" && rawMeetingId.trim()) {
    const meetingId = rawMeetingId.trim();
    if (!/^[A-Za-z0-9_-]{8,128}$/.test(meetingId)) {
      throw new HttpsError("invalid-argument", "meetingId is invalid.");
    }
    ref = meetings.doc(meetingId);
    if ((await ref.get()).exists) {
      throw new HttpsError(
        "invalid-argument", "That meeting has already been recorded."
      );
    }
  }
  const attachments = await requireAttachments(
    organizationId, ref.id, request, attendeeUids
  );
  const signatures = attachments
    .filter((a) => a.kind === "signature")
    .map((a) => ({
      name: a.attendeeName ?? "",
      uid: a.attendeeUid ?? null,
      path: a.path,
      fileName: a.fileName,
    }));
  await ref.set({
    organizationId,
    kind,
    siteId,
    siteName,
    date,
    subjects,
    topics: subjects.map((s) => s.title),
    attachments,
    signatures,
    attendeeUids,
    attendeeNames,
    otherAttendees,
    attendeeCount: attendeeUids.length + otherAttendees.length,
    concerns,
    notes,
    minutes,
    facilitatorUid: caller.uid,
    facilitatorName: caller.name,
    createdAt: FieldValue.serverTimestamp(),
  });

  return {id: ref.id};
});
