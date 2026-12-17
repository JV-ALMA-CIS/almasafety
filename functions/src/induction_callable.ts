/**
 * UPGRADE PHASE 3a — PROJECT INDUCTION (backend).
 *
 * Approved decisions: docs/ALMASAFETY_UPGRADE_PLAN.md (P3-1 to P3-10,
 * B1–B3, correction C2). Pure rules live in `induction_model.ts`.
 *
 * CONTENT (P3-4, B3, C2) — `induction_programmes/{projectId}` with
 * numbered `versions/{versionId}`, each holding English AND Kiswahili text:
 *  - Admin owns the draft and edits it ([saveInductionDraft]).
 *  - A Safety Officer may edit the Kiswahili ([editInductionKiswahili]).
 *    Their edit returns the version to draft, for the Admin to adopt.
 *  - Admin or Safety Officer records the AI language-quality check of
 *    exactly the current text ([recordInductionLanguageCheck]). It is
 *    interim language QA: it approves, adopts, verifies and publishes
 *    nothing, and is not a substitute for review by a qualified native
 *    Kiswahili speaker. No reviewer name is recorded or invented.
 *  - Admin ADOPTS the complete bilingual version.
 *  - A Safety Officer VERIFIES its safety meaning, or RETURNS it. The
 *    verifier must not have edited that version's Kiswahili.
 *  - Site Manager PUBLISHES it, only once verified.
 *    Both languages must be complete, and the language check must cover
 *    exactly the current text, at adoption, verification and publication.
 *    Nobody verifies or publishes a version they created, adopted, edited
 *    or verified.
 *
 * ENFORCEMENT (B1, B2):
 *  - Induction applies to a project from its FIRST published version. At
 *    that moment the project's active Foremen and Workers are snapshotted,
 *    in the same transaction, as AWAITING SIGN-OFF
 *    (`awaitingSignOffUids`): never refused a GO automatically, and
 *    distinct from inducted. Anyone added later must be inducted.
 *  - A NEWER published version makes every earlier acknowledgement and
 *    sign-off insufficient: those people are RE-ACKNOWLEDGEMENT DUE
 *    (worked out from their record's version — no grace period) and are
 *    told so.
 *  - [submitPreStartCheck] refuses a GO for a worker who is not inducted,
 *    re-acknowledgement due or expired; STOP is always accepted. Schedule
 *    clearance shows them as "Not inducted – Not cleared". Publishing a
 *    week is NOT blocked (provisional assignment, P3-1). Meeting
 *    attendance is independent (D7).
 *
 * INDUCTING (P3-2, P3-5, P3-10):
 *  - A Safety Officer or Site Manager starts a session for named people on
 *    the project (pre-filled lists come from [getInductionRegister]).
 *  - Each person acknowledges FOR THEMSELVES, signed in to their own
 *    account: on their own phone, on a shared device they signed in to
 *    just now, or on the conductor's / assisting Foreman's device by
 *    signing in there with their own credentials (verified fresh ID
 *    token). A Foreman may assist; nobody records or acknowledges an
 *    induction for someone else. One acknowledgement = one person.
  *  - P3-9: the Site Manager signs off awaiting people BY NAME, each audited.
  *  - Sessions are listed from the server, never from screen-local state:
  *    the register ([getInductionRegister]) carries the project's open
  *    sessions for Site Managers and Safety Officers, and an assisting
  *    Foreman lists ONLY the open sessions recorded with them as
  *    assisting Foreman, on a live project one of their active sites
  *    belongs to ([getForemanAssistedInductionSessions]). A Foreman may
  *    view and assist with those; they cannot start, close or publish
  *    with them, and never acknowledge for anyone else.
  *
 * SEPARATE RECORDS: induction never satisfies, and is never satisfied by,
 * an activity briefing, a video, an alert acknowledgement or attendance.
 *
 * NOT HERE (approved): no ID numbers (P3-3), no PIN (Phase 6), no drawn
 * signatures or uploads (D2), no refresher interval (P3-6), no time-gap
 * trigger (P3-7). Every collection is server-only (default deny).
 */

import {getAuth} from "firebase-admin/auth";
import {getStorage} from "firebase-admin/storage";
import {FieldValue, getFirestore, Timestamp} from "firebase-admin/firestore";
import {logger} from "firebase-functions";
import {CallableRequest, HttpsError, onCall} from "firebase-functions/v2/https";
import {onSchedule} from "firebase-functions/v2/scheduler";
import {createNotification} from "./notification_callable";
import {confirmWorkerPin} from "./login_pin_callable";
import {assertIndependentVerifier} from "./permissions";
import {Caller, isManager, isOfficer, loadCaller} from "./video_callable";
import {
  programmeRef,
  recordRef,
  recordState,
} from "./induction_status";
import {
  FRESH_SIGN_IN_MAX_AGE_SECONDS,
  INDUCTION_ACK_STATEMENTS,
  INDUCTION_ACK_STATEMENT_VERSION,
  InductionContent,
  MAX_PEOPLE_PER_CALL,
  ProgrammeState,
  contentCompleteness,
  contentHash,
  effectiveInductionStatus,
  inductionBlock,
  refresherDueAt,
  validateContent,
  validateInductionAnswers,
  validateLanguageCheck,
  LANGUAGE_CHECK_NOTICE,
} from "./induction_model";

type Data = FirebaseFirestore.DocumentData;
const ID_RE = /^[A-Za-z0-9_-]{1,128}$/;

/**
 * The single refusal for authorization failures.
 *
 * @return {HttpsError} permission-denied.
 */
function denied(): HttpsError {
  return new HttpsError("permission-denied",
    "You don't have permission to do that.");
}

/**
 * A `failed-precondition` error.
 *
 * @param {string} message the message.
 * @return {HttpsError} the error.
 */
function precondition(message: string): HttpsError {
  return new HttpsError("failed-precondition", message);
}

/**
 * A required id argument.
 *
 * @param {CallableRequest} request the request.
 * @param {string} field the field.
 * @return {string} the id.
 */
function idArg(request: CallableRequest, field: string): string {
  const value = (request.data ?? {})[field];
  if (typeof value !== "string" || !ID_RE.test(value)) {
    throw new HttpsError("invalid-argument", `${field} is not a valid id.`);
  }
  return value;
}

/**
 * A required list of person ids, at most [MAX_PEOPLE_PER_CALL], no
 * duplicates.
 *
 * @param {CallableRequest} request the request.
 * @param {string} field the field.
 * @return {string[]} the ids.
 */
function idList(request: CallableRequest, field: string): string[] {
  const value = (request.data ?? {})[field];
  if (!Array.isArray(value) || value.length === 0) {
    throw new HttpsError("invalid-argument", "Name at least one person.");
  }
  if (value.length > MAX_PEOPLE_PER_CALL) {
    throw new HttpsError("invalid-argument",
      `At most ${MAX_PEOPLE_PER_CALL} people at a time.`);
  }
  const ids = value.map((v) => {
    if (typeof v !== "string" || !ID_RE.test(v)) {
      throw new HttpsError("invalid-argument", `${field} has an invalid id.`);
    }
    return v;
  });
  if (new Set(ids).size !== ids.length) {
    throw new HttpsError("invalid-argument", "Each person is named once.");
  }
  return ids;
}

/**
 * Today in Kenya, `yyyy-MM-dd`.
 *
 * @param {Date} now the time.
 * @return {string} the day.
 */
function kenyaToday(now: Date): string {
  return new Date(now.getTime() + 3 * 60 * 60 * 1000).toISOString()
    .slice(0, 10);
}

// Paths.
const org = (o: string) => `organizations/${o}`;
const versionRef = (o: string, projectId: string, versionId: string) =>
  programmeRef(o, projectId).collection("versions").doc(versionId);
const sessionRef = (o: string, sessionId: string) =>
  getFirestore().doc(`${org(o)}/induction_sessions/${sessionId}`);
const ackRef = (o: string, sessionId: string, uid: string) =>
  getFirestore().doc(`${org(o)}/induction_acknowledgements/` +
    `${sessionId}__${uid}`);

/**
 * Writes an audit entry in [tx].
 *
 * @param {FirebaseFirestore.Transaction} tx the transaction.
 * @param {object} entry the entry.
 */
