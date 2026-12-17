/**
 * Daily Safety Meeting callables for JVA Safety.
 *
 * Stores one document per meeting at
 * `organizations/{orgId}/daily_safety_meetings/{id}` —
 * `firestore.rules` denies every client write to that collection outright,
 * so these callables are the only path that can create, edit or complete
 * one. Mirrors `worker_learning_callable.ts`'s shape: this is the SECOND
 * surface in this codebase where an ordinary operational role (`foreman`)
 * causes a write, and it follows the same "derive the acting identity from
 * `request.auth.uid` alone, never accept it as an argument" discipline.
 *
 * WHAT THE PLATFORM DOES AND DOES NOT DO
 *
 * This is a RECORD-KEEPING tool, not a meeting-conduct tool. The physical
 * toolbox talk happens off-platform; the foreman comes back afterward and
 * records what was covered — which activities, which meeting points, any
 * concerns raised, and that the meeting happened. A crew may meet in its own
 * language and attach a recording; nothing here transcribes or translates it,
 * so a meeting with a recording needs a written summary before it is sent
 * (2026-12-17): `concerns` is a caller-supplied list of plain
 * strings, stored and returned verbatim, never processed.
 *
 * WHAT AUTHORIZES A CALLER
 *
 * `requireActiveForeman`: the caller's OWN stored profile must be `active`,
 * belong to the named `organizationId`, hold the `foreman` role, and have
 * the named `siteId` in their own `siteIds` (granted only through
 * `assignWorkerToSite` — see `site_assignment_callable.ts`). This is
 * narrower than `requireOrganizationScopedManager`: a `siteManager` does not
 * automatically get to create or edit a site's daily meeting through this
 * file, because running a toolbox talk is a foreman's operational duty, not
 * an administrative one. `siteManager`/`admin` instead review the resulting
 * meeting record read-only — see PROJECT_CONTEXT.md §22A.
 *
 * None of these callables accept a `foremanId` argument on create, and every
 * subsequent callable re-fetches the stored meeting and checks
 * `meeting.foremanId === request.auth.uid` before allowing any edit — a
 * foreman can only ever act on a meeting they themselves started.
 *
 * THE VALIDATION CHAIN ON CREATE
 *
 * 1. The named site must exist within `organizationId` and its own
 *    `projectId` must match the one given — re-fetched fresh, never trusted
 *    from the request, mirroring `createActivity`'s site check.
 * 2. Every id in `activityIds` must name an existing, ACTIVE activity that
 *    belongs to that same site.
 * 3. Every id in `meetingPointIds` must name an existing, ACTIVE safety
 *    meeting point in the organization.
 *
 * A caller cannot create a meeting for an organization/project/site their
 * own profile does not grant them access to — see `requireActiveForeman`
 * above; nothing here trusts `organizationId`/`siteId` from the request
 * beyond using them to look up real documents to check against the caller's
 * own stored profile.
 *
 * WHAT A CALLER CANNOT DO
 *
 * - Create a meeting for an organization, project or site they do not have
 *   foreman access to (see the validation chain above).
 * - Edit or complete another foreman's meeting — every edit callable
 *   re-checks `meeting.foremanId === request.auth.uid` against the freshly
 *   fetched document, not the request payload.
 * - Move a meeting to a different organization/project/site after creation:
 *   `organizationId`, `projectId`, `siteId` and `foremanId` are all
 *   immutable.
 * - Learn anything from a refusal: every authorization failure returns the
 *   same opaque `permission-denied`.
 *
 * ATTENDANCE
 *
 * `recordMeetingAttendance` stores one `present`/`absent` record per worker
 * per meeting at `daily_safety_meetings/{id}/attendance/{workerId}` —
 * deterministic id, mirroring `worker_learning_callable.ts`'s
 * `${workerUid}_${learningId}` idempotency pattern. It is deliberately
 * unrelated to Safety Learning: it never reads or writes
 * `worker_learning_records`.
 *
 * Authorization for attendance is the SAME `requireOwnMeeting` chain as
 * `updateDailySafetyMeeting` (only the meeting's own foreman, only while
 * `inProgress`), plus two more checks specific to attendance:
 *
 * 1. `workerId` must belong to the meeting's own site — the caller cannot
 *    mark attendance for a worker outside their site, even one in the same
 *    organization.
 * 2. `workerId` must not equal the caller's own uid — a worker cannot mark
 *    themselves present, because the whole point of foreman-recorded
 *    attendance is that someone else vouches for who showed up.
 *
 * CONCERNS
 *
 * `addMeetingConcern`/`updateMeetingConcern`/`removeMeetingConcern` manage
 * structured concerns at `daily_safety_meetings/{id}/concerns/{concernId}` —
 * an auto-id subcollection (unlike `attendance`'s deterministic worker-uid
 * id, since a meeting can have many concerns and there is no natural unique
 * key to key them by). Each stores a `description`, a `category` (fixed
 * enum: `safety`/`equipment`/`environment`/`worker`/`other`) and a `status`
 * (`open`/`resolved`, always written `open` — resolving a concern is a later
 * feature's job, not this one's).
 *
 * Authorization: only the meeting's own foreman, always — but NOT uniformly
 * `inProgress`-only. `addMeetingConcern` deliberately ALSO accepts a
 * COMPLETED meeting (a worker may raise something with the foreman a day
 * later, or the foreman remembers something back at the office) — see that
 * callable's own doc comment for why. `updateMeetingConcern`/
 * `removeMeetingConcern` remain `inProgress`-only: a concern once logged can
 * never be edited or retracted after the fact, completed or not. This is
 * what "prevent silently altering historical meeting data" means at the
 * data layer for THOSE two — the callable itself is the only write path,
 * and it hard-stops once `status !== "inProgress"`.
 *
 * DISCUSSION CONTEXT (point notes)
 *
 * `setMeetingPointNote`/`removeMeetingPointNote` manage a discussion note per
 * COVERED meeting point at
 * `daily_safety_meetings/{id}/point_notes/{meetingPointId}` — a
 * DETERMINISTIC id keyed by the meeting point itself, mirroring
 * `attendance/{workerId}`'s shape (one current record per key), unlike
 * `concerns`' auto-id subcollection. **This is deliberately NOT a Concern.**
 * A note is plain free text describing what was actually explained/
 * discussed/decided about a covered point — e.g. "reminded workers to
 * maintain three points of contact on ladders; team confirmed
 * understanding" — never an issue with a category or status. It exists to
 * close the specific evidentiary gap where checking a meeting point's
 * checkbox alone proves nothing about whether it was genuinely discussed.
 * Optional: a meeting completes with or without notes on any given point.
 *
 * Authorization: only the meeting's own foreman. `setMeetingPointNote`
 * deliberately ALSO accepts a COMPLETED meeting, matching
 * `addMeetingConcern`'s exception — see that callable's doc comment. It
 * additionally confirms the named `meetingPointId` is currently on the
 * meeting's own `meetingPointIds` — a note is meaningless for a point that
 * was never actually recorded as covered. `removeMeetingPointNote` remains
 * `inProgress`-only.
 *
 * THE FOREMAN'S OWN POINTS
 *
 * `saveMeetingForemanPoint`/`removeMeetingForemanPoint` manage points the
 * Foreman types themself — a title, an optional "what was discussed" note
 * and an optional link to one of the meeting's activities — at
 * `daily_safety_meetings/{id}/foreman_points/{pointId}`. They belong to
 * that meeting only and never reach the Safety Meeting Point library (only
 * a Site Manager or Admin adds library points). A meeting can be completed
 * with library points, the Foreman's own points, or both.
 *
 * The meeting's `foremanPointCount` is kept in step in the same
 * transaction, so lists can show the total without reading the points.
 * `pointId` is chosen by the app, so a point saved with no signal and sent
 * twice is only stored once. Adding is allowed after completion (like
 * concerns and evidence), and until the Safety Officer ACCEPTS the
 * submitted meeting; editing and removing are likewise open to the
 * recorder (or the organization's Safety Officer) until acceptance.
 *
 * EVIDENCE
 *
 * `addMeetingEvidence`/`removeMeetingEvidence` manage supporting proof (a
 * photo of the foreman's handwritten toolbox-talk book, a sign-in sheet, a
 * briefing/site photo, or another document) at
 * `daily_safety_meetings/{id}/evidence/{evidenceId}` — an auto-id
 * subcollection, mirroring `concerns`' shape (a meeting can have many
 * pieces of evidence, no natural unique key). The actual file bytes are
 * uploaded to Cloud Storage by the CLIENT before calling this — see
 * `DailySafetyMeetingService.uploadMeetingEvidence`'s doc comment for the
 * pre-allocate-id / upload / then-call-the-callable sequencing, which
 * mirrors `HazardService.reportHazard` exactly. This callable only writes
 * the Firestore METADATA row (`storagePath`, `downloadUrl`, `evidenceType`,
 * `fileType`, an optional `description`, `uploadedBy`, `createdAt`), after
 * checking that the file really is in Storage (D2).
 *
 * **DELIBERATE EXCEPTION to the "everything freezes at completion" rule
 * that governs `activityIds`/`meetingPointIds`/`concerns`/point notes:
 * `addMeetingEvidence` may still be called on a COMPLETED meeting.** A
 * foreman may not have their physical safety book on hand at the exact
 * moment they complete the meeting on their phone; forcing them to keep
 * the meeting artificially `inProgress` until every photo is uploaded would
 * be worse for real field use than allowing evidence to arrive afterward.
 * This is why `addMeetingEvidence` calls `requireMeetingEditor` without
 * `assertMeetingEditable` — evidence may be added even to an accepted
 * meeting. Evidence METADATA is otherwise
 * immutable once written (no `updateMeetingEvidence` exists at all — a
 * wrong caption means delete-and-re-add, never a silent edit).
 * `removeMeetingEvidence`, by contrast, is refused once the meeting is
 * PUBLISHED or ACCEPTED — before publication (including after submission)
 * the recorder and the Safety Officer may still correct the record;
 * publication to the Site Manager freezes it, exactly like
 * `corrective_actions`' own "no delete" rule for a permanent record.
 *
 * D7 TRANSITION (R4/P5 completion, 2026-12-01): ATTENDANCE IS INDEPENDENT
 * OF LEARNING. The legacy "Needed today" learning gates described below
 * were REMOVED from meeting start, completion and attendance: a missing
 * acknowledgement never blocks attendance, a meeting start or its
 * completion. R4 briefing requirements (video or in-person briefing, each
 * acknowledged by the person) are the learning evidence; they are shown,
 * never enforced here. Historical attendance records keep their stored
 * `briefedInPerson`/`briefedLearningTitles` values unchanged. The text
 * below is kept as the record of the previous behaviour.
 *
 * SAFETY LEARNING GATE (LEARN -> BRIEF -> WORK, Phase 2/3) — REMOVED (D7)
 *
 * `createDailySafetyMeeting` and `completeDailySafetyMeeting` both require
 * the FOREMAN THEMSELF to have COMPLETED every ATTENDANCE-GATING
 * `SafetyLearning` item required for the meeting's own
 * `siteId`/`activityIds` — see `requireForemanLearningComplete`, called
 * once at creation (so a foreman cannot even START today's meeting with
 * outstanding gating learning) and again at completion (defense in depth,
 * in case a requirement newly applies mid-meeting — e.g. a meeting
 * point/activity is added via `updateDailySafetyMeeting` that carries its
 * own requirement). The rationale is that the foreman is the one
 * certifying, by running and then completing this record, that the toolbox
 * talk covered the required ground — that certification is not credible if
 * the foreman has not themselves completed the GATING learning the
 * organization requires for the very activities/site they are briefing on.
 *
 * `recordMeetingAttendance` requires the SAME of each individual WORKER
 * before they may be marked `present` (not `absent`) — resolved from the
 * meeting's own scope the same way. A worker with outstanding gating
 * learning may still attend and be marked `absent`, so the record is never
 * structurally stuck; they simply cannot be certified `present` until their
 * own gating learning is complete.
 *
 * **REQUIRED vs. ATTENDANCE-GATING — these are deliberately not the same
 * set.** `SafetyRequirement.gatesAttendance` (see that class's own doc
 * comment) distinguishes learning that is merely REQUIRED of a worker
 * (visible on `MySafetyLearningScreen`, counted in compliance — resolved by
 * `resolveRequiredLearningForScope`, unchanged) from the narrower subset
 * that additionally blocks Daily Safety Meeting attendance (resolved by
 * `resolveAttendanceGatingLearningIds`, both in
 * `worker_learning_callable.ts`). Every gate in THIS file —
 * `requireForemanLearningComplete`, `recordMeetingAttendance`'s
 * present-check, and `getMeetingAttendeeLearningStatus`'s preview below —
 * uses the GATING resolver exclusively. A requirement whose
 * `gatesAttendance` is `false` still contributes its learning ids to a
 * worker's overall required set (unaffected), it simply never appears in
 * `outstandingLearningTitles` here. A learning id required by BOTH a
 * gating and a non-gating requirement is still gating — see
 * `resolveAttendanceGatingLearningIds`'s own doc comment for exactly how
 * that overlap is resolved (per-learning-id, not per-requirement).
 *
 * The check re-derives gating learning from the MEETING's own
 * `siteId`/`activityIds` via `resolveAttendanceGatingLearningIds`
 * (`worker_learning_callable.ts`) — NOT from any `ActivityAssignment` the
 * foreman might hold, because that mechanism is `worker`-role only (see
 * `activity_assignment_callable.ts`'s `requireWorkerEligible`) and a foreman
 * is never assigned to an activity that way. Completion is checked against
 * the foreman's own `worker_learning_records` — the exact same collection
 * and `status == "completed"` rule `worker_learning_callable.ts` uses for a
 * worker's own progress, so "the foreman completed this" means the same
 * thing here as it does on `MySafetyLearningScreen`. A foreman with nothing
 * gating required of them for this meeting is never blocked.
 *
 * ATTENDEE LEARNING VISIBILITY (Phase 3, informational only)
 *
 * `getMeetingAttendeeLearningStatus` is the narrow, read-only counterpart to
 * the gate above: it lets a foreman see which of THEIR OWN meeting's
 * attendees have outstanding ATTENDANCE-GATING learning, without granting
 * any broader access to `worker_learning_records` — that collection's own
 * `firestore.rules` entry still denies `foreman` read access outright; this
 * callable is the deliberate, audited "elsewhere" its comment refers to. It
 * never blocks or gates anything (unlike `requireForemanLearningComplete`,
 * still the only hard gate, still checked only against the foreman) — it
 * exists purely so the workspace UI can show the foreman a heads-up before
 * they mark someone present, not to enforce a new rule on workers. It
 * deliberately uses the SAME gating resolver as the real gate (not the
 * broader "required" resolver) so this preview can never disagree with
 * what `recordMeetingAttendance` will actually enforce.
 */

import {FieldValue, Timestamp, getFirestore} from "firebase-admin/firestore";
import {getStorage} from "firebase-admin/storage";
import {CallableRequest, HttpsError, onCall} from "firebase-functions/v2/https";
import {isOfficerTitle} from "./account_approval";
import {createNotification} from "./notification_callable";
import {
  PRE_START_OUTCOMES,
  PreStartOutcome,
  siteManagersOf,
} from "./pre_start_check_callable";
import {changedFields, meetingAuditEntry} from "./meeting_audit";
import {changeConcerns} from "./meeting_concern_count";
import {siteTimeZone} from "./schedule_model";
import {projectInductionStatus} from "./induction_status";
import {INDUCTION_BLOCK_MESSAGES} from "./induction_model";
import {
  readSubmissionParts,
  snapshotSubmission,
} from "./meeting_review_callable";

/**
 * The site-local wall-clock time now (`HH:mm`, the site's time zone).
 *
 * @param {FirebaseFirestore.DocumentData | undefined} site the site.
 * @param {Date} now the instant.
 * @return {string} e.g. "07:05".
 */
export function siteLocalTime(
  site: FirebaseFirestore.DocumentData | undefined,
  now: Date = new Date()
): string {
  return new Intl.DateTimeFormat("en-GB", {timeZone: siteTimeZone(site),
    hour: "2-digit", minute: "2-digit", hourCycle: "h23"}).format(now);
}

/** A client-chosen idempotency id. */
export const CLIENT_ID_RE = /^[A-Za-z0-9_-]{8,64}$/;

/**
 * The single refusal returned for every authorization failure. Mirrors
 * `denied()` in `worker_learning_callable.ts`.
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
 * Reads and validates a required non-empty string argument. Duplicated
 * per-file per this codebase's existing convention.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @param {string} field the argument name.
 * @return {string} the validated value.
 */
function requireString(request: CallableRequest, field: string): string {
  const value = (request.data ?? {})[field];
  if (typeof value !== "string" || !value.trim()) {
    throw new HttpsError("invalid-argument", `${field} is required.`);
  }
  return value.trim();
}

/**
 * Reads an optional string-array argument (e.g. `activityIds`,
 * `meetingPointIds`, `concerns`), defaulting to an empty array.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @param {string} field the argument name.
 * @return {string[]} the validated array.
 */
function stringArray(request: CallableRequest, field: string): string[] {
  const value = (request.data ?? {})[field];
  if (value === undefined) return [];
  if (
    !Array.isArray(value) ||
    !value.every((item) => typeof item === "string" && item.trim())
  ) {
    throw new HttpsError(
      "invalid-argument",
      `${field} must be an array of non-empty strings.`
    );
  }
  return value.map((item) => (item as string).trim());
}

/**
 * Reads an optional string-array argument, returning null when absent so an
 * update callable can distinguish "not supplied" from "set to empty".
 *
 * @param {CallableRequest} request the incoming callable request.
 * @param {string} field the argument name.
 * @return {string[] | null} the validated array, or null.
 */
function optionalStringArray(
  request: CallableRequest,
  field: string
): string[] | null {
  if ((request.data ?? {})[field] === undefined) return null;
  return stringArray(request, field);
}

/**
 * Authorizes the caller as an active `foreman` of [organizationId] with
 * access to [siteId] through their own `siteIds`, and returns their uid.
 *
 * Every condition is checked server-side against the caller's own stored
 * profile — see this file's header note.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @param {string} organizationId the organization the action targets.
 * @param {string} siteId the site the action targets.
 * @return {Promise<string>} the authorized caller's own uid.
 */
export async function requireActiveForeman(
  request: CallableRequest,
  organizationId: string,
  siteId: string
): Promise<string> {
  return (await requireActiveRecorder(request, organizationId, siteId)).uid;
}

/** Who may record a daily safety meeting, and how they are displayed. */
export interface ActiveRecorder {
  uid: string;
  role: string;
  workerType: string | null;
  /** Display designation stored on the meeting: the role id, except a
   * subcontractor-type recorder, who is shown as
   * "subcontractorSafetyOfficer" (D-4: the subcontractor's Safety Officer
   * works through the existing Foreman account — a displayed designation
   * only, never wider access). */
  designation: string;
}

/**
 * Authorizes the caller to RECORD a daily safety meeting at [siteId] —
 * two recorder shapes, both checked against the caller's own stored
 * membership server-side:
 *
 * - an active `foreman` with [siteId] in their own `siteIds` (the classic
 *   recorder; a subcontractor's Safety Officer uses this same Foreman
 *   account and is displayed as such — D-4);
 * - an active `safetyOfficer` of the organization (company Safety Officer
 *   recording at any site — their `siteIds` are always empty by design,
 *   so the site check is the site-exists check at the call site).
 *
 * A Worker never records one, subcontractor or not (user, 2026-12-16).
 *
 * A Foreman must additionally be cleared by the site's project induction
 * where that project has induction in enforcement; the company Safety
 * Officer is exempt.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @param {string} organizationId the organization the action targets.
 * @param {string} siteId the site the action targets.
 * @return {Promise<ActiveRecorder>} the authorized recorder.
 */