function audit(tx: FirebaseFirestore.Transaction, entry: {
  organizationId: string; actorUid: string; action: string;
  targetCollection: string; targetDocId: string;
  metadata: Record<string, unknown>;
}): void {
  tx.set(getFirestore().collection("audit_logs").doc(), {
    ...entry, createdAt: FieldValue.serverTimestamp()});
}

/**
 * Adds an entry to a person's induction history in [tx]. History is only
 * ever added to.
 *
 * @param {FirebaseFirestore.Transaction} tx the transaction.
 * @param {FirebaseFirestore.DocumentReference} ref the record.
 * @param {object} entry the entry.
 */
function addHistory(tx: FirebaseFirestore.Transaction,
  ref: FirebaseFirestore.DocumentReference, entry: Record<string, unknown>):
  void {
  tx.create(ref.collection("history").doc(), {...entry,
    at: FieldValue.serverTimestamp()});
}

/**
 * Loads an active project of [organizationId].
 *
 * @param {string} organizationId the organization.
 * @param {string} projectId the project.
 * @return {Promise<Data>} the project.
 */
async function requireProject(organizationId: string, projectId: string):
  Promise<Data> {
  const project = (await getFirestore()
    .doc(`${org(organizationId)}/projects/${projectId}`).get()).data();
  if (!project || project.status === "archived") {
    throw new HttpsError("not-found", "That project could not be found.");
  }
  return project;
}

/**
 * The ids of the project's sites.
 *
 * @param {string} organizationId the organization.
 * @param {string} projectId the project.
 * @return {Promise<string[]>} the site ids.
 */
async function projectSiteIds(organizationId: string, projectId: string):
  Promise<string[]> {
  const sites = await getFirestore().collection(`${org(organizationId)}/sites`)
    .where("projectId", "==", projectId).get();
  return sites.docs.filter((s) => s.data().status !== "archived")
    .map((s) => s.id).sort();
}

/** One person on a project. */
interface ProjectPerson {
  uid: string;
  role: "foreman" | "worker";
  siteIds: string[];
}

/**
 * The project's active Foremen and Workers (their membership covers one of
 * the project's sites), from the existing indexed membership query.
 *
 * @param {string} organizationId the organization.
 * @param {string[]} siteIds the project's sites.
 * @param {FirebaseFirestore.Transaction} [tx] read inside this transaction.
 * @return {Promise<Map<string, ProjectPerson>>} the people.
 */
async function projectPeople(organizationId: string, siteIds: string[],
  tx?: FirebaseFirestore.Transaction): Promise<Map<string, ProjectPerson>> {
  const db = getFirestore();
  const people = new Map<string, ProjectPerson>();
  for (const siteId of siteIds) {
    const query = db.collectionGroup("memberships")
      .where("organizationId", "==", organizationId)
      .where("siteIds", "array-contains", siteId);
    const snap = tx ? await tx.get(query) : await query.get();
    for (const doc of snap.docs) {
      const m = doc.data();
      const uid = doc.ref.parent.parent?.id;
      if (!uid || m.status !== "active") continue;
      if (m.role !== "foreman" && m.role !== "worker") continue;
      const person: ProjectPerson = people.get(uid) ??
        {uid, role: m.role, siteIds: [] as string[]};
      person.siteIds.push(siteId);
      people.set(uid, person);
    }
  }
  return people;
}

/**
 * Loads the caller as an active Admin (content governance), for an
 * organization that exists.
 *
 * @param {CallableRequest} request the request.
 * @param {string} organizationId the organization.
 * @return {Promise<Caller>} the Admin.
 */
async function requireAdmin(request: CallableRequest,
  organizationId: string): Promise<Caller> {
  const caller = await loadCaller(request, organizationId);
  if (!caller.isAdmin) throw denied();
  if (!(await getFirestore().doc(org(organizationId)).get()).exists) {
    throw denied();
  }
  return caller;
}

/**
 * Loads the caller as an active Site Manager or Safety Officer.
 *
 * @param {CallableRequest} request the request.
 * @param {string} organizationId the organization.
 * @return {Promise<Caller>} the caller.
 */
async function requireConductor(request: CallableRequest,
  organizationId: string): Promise<Caller> {
  const caller = await loadCaller(request, organizationId);
  if (!isManager(caller) && !isOfficer(caller)) throw denied();
  return caller;
}

/**
 * Loads a content version in [tx], refusing an unknown one.
 *
 * @param {FirebaseFirestore.Transaction} tx the transaction.
 * @param {string} organizationId the organization.
 * @param {string} projectId the project.
 * @param {string} versionId the version.
 * @return {Promise<Data>} the version.
 */
async function loadVersion(tx: FirebaseFirestore.Transaction,
  organizationId: string, projectId: string, versionId: string):
  Promise<Data> {
  const version = (await tx.get(versionRef(organizationId, projectId,
    versionId))).data();
  if (!version) {
    throw new HttpsError("not-found",
      "That induction version could not be found.");
  }
  return version;
}

/**
 * Refuses a version that is not complete in both languages, or whose AI
 * language-quality check does not cover its current text (B3, C2).
 *
 * @param {Data} version the version.
 */
function requireReadyContent(version: Data): void {
  const content = version.content as InductionContent;
  const problems = contentCompleteness(content);
  if (problems.length) throw precondition(problems.join(" "));
  const check = version.languageCheck;
  if (!check || check.contentHash !== contentHash(content)) {
    throw precondition("Record the AI language-quality check of exactly " +
      "this text before it can go further.");
  }
}

/**
 * Everyone who did work on [version] and so may not verify or publish it:
 * its creator, its adopter and every Safety Officer who edited it (C2).
 *
 * @param {Data} version the version.
 * @return {Array<string | null | undefined>} their uids.
 */
function contributors(version: Data): Array<string | null | undefined> {
  const editors = Array.isArray(version.kiswahiliEditedBy) ?
    version.kiswahiliEditedBy as string[] : [];
  return [version.createdBy, version.adoptedBy, ...editors];
}

// ------------------------------------------------------------------ content

/**
 * Admin or Safety Officer: creates a draft version (no [versionId]) or
 * changes a draft's English and Kiswahili content. The Safety Officer
 * leads induction per project, so she may draft its content; adoption
 * stays the Admin's and verification still bars everyone who created,
 * adopted or edited the version (C2). Changing the text clears the AI
 * language check, which must be recorded again for the new text.
 */
export const saveInductionDraft = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const projectId = idArg(request, "projectId");
  const admin = await loadCaller(request, organizationId);
  if (!admin.isAdmin && !isOfficer(admin)) throw denied();
  if (!(await getFirestore().doc(org(organizationId)).get()).exists) {
    throw denied();
  }
  await requireProject(organizationId, projectId);
  const content = validateContent((request.data ?? {}).content);
  const hash = contentHash(content);
  const rawVersionId = (request.data ?? {}).versionId;
  const db = getFirestore();
  return db.runTransaction(async (tx) => {
    const pRef = programmeRef(organizationId, projectId);
    const programme = (await tx.get(pRef)).data();
    if (rawVersionId === undefined || rawVersionId === null) {
      const open = await tx.get(pRef.collection("versions")
        .where("status", "in", ["draft", "adopted", "verified"]));
      if (!open.empty) {
        throw precondition("This project already has an induction version " +
          "in progress. Finish or change that one.");
      }
      const versionNumber = (programme?.lastVersionNumber ?? 0) + 1;
      const vRef = pRef.collection("versions").doc();
      if (!programme) {
        tx.create(pRef, {organizationId, projectId, currentVersionId: null,
          currentVersionNumber: null, enforcementStartedAt: null,
          awaitingSignOffUids: [], refresherIntervalDays: null,
          lastVersionNumber: versionNumber,
          createdAt: FieldValue.serverTimestamp()});
      } else {
        tx.update(pRef, {lastVersionNumber: versionNumber});
      }
      tx.create(vRef, {organizationId, projectId, versionNumber,
        status: "draft", content, contentHash: hash, languageCheck: null,
        kiswahiliEditedBy: [], createdBy: admin.uid,
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp()});
      audit(tx, {organizationId, actorUid: admin.uid,
        action: "induction.draftCreated",
        targetCollection: "induction_programmes", targetDocId: vRef.id,
        metadata: {projectId, versionNumber}});
      return {projectId, versionId: vRef.id, versionNumber};
    }
    if (typeof rawVersionId !== "string" || !ID_RE.test(rawVersionId)) {
      throw new HttpsError("invalid-argument", "versionId is not a valid id.");
    }
    const version = await loadVersion(tx, organizationId, projectId,
      rawVersionId);
    if (version.status !== "draft") {
      throw precondition("Only a draft can be changed.");
    }
    const textChanged = version.contentHash !== hash;
    tx.update(versionRef(organizationId, projectId, rawVersionId), {
      content, contentHash: hash,
      ...(textChanged ? {languageCheck: null} : {}),
      updatedAt: FieldValue.serverTimestamp()});
    audit(tx, {organizationId, actorUid: admin.uid,
      action: "induction.draftChanged",
      targetCollection: "induction_programmes", targetDocId: rawVersionId,
      metadata: {projectId, languageCheckCleared: textChanged &&
        version.languageCheck != null}});
    return {projectId, versionId: rawVersionId,
      versionNumber: version.versionNumber};
  });
});