export async function requireActiveRecorder(
  request: CallableRequest,
  organizationId: string,
  siteId: string
): Promise<ActiveRecorder> {
  const uid = request.auth?.uid;
  if (!uid) throw denied();

  const snapshot = await getFirestore().doc(`users/${uid}`).get();
  const profile = snapshot.data();
  if (!snapshot.exists || !profile) throw denied();
  if (profile.accountStatus !== "active") throw denied();

  const membershipSnapshot = await getFirestore()
    .doc(`users/${uid}/memberships/${organizationId}`)
    .get();
  const membership = membershipSnapshot.data();
  if (!membershipSnapshot.exists || !membership) throw denied();
  if (membership.status !== "active") throw denied();

  const role = typeof membership.role === "string" ? membership.role : "";
  const workerType = typeof membership.workerType === "string" ?
    membership.workerType :
    null;
  const siteIds: unknown = membership.siteIds;
  const atSite = Array.isArray(siteIds) && siteIds.includes(siteId);

  const isForeman = role === "foreman" && atSite;
  const isSafetyOfficer = role === "safetyOfficer";
  if (!isForeman && !isSafetyOfficer) throw denied();

  // Project induction blocks recording: a Foreman who has not completed
  // this project's induction (or owes its re-acknowledgement) cannot
  // record its daily meetings. The
  // company Safety Officer leads induction and is never blocked here;
  // awaiting sign-off never blocks (B1).
  if (!isSafetyOfficer) {
    const site = (await getFirestore().doc(
      `organizations/${organizationId}/sites/${siteId}`).get()).data();
    const projectId = typeof site?.projectId === "string" &&
      site.projectId ? site.projectId : null;
    if (projectId) {
      const {block} = await projectInductionStatus(organizationId,
        projectId, uid, new Date());
      if (block) {
        throw new HttpsError("failed-precondition",
          INDUCTION_BLOCK_MESSAGES[block]);
      }
    }
  }

  return {
    uid,
    role,
    workerType,
    designation: workerType === "subcontractor" && !isSafetyOfficer ?
      "subcontractorSafetyOfficer" :
      isSafetyOfficer && isOfficerTitle(membership.officerTitle) ?
        membership.officerTitle :
        role,
  };
}

/**
 * Whether [uid] holds an active `safetyOfficer` membership in
 * [organizationId] — the company Safety Officer who receives submitted
 * daily meetings and may still edit one before accepting it.
 *
 * @param {string} organizationId the organization.
 * @param {string} uid the caller.
 * @return {Promise<boolean>} true for an active Safety Officer.
 */
async function isOrganizationSafetyOfficer(
  organizationId: string,
  uid: string
): Promise<boolean> {
  const membership = (
    await getFirestore().doc(`users/${uid}/memberships/${organizationId}`)
      .get()
  ).data();
  return membership?.status === "active" &&
    membership?.role === "safetyOfficer";
}

/**
 * Loads a meeting for an EDIT: the meeting's own recorder, or the
 * organization's Safety Officer. Unlike [requireOwnMeeting] this does
 * not decide editability — [assertMeetingEditable] does, so evidence
 * can be added by an editor even after acceptance while summary and
 * topics cannot.
 *
 * @param {string} organizationId the organization the action targets.
 * @param {string} id the meeting's id.
 * @param {string} callerUid the caller's own uid.
 * @return {Promise<FirebaseFirestore.DocumentData>} the meeting's data.
 */
async function requireMeetingEditor(
  organizationId: string,
  id: string,
  callerUid: string
): Promise<FirebaseFirestore.DocumentData> {
  const snapshot = await getFirestore()
    .doc(`organizations/${organizationId}/daily_safety_meetings/${id}`)
    .get();
  const meeting = snapshot.data();
  if (!snapshot.exists || !meeting) {
    throw new HttpsError("not-found", "That meeting no longer exists.");
  }
  if (meeting.organizationId !== organizationId) {
    throw new HttpsError(
      "failed-precondition",
      "That meeting does not belong to the given organization."
    );
  }
  if (meeting.foremanId === callerUid) return meeting;
  if (await isOrganizationSafetyOfficer(organizationId, callerUid)) {
    return meeting;
  }
  throw denied();
}

/**
 * Refuses edits to a meeting the Safety Officer has already PUBLISHED —
 * publication to the Site Manager freezes the summary and topics (and
 * acceptance, the Site Manager's sign-off, keeps them frozen).
 *
 * @param {FirebaseFirestore.DocumentData} meeting the loaded meeting.
 */
function assertMeetingEditable(
  meeting: FirebaseFirestore.DocumentData
): void {
  if (meeting.review?.state === "accepted" ||
      meeting.review?.state === "published") {
    throw new HttpsError(
      "failed-precondition",
      "That meeting has already been published and can no longer " +
      "be changed."
    );
  }
}

/**
 * Loads the target site and confirms it belongs to [organizationId] and
 * [projectId].
 *
 * Exported so `safety_alert_callable.ts` can import this exact
 * implementation instead of maintaining its own copy — mirrors
 * `requireOrganizationScopedManager`'s own "define once, export, import
 * elsewhere" shape in `site_assignment_callable.ts`.
 *
 * @param {string} organizationId the organization the action targets.
 * @param {string} projectId the project the action targets.
 * @param {string} siteId the target site's id.
 * @return {Promise<void>} resolves when every check passes.
 */
export async function requireSiteMatches(
  organizationId: string,
  projectId: string,
  siteId: string
): Promise<void> {
  const snapshot = await getFirestore()
    .doc(`organizations/${organizationId}/sites/${siteId}`)
    .get();
  const site = snapshot.data();
  if (!snapshot.exists || !site) {
    throw new HttpsError("failed-precondition", "That site does not exist.");
  }
  if (site.organizationId !== organizationId || site.projectId !== projectId) {
    throw new HttpsError(
      "failed-precondition",
      "That site does not belong to the given organization and project."
    );
  }
}

/**
 * Validates that every id in [activityIds] refers to an existing, ACTIVE
 * `Activity` document within [organizationId] that belongs to [siteId].
 * Fetched fresh, never trusted from the request payload alone — mirrors
 * `requireLearningItemsExist` in `safety_learning_callable.ts`.
 *
 * @param {string} organizationId the organization the meeting belongs to.
 * @param {string} siteId the site the meeting belongs to.
 * @param {string[]} activityIds the ids to validate.
 * @return {Promise<void>} resolves when every id is confirmed valid.
 */
async function requireActivitiesAtSite(
  organizationId: string,
  siteId: string,
  activityIds: string[]
): Promise<void> {
  if (activityIds.length === 0) return;
  const db = getFirestore();
  const snapshots = await Promise.all(
    activityIds.map((id) =>
      db.doc(`organizations/${organizationId}/activities/${id}`).get()
    )
  );
  const invalid = snapshots
    .map((snapshot, index) => ({snapshot, id: activityIds[index]}))
    .filter(({snapshot}) => {
      const data = snapshot.data();
      return !snapshot.exists ||
        !data ||
        data.siteId !== siteId ||
        data.status !== "active";
    });
  if (invalid.length > 0) {
    throw new HttpsError(
      "failed-precondition",
      "One or more activities are not active at this site: " +
        invalid.map(({id}) => id).join(", ")
    );
  }
}

/**
 * Validates that every id in [meetingPointIds] refers to an existing,
 * ACTIVE `SafetyMeetingPoint` document within [organizationId]. Mirrors
 * `requireActivitiesAtSite` above.
 *
 * @param {string} organizationId the organization the meeting belongs to.
 * @param {string[]} meetingPointIds the ids to validate.
 * @return {Promise<void>} resolves when every id is confirmed valid.
 */
async function requireActiveMeetingPoints(
  organizationId: string,
  meetingPointIds: string[]
): Promise<void> {
  if (meetingPointIds.length === 0) return;
  const db = getFirestore();
  const snapshots = await Promise.all(
    meetingPointIds.map((id) =>
      db
        .doc(`organizations/${organizationId}/safety_meeting_points/${id}`)
        .get()
    )
  );
  const invalid = snapshots
    .map((snapshot, index) => ({snapshot, id: meetingPointIds[index]}))
    .filter(({snapshot}) => {
      const data = snapshot.data();
      return !snapshot.exists || !data || data.status !== "active";
    });
  if (invalid.length > 0) {
    throw new HttpsError(
      "failed-precondition",
      "One or more safety meeting points are not active: " +
        invalid.map(({id}) => id).join(", ")
    );
  }
}

/**
 * Loads the target meeting, confirms it belongs to [organizationId], and
 * confirms the caller is its own foreman. Returns the stored data.
 *
 * Exported so `corrective_action_callable.ts` can authorize a corrective
 * action raised from a meeting with this exact check.
 *
 * @param {string} organizationId the organization the action targets.
 * @param {string} id the meeting's id.
 * @param {string} callerUid the caller's own uid.
 * @return {Promise<FirebaseFirestore.DocumentData>} the meeting's stored
 * data.
 */
export async function requireOwnMeeting(
  organizationId: string,
  id: string,
  callerUid: string
): Promise<FirebaseFirestore.DocumentData> {
  const snapshot = await getFirestore()
    .doc(`organizations/${organizationId}/daily_safety_meetings/${id}`)
    .get();
  const meeting = snapshot.data();
  if (!snapshot.exists || !meeting) {
    throw new HttpsError("not-found", "That meeting no longer exists.");
  }
  if (meeting.organizationId !== organizationId) {
    throw new HttpsError(
      "failed-precondition",
      "That meeting does not belong to the given organization."
    );
  }
  if (meeting.foremanId !== callerUid) {
    throw denied();
  }
  return meeting;
}

/**
 * Validates the risk assessments (AHAs) a Foreman says were covered at this
 * meeting: each must be an ACCEPTED AHA for the meeting's own site. Returns
 * a snapshot of each (name and revision) to store on the meeting, so the
 * record still reads correctly after the AHA is revised.
 *
 * @param {string} organizationId the organization.
 * @param {string} siteId the meeting's site.
 * @param {string[]} ids the covered AHA ids.
 * @return {Promise<object[]>} id, featureOfWork and revision of each.
 */
async function requireAcceptedAhasAtSite(
  organizationId: string,
  siteId: string,
  ids: string[]
): Promise<{id: string; featureOfWork: string; revision: number}[]> {
  const db = getFirestore();
  return Promise.all(ids.map(async (id) => {
    const aha = (
      await db.doc(`organizations/${organizationId}/risk_assessments/${id}`)
        .get()
    ).data();
    if (!aha || aha.status !== "accepted" || aha.siteId !== siteId) {
      throw new HttpsError(
        "invalid-argument",
        "Only an accepted risk assessment for this site can be covered."
      );
    }
    return {
      id,
      featureOfWork: typeof aha.featureOfWork === "string" ?
        aha.featureOfWork :
        "",
      revision: typeof aha.revision === "number" ? aha.revision : 1,
    };
  }));
}

/**
 * Today's activities that still need their risk assessment (AHA) covered.
 * The Safety Plan: Foremen cover the activity hazard analysis with the crew
 * before work begins. An accepted AHA of the site applies to an activity
 * when it lists that activity, or lists none (it covers the whole site).
 * An activity with an applicable AHA is covered once ANY applicable AHA is
 * in [coveredIds]; an activity with none applicable needs nothing.
 *
 * @param {string} organizationId the organization.
 * @param {string} siteId the meeting's site.
 * @param {string[]} activityIds the meeting's activities.
 * @param {string[]} coveredIds the AHAs ticked as covered.
 * @return {Promise<string[]>} the names of the activities still needing
 * one (empty when the meeting may be completed).
 */