/**
 * Safety Officer: edits the Kiswahili of a draft or adopted version (C2).
 * The English is the Admin's and is unchanged. The edit returns the
 * version to DRAFT, so the Admin must adopt it again, and clears the AI
 * language check. The editor is recorded and can never verify or publish
 * this version; another Safety Officer verifies it.
 */
export const editInductionKiswahili = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const projectId = idArg(request, "projectId");
  const versionId = idArg(request, "versionId");
  const caller = await loadCaller(request, organizationId);
  if (!isOfficer(caller)) throw denied();
  return getFirestore().runTransaction(async (tx) => {
    const version = await loadVersion(tx, organizationId, projectId,
      versionId);
    if (version.status !== "draft" && version.status !== "adopted") {
      throw precondition("Only a draft or adopted version can be edited.");
    }
    const current = version.content as InductionContent;
    const content = validateContent({en: current.en,
      sw: (request.data ?? {}).sw});
    const hash = contentHash(content);
    if (hash === version.contentHash) {
      throw precondition("That is the same Kiswahili as the current text.");
    }
    const wasAdopted = version.status === "adopted";
    tx.update(versionRef(organizationId, projectId, versionId), {
      content, contentHash: hash, languageCheck: null, status: "draft",
      adoptedBy: null, adoptedAt: null,
      kiswahiliEditedBy: FieldValue.arrayUnion(caller.uid),
      kiswahiliEditedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp()});
    audit(tx, {organizationId, actorUid: caller.uid,
      action: "induction.kiswahiliEdited",
      targetCollection: "induction_programmes", targetDocId: versionId,
      metadata: {projectId, returnedToDraft: wasAdopted,
        languageCheckCleared: version.languageCheck != null}});
    return {versionId, status: "draft", contentHash: hash};
  });
});

/**
 * Admin or Safety Officer: records the AI language-quality check of a
 * draft or adopted version's current text (B3, C2) — its result, findings
 * (with suggestions and uncertainty), date and the exact content checked.
 * It changes no status: AI approves, adopts, verifies and publishes
 * nothing. Interim QA, not a substitute for review by a qualified native
 * Kiswahili speaker.
 */
export const recordInductionLanguageCheck = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const projectId = idArg(request, "projectId");
  const versionId = idArg(request, "versionId");
  const caller = await loadCaller(request, organizationId);
  if (!caller.isAdmin && !isOfficer(caller)) throw denied();
  const check = validateLanguageCheck((request.data ?? {}).check,
    kenyaToday(new Date()));
  return getFirestore().runTransaction(async (tx) => {
    const version = await loadVersion(tx, organizationId, projectId,
      versionId);
    if (version.status !== "draft" && version.status !== "adopted") {
      throw precondition("Record the check while the version is a draft " +
        "or adopted.");
    }
    const problems = contentCompleteness(version.content);
    if (problems.length) throw precondition(problems.join(" "));
    if (check.contentHash !== contentHash(version.content)) {
      throw precondition("The check is for different text. Check the " +
        "current text again.");
    }
    tx.update(versionRef(organizationId, projectId, versionId), {
      languageCheck: {...check, versionNumber: version.versionNumber,
        recordedBy: caller.uid, recordedAt: FieldValue.serverTimestamp()},
      updatedAt: FieldValue.serverTimestamp()});
    audit(tx, {organizationId, actorUid: caller.uid,
      action: "induction.languageCheckRecorded",
      targetCollection: "induction_programmes", targetDocId: versionId,
      metadata: {projectId, result: check.result,
        findings: check.findings.length,
        uncertain: check.findings.filter((f) => f.uncertain).length,
        checkedOn: check.checkedOn, contentHash: check.contentHash}});
    return {versionId, result: check.result, notice: LANGUAGE_CHECK_NOTICE};
  });
});

/**
 * Admin: ADOPTS a complete bilingual draft whose current text has an AI
 * language check, and sends it to a Safety Officer for verification.
 */
export const adoptInductionVersion = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const projectId = idArg(request, "projectId");
  const versionId = idArg(request, "versionId");
  const admin = await requireAdmin(request, organizationId);
  return getFirestore().runTransaction(async (tx) => {
    const version = await loadVersion(tx, organizationId, projectId,
      versionId);
    if (version.status !== "draft") {
      throw precondition("Only a draft can be adopted.");
    }
    requireReadyContent(version);
    tx.update(versionRef(organizationId, projectId, versionId), {
      status: "adopted", adoptedBy: admin.uid,
      adoptedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp()});
    audit(tx, {organizationId, actorUid: admin.uid,
      action: "induction.adopted", targetCollection: "induction_programmes",
      targetDocId: versionId, metadata: {projectId}});
    return {versionId, status: "adopted"};
  });
});

/**
 * Safety Officer: returns an adopted version to the Admin, with a reason.
 */
export const returnInductionVersion = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const projectId = idArg(request, "projectId");
  const versionId = idArg(request, "versionId");
  const caller = await loadCaller(request, organizationId);
  if (!isOfficer(caller)) throw denied();
  const reason = typeof request.data?.reason === "string" ?
    request.data.reason.trim() : "";
  if (reason.length < 3 || reason.length > 1000) {
    throw new HttpsError("invalid-argument",
      "Say what needs changing (3–1000 characters).");
  }
  return getFirestore().runTransaction(async (tx) => {
    const version = await loadVersion(tx, organizationId, projectId,
      versionId);
    if (version.status !== "adopted") {
      throw precondition("Only an adopted version can be returned.");
    }
    tx.update(versionRef(organizationId, projectId, versionId), {
      status: "draft", returnedBy: caller.uid, returnReason: reason,
      returnedAt: FieldValue.serverTimestamp(), adoptedBy: null,
      adoptedAt: null, updatedAt: FieldValue.serverTimestamp()});
    audit(tx, {organizationId, actorUid: caller.uid,
      action: "induction.returned", targetCollection: "induction_programmes",
      targetDocId: versionId, metadata: {projectId, reason}});
    return {versionId, status: "draft"};
  });
});

/**
 * Safety Officer: VERIFIES that an adopted version's Kiswahili keeps the
 * safety meaning of the English (B3, C2), confirmed with
 * `safetyMeaningVerified: true`. The verifier must be independent of whoever
 * created or adopted it and of every Safety Officer who edited it.
 */
export const verifyInductionVersion = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const projectId = idArg(request, "projectId");
  const versionId = idArg(request, "versionId");
  const caller = await loadCaller(request, organizationId);
  if (!isOfficer(caller)) throw denied();
  if ((request.data ?? {}).safetyMeaningVerified !== true) {
    throw new HttpsError("invalid-argument", "Confirm you checked that the " +
      "Kiswahili keeps the safety meaning of the English.");
  }
  return getFirestore().runTransaction(async (tx) => {
    const version = await loadVersion(tx, organizationId, projectId,
      versionId);
    if (version.status !== "adopted") {
      throw precondition("Only an adopted version can be verified.");
    }
    assertIndependentVerifier(caller.uid, contributors(version));
    requireReadyContent(version);
    tx.update(versionRef(organizationId, projectId, versionId), {
      status: "verified", verifiedBy: caller.uid,
      safetyMeaningVerified: true,
      verifiedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp()});
    audit(tx, {organizationId, actorUid: caller.uid,
      action: "induction.verified", targetCollection: "induction_programmes",
      targetDocId: versionId, metadata: {projectId}});
    return {versionId, status: "verified"};
  });
});