async function activitiesNeedingAha(
  organizationId: string,
  siteId: string,
  activityIds: string[],
  coveredIds: string[]
): Promise<string[]> {
  const db = getFirestore();
  const snapshot = await db
    .collection(`organizations/${organizationId}/risk_assessments`)
    .where("siteId", "==", siteId)
    .where("status", "==", "accepted")
    .get();
  const ahas = snapshot.docs.map((doc) => ({
    id: doc.id,
    activityIds: (doc.data().activityIds as string[] | undefined) ?? [],
  }));
  const missing = activityIds.filter((activityId) => {
    const applicable = ahas.filter(
      (a) => a.activityIds.length === 0 || a.activityIds.includes(activityId)
    );
    return applicable.length > 0 &&
      !applicable.some((a) => coveredIds.includes(a.id));
  });
  return Promise.all(missing.map(async (id) => {
    const activity = (
      await db.doc(`organizations/${organizationId}/activities/${id}`).get()
    ).data();
    return typeof activity?.name === "string" ? activity.name : id;
  }));
}

/**
 * Updates an in-progress meeting's `activityIds`, `meetingPointIds` and/or
 * `concerns` and/or `ahaIds` (the accepted risk assessments covered with
 * the crew) — the foreman accepting/removing/adding recommended meeting
 * points and recording concerns after the physical meeting. Only the
 * meeting's own foreman may call this (see `requireOwnMeeting`), and only
 * while it is still `inProgress`: a completed meeting is a closed record.
 */
export const updateDailySafetyMeeting = onCall(async (request) => {
  const organizationId = requireString(request, "organizationId");
  const id = requireString(request, "id");
  const foremanId = request.auth?.uid;
  if (!foremanId) throw denied();

  const meeting = await requireOwnMeeting(organizationId, id, foremanId);
  if (meeting.status !== "inProgress") {
    throw new HttpsError(
      "failed-precondition",
      "That meeting has already been completed."
    );
  }

  const activityIds = optionalStringArray(request, "activityIds");
  const meetingPointIds = optionalStringArray(request, "meetingPointIds");
  const concerns = optionalStringArray(request, "concerns");
  const ahaIds = optionalStringArray(request, "ahaIds");
  // Retired 2026-12-02: a legacy (manual-activity) meeting is a historical
  // record — its activities and legacy risk-assessment coverage are no
  // longer edited.
  if (meeting.source !== "schedule") {
    throw new HttpsError("failed-precondition",
      "This meeting belongs to the retired manual-activity workflow and is " +
        "kept read-only. Today's meetings start from the schedule.");
  }
  // P5: a schedule-linked meeting covers its SCHEDULED activities and the
  // plan's AHAs (startScheduledMeeting / setScheduledMeetingAhaCoverage) —
  // never legacy activities or legacy risk assessments.
  if (meeting.source === "schedule" &&
    ((activityIds !== null && activityIds.length > 0) ||
      (ahaIds !== null && ahaIds.length > 0))) {
    throw new HttpsError(
      "failed-precondition",
      "This meeting covers its scheduled activities; legacy activities " +
        "and risk assessments cannot be added to it."
    );
  }
  const ahasCovered = ahaIds === null ?
    null :
    await requireAcceptedAhasAtSite(
      organizationId,
      meeting.siteId as string,
      [...new Set(ahaIds)]
    );

  if (activityIds !== null) {
    await requireActivitiesAtSite(
      organizationId,
      meeting.siteId as string,
      activityIds
    );
  }
  if (meetingPointIds !== null) {
    await requireActiveMeetingPoints(organizationId, meetingPointIds);
  }

  const update: Record<string, unknown> = {
    ...(activityIds !== null ? {activityIds} : {}),
    ...(meetingPointIds !== null ? {meetingPointIds} : {}),
    ...(concerns !== null ? {concerns} : {}),
    ...(ahasCovered !== null ?
      {ahaIds: ahasCovered.map((a) => a.id), ahasCovered} :
      {}),
  };
  // Nothing recognised to change (only unknown fields were sent).
  if (Object.keys(update).length === 0) return {id, organizationId};

  // The audit entry names only what changed; `ahasCovered` is left out as
  // it only repeats `ahaIds` with names. An update that changes nothing
  // writes no entry.
  const audited = {...update};
  delete audited.ahasCovered;
  const changes = changedFields(meeting, audited);

  const db = getFirestore();
  const batch = db.batch();
  batch.update(
    db.doc(`organizations/${organizationId}/daily_safety_meetings/${id}`),
    update
  );
  if (Object.keys(changes.after).length > 0) {
    const audit = meetingAuditEntry({
      organizationId,
      meetingId: id,
      actorUid: foremanId,
      action: "meeting.updated",
      metadata: changes,
    });
    batch.set(audit.ref, audit.data);
  }
  await batch.commit();

  return {id, organizationId};
});

/**
 * Completes an in-progress meeting: sets `status` to `completed`,
 * `endTime`/`completedAt` to the server time. Only the meeting's own
 * foreman may call this, and only while it is still `inProgress` —
 * completion is a one-way transition, matching every other terminal status
 * in this codebase (e.g. a completed `WorkerLearningRecord`).
 *
 * At least one activity and one meeting point must be recorded before a
 * meeting can be completed — an empty completed meeting would be a record
 * of nothing having been discussed, which defeats the point of keeping this
 * record at all.
 */
export const completeDailySafetyMeeting = onCall(async (request) => {
  const organizationId = requireString(request, "organizationId");
  const id = requireString(request, "id");
  const foremanId = request.auth?.uid;
  if (!foremanId) throw denied();

  const meeting = await requireOwnMeeting(organizationId, id, foremanId);
  if (meeting.status !== "inProgress") {
    throw new HttpsError(
      "failed-precondition",
      "That meeting has already been completed."
    );
  }

  // Retired 2026-12-02: legacy (manual-activity) meetings are historical
  // records and cannot be completed now.
  if (meeting.source !== "schedule") {
    throw new HttpsError("failed-precondition",
      "This meeting belongs to the retired manual-activity workflow and is " +
        "kept read-only. Today's meetings start from the schedule.");
  }
  const activityIds = (meeting.activityIds as string[] | undefined) ?? [];
  const meetingPointIds =
    (meeting.meetingPointIds as string[] | undefined) ?? [];
  const fromSchedule = meeting.source === "schedule";
  const links = (meeting.scheduleLinks ?? []) as FirebaseFirestore
    .DocumentData[];
  // A point the Foreman typed counts the same as a library point.
  const foremanPointCount = (await getFirestore()
    .collection(
      `organizations/${organizationId}/daily_safety_meetings/${id}` +
        "/foreman_points"
    )
    .count()
    .get()).data().count;
  if (
    (fromSchedule ? links.length : activityIds.length) === 0 ||
    meetingPointIds.length + foremanPointCount === 0
  ) {
    throw new HttpsError(
      "failed-precondition",
      "At least one activity and one meeting point must be recorded before " +
        "completing this meeting."
    );
  }

  // Safety Plan: Foremen cover the activity hazard analysis with the crew
  // before work begins — for a schedule-linked meeting, at least one of
  // each scheduled activity's PLAN AHAs (the same rule, on the baseline).
  const covered = new Set<string>(
    (meeting.baselineAhaIds as string[] | undefined) ?? []);
  const needingAha = fromSchedule ?
    links
      .filter((l) => Array.isArray(l.ahas) && l.ahas.length > 0 &&
        !l.ahas.some((a: {id: string}) => covered.has(a.id)))
      .map((l) => String(l.activityName)) :
    await activitiesNeedingAha(
      organizationId,
      meeting.siteId as string,
      activityIds,
      (meeting.ahaIds as string[] | undefined) ?? []
    );
  if (needingAha.length > 0) {
    throw new HttpsError(
      "failed-precondition",
      "Cover the risk assessment (AHA) with the crew, and tick it, for: " +
        needingAha.join(", ") + "."
    );
  }

  // Not everyone speaks the crew's language: a recording alone is not a
  // record the office can read.
  if (!String(meeting.summary ?? "").trim()) {
    const files = await getFirestore().collection(
      `organizations/${organizationId}/daily_safety_meetings/${id}/evidence`
    ).get();
    if (files.docs.some((d) =>
      String(d.data().fileType ?? "").startsWith("audio/"))) {
      throw new HttpsError("failed-precondition",
        "This meeting has a recording. Write a short summary too, so " +
          "everyone can read what was said.");
    }
  }

  // D7: no learning gate on completing a meeting.

  const {crewOutcome, crewOutcomeNote} = optionalCrewOutcome(request);

  const now = FieldValue.serverTimestamp();
  const db = getFirestore();
  // A subcontractor's Safety Officer shares the Foreman's account: the
  // record names both.
  const safetyOfficerName = (await db.doc(
    `users/${foremanId}/memberships/${organizationId}`).get())
    .data()?.safetyOfficerName ?? null;
  // R4/P5 (Area D): every completion is a SUBMISSION — an immutable
  // snapshot for the Site Manager's review (see meeting_review_callable).
  const parts = await readSubmissionParts(organizationId, id);
  const audit = meetingAuditEntry({
    organizationId,
    meetingId: id,
    actorUid: foremanId,
    action: meeting.correction ? "meeting.resubmitted" : "meeting.completed",
    metadata: {
      crewOutcome,
      activityIds,
      meetingPointIds,
      foremanPointCount,
      ahaIds: (meeting.ahaIds as string[] | undefined) ?? [],
      ...(fromSchedule ? {
        scheduleEntryIds: links.map((l) => l.entryId),
        baselineAhaIds: Array.from(covered),
      } : {}),
    },
  });
  const batch = db.batch();
  const submission = snapshotSubmission(batch, {organizationId,
    meetingId: id, meeting, parts, submittedBy: foremanId,
    completion: {status: "completed", crewOutcome, crewOutcomeNote,
      safetyOfficerName}});
  batch.update(
    db.doc(`organizations/${organizationId}/daily_safety_meetings/${id}`),
    {
      status: "completed",
      endTime: now,
      completedAt: now,
      crewOutcome,
      crewOutcomeNote,
      safetyOfficerName,
      ...submission.update,
    }
  );
  audit.data.metadata = {...audit.data.metadata,
    submissionNumber: submission.submissionNumber};
  batch.set(audit.ref, audit.data);
  await batch.commit();

  if (crewOutcome === "stop") {
    const managers = await siteManagersOf(organizationId);
    await Promise.all(managers.map((recipientUid) => createNotification({
      organizationId,
      recipientUid,
      type: "safetyMeeting",
      title: "Crew STOP at today's safety meeting",
      message: `The Foreman stopped work for the crew: ${crewOutcomeNote}`,
      relatedEntityType: "dailySafetyMeeting",
      relatedEntityId: id,
      // UPGRADE PHASE 2: an immediate alert (B), never grouped.
      alert: {kind: "crewStop", siteId: typeof meeting.siteId === "string" ?
        meeting.siteId : null},
    })));
  }

  return {id, organizationId, status: "completed", crewOutcome,
    submissionNumber: submission.submissionNumber};
});