/**
 * Site Manager: PUBLISHES a verified version. The previous version is
 * superseded. On the project's FIRST publication its induction starts to
 * apply and its current Foremen and Workers are snapshotted as AWAITING
 * SIGN-OFF (B1) in the same transaction. On a later one, everyone
 * inducted or signed off on an earlier version becomes RE-ACKNOWLEDGEMENT
 * DUE (B2) and is told.
 */
export const publishInductionVersion = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const projectId = idArg(request, "projectId");
  const versionId = idArg(request, "versionId");
  const caller = await loadCaller(request, organizationId);
  if (!isManager(caller)) throw denied();
  await requireProject(organizationId, projectId);
  const siteIds = await projectSiteIds(organizationId, projectId);
  const db = getFirestore();
  const result = await db.runTransaction(async (tx) => {
    const pRef = programmeRef(organizationId, projectId);
    const programme = (await tx.get(pRef)).data();
    const version = await loadVersion(tx, organizationId, projectId,
      versionId);
    if (!programme) throw precondition("This project has no induction yet.");
    if (version.status !== "verified") {
      throw precondition("Only a verified version can be published.");
    }
    assertIndependentVerifier(caller.uid, [...contributors(version),
      version.verifiedBy]);
    requireReadyContent(version);
    const first = !programme.enforcementStartedAt;
    const people = first ?
      [...(await projectPeople(organizationId, siteIds, tx)).keys()].sort() :
      [];
    const previousId: string | null = programme.currentVersionId ?? null;
    if (previousId) {
      tx.update(versionRef(organizationId, projectId, previousId), {
        status: "superseded", supersededBy: versionId,
        supersededAt: FieldValue.serverTimestamp()});
    }
    tx.update(versionRef(organizationId, projectId, versionId), {
      status: "published", publishedBy: caller.uid,
      publishedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp()});
    tx.update(pRef, {
      currentVersionId: versionId,
      currentVersionNumber: version.versionNumber,
      ...(first ? {
        enforcementStartedAt: FieldValue.serverTimestamp(),
        awaitingSignOffUids: people,
      } : {}),
      updatedAt: FieldValue.serverTimestamp(),
    });
    audit(tx, {organizationId, actorUid: caller.uid,
      action: "induction.published", targetCollection: "induction_programmes",
      targetDocId: versionId, metadata: {projectId,
        versionNumber: version.versionNumber, previousVersionId: previousId,
        firstPublication: first,
        ...(first ? {awaitingSignOffUids: people} : {})}});
    return {first, previousId, versionNumber: version.versionNumber,
      awaitingSignOff: people.length};
  });

  // B2: tell everyone whose acknowledgement or sign-off is now for an
  // older version. Best effort — their status is already worked out from
  // their record, whether or not this reaches them.
  let reAcknowledgementDue: string[] = [];
  if (!result.first) {
    const records = await db.collection(`${org(organizationId)}/` +
      "induction_records").where("projectId", "==", projectId).get();
    reAcknowledgementDue = records.docs.map((d) => d.data())
      .filter((r) => (r.status === "inducted" ||
        r.status === "grandfathered") && r.versionId !== versionId)
      .map((r) => String(r.workerUid)).sort();
    await Promise.all(reAcknowledgementDue.map((uid) => createNotification({
      organizationId, recipientUid: uid, type: "safetyLearning",
      id: `induction-reack-${versionId}-${uid}`,
      title: "Project induction updated",
      message: "The project induction has been updated. Acknowledge the " +
        "new version before your next Pre-Start GO. You can still report " +
        "a STOP at any time.",
      relatedEntityType: "inductionProgramme", relatedEntityId: projectId,
      alert: {kind: "inductionReacknowledgementDue", projectId},
    }).catch((e) => logger.warn("Induction update notice not sent", e))));
  }
  return {projectId, versionId, status: "published",
    versionNumber: result.versionNumber,
    firstPublication: result.first,
    awaitingSignOff: result.awaitingSignOff,
    reAcknowledgementDue: reAcknowledgementDue.length};
});

/**
 * Admin, Safety Officer or Site Manager: the project's induction programme
 * and every version, with content, for preparing, reviewing and publishing.
 */
export const getInductionProgramme = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const projectId = idArg(request, "projectId");
  const caller = await loadCaller(request, organizationId);
  if (!caller.isAdmin && !isManager(caller) && !isOfficer(caller)) {
    throw denied();
  }
  const pRef = programmeRef(organizationId, projectId);
  const [programme, versions] = await Promise.all([
    pRef.get(), pRef.collection("versions").get()]);
  const p = programme.data();
  const millis = (v: unknown) => v instanceof Timestamp ? v.toMillis() : null;
  return {
    projectId,
    currentVersionId: p?.currentVersionId ?? null,
    currentVersionNumber: p?.currentVersionNumber ?? null,
    enforcementStartedAt: millis(p?.enforcementStartedAt),
    refresherIntervalDays: p?.refresherIntervalDays ?? null,
    versions: versions.docs.map((d) => {
      const v = d.data();
      return {
        versionId: d.id, versionNumber: v.versionNumber, status: v.status,
        content: v.content,
        complete: contentCompleteness(v.content).length === 0,
        contentHash: v.contentHash,
        languageChecked: v.languageCheck?.contentHash === v.contentHash,
        languageCheck: v.languageCheck ? {
          result: v.languageCheck.result,
          findings: v.languageCheck.findings,
          checkedOn: v.languageCheck.checkedOn,
          contentHash: v.languageCheck.contentHash,
          versionNumber: v.languageCheck.versionNumber,
          notice: LANGUAGE_CHECK_NOTICE} : null,
        kiswahiliEditedBy: v.kiswahiliEditedBy ?? [],
        returnReason: v.status === "draft" ? v.returnReason ?? null : null,
        adoptedBy: v.adoptedBy ?? null, verifiedBy: v.verifiedBy ?? null,
        publishedBy: v.publishedBy ?? null,
      };
    }).sort((a, b) => b.versionNumber - a.versionNumber),
  };
});

// ----------------------------------------------------------------- register

/**
 * Display summaries of induction session documents, newest first. Invitee
 * names come from their profiles; no phone numbers are included. The
 * caller has already scoped [docs] (one project for a conductor, the
 * caller's assigned sessions for a Foreman) and filtered to open ones.
 *
 * @param {string} organizationId the organization.
 * @param {FirebaseFirestore.QueryDocumentSnapshot[]} docs the sessions.
 * @return {Promise<object[]>} the summaries.
 */
async function sessionSummaries(organizationId: string,
  docs: FirebaseFirestore.QueryDocumentSnapshot[]): Promise<object[]> {
  const db = getFirestore();
  const inviteeUids = [...new Set(docs.flatMap((d) => {
    const invitees = d.data().invitees;
    return Array.isArray(invitees) ?
      invitees.filter((u): u is string => typeof u === "string") : [];
  }))].sort();
  const profiles = inviteeUids.length ? await db.getAll(...inviteeUids
    .map((u) => db.doc(`users/${u}`))) : [];
  const names = new Map(inviteeUids.map((uid, i) => [uid,
    typeof profiles[i]?.data()?.name === "string" ?
      profiles[i].data()?.name as string : ""]));
  const millis = (v: unknown) => v instanceof Timestamp ? v.toMillis() : null;
  return docs.map((d) => {
    const s = d.data();
    const acknowledgedUids: string[] = Array.isArray(s.acknowledgedUids) ?
      s.acknowledgedUids.filter((u): u is string => typeof u === "string") :
      [];
    const invitees: string[] = Array.isArray(s.invitees) ?
      s.invitees.filter((u): u is string => typeof u === "string") : [];
    return {
      sessionId: d.id,
      projectId: s.projectId ?? null,
      versionId: s.versionId ?? null,
      versionNumber: s.versionNumber ?? null,
      conductedBy: s.conductedBy ?? null,
      conductorRole: s.conductorRole ?? null,
      assistingForemanUid: s.assistingForemanUid ?? null,
      status: s.status ?? null,
      acknowledgedUids,
      evidence: (Array.isArray(s.evidenceAttachments) ?
        s.evidenceAttachments.filter((e): e is Data =>
          !!e && typeof e === "object") : []).map((e) => ({
        path: typeof e.path === "string" ? e.path : "",
        fileName: typeof e.fileName === "string" ? e.fileName : "",
        kind: typeof e.kind === "string" ? e.kind : "other",
        contentType: typeof e.contentType === "string" ? e.contentType : "",
        sizeBytes: typeof e.sizeBytes === "number" ? e.sizeBytes : 0,
      })),
      invitees: invitees.map((uid) => ({uid, name: names.get(uid) ?? "",
        acknowledged: acknowledgedUids.includes(uid)})),
      createdAt: millis(s.createdAt),
    };
  }).sort((a, b) => ((b.createdAt ?? 0) - (a.createdAt ?? 0)) ||
    (a.sessionId < b.sessionId ? -1 : 1));
}

/**
 * Site Manager or Safety Officer: the project's induction register,
 * pre-filled from its sites' active Foremen and Workers and their primary
 * Foreman (Phase 1 crews). Phone numbers go to the Site Manager only — the
 * Safety Officer's existing oversight boundary withholds them. No ID
 * numbers exist (P3-3). The response also carries the project's currently
 * OPEN sessions, so revisiting the register always shows them from the
 * server rather than from screen-local state.
 */
export const getInductionRegister = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const projectId = idArg(request, "projectId");
  const caller = await requireConductor(request, organizationId);
  // D-4: JV ALMA Safety Officers see crew phone numbers too.
  const withPhone = isManager(caller) || isOfficer(caller);
  await requireProject(organizationId, projectId);
  const db = getFirestore();
  const siteIds = await projectSiteIds(organizationId, projectId);
  const [programmeSnap, people] = await Promise.all([
    programmeRef(organizationId, projectId).get(),
    projectPeople(organizationId, siteIds)]);
  const programme = programmeSnap.data() as ProgrammeState | undefined;
  const uids = [...people.keys()].sort();
  const [profiles, records, crews] = await Promise.all([
    uids.length ? db.getAll(...uids.map((u) => db.doc(`users/${u}`))) : [],
    uids.length ? db.getAll(...uids.map((u) =>
      recordRef(organizationId, projectId, u))) : [],
    uids.length ? db.getAll(...uids.map((u) => db.doc(
      `${org(organizationId)}/primary_crews/${projectId}__${u}`))) : [],
  ]);
  const now = new Date();
  const millis = (v: unknown) => v instanceof Timestamp ? v.toMillis() : null;
  const rows = uids.map((uid, i) => {
    const profile = profiles[i]?.data();
    const record = records[i]?.data();
    const status = effectiveInductionStatus(programme, recordState(record),
      uid, now);
    const person = people.get(uid) as ProjectPerson;
    return {
      uid,
      name: typeof profile?.name === "string" ? profile.name : "",
      ...(withPhone ? {phone: typeof profile?.phone === "string" ?
        profile.phone : null} : {}),
      role: person.role,
      siteIds: person.siteIds,
      primaryForemanUid: crews[i]?.data()?.foremanUid ?? null,
      status,
      cleared: inductionBlock(status) === null,
      versionNumber: record?.versionNumber ?? null,
      inductedAt: millis(record?.inductedAt),
      signedOffAt: millis(record?.signedOffAt),
    };
  }).sort((a, b) => a.name.localeCompare(b.name) ||
    (a.uid < b.uid ? -1 : 1));
  const counts: Record<string, number> = {};
  for (const r of rows) counts[r.status] = (counts[r.status] ?? 0) + 1;
  // Single-field query, filtered in memory: no composite index is assumed.
  const sessionSnap = await db.collection(`${org(organizationId)}/` +
    "induction_sessions").where("projectId", "==", projectId).get();
  const openSessions = await sessionSummaries(organizationId,
    sessionSnap.docs.filter((d) => d.data().status === "open"));
  const pastSessions = await sessionSummaries(organizationId,
    sessionSnap.docs.filter((d) => d.data().status !== "open")
      .sort((a, b) => {
        const am = a.data().createdAt instanceof Timestamp ?
          a.data().createdAt.toMillis() : 0;
        const bm = b.data().createdAt instanceof Timestamp ?
          b.data().createdAt.toMillis() : 0;
        return bm - am;
      }).slice(0, 20));
  return {
    projectId,
    applies: Boolean(programme?.enforcementStartedAt),
    currentVersionNumber: programmeSnap.data()?.currentVersionNumber ?? null,
    counts,
    people: rows,
    openSessions,
    pastSessions,
  };
});

/**
 * P3-9: the Site Manager signs off people AWAITING SIGN-OFF, each NAMED in
 * [workerUids] and each audited separately. Only someone awaiting sign-off
 * can be signed off; nobody is signed off by default.
 */
export const signOffAwaitingWorkers = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const projectId = idArg(request, "projectId");
  const workerUids = idList(request, "workerUids");
  const caller = await loadCaller(request, organizationId);
  if (!isManager(caller)) throw denied();
  const db = getFirestore();
  const now = new Date();
  return db.runTransaction(async (tx) => {
    const programme = (await tx.get(programmeRef(organizationId, projectId)))
      .data();
    if (!programme?.enforcementStartedAt) {
      throw precondition("This project's induction has not started.");
    }
    const refs = workerUids.map((u) => recordRef(organizationId, projectId,
      u));
    const records = await Promise.all(refs.map((r) => tx.get(r)));
    const profiles = await Promise.all(workerUids.map((u) =>
      tx.get(db.doc(`users/${u}`))));
    workerUids.forEach((uid, i) => {
      const status = effectiveInductionStatus(programme as ProgrammeState,
        recordState(records[i].data()), uid, now);
      if (status !== "awaitingSignOff") {
        throw precondition(`${profiles[i].data()?.name || uid} is not ` +
          "awaiting sign-off.");
      }
    });
    workerUids.forEach((uid, i) => {
      const profile = profiles[i].data();
      tx.set(refs[i], {organizationId, projectId, workerUid: uid,
        status: "grandfathered",
        versionId: programme.currentVersionId,
        versionNumber: programme.currentVersionNumber,
        signedOffBy: caller.uid, signedOffAt: FieldValue.serverTimestamp(),
        nameAtInduction: typeof profile?.name === "string" ? profile.name :
          "",
        phoneAtInduction: typeof profile?.phone === "string" ?
          profile.phone : null,
        validUntil: null, updatedAt: FieldValue.serverTimestamp()});
      addHistory(tx, refs[i], {action: "signedOff", status: "grandfathered",
        versionId: programme.currentVersionId, actorUid: caller.uid});
      audit(tx, {organizationId, actorUid: caller.uid,
        action: "induction.signedOff", targetCollection: "induction_records",
        targetDocId: refs[i].id, metadata: {projectId, workerUid: uid,
          versionId: programme.currentVersionId}});
    });
    return {projectId, signedOff: workerUids.length};
  });
});

// ---------------------------------------------------------------- sessions

/**
 * Safety Officer or Site Manager: starts an induction session on the
 * current published version for named Foremen and Workers of the project,
 * optionally with a Foreman of the project assisting (their device may be
 * used; they cannot acknowledge for anyone). Invitees are told.
 */