/**
 * Reads the Foreman's crew result for a meeting being completed — GO, GO
 * corrected, or STOP, the same three outcomes as a worker's Pre-Start Check
 * — and its note, which is required for anything other than GO.
 *
 * Optional on the server so a client built before crew results existed can
 * still complete a meeting (stored as null); the app always sends one.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @return {object} the validated `crewOutcome` (or null) and its
 * `crewOutcomeNote` (or null).
 */
function optionalCrewOutcome(request: CallableRequest): {
  crewOutcome: PreStartOutcome | null;
  crewOutcomeNote: string | null;
} {
  const data = request.data ?? {};
  const outcome = data.crewOutcome;
  if (outcome === undefined || outcome === null) {
    return {crewOutcome: null, crewOutcomeNote: null};
  }
  if (!(PRE_START_OUTCOMES as readonly unknown[]).includes(outcome)) {
    throw new HttpsError(
      "invalid-argument",
      "crewOutcome must be one of: " + PRE_START_OUTCOMES.join(", ")
    );
  }
  const note = typeof data.crewOutcomeNote === "string" ?
    data.crewOutcomeNote.trim() :
    "";
  if (outcome !== "go" && !note) {
    throw new HttpsError(
      "invalid-argument",
      "Please add a note explaining the crew result."
    );
  }
  if (note.length > 500) {
    throw new HttpsError(
      "invalid-argument",
      "The crew result note must be 500 characters or fewer."
    );
  }
  return {
    crewOutcome: outcome as PreStartOutcome,
    crewOutcomeNote: note || null,
  };
}

/**
 * Validates that [workerId] refers to an existing, active user who belongs
 * to [siteId] within [organizationId] — re-fetched fresh, never trusted from
 * the request payload. Mirrors `requireActiveForeman`'s own profile checks,
 * applied to the TARGET worker instead of the caller.
 *
 * Exported so `hazard_callable.ts` can import this exact implementation
 * instead of maintaining its own copy — mirrors `requireSiteMatches`'s own
 * "define once, export, import elsewhere" shape in this same file. There, it
 * confirms a hazard reporter actually has site access before a hazard can be
 * filed against that site.
 *
 * @param {string} organizationId the organization the meeting belongs to.
 * @param {string} siteId the meeting's own site.
 * @param {string} workerId the worker being marked present/absent.
 * @return {Promise<void>} resolves when every check passes.
 */
export async function requireWorkerAtSite(
  organizationId: string,
  siteId: string,
  workerId: string
): Promise<void> {
  const snapshot = await getFirestore().doc(`users/${workerId}`).get();
  const profile = snapshot.data();
  if (!snapshot.exists || !profile) {
    throw new HttpsError("failed-precondition", "That worker does not exist.");
  }
  if (profile.accountStatus !== "active") {
    throw new HttpsError(
      "failed-precondition",
      "That worker is not an active member of this organization."
    );
  }

  // Organization membership and siteIds live on the worker's own membership
  // document for this organization under the multi-organization model, not
  // scalar profile fields.
  const membershipSnapshot = await getFirestore()
    .doc(`users/${workerId}/memberships/${organizationId}`)
    .get();
  const membership = membershipSnapshot.data();
  if (
    !membershipSnapshot.exists || !membership ||
    membership.status !== "active"
  ) {
    throw new HttpsError(
      "failed-precondition",
      "That worker does not belong to the given organization."
    );
  }
  const siteIds: unknown = membership.siteIds;
  const hasSiteAccess = Array.isArray(siteIds) && siteIds.includes(siteId);
  if (!hasSiteAccess) {
    throw new HttpsError(
      "failed-precondition",
      "That worker does not belong to this meeting's site."
    );
  }
}

/**
 * Records or updates one worker's `present`/`absent` attendance status for
 * an in-progress meeting, at
 * `daily_safety_meetings/{id}/attendance/{workerId}`.
 *
 * Only the meeting's own foreman may call this (see `requireOwnMeeting`),
 * only while the meeting is still `inProgress`, and never for the caller's
 * own uid — a worker cannot mark themselves present, and since only the
 * foreman may call this at all, the foreman cannot record their own
 * attendance either. `workerId` must belong to the meeting's own site (see
 * `requireWorkerAtSite`). Idempotent: calling again for the same worker
 * overwrites their previous status rather than creating a duplicate,
 * because the document id is the worker's own uid.
 *
 * LEARN -> BRIEF -> WORK (Phase 3): marking a worker `present` also
 * requires that worker to have COMPLETED every ATTENDANCE-GATING
 * `SafetyLearning` item required for this meeting's own
 * `siteId`/`activityIds` — resolved via `resolveAttendanceGatingLearningIds`
 * and `outstandingLearningTitles`, the same helpers
 * `requireForemanLearningComplete` uses for the foreman (see this file's
 * header note, "REQUIRED vs. ATTENDANCE-GATING", for why this is
 * deliberately narrower than the worker's overall required-learning set).
 * A worker with outstanding gating learning may still be marked `absent`,
 * so the attendance record is never structurally stuck — only `present` is
 * gated.
 */
export const recordMeetingAttendance = onCall(async (request) => {
  const organizationId = requireString(request, "organizationId");
  const meetingId = requireString(request, "meetingId");
  const workerId = requireString(request, "workerId");
  const statusValue = requireString(request, "status");
  if (statusValue !== "present" && statusValue !== "absent" &&
    statusValue !== "late") {
    throw new HttpsError(
      "invalid-argument",
      "status must be 'present', 'late' or 'absent'."
    );
  }
  // P5: an optional note (why absent, how late). Plain text, kept verbatim.
  const rawNote = (request.data ?? {}).note;
  if (rawNote !== undefined && rawNote !== null &&
    (typeof rawNote !== "string" || rawNote.trim().length > 300)) {
    throw new HttpsError("invalid-argument",
      "note must be at most 300 characters.");
  }
  const attendanceNote = typeof rawNote === "string" && rawNote.trim() ?
    rawNote.trim() : null;

  const foremanId = request.auth?.uid;
  if (!foremanId) throw denied();

  if (workerId === foremanId) {
    throw new HttpsError(
      "failed-precondition",
      "You cannot record your own attendance."
    );
  }

  const meeting = await requireOwnMeeting(organizationId, meetingId, foremanId);
  if (meeting.status !== "inProgress") {
    throw new HttpsError(
      "failed-precondition",
      "That meeting has already been completed."
    );
  }

  const siteId = meeting.siteId as string;
  await requireWorkerAtSite(organizationId, siteId, workerId);

  // P5: on a schedule-linked meeting only the CREW of its scheduled
  // activities attend — as linked, or as the entry stands now.
  let crewEntryIds: string[] | null = null;
  if (meeting.source === "schedule") {
    const links = (meeting.scheduleLinks ?? []) as FirebaseFirestore
      .DocumentData[];
    const current = await Promise.all(links.map((l) => getFirestore()
      .doc(`organizations/${organizationId}/work_schedules/` +
        `${l.scheduleId}/entries/${l.entryId}`).get()));
    crewEntryIds = links
      .filter((l, i) => (l.crewUids ?? []).includes(workerId) ||
        (current[i].data()?.crewUids ?? []).includes(workerId))
      .map((l) => String(l.entryId));
    if (crewEntryIds.length === 0) {
      throw new HttpsError(
        "failed-precondition",
        "That worker is not on the crew of this meeting's scheduled " +
          "activities."
      );
    }
  }

  // D7: attendance is independent of learning — no learning check here.
  // A legacy client's `briefedInPerson` flag is ignored.

  // Conflict protection: `basisStatus` is the status the Foreman saw when
  // marking ("none" for no record). If someone else's mark landed in
  // between (another device, or an older offline replay), the change is
  // REFUSED — never silently overwritten — unless it already matches.
  const rawBasis = (request.data ?? {}).basisStatus;
  const basisStatus = rawBasis === undefined || rawBasis === null ?
    null : rawBasis;
  if (basisStatus !== null && !["none", "present", "late", "absent"]
    .includes(basisStatus)) {
    throw new HttpsError("invalid-argument",
      "basisStatus must be none, present, late or absent.");
  }

  const db = getFirestore();
  const attendanceRef = db.doc(
    `organizations/${organizationId}/daily_safety_meetings/${meetingId}` +
      `/attendance/${workerId}`
  );
  const outcome = await db.runTransaction(async (tx) => {
    const previous = (await tx.get(attendanceRef)).data();
    const stored = String(previous?.status ?? "none");
    if (previous && stored === statusValue &&
      (previous.note ?? null) === attendanceNote) {
      return {alreadyRecorded: true};
    }
    if (basisStatus !== null && stored !== basisStatus) {
      throw new HttpsError("aborted",
        `This worker's attendance was changed to "${stored}" since you ` +
          "looked. Check it and record it again if it is still wrong.");
    }
    const audit = meetingAuditEntry({
      organizationId,
      meetingId,
      actorUid: foremanId,
      action: "meeting.attendanceRecorded",
      metadata: {
        workerId,
        before: previous ? {status: previous.status ?? null} : null,
        after: {status: statusValue},
        ...(attendanceNote ? {hasNote: true} : {}),
      },
    });
    tx.set(attendanceRef, {
      meetingId,
      organizationId,
      siteId,
      workerId,
      status: statusValue,
      note: attendanceNote,
      ...(crewEntryIds ? {entryIds: crewEntryIds} : {}),
      recordedAt: FieldValue.serverTimestamp(),
      recordedBy: foremanId,
      // MERGE: fields of an earlier mark that this one does not set — a
      // pre-D7 record's `briefedInPerson`/`briefedLearningTitles`, the
      // late-arrival `supplementaryBriefingIds` — are kept, never dropped.
    }, {merge: true});
    tx.set(audit.ref, audit.data);
    return {alreadyRecorded: false};
  });

  return {
    organizationId,
    meetingId,
    workerId,
    status: statusValue,
    ...outcome,
  };
});