export const startInductionSession = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const projectId = idArg(request, "projectId");
  const workerUids = idList(request, "workerUids");
  const rawAssist = (request.data ?? {}).assistingForemanUid;
  const caller = await requireConductor(request, organizationId);
  await requireProject(organizationId, projectId);
  const db = getFirestore();
  const siteIds = await projectSiteIds(organizationId, projectId);
  const people = await projectPeople(organizationId, siteIds);
  let assistingForemanUid: string | null = null;
  if (rawAssist !== undefined && rawAssist !== null) {
    if (typeof rawAssist !== "string" || !ID_RE.test(rawAssist)) {
      throw new HttpsError("invalid-argument",
        "assistingForemanUid is not a valid id.");
    }
    if (people.get(rawAssist)?.role !== "foreman") {
      throw precondition("The assisting person must be a Foreman on this " +
        "project.");
    }
    assistingForemanUid = rawAssist;
  }
  for (const uid of workerUids) {
    if (uid === caller.uid) {
      throw precondition("You can't induct yourself.");
    }
    if (!people.has(uid)) {
      throw precondition("Everyone inducted must be an active Foreman or " +
        "Worker on one of this project's sites.");
    }
  }
  const now = new Date();
  const sRef = db.collection(`${org(organizationId)}/induction_sessions`)
    .doc();
  const session = await db.runTransaction(async (tx) => {
    const programme = (await tx.get(programmeRef(organizationId, projectId)))
      .data();
    if (!programme?.currentVersionId) {
      throw precondition("Publish this project's induction first.");
    }
    const records = await Promise.all(workerUids.map((u) =>
      tx.get(recordRef(organizationId, projectId, u))));
    workerUids.forEach((uid, i) => {
      if (effectiveInductionStatus(programme as ProgrammeState,
        recordState(records[i].data()), uid, now) === "inducted") {
        throw precondition("Someone named is already inducted on the " +
          "current version.");
      }
    });
    const data = {organizationId, projectId,
      versionId: programme.currentVersionId,
      versionNumber: programme.currentVersionNumber,
      conductedBy: caller.uid,
      conductorRole: isManager(caller) ? "siteManager" : "safetyOfficer",
      assistingForemanUid, invitees: workerUids, acknowledgedUids: [],
      status: "open", createdAt: FieldValue.serverTimestamp()};
    tx.create(sRef, data);
    audit(tx, {organizationId, actorUid: caller.uid,
      action: "induction.sessionStarted",
      targetCollection: "induction_sessions", targetDocId: sRef.id,
      metadata: {projectId, invitees: workerUids, assistingForemanUid}});
    return data;
  });
  await Promise.all(workerUids.map((uid) => createNotification({
    organizationId, recipientUid: uid, type: "safetyLearning",
    id: `induction-invite-${sRef.id}-${uid}`,
    title: "Project induction",
    message: "You have been invited to this project's induction. " +
      "Acknowledge it yourself, signed in to your own account.",
    relatedEntityType: "inductionSession", relatedEntityId: sRef.id,
    alert: {kind: "inductionInvited", projectId},
  }).catch((e) => logger.warn("Induction invite not sent", e))));
  return {sessionId: sRef.id, projectId, versionId: session.versionId,
    invitees: workerUids};
});

/**
 * The conductor, or any Site Manager or Safety Officer, closes a session.
 * A closed session never changes again.
 */
export const closeInductionSession = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const sessionId = idArg(request, "sessionId");
  const caller = await requireConductor(request, organizationId);
  return getFirestore().runTransaction(async (tx) => {
    const ref = sessionRef(organizationId, sessionId);
    const session = (await tx.get(ref)).data();
    if (!session) throw new HttpsError("not-found", "Session not found.");
    if (session.status !== "open") throw precondition("Already closed.");
    tx.update(ref, {status: "closed", closedBy: caller.uid,
      closedAt: FieldValue.serverTimestamp()});
    audit(tx, {organizationId, actorUid: caller.uid,
      action: "induction.sessionClosed",
      targetCollection: "induction_sessions", targetDocId: sessionId,
      metadata: {projectId: session.projectId,
        acknowledged: (session.acknowledgedUids ?? []).length,
        invited: (session.invitees ?? []).length}});
    return {sessionId, status: "closed"};
  });
});

/** Evidence kinds an induction session can carry (the project's own
 * Safety Plan, what was discussed, signed acknowledgement forms,
 * consent forms, anything else). */
const EVIDENCE_KINDS = new Set([
  "safetyPlan", "discussionRecord", "acknowledgementForm",
  "consentForm", "other",
]);
const EVIDENCE_TYPES = new Set([
  "application/pdf", "image/jpeg", "image/png",
]);
const MAX_EVIDENCE_PER_CALL = 10;
const MAX_EVIDENCE_TOTAL = 30;
const MAX_EVIDENCE_BYTES = 10 * 1024 * 1024;

/**
 * Safety Officer or Site Manager: attaches evidence files to an
 * induction session — the project's Safety Plan, the record of what
 * was discussed, signed acknowledgement forms and consent forms —
 * so the project has its own record if an injury is later disputed.
 * Files are uploaded to `organizations/{org}/induction_sessions/
 * {sessionId}/` first and verified against the bucket here (exist,
 * PDF/image, ≤10 MB); only verified paths are stored on the session.
 * Open and closed sessions both accept evidence; attendance and
 * acknowledgements are never changed by this.
 */
export const attachInductionEvidence = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const sessionId = idArg(request, "sessionId");
  const caller = await requireConductor(request, organizationId);
  const raw = (request.data ?? {}).attachments;
  if (!Array.isArray(raw) || raw.length === 0 ||
    raw.length > MAX_EVIDENCE_PER_CALL) {
    throw new HttpsError("invalid-argument",
      `Attach between 1 and ${MAX_EVIDENCE_PER_CALL} files.`);
  }
  const prefix =
    `organizations/${organizationId}/induction_sessions/${sessionId}/`;
  const bucket = getStorage().bucket();
  const verified: Data[] = [];
  for (const entry of raw) {
    if (!entry || typeof entry !== "object" || Array.isArray(entry)) {
      throw new HttpsError("invalid-argument",
        "Each attachment must be an object.");
    }
    const value = entry as Record<string, unknown>;
    const fileName = typeof value.fileName === "string" ?
      value.fileName.trim() : "";
    const path = typeof value.path === "string" ? value.path.trim() : "";
    if (!fileName || fileName.length > 200 || !path) {
      throw new HttpsError("invalid-argument",
        "Each attachment needs a file name and path.");
    }
    if (!path.startsWith(prefix) || !path.endsWith(fileName)) {
      throw new HttpsError("invalid-argument",
        "Each attachment must be uploaded to this session's folder.");
    }
    const kind = typeof value.kind === "string" &&
      EVIDENCE_KINDS.has(value.kind) ? value.kind : "other";
    let metadata;
    try {
      [metadata] = await bucket.file(path).getMetadata();
    } catch {
      throw new HttpsError("invalid-argument",
        `Attachment ${fileName} was not found.`);
    }
    const sizeBytes = Number(metadata.size ?? 0);
    if (!sizeBytes || sizeBytes > MAX_EVIDENCE_BYTES) {
      throw new HttpsError("invalid-argument",
        `Attachment ${fileName} is too large.`);
    }
    const storedType = typeof metadata.contentType === "string" ?
      metadata.contentType : "";
    if (!EVIDENCE_TYPES.has(storedType)) {
      throw new HttpsError("invalid-argument",
        "Attachments must be PDF or image files.");
    }
    verified.push({fileName, path, kind, contentType: storedType,
      sizeBytes, uploadedBy: caller.uid});
  }
  return getFirestore().runTransaction(async (tx) => {
    const ref = sessionRef(organizationId, sessionId);
    const session = (await tx.get(ref)).data();
    if (!session) throw new HttpsError("not-found", "Session not found.");
    const existing: Data[] = Array.isArray(session.evidenceAttachments) ?
      session.evidenceAttachments : [];
    const seen = new Set(existing.map((e) => e.path));
    const added = verified.filter((e) => !seen.has(e.path));
    if (existing.length + added.length > MAX_EVIDENCE_TOTAL) {
      throw precondition(
        `A session can hold at most ${MAX_EVIDENCE_TOTAL} evidence files.`);
    }
    tx.update(ref, {
      evidenceAttachments: [...existing, ...added],
      evidenceUpdatedAt: FieldValue.serverTimestamp(),
    });
    audit(tx, {organizationId, actorUid: caller.uid,
      action: "induction.evidenceAttached",
      targetCollection: "induction_sessions", targetDocId: sessionId,
      metadata: {projectId: session.projectId,
        files: added.map((e) => e.fileName)}});
    return {sessionId, added: added.length,
      total: existing.length + added.length};
  });
});

/**
 * Foreman: the OPEN induction sessions explicitly recorded with this
 * Foreman as the assisting Foreman (`assistingForemanUid`), on live
 * projects one of their active sites belongs to. Nothing else is listed —
 * not other sessions of the same project, not closed sessions, and not
 * sessions recorded against anyone else. Listing is read-only: it grants
 * no power to start, close, publish or manage a session, and never
 * acknowledges anyone's induction (the assisted acknowledgement still
 * needs that person's own fresh sign-in).
 */
export const getForemanAssistedInductionSessions = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const caller = await loadCaller(request, organizationId);
  const m = caller.membership;
  if (m?.status !== "active" || m.role !== "foreman") throw denied();
  const db = getFirestore();
  const siteIds: string[] = Array.isArray(m.siteIds) ?
    m.siteIds.filter((s): s is string => typeof s === "string" &&
      ID_RE.test(s)) : [];
  const snap = await db.collection(`${org(organizationId)}/` +
    "induction_sessions").where("assistingForemanUid", "==", caller.uid)
    .get();
  if (!snap.docs.length || !siteIds.length) {
    return {organizationId, sessions: []};
  }
  const siteDocs = await db.getAll(...siteIds.map((s) =>
    db.doc(`${org(organizationId)}/sites/${s}`)));
  const projectIds = new Set(siteDocs
    .filter((s) => s.data()?.status !== "archived" &&
      typeof s.data()?.projectId === "string")
    .map((s) => s.data()?.projectId as string));
  const candidateIds = [...new Set(snap.docs
    .map((d) => d.data().projectId)
    .filter((p): p is string => typeof p === "string" && ID_RE.test(p)))];
  const projectDocs = candidateIds.length ? await db.getAll(...candidateIds
    .map((p) => db.doc(`${org(organizationId)}/projects/${p}`))) : [];
  const liveProjects = new Set(candidateIds.filter((p, i) =>
    projectDocs[i]?.exists && projectDocs[i].data()?.status !== "archived"));
  const open = snap.docs.filter((d) => {
    const s = d.data();
    return s.status === "open" && projectIds.has(s.projectId) &&
      liveProjects.has(s.projectId);
  });
  return {organizationId,
    sessions: await sessionSummaries(organizationId, open)};
});

/**
 * Records ONE person's own acknowledgement and marks them inducted on the
 * session's version — the shared write for [acknowledgeInduction] and
 * [recordAssistedInductionAcknowledgement].
 *
 * @param {object} p the acknowledgement.
 * @return {Promise<object>} the result.
 */
async function recordAcknowledgement(p: {
  organizationId: string;
  sessionId: string;
  workerUid: string;
  enteredBy: string;
  method: "ownDevice" | "sharedDevice" | "assisted";
  credentialConfirmedAt: Date | null;
  confirmedWith?: "pin" | "password";
  answers: Record<string, boolean>;
}): Promise<{acknowledgementId: string; alreadyRecorded: boolean}> {
  const db = getFirestore();
  const aRef = ackRef(p.organizationId, p.sessionId, p.workerUid);
  const now = new Date();
  const result = await db.runTransaction(async (tx) => {
    const sRef = sessionRef(p.organizationId, p.sessionId);
    const [sessionSnap, existing, profileSnap, membershipSnap] =
      await Promise.all([tx.get(sRef), tx.get(aRef),
        tx.get(db.doc(`users/${p.workerUid}`)),
        tx.get(db.doc(`users/${p.workerUid}/memberships/` +
          p.organizationId))]);
    if (existing.exists) return {alreadyRecorded: true};
    const session = sessionSnap.data();
    if (!session) throw new HttpsError("not-found", "Session not found.");
    if (session.status !== "open") {
      throw precondition("This induction session has closed.");
    }
    if (!(session.invitees ?? []).includes(p.workerUid)) {
      throw new HttpsError("permission-denied",
        "You are not on this induction session.");
    }
    const projectId = String(session.projectId);
    const pRef = programmeRef(p.organizationId, projectId);
    const programme = (await tx.get(pRef)).data();
    if (programme?.currentVersionId !== session.versionId) {
      throw precondition("This project's induction has been updated. Ask " +
        "for a new session on the new version.");
    }
    const profile = profileSnap.data();
    const membership = membershipSnap.data();
    const siteIds: string[] = Array.isArray(membership?.siteIds) ?
      membership?.siteIds : [];
    const projectSites = await tx.get(db.collection(
      `${org(p.organizationId)}/sites`).where("projectId", "==", projectId));
    if (profile?.accountStatus !== "active" ||
      membership?.status !== "active" ||
      (membership?.role !== "worker" && membership?.role !== "foreman") ||
      !projectSites.docs.some((s) => siteIds.includes(s.id))) {
      throw precondition("Only an active Foreman or Worker on this " +
        "project can be inducted.");
    }
    const rRef = recordRef(p.organizationId, projectId, p.workerUid);
    const before = recordState((await tx.get(rRef)).data());
    const name = typeof profile?.name === "string" ? profile.name : "";
    const phone = typeof profile?.phone === "string" ? profile.phone : null;
    tx.create(aRef, {
      organizationId: p.organizationId, projectId, sessionId: p.sessionId,
      versionId: session.versionId, versionNumber: session.versionNumber,
      workerUid: p.workerUid, declaredBy: p.workerUid, enteredBy: p.enteredBy,
      method: p.method, credentialConfirmedAt: p.credentialConfirmedAt,
      confirmedWith: p.confirmedWith ?? null,
      statementVersion: INDUCTION_ACK_STATEMENT_VERSION,
      statements: INDUCTION_ACK_STATEMENTS, answers: p.answers,
      nameAtInduction: name, phoneAtInduction: phone,
      receivedAt: FieldValue.serverTimestamp(),
    });
    const validUntil = refresherDueAt(now,
      typeof programme?.refresherIntervalDays === "number" ?
        programme.refresherIntervalDays : null);
    tx.set(rRef, {organizationId: p.organizationId, projectId,
      workerUid: p.workerUid, status: "inducted",
      versionId: session.versionId, versionNumber: session.versionNumber,
      sessionId: p.sessionId, acknowledgementId: aRef.id,
      inductedAt: FieldValue.serverTimestamp(),
      nameAtInduction: name, phoneAtInduction: phone,
      validUntil: validUntil ? Timestamp.fromDate(validUntil) : null,
      updatedAt: FieldValue.serverTimestamp()}, {merge: true});
    addHistory(tx, rRef, {action: "acknowledged", status: "inducted",
      previousStatus: before?.status ?? null, versionId: session.versionId,
      acknowledgementId: aRef.id, method: p.method, actorUid: p.enteredBy});
    tx.update(sRef, {acknowledgedUids: FieldValue.arrayUnion(p.workerUid)});
    audit(tx, {organizationId: p.organizationId, actorUid: p.enteredBy,
      action: "induction.acknowledged",
      targetCollection: "induction_acknowledgements", targetDocId: aRef.id,
      metadata: {projectId, workerUid: p.workerUid, method: p.method,
        versionId: session.versionId}});
    return {alreadyRecorded: false};
  });
  return {acknowledgementId: aRef.id, ...result};
}

/**
 * A Foreman or Worker acknowledges THEIR OWN induction on a session they
 * are invited to: on their own phone (`ownDevice`), or on a shared device
 * they signed in to in the last 10 minutes (`sharedDevice`). Every
 * statement must be confirmed. Resending returns the existing record.
 */
export const acknowledgeInduction = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const sessionId = idArg(request, "sessionId");
  const caller = await loadCaller(request, organizationId);
  const method = (request.data ?? {}).method;
  if (method !== "ownDevice" && method !== "sharedDevice") {
    throw new HttpsError("invalid-argument",
      "method must be ownDevice or sharedDevice.");
  }
  let credentialConfirmedAt: Date | null = null;
  if (method === "sharedDevice") {
    const authTime = Number(request.auth?.token?.auth_time ?? 0);
    const age = Math.floor(Date.now() / 1000) - authTime;
    if (!authTime || age > FRESH_SIGN_IN_MAX_AGE_SECONDS) {
      throw new HttpsError("unauthenticated",
        "On a shared device, sign in yourself just now to acknowledge.");
    }
    credentialConfirmedAt = new Date(authTime * 1000);
  }
  const answers = validateInductionAnswers((request.data ?? {}).answers);
  return {organizationId, sessionId, ...await recordAcknowledgement({
    organizationId, sessionId, workerUid: caller.uid, enteredBy: caller.uid,
    method, credentialConfirmedAt, answers})};
});