/**
 * The Foreman's SUMMARY of their meeting (what was discussed and decided;
 * plain text, at most 2000 characters, stored verbatim). Recorder or
 * Safety Officer editor, until accepted (including one returned for
 * correction). Audited.
 */
export const setMeetingSummary = onCall(async (request) => {
  const organizationId = requireString(request, "organizationId");
  const meetingId = requireString(request, "meetingId");
  const raw = (request.data ?? {}).summary;
  if (typeof raw !== "string" || !raw.trim() || raw.trim().length > 2000) {
    throw new HttpsError("invalid-argument",
      "summary is required (at most 2000 characters).");
  }
  const summary = raw.trim();
  const foremanId = request.auth?.uid;
  if (!foremanId) throw denied();
  const meeting = await requireMeetingEditor(organizationId, meetingId,
    foremanId);
  assertMeetingEditable(meeting);
  if (meeting.summary === summary) return {meetingId, summary};
  const db = getFirestore();
  const audit = meetingAuditEntry({organizationId, meetingId,
    actorUid: foremanId, action: "meeting.summarySet",
    metadata: {hadSummary: typeof meeting.summary === "string",
      length: summary.length}});
  const batch = db.batch();
  batch.update(db.doc(`organizations/${organizationId}/` +
    `daily_safety_meetings/${meetingId}`), {summary,
    summaryUpdatedAt: Timestamp.now()});
  batch.set(audit.ref, audit.data);
  await batch.commit();
  return {meetingId, summary};
});

const CONCERN_CATEGORIES = [
  "safety",
  "equipment",
  "environment",
  "worker",
  "other",
] as const;
type ConcernCategory = (typeof CONCERN_CATEGORIES)[number];

/**
 * Validates and returns the `category` argument, refusing anything outside
 * the fixed set this stage supports.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @return {ConcernCategory} the validated category.
 */
function requireConcernCategory(request: CallableRequest): ConcernCategory {
  const value = requireString(request, "category");
  if (!(CONCERN_CATEGORIES as readonly string[]).includes(value)) {
    throw new HttpsError(
      "invalid-argument",
      "category must be one of: " + CONCERN_CATEGORIES.join(", ")
    );
  }
  return value as ConcernCategory;
}

/**
 * Loads the target meeting via `requireOwnMeeting` and additionally confirms
 * it is still `inProgress` — the shared precondition for every concern
 * write. Concerns become part of the permanent meeting record once
 * completed, so every one of `addMeetingConcern`/`updateMeetingConcern`/
 * `removeMeetingConcern` refuses past that point, with no exception for the
 * meeting's own foreman.
 *
 * @param {string} organizationId the organization the action targets.
 * @param {string} meetingId the meeting's id.
 * @param {string} callerUid the caller's own uid.
 * @return {Promise<FirebaseFirestore.DocumentData>} the meeting's stored
 * data.
 */
async function requireInProgressOwnMeeting(
  organizationId: string,
  meetingId: string,
  callerUid: string
): Promise<FirebaseFirestore.DocumentData> {
  const meeting = await requireOwnMeeting(organizationId, meetingId, callerUid);
  if (meeting.status !== "inProgress") {
    throw new HttpsError(
      "failed-precondition",
      "That meeting has already been completed."
    );
  }
  return meeting;
}

/**
 * Loads the target concern and confirms it belongs to [organizationId] and
 * [meetingId] — re-fetched fresh, never trusted from the request payload.
 * Mirrors `requireOwnMeeting`'s own shape, applied to a concern instead of
 * the meeting itself.
 *
 * @param {string} organizationId the organization the action targets.
 * @param {string} meetingId the meeting the concern must belong to.
 * @param {string} concernId the concern's id.
 * @return {Promise<FirebaseFirestore.DocumentReference>} a reference to the
 * validated concern document.
 */
async function requireOwnMeetingConcern(
  organizationId: string,
  meetingId: string,
  concernId: string
): Promise<FirebaseFirestore.DocumentReference> {
  const ref = getFirestore().doc(
    `organizations/${organizationId}/daily_safety_meetings/${meetingId}` +
      `/concerns/${concernId}`
  );
  const snapshot = await ref.get();
  const concern = snapshot.data();
  if (!snapshot.exists || !concern) {
    throw new HttpsError("not-found", "That concern no longer exists.");
  }
  if (
    concern.organizationId !== organizationId ||
    concern.meetingId !== meetingId
  ) {
    throw new HttpsError(
      "failed-precondition",
      "That concern does not belong to the given meeting."
    );
  }
  return ref;
}

/**
 * Adds a new concern to a meeting, at
 * `daily_safety_meetings/{id}/concerns/{concernId}`.
 *
 * Only the meeting's own foreman may call this (see `requireOwnMeeting`).
 * `organizationId` and `siteId` are always copied from the freshly-fetched
 * meeting document, never accepted from the request, so a concern can never
 * be created for an organization/site other than the one its own meeting
 * belongs to.
 *
 * **DELIBERATE EXCEPTION, same as `addMeetingEvidence`: a concern may still
 * be ADDED to a COMPLETED meeting.** A worker may raise something with the
 * foreman a day after the toolbox talk, or the foreman may simply remember
 * something once back at the office — see this file's header note. Only
 * ADDING is exempted; `updateMeetingConcern`/`removeMeetingConcern` below
 * remain `inProgress`-only, so a concern once logged cannot be edited or
 * retracted after the fact, completed meeting or not.
 */
export const addMeetingConcern = onCall(async (request) => {
  const organizationId = requireString(request, "organizationId");
  const meetingId = requireString(request, "meetingId");
  const description = requireString(request, "description");
  const category = requireConcernCategory(request);

  const foremanId = request.auth?.uid;
  if (!foremanId) throw denied();

  const meeting = await requireOwnMeeting(organizationId, meetingId, foremanId);
  // P5: a concern may name one of the meeting's scheduled activities.
  const rawEntryId = (request.data ?? {}).entryId;
  const entryId = typeof rawEntryId === "string" && rawEntryId ?
    rawEntryId : null;
  if (entryId !== null &&
    !((meeting.scheduleEntryIds as string[] | undefined) ?? [])
      .includes(entryId)) {
    throw new HttpsError("invalid-argument",
      "That activity is not part of this meeting.");
  }

  // Offline-safe: an app-chosen `concernId` makes a replay land once; the
  // same id with different content is refused, never overwritten.
  const rawConcernId = (request.data ?? {}).concernId;
  if (rawConcernId !== undefined && rawConcernId !== null &&
    (typeof rawConcernId !== "string" || !CLIENT_ID_RE.test(rawConcernId))) {
    throw new HttpsError("invalid-argument",
      "concernId must be 8-64 letters, digits, '-' or '_'.");
  }
  const concerns = getFirestore().collection(
    `organizations/${organizationId}/daily_safety_meetings/${meetingId}` +
      "/concerns");
  const ref = typeof rawConcernId === "string" ?
    concerns.doc(rawConcernId) : concerns.doc();
  if (typeof rawConcernId === "string") {
    const existing = (await ref.get()).data();
    if (existing) {
      if (existing.description === description &&
        existing.category === category &&
        (existing.entryId ?? null) === entryId) {
        return {id: ref.id, organizationId, meetingId, alreadyRecorded: true};
      }
      throw new HttpsError("already-exists",
        "That concern was already recorded with different details.");
    }
  }
  const audit = meetingAuditEntry({
    organizationId,
    meetingId,
    actorUid: foremanId,
    action: "meeting.concernAdded",
    metadata: {
      concernId: ref.id,
      category,
      afterCompletion: meeting.status !== "inProgress",
    },
  });
  await changeConcerns(organizationId, meetingId, 1, (transaction) => {
    transaction.create(ref, {
      meetingId,
      organizationId,
      siteId: meeting.siteId,
      description,
      category,
      reportedBy: foremanId,
      status: "open",
      ...(entryId ? {entryId} : {}),
      createdAt: FieldValue.serverTimestamp(),
    });
    transaction.set(audit.ref, audit.data);
  });

  return {id: ref.id, organizationId, meetingId};
});

/**
 * Edits an existing concern's `description` and/or `category` while its
 * meeting is still `inProgress` — the foreman correcting a concern before
 * completing the meeting. Only the meeting's own foreman may call this, and
 * only for a concern that actually belongs to the named meeting (see
 * `requireOwnMeetingConcern`). Refuses once the meeting is `completed`,
 * exactly like `addMeetingConcern`.
 */
export const updateMeetingConcern = onCall(async (request) => {
  const organizationId = requireString(request, "organizationId");
  const meetingId = requireString(request, "meetingId");
  const concernId = requireString(request, "concernId");

  const foremanId = request.auth?.uid;
  if (!foremanId) throw denied();

  await requireInProgressOwnMeeting(organizationId, meetingId, foremanId);
  const ref = await requireOwnMeetingConcern(
    organizationId,
    meetingId,
    concernId
  );

  const descriptionValue = (request.data ?? {}).description;
  const categoryValue = (request.data ?? {}).category;
  if (descriptionValue === undefined && categoryValue === undefined) {
    throw new HttpsError(
      "invalid-argument",
      "Provide at least one of description or category to update."
    );
  }

  const update: Record<string, unknown> = {};
  if (descriptionValue !== undefined) {
    update.description = requireString(request, "description");
  }
  if (categoryValue !== undefined) {
    update.category = requireConcernCategory(request);
  }

  // The description is free text and stays out of the audit entry (see
  // `meeting_audit.ts`); only whether it changed is recorded.
  const before = (await ref.get()).data() ?? {};
  const audit = meetingAuditEntry({
    organizationId,
    meetingId,
    actorUid: foremanId,
    action: "meeting.concernUpdated",
    metadata: {
      concernId,
      descriptionChanged: update.description !== undefined &&
        update.description !== before.description,
      ...(update.category !== undefined ?
        {before: {category: before.category ?? null},
          after: {category: update.category}} :
        {}),
    },
  });
  const batch = getFirestore().batch();
  batch.update(ref, update);
  batch.set(audit.ref, audit.data);
  await batch.commit();

  return {id: concernId, organizationId, meetingId};
});

/**
 * Removes a concern from an in-progress meeting before it is completed.
 * Only the meeting's own foreman may call this, and only for a concern that
 * actually belongs to the named meeting — see `updateMeetingConcern`'s doc
 * comment for the shared preconditions.
 */
export const removeMeetingConcern = onCall(async (request) => {
  const organizationId = requireString(request, "organizationId");
  const meetingId = requireString(request, "meetingId");
  const concernId = requireString(request, "concernId");

  const foremanId = request.auth?.uid;
  if (!foremanId) throw denied();

  await requireInProgressOwnMeeting(organizationId, meetingId, foremanId);
  const ref = await requireOwnMeetingConcern(
    organizationId,
    meetingId,
    concernId
  );

  const removed = (await ref.get()).data() ?? {};
  const audit = meetingAuditEntry({
    organizationId,
    meetingId,
    actorUid: foremanId,
    action: "meeting.concernRemoved",
    metadata: {concernId, category: removed.category ?? null},
  });
  await changeConcerns(organizationId, meetingId, -1, (transaction) => {
    transaction.delete(ref);
    transaction.set(audit.ref, audit.data);
  });

  return {id: concernId, organizationId, meetingId};
});

/**
 * Confirms [meetingPointId] is currently on [meeting]'s own
 * `meetingPointIds` — the discussion note is meaningless (and could
 * otherwise reference a point that was never actually on this meeting, or
 * was already removed) for anything outside that set.
 *
 * @param {FirebaseFirestore.DocumentData} meeting the freshly-fetched
 * meeting document.
 * @param {string} meetingPointId the point id to check.
 * @return {void}
 */
function requireMeetingPointOnMeeting(
  meeting: FirebaseFirestore.DocumentData,
  meetingPointId: string
): void {
  const meetingPointIds: unknown = meeting.meetingPointIds;
  const isOnMeeting =
    Array.isArray(meetingPointIds) && meetingPointIds.includes(meetingPointId);
  if (!isOnMeeting) {
    throw new HttpsError(
      "failed-precondition",
      "That safety meeting point is not on this meeting."
    );
  }
}

/**
 * Sets (creates or overwrites) the discussion note for one meeting point, at
 * `daily_safety_meetings/{id}/point_notes/{meetingPointId}` — a
 * DETERMINISTIC id keyed by the meeting point itself (mirrors
 * `attendance/{workerId}`'s one-record-per-key shape, unlike `concerns`'
 * auto-id subcollection), since a meeting point can only ever have one
 * current note, not many.
 *
 * DISCUSSION CONTEXT vs. CONCERNS: this is deliberately a separate concept
 * from `MeetingConcern` — see this file's header note. A note is plain free
 * text describing what was actually explained/discussed about a covered
 * safety meeting point (e.g. "reminded workers to maintain three points of
 * contact on ladders; team confirmed understanding"), never an issue with a
 * category or status. Optional: a meeting completes with or without notes
 * on any given point, exactly like meeting points themselves are optional
 * beyond the one-activity-one-point completion gate.
 *
 * **DELIBERATE EXCEPTION, same as `addMeetingConcern`/`addMeetingEvidence`:
 * a note may still be SET on a COMPLETED meeting** — a foreman may
 * remember additional context worth recording after the fact. Authorization
 * is `requireOwnMeeting`, not `requireInProgressOwnMeeting`. Only
 * `removeMeetingPointNote` below remains `inProgress`-only.
 */
export const setMeetingPointNote = onCall(async (request) => {
  const organizationId = requireString(request, "organizationId");
  const meetingId = requireString(request, "meetingId");
  const meetingPointId = requireString(request, "meetingPointId");
  const note = requireString(request, "note");

  const foremanId = request.auth?.uid;
  if (!foremanId) throw denied();

  const meeting = await requireOwnMeeting(organizationId, meetingId, foremanId);
  requireMeetingPointOnMeeting(meeting, meetingPointId);

  const ref = getFirestore().doc(
    `organizations/${organizationId}/daily_safety_meetings/${meetingId}` +
      `/point_notes/${meetingPointId}`
  );
  await ref.set({
    meetingId,
    organizationId,
    siteId: meeting.siteId,
    meetingPointId,
    note,
    recordedBy: foremanId,
    createdAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
  });

  return {meetingId, meetingPointId, organizationId};
});

/**
 * Removes a meeting point's discussion note from an in-progress meeting.
 * Only the meeting's own foreman may call this. A no-op-shaped success (not
 * a `not-found` error) if no note currently exists for that point — clearing
 * an already-empty note is not an error condition worth surfacing to the
 * caller, matching how the UI offers this as "clear note" rather than a
 * delete-a-specific-record action.
 *
 * Note removal is NOT gated on `requireMeetingPointOnMeeting`: unlike
 * `setMeetingPointNote`, this also runs as a side effect of REMOVING a
 * meeting point from the meeting entirely (see `updateDailySafetyMeeting`'s
 * own doc comment) — at that moment the point is no longer on
 * `meetingPointIds`, so gating removal on membership would make the note
 * un-removable exactly when it needs removing.
 */
export const removeMeetingPointNote = onCall(async (request) => {
  const organizationId = requireString(request, "organizationId");
  const meetingId = requireString(request, "meetingId");
  const meetingPointId = requireString(request, "meetingPointId");

  const foremanId = request.auth?.uid;
  if (!foremanId) throw denied();

  await requireInProgressOwnMeeting(organizationId, meetingId, foremanId);

  const ref = getFirestore().doc(
    `organizations/${organizationId}/daily_safety_meetings/${meetingId}` +
      `/point_notes/${meetingPointId}`
  );
  await ref.delete();

  return {meetingId, meetingPointId, organizationId};
});

/** Longest title a Foreman's own point may have — kept short. */
export const FOREMAN_POINT_TITLE_MAX = 120;

/** Longest "what was discussed" note, matching point notes in the app. */
export const FOREMAN_POINT_NOTE_MAX = 500;

/**
 * Reads the app-chosen `pointId` — letters and digits only, the shape of a
 * Firestore auto-id, so it can never name another path.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @return {string} the validated id.
 */
function requirePointId(request: CallableRequest): string {
  const pointId = requireString(request, "pointId");
  if (!/^[A-Za-z0-9]{8,40}$/.test(pointId)) {
    throw new HttpsError("invalid-argument", "pointId is not valid.");
  }
  return pointId;
}

const FOREMAN_POINT_MAX_SUBPOINTS = 20;
const FOREMAN_POINT_SUBPOINT_MAX = 300;

/**
 * Reads the typed subsections under one of the recorder's own points —
 * e.g. under the topic "Scaffolding": "Base plates on sole boards",
 * "Ties to the building every 4 m", ... Free text in whatever language
 * the meeting was discussed in, stored verbatim. Absent means none.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @return {string[]} the validated subsections.
 */
function requireSubPoints(request: CallableRequest): string[] {
  const raw = (request.data ?? {}).subPoints;
  if (raw === undefined || raw === null) return [];
  if (!Array.isArray(raw) || raw.length > FOREMAN_POINT_MAX_SUBPOINTS) {
    throw new HttpsError(
      "invalid-argument",
      `subPoints must list at most ${FOREMAN_POINT_MAX_SUBPOINTS} items.`
    );
  }
  const subPoints: string[] = [];
  for (const value of raw) {
    if (typeof value !== "string") {
      throw new HttpsError("invalid-argument",
        "Every subsection must be text.");
    }
    const trimmed = value.trim();
    if (!trimmed) continue;
    if (trimmed.length > FOREMAN_POINT_SUBPOINT_MAX) {
      throw new HttpsError(
        "invalid-argument",
        `Every subsection must be ${FOREMAN_POINT_SUBPOINT_MAX} ` +
          "characters or fewer."
      );
    }
    subPoints.push(trimmed);
  }
  return subPoints;
}

/**
 * Reads a free-text argument and refuses it when longer than [max].
 *
 * @param {string | undefined} value the trimmed value, if any.
 * @param {string} label how the field is named in the refusal.
 * @param {number} max the longest allowed length.
 * @return {string | undefined} the value, unchanged.
 */
function requireMaxLength(
  value: string | undefined,
  label: string,
  max: number
): string | undefined {
  if (value !== undefined && value.length > max) {
    throw new HttpsError(
      "invalid-argument",
      `${label} must be ${max} characters or fewer.`
    );
  }
  return value;
}

/**
 * Adds or edits one of the Foreman's own points on their meeting, at
 * `daily_safety_meetings/{id}/foreman_points/{pointId}` — see this file's
 * header note on THE FOREMAN'S OWN POINTS.
 *
 * - A new `pointId` adds the point, on an in-progress OR completed meeting.
 * - An existing `pointId` with exactly the stored values is a no-op success:
 *   the same point sent again after a dropped signal.
 * - An existing `pointId` with different values edits it (recorder or
 *   Safety Officer, until the meeting is accepted).
 *
 * `activityId`, when given, must be one of the meeting's own activities.
 */