/**
 * ASSISTED: on the conductor's or the session's assisting Foreman's
 * device, the invited person acknowledges with their own 4-digit PIN
 * (`workerPin`). An app made before PINs sends their fresh sign-in instead
 * (`workerIdToken`: verified here, revocation checked, at most 10 minutes
 * old). The acknowledgement is theirs (`declaredBy`); the device holder is
 * only `enteredBy`.
 */
export const recordAssistedInductionAcknowledgement = onCall(
  async (request) => {
    const organizationId = idArg(request, "organizationId");
    const sessionId = idArg(request, "sessionId");
    const workerUid = idArg(request, "workerUid");
    const {workerIdToken: token, workerPin} = request.data ?? {};
    const caller = await loadCaller(request, organizationId);
    const session = (await sessionRef(organizationId, sessionId).get())
      .data();
    if (!session) throw new HttpsError("not-found", "Session not found.");
    const holder = caller.uid === session.conductedBy ||
      (caller.uid === session.assistingForemanUid &&
        caller.membership?.role === "foreman" &&
        caller.membership?.status === "active");
    if (!holder) throw denied();
    // An assisting-Foreman holder must still be an active Foreman on a
    // live site of this session's project (the conductor needs no site).
    if (caller.uid === session.assistingForemanUid &&
      caller.uid !== session.conductedBy) {
      const callerSiteIds: string[] = Array.isArray(
        caller.membership?.siteIds) ?
        caller.membership?.siteIds.filter((s: unknown): s is string =>
          typeof s === "string") : [];
      const projectSites = await getFirestore().collection(
        `${org(organizationId)}/sites`)
        .where("projectId", "==", session.projectId).get();
      const liveSiteIds = projectSites.docs
        .filter((s) => s.data().status !== "archived").map((s) => s.id);
      if (!callerSiteIds.some((s) => liveSiteIds.includes(s))) {
        throw denied();
      }
    }
    if (workerUid === caller.uid) {
      throw new HttpsError("invalid-argument",
        "Acknowledge your own induction on your own account.");
    }
    const acknowledged = {organizationId, sessionId, workerUid,
      enteredBy: caller.uid, method: "assisted" as const};
    if (workerPin !== undefined) {
      const answers = validateInductionAnswers((request.data ?? {}).answers);
      // Only someone on this session can be asked for a PIN here.
      if (!(session.invitees ?? []).includes(workerUid)) throw denied();
      await confirmWorkerPin(workerUid, workerPin);
      return {organizationId, sessionId, workerUid,
        ...await recordAcknowledgement({...acknowledged, answers,
          credentialConfirmedAt: new Date(), confirmedWith: "pin"})};
    }
    if (typeof token !== "string" || token.length > 8192) {
      throw new HttpsError("invalid-argument", "workerIdToken is required.");
    }
    let decoded;
    try {
      decoded = await getAuth().verifyIdToken(token, true);
    } catch {
      throw new HttpsError("unauthenticated",
        "The worker's sign-in could not be confirmed. Ask them to sign in " +
          "again.");
    }
    const age = Math.floor(Date.now() / 1000) - (decoded.auth_time ?? 0);
    if (decoded.uid !== workerUid || age > FRESH_SIGN_IN_MAX_AGE_SECONDS) {
      throw new HttpsError("unauthenticated",
        "The worker must sign in themselves, just now, to acknowledge.");
    }
    const answers = validateInductionAnswers((request.data ?? {}).answers);
    return {organizationId, sessionId, workerUid,
      ...await recordAcknowledgement({...acknowledged, answers,
        credentialConfirmedAt: new Date((decoded.auth_time ?? 0) * 1000),
        confirmedWith: "password"})};
  });

// ------------------------------------------------------------------ worker

/**
 * A Foreman or Worker: their own induction on each project of their sites
 * — status, the current content in both languages, and the open sessions
 * they are invited to and have not yet acknowledged.
 */
export const getMyInduction = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const caller = await loadCaller(request, organizationId);
  const m = caller.membership;
  if (m?.status !== "active" || (m.role !== "worker" &&
    m.role !== "foreman")) {
    throw denied();
  }
  const db = getFirestore();
  const siteIds: string[] = Array.isArray(m.siteIds) ? m.siteIds : [];
  const sites = siteIds.length ? await db.getAll(...siteIds.map((s) =>
    db.doc(`${org(organizationId)}/sites/${s}`))) : [];
  const projectIds = [...new Set(sites.map((s) => s.data()?.projectId)
    .filter((p): p is string => typeof p === "string" && ID_RE.test(p)))]
    .sort();
  const now = new Date();
  const sessions = await db.collection(`${org(organizationId)}/` +
    "induction_sessions").where("invitees", "array-contains", caller.uid)
    .get();
  const projects = await Promise.all(projectIds.map(async (projectId) => {
    const [programmeSnap, recordSnap] = await Promise.all([
      programmeRef(organizationId, projectId).get(),
      recordRef(organizationId, projectId, caller.uid).get()]);
    const programme = programmeSnap.data();
    const status = effectiveInductionStatus(
      programme as ProgrammeState | undefined, recordState(recordSnap.data()),
      caller.uid, now);
    const current = programme?.currentVersionId ?
      (await versionRef(organizationId, projectId,
        programme.currentVersionId).get()).data() : undefined;
    return {
      projectId,
      status,
      cleared: inductionBlock(status) === null,
      currentVersionNumber: programme?.currentVersionNumber ?? null,
      content: current?.content ?? null,
      openSessions: sessions.docs.filter((s) => {
        const d = s.data();
        return d.projectId === projectId && d.status === "open" &&
          d.versionId === programme?.currentVersionId &&
          !(d.acknowledgedUids ?? []).includes(caller.uid);
      }).map((s) => s.id).sort(),
    };
  }));
  return {organizationId, statements: INDUCTION_ACK_STATEMENTS,
    statementVersion: INDUCTION_ACK_STATEMENT_VERSION, projects};
});

// --------------------------------------------------------------- refresher

/**
 * P3-6: marks inductions whose refresher has fallen due as EXPIRED (with
 * history). No interval is enabled, so this finds nothing; the GO and
 * clearance checks already treat a past `validUntil` as expired, so this
 * only keeps the stored record and its history in step.
 *
 * @param {Date} now the time.
 * @return {Promise<number>} how many records expired.
 */
export async function expireInductionRefreshers(now: Date): Promise<number> {
  const db = getFirestore();
  let expired = 0;
  const orgs = await db.collection("organizations").get();
  for (const o of orgs.docs) {
    const programmes = await db.collection(`${org(o.id)}/` +
      "induction_programmes").where("refresherIntervalDays", ">", 0).get();
    for (const p of programmes.docs) {
      const records = await db.collection(`${org(o.id)}/induction_records`)
        .where("projectId", "==", p.id).get();
      for (const r of records.docs) {
        const d = r.data();
        const until = d.validUntil instanceof Timestamp ?
          d.validUntil.toDate() : null;
        if (!until || until.getTime() > now.getTime() ||
          (d.status !== "inducted" && d.status !== "grandfathered")) continue;
        await db.runTransaction(async (tx) => {
          tx.update(r.ref, {status: "expired",
            updatedAt: FieldValue.serverTimestamp()});
          addHistory(tx, r.ref, {action: "expired", status: "expired",
            previousStatus: d.status, versionId: d.versionId ?? null,
            actorUid: null});
        });
        expired++;
      }
    }
  }
  return expired;
}

/** Daily: does nothing while no refresher interval is enabled (P3-6). */
export const expireInductionRefreshersDaily = onSchedule(
  {schedule: "every day 02:00", timeZone: "Africa/Nairobi"},
  async () => {
    await expireInductionRefreshers(new Date());
  });