export const saveMeetingForemanPoint = onCall(async (request) => {
  const organizationId = requireString(request, "organizationId");
  const meetingId = requireString(request, "meetingId");
  const pointId = requirePointId(request);
  const title = requireMaxLength(
    requireString(request, "title"),
    "The point",
    FOREMAN_POINT_TITLE_MAX
  ) as string;
  const note = requireMaxLength(
    optionalString(request, "note"),
    "What was discussed",
    FOREMAN_POINT_NOTE_MAX
  ) ?? null;
  const subPoints = requireSubPoints(request);
  const activityId = optionalString(request, "activityId") ?? null;

  const foremanId = request.auth?.uid;
  if (!foremanId) throw denied();

  const meeting = await requireMeetingEditor(organizationId, meetingId,
    foremanId);
  assertMeetingEditable(meeting);
  const db = getFirestore();
  const meetingRef = db.doc(
    `organizations/${organizationId}/daily_safety_meetings/${meetingId}`
  );
  const ref = meetingRef.collection("foreman_points").doc(pointId);
  const afterCompletion = meeting.status !== "inProgress";

  await db.runTransaction(async (transaction) => {
    const existing = (await transaction.get(ref)).data();
    const existingSubPoints: string[] = Array.isArray(existing?.subPoints) ?
      existing.subPoints.filter(
        (value: unknown): value is string => typeof value === "string"
      ) :
      [];
    if (
      existing &&
      existing.title === title &&
      (existing.note ?? null) === note &&
      (existing.activityId ?? null) === activityId &&
      JSON.stringify(existingSubPoints) === JSON.stringify(subPoints)
    ) {
      return;
    }
    // Checked only when the link changes, so an edit to the title or note
    // still saves after the linked activity was taken off the meeting.
    if (
      activityId !== null &&
      activityId !== (existing?.activityId ?? null)
    ) {
      // P5: on a schedule-linked meeting the link is a scheduled entry.
      const activityIds: unknown = [
        ...(Array.isArray(meeting.activityIds) ? meeting.activityIds : []),
        ...(Array.isArray(meeting.scheduleEntryIds) ?
          meeting.scheduleEntryIds : []),
      ];
      if (!Array.isArray(activityIds) || !activityIds.includes(activityId)) {
        throw new HttpsError(
          "failed-precondition",
          "That activity is not on this meeting."
        );
      }
    }

    const now = FieldValue.serverTimestamp();
    if (existing) {
      transaction.update(ref, {title, note, subPoints, activityId,
        updatedAt: now});
    } else {
      transaction.set(ref, {
        meetingId,
        organizationId,
        siteId: meeting.siteId,
        title,
        note,
        subPoints,
        activityId,
        recordedBy: foremanId,
        createdAt: now,
        updatedAt: now,
      });
      transaction.update(meetingRef, {
        foremanPointCount: FieldValue.increment(1),
      });
    }
    // The title and note are free text and stay out of the audit entry
    // (see `meeting_audit.ts`); only what changed is recorded.
    const audit = meetingAuditEntry({
      organizationId,
      meetingId,
      actorUid: foremanId,
      action: existing ?
        "meeting.foremanPointUpdated" :
        "meeting.foremanPointAdded",
      metadata: existing ?
        {
          pointId,
          titleChanged: existing.title !== title,
          noteChanged: (existing.note ?? null) !== note,
          subPointCount: subPoints.length,
          ...changedFields({activityId: existing.activityId ?? null},
            {activityId}),
        } :
        {pointId, activityId, hasNote: note !== null,
          subPointCount: subPoints.length, afterCompletion},
    });
    transaction.set(audit.ref, audit.data);
  });

  return {id: pointId, organizationId, meetingId};
});

/**
 * Removes one of the Foreman's own points from an in-progress meeting.
 * Succeeds when the point is already gone — a removal sent again after a
 * dropped signal.
 */
export const removeMeetingForemanPoint = onCall(async (request) => {
  const organizationId = requireString(request, "organizationId");
  const meetingId = requireString(request, "meetingId");
  const pointId = requirePointId(request);

  const foremanId = request.auth?.uid;
  if (!foremanId) throw denied();

  const meetingToEdit = await requireMeetingEditor(organizationId, meetingId,
    foremanId);
  assertMeetingEditable(meetingToEdit);
  const db = getFirestore();
  const meetingRef = db.doc(
    `organizations/${organizationId}/daily_safety_meetings/${meetingId}`
  );
  const ref = meetingRef.collection("foreman_points").doc(pointId);

  await db.runTransaction(async (transaction) => {
    const existing = (await transaction.get(ref)).data();
    if (!existing) return;
    const audit = meetingAuditEntry({
      organizationId,
      meetingId,
      actorUid: foremanId,
      action: "meeting.foremanPointRemoved",
      metadata: {pointId, activityId: existing.activityId ?? null},
    });
    transaction.delete(ref);
    transaction.update(meetingRef, {
      foremanPointCount: FieldValue.increment(-1),
    });
    transaction.set(audit.ref, audit.data);
  });

  return {id: pointId, organizationId, meetingId};
});

const EVIDENCE_TYPES = [
  "handwrittenNotes",
  "signInSheet",
  "briefingPhoto",
  "document",
  "other",
] as const;
type EvidenceType = (typeof EVIDENCE_TYPES)[number];

/**
 * Validates and returns the `evidenceType` argument, refusing anything
 * outside the fixed set this stage supports. Mirrors
 * `requireConcernCategory`.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @return {EvidenceType} the validated evidence type.
 */
function requireEvidenceType(request: CallableRequest): EvidenceType {
  const value = requireString(request, "evidenceType");
  if (!(EVIDENCE_TYPES as readonly string[]).includes(value)) {
    throw new HttpsError(
      "invalid-argument",
      "evidenceType must be one of: " + EVIDENCE_TYPES.join(", ")
    );
  }
  return value as EvidenceType;
}

/**
 * Reads an optional string argument, returning undefined (not written at
 * all) rather than null when absent — used for `description`, which should
 * simply be omitted from the stored document when the caller supplies
 * nothing, not stored as an explicit null.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @param {string} field the argument name.
 * @return {string | undefined} the trimmed value, or undefined.
 */
function optionalString(
  request: CallableRequest,
  field: string
): string | undefined {
  const value = (request.data ?? {})[field];
  if (value === undefined || value === null) return undefined;
  if (typeof value !== "string") {
    throw new HttpsError("invalid-argument", `${field} must be a string.`);
  }
  const trimmed = value.trim();
  return trimmed.length > 0 ? trimmed : undefined;
}

/** PDF, pictures, and sound recordings of the meeting. */
export const EVIDENCE_FILE_TYPES = new Set([
  "application/pdf",
  "image/jpeg",
  "image/png",
  "audio/mpeg",
  "audio/mp4",
  "audio/aac",
  "audio/wav",
  "audio/ogg",
  "audio/webm",
  "audio/3gpp",
  "audio/amr",
]);

/** The Storage rules' own limit for one file. */
const MAX_EVIDENCE_BYTES = 25 * 1024 * 1024;

/**
 * Refuses evidence whose file was never uploaded, is empty or too large:
 * a record must not point at nothing (D2).
 *
 * @param {string} storagePath where the client says it uploaded the file.
 * @return {Promise<number>} the file's size in bytes.
 */
export async function requireUploadedFile(
  storagePath: string
): Promise<number> {
  const metadata = await getStorage().bucket().file(storagePath)
    .getMetadata().then(([m]) => m).catch(() => null);
  const sizeBytes = Number(metadata?.size ?? 0);
  if (!sizeBytes) {
    throw new HttpsError("failed-precondition",
      "The file did not finish uploading. Please try again.");
  }
  if (sizeBytes > MAX_EVIDENCE_BYTES) {
    throw new HttpsError("failed-precondition", "That file is too large.");
  }
  return sizeBytes;
}

/**
 * Records one piece of evidence's METADATA for a meeting, at
 * `daily_safety_meetings/{id}/evidence/{evidenceId}`. The caller must have
 * already uploaded the actual file to Cloud Storage and supplies the
 * resulting `storagePath`/`downloadUrl` here — see this file's header note
 * on EVIDENCE for the full client-side sequencing and why this callable
 * accepts a completed meeting (unlike every other write callable here).
 *
 * `evidenceId` is CALLER-SUPPLIED (pre-allocated client-side, mirroring
 * `HazardService.allocateHazardId`'s pattern) rather than server-generated
 * — the client must know the id before this call, since it names the
 * Storage upload path that happens first. Refuses if a document already
 * exists at that id (`.create()`, not `.set()`) so a modified client cannot
 * overwrite another piece of evidence's metadata by reusing its id.
 */
export const addMeetingEvidence = onCall(async (request) => {
  const organizationId = requireString(request, "organizationId");
  const meetingId = requireString(request, "meetingId");
  const evidenceId = requireString(request, "evidenceId");
  const storagePath = requireString(request, "storagePath");
  const downloadUrl = requireString(request, "downloadUrl");
  const fileType = requireString(request, "fileType");
  const evidenceType = requireEvidenceType(request);
  const description = optionalString(request, "description");

  const uploaderId = request.auth?.uid;
  if (!uploaderId) throw denied();

  // Deliberately requireMeetingEditor WITHOUT assertMeetingEditable —
  // see this file's header note on EVIDENCE for why a completed meeting
  // still accepts new evidence, even once accepted.
  const meeting = await requireMeetingEditor(
    organizationId,
    meetingId,
    uploaderId
  );

  const expectedPathPrefix =
    `organizations/${organizationId}/daily_safety_meetings/${meetingId}/`;
  if (!storagePath.startsWith(expectedPathPrefix)) {
    throw new HttpsError(
      "failed-precondition",
      "storagePath does not belong to this meeting."
    );
  }

  if (!EVIDENCE_FILE_TYPES.has(fileType)) {
    throw new HttpsError("invalid-argument",
      "Attachments must be PDF, picture or sound files.");
  }
  const sizeBytes = await requireUploadedFile(storagePath);

  const ref = getFirestore().doc(
    `organizations/${organizationId}/daily_safety_meetings/${meetingId}` +
      `/evidence/${evidenceId}`
  );

  try {
    await ref.create({
      meetingId,
      organizationId,
      siteId: meeting.siteId,
      evidenceType,
      storagePath,
      downloadUrl,
      fileType,
      sizeBytes,
      ...(description !== undefined ? {description} : {}),
      uploadedBy: uploaderId,
      createdAt: FieldValue.serverTimestamp(),
    });
  } catch {
    throw new HttpsError(
      "already-exists",
      "That evidence id has already been used."
    );
  }

  return {id: evidenceId, organizationId, meetingId};
});

/**
 * Removes one piece of evidence's metadata from a meeting that is not
 * yet ACCEPTED — after submission the recorder (or the Safety Officer)
 * may still correct the record, and acceptance freezes it. Unlike
 * `addMeetingEvidence`, removal of a frozen record is refused, matching
 * `corrective_actions`' "no delete" rule for a permanent record. See
 * this file's header note on EVIDENCE.
 *
 * This deletes ONLY the Firestore metadata row — the underlying Storage
 * file is left in place (mirrors how removing other records in this
 * codebase never reaches into Storage); an orphaned file with no matching
 * metadata is a low-severity cleanup concern, not a security issue, since
 * nothing reads Storage independently of this metadata.
 */
export const removeMeetingEvidence = onCall(async (request) => {
  const organizationId = requireString(request, "organizationId");
  const meetingId = requireString(request, "meetingId");
  const evidenceId = requireString(request, "evidenceId");

  const foremanId = request.auth?.uid;
  if (!foremanId) throw denied();

  const meetingToEdit = await requireMeetingEditor(organizationId, meetingId,
    foremanId);
  assertMeetingEditable(meetingToEdit);

  const ref = getFirestore().doc(
    `organizations/${organizationId}/daily_safety_meetings/${meetingId}` +
      `/evidence/${evidenceId}`
  );
  const snapshot = await ref.get();
  if (!snapshot.exists) {
    throw new HttpsError("not-found", "That evidence no longer exists.");
  }

  await ref.delete();

  return {id: evidenceId, organizationId, meetingId};
});
