/**
 * R2 — Safety Plan SOURCE DOCUMENTS: immutable, server-mediated files.
 *
 * D2 (Revision 5 baseline) compliance. Clients have NO Storage permission
 * on any Safety Plan path: every byte passes through these callables, so
 * the open P14 choice (E1 rules lookups vs E2 signed PUT URLs) and the
 * unapproved signing identities (P1) are not needed. In line with the
 * baseline's evidence principles:
 *  - objects are create-only (`ifGenerationMatch: 0`), never overwritten,
 *    updated or deleted; paths are built by the server, never the client;
 *  - the SHA-256 is computed server-side over the exact assembled bytes and
 *    must equal the one the uploader declared; size and content type are
 *    checked, and the content must match its declared type;
 *  - Firestore is authoritative: the document revision is written in one
 *    transaction with the plan version update and its audit entry;
 *  - files are referenced by `storagePath` only — no download URL or token
 *    is ever created or returned; reading goes through
 *    [readSafetyPlanDocumentChunk], which re-checks access every call;
 *  - objects carry `Cache-Control: private, no-store, max-age=0`.
 *
 * Storage layout (server-only):
 *   organizations/{org}/safety_plan_upload_staging/{sessionId}/{index}
 *   organizations/{org}/safety_plans/{planId}/documents/{documentId}/
 *     {revisionId}/{sha256}.{ext}
 *
 * UPLOAD: Admin only, to a DRAFT version, in chunks of at most
 * [CHUNK_BYTES] (keeps every callable request small):
 * [startSafetyPlanDocumentUpload] → [uploadSafetyPlanDocumentChunk]×n →
 * [completeSafetyPlanDocumentUpload]. A new revision of an existing
 * document replaces that document's previous revision in the version;
 * every item citing the replaced revision returns to `unverified` with
 * `citationOutdated` until corrected against the new one, and every item
 * beneath those items returns to `unverified` too.
 */

import {createHash} from "crypto";
import {FieldValue, getFirestore} from "firebase-admin/firestore";
import {getStorage} from "firebase-admin/storage";
import {logger} from "firebase-functions";
import {saveCreateOnly} from "./storage_write";
import {CallableRequest, HttpsError, onCall} from "firebase-functions/v2/https";
import {hasRoleCapability, requireContentGovernanceAdmin} from "./permissions";
import {loadTree, planAudit} from "./safety_plan_callable";
import {
  DOCUMENT_CONTENT_TYPES,
  DOCUMENT_ROLES,
  contentMatchesType,
  isOneOf,
  requiredString,
  withDescendants,
} from "./safety_plan_model";

/** The largest chunk accepted per call (raw bytes, before base64). */
export const CHUNK_BYTES = 2 * 1024 * 1024;
/** The largest source document accepted. */
export const MAX_DOCUMENT_BYTES = 50 * 1024 * 1024;
/** How long an unfinished upload session stays usable. */
const SESSION_TTL_MS = 2 * 60 * 60 * 1000;

/**
 * The opaque refusal for every authorization failure.
 *
 * @return {HttpsError} the permission-denied error.
 */
function denied(): HttpsError {
  return new HttpsError(
    "permission-denied",
    "You do not have permission to do that."
  );
}

/**
 * Reads a required string argument.
 *
 * @param {CallableRequest} request the request.
 * @param {string} field the argument.
 * @param {number} [max] the longest accepted value.
 * @return {string} the value.
 */
function arg(request: CallableRequest, field: string, max = 200): string {
  return requiredString((request.data ?? {})[field], field, max);
}

/**
 * Authorizes an active Admin.
 *
 * @param {CallableRequest} request the request.
 * @return {Promise<string>} the Admin's uid.
 */
async function requireAdmin(request: CallableRequest): Promise<string> {
  const uid = request.auth?.uid;
  if (!uid) throw denied();
  const profile = (await getFirestore().doc(`users/${uid}`).get()).data();
  try {
    requireContentGovernanceAdmin(profile);
  } catch {
    throw denied();
  }
  return uid;
}

/**
 * The upload-session reference.
 *
 * @param {string} organizationId the organization.
 * @param {string} sessionId the session.
 * @return {FirebaseFirestore.DocumentReference} the session document.
 */
function sessionRef(organizationId: string, sessionId: string):
  FirebaseFirestore.DocumentReference {
  return getFirestore().doc(
    `organizations/${organizationId}/safety_plan_upload_sessions/${sessionId}`
  );
}

/**
 * The staging object for one chunk.
 *
 * @param {string} organizationId the organization.
 * @param {string} sessionId the session.
 * @param {number} index the chunk index.
 * @return {string} the Storage path.
 */
function chunkPath(
  organizationId: string,
  sessionId: string,
  index: number
): string {
  return `organizations/${organizationId}/safety_plan_upload_staging/` +
    `${sessionId}/${String(index).padStart(5, "0")}`;
}

/**
 * Opens an upload of one source document to a DRAFT plan version. Admin
 * only. Give `documentId` to upload a new revision of an existing
 * document; otherwise give `title` and `role` for a new document. The
 * declared `sha256`, `sizeBytes` and `contentType` are checked on
 * completion.
 */
export const startSafetyPlanDocumentUpload = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const planId = arg(request, "planId");
  const versionId = arg(request, "versionId");
  const fileName = arg(request, "fileName", 200);
  const contentType = arg(request, "contentType", 120);
  const sha256 = arg(request, "sha256", 64).toLowerCase();
  const sizeBytes = (request.data ?? {}).sizeBytes;
  const data = request.data ?? {};
  const documentId = typeof data.documentId === "string" &&
    data.documentId.trim() ?
    data.documentId.trim() :
    null;
  if (!DOCUMENT_CONTENT_TYPES[contentType]) {
    throw new HttpsError("invalid-argument",
      "Accepted files: PDF, Word (.docx), JPEG or PNG.");
  }
  if (!/^[0-9a-f]{64}$/.test(sha256)) {
    throw new HttpsError("invalid-argument",
      "sha256 must be 64 hexadecimal characters.");
  }
  if (typeof sizeBytes !== "number" || !Number.isInteger(sizeBytes) ||
    sizeBytes < 1 || sizeBytes > MAX_DOCUMENT_BYTES) {
    throw new HttpsError("invalid-argument",
      "sizeBytes must be between 1 byte and 50 MB.");
  }
  const title = documentId ? null : arg(request, "title", 200);
  const role = documentId ? null : data.role;
  if (!documentId && !isOneOf(DOCUMENT_ROLES, role)) {
    throw new HttpsError("invalid-argument",
      "role must be one of: " + DOCUMENT_ROLES.join(", "));
  }
  const uid = await requireAdmin(request);
  const db = getFirestore();
  const plan = `organizations/${organizationId}/safety_plans/${planId}`;
  const existingRole = documentId ? (await db.doc(
    `${plan}/documents/${documentId}`).get()).data()?.role : null;
  if (contentType ===
      "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" &&
    ((role ?? existingRole) !== "gantt" ||
      !fileName.toLowerCase().endsWith(".xlsx"))) {
    throw new HttpsError("invalid-argument",
      "Excel workbooks are accepted only as .xlsx Gantt documents.");
  }
  const version = (await db.doc(`${plan}/versions/${versionId}`).get()).data();
  if (!version) {
    throw new HttpsError("not-found", "That plan version does not exist.");
  }
  if (version.status !== "draft") {
    throw new HttpsError("failed-precondition",
      "Documents can only be added to a draft plan version.");
  }
  if (documentId &&
    !(await db.doc(`${plan}/documents/${documentId}`).get()).exists) {
    throw new HttpsError("not-found", "That document does not exist.");
  }

  const ref = db.collection(
    `organizations/${organizationId}/safety_plan_upload_sessions`).doc();
  await ref.create({
    organizationId,
    planId,
    versionId,
    documentId,
    title,
    role,
    uploadKind: "planVersion",
    fileName,
    contentType,
    sha256,
    sizeBytes,
    receivedBytes: 0,
    nextIndex: 0,
    status: "open",
    uploaderUid: uid,
    expiresAt: new Date(Date.now() + SESSION_TTL_MS),
    createdAt: FieldValue.serverTimestamp(),
  });
  return {sessionId: ref.id, chunkBytes: CHUNK_BYTES};
});

/**
 * Starts an Admin-only Gantt revision for a published site. The Gantt is an
 * operational programme document; this path never opens or edits a Safety
 * Plan version and never changes its adopted AHA baseline.
 */
export const startSiteGanttRevisionUpload = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const siteId = arg(request, "siteId");
  const fileName = arg(request, "fileName", 200);
  const contentType = arg(request, "contentType", 120);
  const sha256 = arg(request, "sha256", 64).toLowerCase();
  const sizeBytes = (request.data ?? {}).sizeBytes;
  const allowed = new Set([
    "application/pdf", "image/jpeg", "image/png",
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
  ]);
  if (!allowed.has(contentType) || !DOCUMENT_CONTENT_TYPES[contentType] ||
    (contentType.endsWith("spreadsheetml.sheet") &&
      !fileName.toLowerCase().endsWith(".xlsx"))) {
    throw new HttpsError("invalid-argument",
      "Gantt files must be PDF, JPEG, PNG or .xlsx.");
  }
  if (!/^[0-9a-f]{64}$/.test(sha256)) {
    throw new HttpsError("invalid-argument",
      "sha256 must be 64 hexadecimal characters.");
  }
  if (typeof sizeBytes !== "number" || !Number.isInteger(sizeBytes) ||
    sizeBytes < 1 || sizeBytes > MAX_DOCUMENT_BYTES) {
    throw new HttpsError("invalid-argument",
      "sizeBytes must be between 1 byte and 50 MB.");
  }
  const uid = await requireAdmin(request);
  const db = getFirestore();
  const siteRef = db.doc(`organizations/${organizationId}/sites/${siteId}`);
  const site = (await siteRef.get()).data();
  const baseline = site?.activeBaseline;
  if (!site || typeof baseline?.planId !== "string" ||
    typeof baseline?.versionId !== "string") {
    throw new HttpsError("failed-precondition",
      "The site needs a published Safety Plan baseline before a Gantt " +
      "revision can be uploaded.");
  }
  const plan = db.doc(`organizations/${organizationId}/safety_plans/` +
    baseline.planId);
  let documentId = typeof site.activeGantt?.documentId === "string" ?
    site.activeGantt.documentId : null;
  if (!documentId) {
    const candidates = await plan.collection("documents")
      .where("role", "==", "gantt").get();
    for (const candidate of candidates.docs) {
      const revisions = await candidate.ref.collection("revisions").get();
      if (revisions.docs.some((r) =>
        (r.data().planVersionId === baseline.versionId) ||
        (r.data().versionId === baseline.versionId))) {
        documentId = candidate.id;
        break;
      }
    }
  }
  const session = db.collection(
    `organizations/${organizationId}/safety_plan_upload_sessions`).doc();
  await session.create({organizationId, planId: baseline.planId,
    versionId: baseline.versionId, siteId, documentId,
    title: documentId ? null : `${site.name ?? "Project"} Gantt programme`,
    role: documentId ? null : "gantt", uploadKind: "activeSiteGantt",
    fileName, contentType, sha256, sizeBytes, receivedBytes: 0, nextIndex: 0,
    status: "open", uploaderUid: uid,
    expiresAt: new Date(Date.now() + SESSION_TTL_MS),
    createdAt: FieldValue.serverTimestamp()});
  return {sessionId: session.id, chunkBytes: CHUNK_BYTES};
});

/**
 * Receives the next chunk (base64) of an open upload. Only its uploader;
 * chunks must arrive in order. Re-sending the chunk that was just stored
 * (a retry) is accepted without storing it twice.
 */
export const uploadSafetyPlanDocumentChunk = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const sessionId = arg(request, "sessionId", 128);
  const index = (request.data ?? {}).index;
  const encoded = (request.data ?? {}).data;
  if (typeof index !== "number" || !Number.isInteger(index) || index < 0) {
    throw new HttpsError("invalid-argument", "index must be a chunk number.");
  }
  if (typeof encoded !== "string" || !encoded) {
    throw new HttpsError("invalid-argument", "data is required.");
  }
  const bytes = Buffer.from(encoded, "base64");
  if (bytes.length === 0 || bytes.length > CHUNK_BYTES ||
    bytes.toString("base64") !== encoded.replace(/\s/g, "")) {
    throw new HttpsError("invalid-argument",
      "data must be base64 of at most 2 MB.");
  }
  const uid = await requireAdmin(request);
  const ref = sessionRef(organizationId, sessionId);
  const session = (await ref.get()).data();
  if (!session || session.uploaderUid !== uid) {
    throw new HttpsError("not-found", "That upload does not exist.");
  }
  if (session.status !== "open" ||
    session.expiresAt.toMillis() < Date.now()) {
    throw new HttpsError("failed-precondition", "That upload has closed.");
  }
  if (index === session.nextIndex - 1) {
    return {sessionId, receivedBytes: session.receivedBytes, duplicate: true};
  }
  if (index !== session.nextIndex) {
    throw new HttpsError("failed-precondition",
      `Expected chunk ${session.nextIndex}.`);
  }
  if (session.receivedBytes + bytes.length > session.sizeBytes) {
    throw new HttpsError("invalid-argument",
      "More data than the declared file size.");
  }
  await saveCreateOnly(
    getStorage().bucket().file(chunkPath(organizationId, sessionId, index)),
    bytes, {metadata: {contentType: "application/octet-stream"}});
  await getFirestore().runTransaction(async (tx) => {
    const fresh = (await tx.get(ref)).data();
    if (!fresh || fresh.nextIndex !== index) {
      throw new HttpsError("aborted", "Upload changed; retry the chunk.");
    }
    tx.update(ref, {
      nextIndex: index + 1,
      receivedBytes: fresh.receivedBytes + bytes.length,
    });
  });
  return {sessionId, receivedBytes: session.receivedBytes + bytes.length};
});

/**
 * Completes an upload: assembles the chunks, checks size, SHA-256 and
 * content type, writes the immutable object, and records the document
 * revision against the draft version — all-or-nothing in Firestore.
 */
export const completeSafetyPlanDocumentUpload = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const sessionId = arg(request, "sessionId", 128);
  const uid = await requireAdmin(request);
  const db = getFirestore();
  const bucket = getStorage().bucket();
  const ref = sessionRef(organizationId, sessionId);
  const session = (await ref.get()).data();
  if (!session || session.uploaderUid !== uid) {
    throw new HttpsError("not-found", "That upload does not exist.");
  }
  if (session.status !== "open") {
    throw new HttpsError("failed-precondition", "That upload has closed.");
  }
  if (session.receivedBytes !== session.sizeBytes) {
    throw new HttpsError("failed-precondition",
      "Not all of the file has been received.");
  }

  const parts: Buffer[] = [];
  for (let i = 0; i < session.nextIndex; i++) {
    const [part] = await bucket.file(chunkPath(organizationId, sessionId, i))
      .download();
    parts.push(part);
  }
  const bytes = Buffer.concat(parts);
  const sha256 = createHash("sha256").update(bytes).digest("hex");
  const fail = async (message: string): Promise<never> => {
    await ref.update({status: "rejected", rejectedReason: message});
    await cleanUpStaging(organizationId, sessionId, session.nextIndex);
    throw new HttpsError("invalid-argument", message);
  };
  if (bytes.length !== session.sizeBytes) {
    await fail("The received file size does not match.");
  }
  if (sha256 !== session.sha256) {
    await fail("The file's SHA-256 does not match the declared one.");
  }
  if (!contentMatchesType(session.contentType, bytes)) {
    await fail("The file's content does not match its declared type.");
  }

  const planPath =
    `organizations/${organizationId}/safety_plans/${session.planId}`;
  const documentRef = session.documentId ?
    db.doc(`${planPath}/documents/${session.documentId}`) :
    db.collection(`${planPath}/documents`).doc();
  const revisionRef = documentRef.collection("revisions").doc();
  const extension = DOCUMENT_CONTENT_TYPES[session.contentType].extension;
  const storagePath = `${planPath}/documents/${documentRef.id}/` +
    `${revisionRef.id}/${sha256}.${extension}`;

  await saveCreateOnly(bucket.file(storagePath), bytes, {
    metadata: {
      contentType: session.contentType,
      cacheControl: "private, no-store, max-age=0",
      metadata: {sha256, uploadedBy: uid},
    },
  });

  // Shown in the document history (other users cannot read profiles).
  const uploaderName = (await db.doc(`users/${uid}`).get()).data()?.name;
  if (session.uploadKind === "activeSiteGantt") {
    const siteId = String(session.siteId ?? "");
    const siteRef = db.doc(`organizations/${organizationId}/sites/${siteId}`);
    const result = await db.runTransaction(async (tx) => {
      const fresh = (await tx.get(ref)).data();
      const site = (await tx.get(siteRef)).data();
      if (!fresh || fresh.status !== "open" || !site ||
        site.activeBaseline?.planId !== session.planId ||
        site.activeBaseline?.versionId !== session.versionId) {
        throw new HttpsError("failed-precondition",
          "The upload or active baseline changed. Start a new Gantt upload.");
      }
      const planRef = db.doc(`organizations/${organizationId}/safety_plans/` +
        `${session.planId}`);
      const plan = (await tx.get(planRef)).data();
      if (!plan || plan.siteId !== siteId ||
        plan.projectId !== site.projectId) {
        throw new HttpsError("failed-precondition",
          "The active Safety Plan does not belong to this site and project.");
      }
      const document = (await tx.get(documentRef)).data();
      if (document && document.role !== "gantt") {
        throw new HttpsError("failed-precondition",
          "The selected source document is not a Gantt programme.");
      }
      const replacedRevisionId = site.activeGantt?.revisionId ??
        document?.latestRevisionId ?? null;
      const revisionNumber = (document?.revisionCount ?? 0) + 1;
      if (!document) {
        tx.create(documentRef, {title: session.title, role: "gantt",
          latestRevisionId: revisionRef.id, revisionCount: 1,
          createdBy: uid, createdAt: FieldValue.serverTimestamp()});
      } else {
        tx.update(documentRef, {latestRevisionId: revisionRef.id,
          revisionCount: revisionNumber});
      }
      tx.create(revisionRef, {documentId: documentRef.id, revisionNumber,
        storagePath, sha256, sizeBytes: bytes.length,
        contentType: session.contentType, fileName: session.fileName,
        planVersionId: session.versionId, siteId,
        sourceScope: "activeSiteProgramme",
        replacesRevisionId: replacedRevisionId,
        uploadedBy: uid,
        uploadedByName: typeof uploaderName === "string" && uploaderName ?
          uploaderName.slice(0, 120) : null,
        uploadedAt: FieldValue.serverTimestamp()});
      const activeGantt = {documentId: documentRef.id,
        revisionId: revisionRef.id, revisionNumber,
        planId: session.planId, baselineVersionId: session.versionId,
        replacesRevisionId: replacedRevisionId,
        updatedAt: FieldValue.serverTimestamp(),
        updatedBy: uid};
      tx.update(siteRef, {activeGantt,
        updatedAt: FieldValue.serverTimestamp(), updatedBy: uid});
      tx.update(ref, {status: "completed", revisionId: revisionRef.id});
      planAudit(tx, {organizationId, planId: session.planId,
        versionId: session.versionId, actorUid: uid,
        action: "schedule.ganttRevisionUploaded",
        metadata: {siteId, documentId: documentRef.id,
          revisionId: revisionRef.id, revisionNumber,
          replacesRevisionId: replacedRevisionId}});
      return {revisionNumber, replacesRevisionId: replacedRevisionId};
    });
    await cleanUpStaging(organizationId, sessionId, session.nextIndex);
    return {documentId: documentRef.id, revisionId: revisionRef.id,
      revisionNumber: result.revisionNumber,
      replacesRevisionId: result.replacesRevisionId, sha256};
  }
  const versionRef = db.doc(`${planPath}/versions/${session.versionId}`);
  const result = await db.runTransaction(async (tx) => {
    const fresh = (await tx.get(ref)).data();
    if (!fresh || fresh.status !== "open") {
      throw new HttpsError("failed-precondition", "That upload has closed.");
    }
    const version = (await tx.get(versionRef)).data();
    if (!version || version.status !== "draft") {
      throw new HttpsError("failed-precondition",
        "Documents can only be added to a draft plan version.");
    }
    const document = (await tx.get(documentRef)).data();
    const replaced = document?.latestRevisionId ?? null;
    const outdated = replaced ?
      await tx.get(versionRef.collection("items")
        .where("citedRevisionIds", "array-contains", replaced)) :
      null;
    const tree = outdated && !outdated.empty ?
      await loadTree(tx, versionRef) :
      [];
    const citing = new Set((outdated?.docs ?? [])
      .filter((d) => d.data().status === "active").map((d) => d.id));
    const dependents = Array.from(withDescendants(tree, Array.from(citing)))
      .filter((id) => !citing.has(id));

    const revisionNumber = (document?.revisionCount ?? 0) + 1;
    if (!document) {
      tx.create(documentRef, {
        title: session.title,
        role: session.role,
        latestRevisionId: revisionRef.id,
        revisionCount: 1,
        createdBy: uid,
        createdAt: FieldValue.serverTimestamp(),
      });
    } else {
      tx.update(documentRef, {
        latestRevisionId: revisionRef.id,
        revisionCount: revisionNumber,
      });
    }
    tx.create(revisionRef, {
      documentId: documentRef.id,
      revisionNumber,
      storagePath,
      sha256,
      sizeBytes: bytes.length,
      contentType: session.contentType,
      fileName: session.fileName,
      planVersionId: session.versionId,
      replacesRevisionId: replaced,
      uploadedBy: uid,
      uploadedByName: typeof uploaderName === "string" && uploaderName ?
        uploaderName.slice(0, 120) : null,
      uploadedAt: FieldValue.serverTimestamp(),
    });
    const revisions = (version.documentRevisionIds ?? [])
      .filter((id: string) => id !== replaced);
    revisions.push(revisionRef.id);
    tx.update(versionRef, {
      documentRevisionIds: revisions,
      updatedAt: FieldValue.serverTimestamp(),
    });
    for (const item of outdated?.docs ?? []) {
      if (item.data().status !== "active") continue;
      tx.update(item.ref, {
        verificationStatus: "unverified",
        verifiedBy: null,
        verifiedAt: null,
        citationOutdated: true,
        reverificationReason: "sourceReplaced",
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
    for (const id of dependents) {
      tx.update(versionRef.collection("items").doc(id), {
        verificationStatus: "unverified",
        verifiedBy: null,
        verifiedAt: null,
        reverificationReason: "dependsOnChangedItem",
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
    tx.update(ref, {status: "completed", revisionId: revisionRef.id});
    planAudit(tx, {organizationId, planId: session.planId,
      versionId: session.versionId, actorUid: uid,
      action: "safetyPlan.documentUploaded",
      metadata: {documentId: documentRef.id, revisionId: revisionRef.id,
        revisionNumber, sha256, replacesRevisionId: replaced,
        outdatedItemCount: citing.size,
        dependentItemCount: dependents.length}});
    return {revisionNumber, outdatedItemCount: citing.size,
      dependentItemCount: dependents.length};
  });
  await cleanUpStaging(organizationId, sessionId, session.nextIndex);
  return {
    documentId: documentRef.id,
    revisionId: revisionRef.id,
    revisionNumber: result.revisionNumber,
    sha256,
    outdatedItemCount: result.outdatedItemCount,
    dependentItemCount: result.dependentItemCount,
  };
});

/**
 * Removes a session's temporary chunk objects (server-only staging data,
 * never a source document). Best effort.
 *
 * @param {string} organizationId the organization.
 * @param {string} sessionId the session.
 * @param {number} count how many chunks were stored.
 */
async function cleanUpStaging(
  organizationId: string,
  sessionId: string,
  count: number
): Promise<void> {
  const bucket = getStorage().bucket();
  await Promise.all(Array.from({length: count}, (_, i) =>
    bucket.file(chunkPath(organizationId, sessionId, i))
      .delete({ignoreNotFound: true})
      .catch((error) => logger.warn("staging clean-up failed",
        {sessionId, error: String(error)}))
  ));
}

/**
 * Returns one chunk (base64) of a source document revision. Re-checks
 * access on every call: an active Admin or Safety Officer of the
 * organization reads any revision; a Site Manager only revisions of a
 * REVIEWED (for the publication handover), PUBLISHED or SUPERSEDED baseline.
 * No URL is ever issued.
 */
export const readSafetyPlanDocumentChunk = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const planId = arg(request, "planId");
  const documentId = arg(request, "documentId", 128);
  const revisionId = arg(request, "revisionId", 128);
  const offset = (request.data ?? {}).offset ?? 0;
  if (typeof offset !== "number" || !Number.isInteger(offset) || offset < 0) {
    throw new HttpsError("invalid-argument", "offset must be a byte offset.");
  }
  const uid = request.auth?.uid;
  if (!uid) throw denied();
  const db = getFirestore();
  const planPath = `organizations/${organizationId}/safety_plans/${planId}`;
  const [profileSnap, membershipSnap, revisionSnap] = await Promise.all([
    db.doc(`users/${uid}`).get(),
    db.doc(`users/${uid}/memberships/${organizationId}`).get(),
    db.doc(`${planPath}/documents/${documentId}/revisions/${revisionId}`)
      .get(),
  ]);
  const profile = profileSnap.data();
  const membership = membershipSnap.data();
  const revision = revisionSnap.data();
  if (!revision) throw denied();
  if (profile?.accountStatus !== "active") throw denied();

  const isAdmin = profile.platformRole === "admin";
  const isSafetyOfficer =
    hasRoleCapability(membership, "verification.siteSafety");
  let allowed = isAdmin || isSafetyOfficer;
  if (!allowed && membership?.status === "active" &&
    membership?.role === "siteManager") {
    const version = (await db.doc(
      `${planPath}/versions/${revision.planVersionId}`).get()).data();
    allowed = version?.status === "reviewed" ||
      version?.status === "published" ||
      version?.status === "superseded";
  }
  if (!allowed) throw denied();

  if (offset >= revision.sizeBytes) {
    throw new HttpsError("invalid-argument", "offset is past the end.");
  }
  const end = Math.min(offset + CHUNK_BYTES, revision.sizeBytes) - 1;
  const [bytes] = await getStorage().bucket().file(revision.storagePath)
    .download({start: offset, end});
  return {
    data: bytes.toString("base64"),
    offset,
    length: bytes.length,
    totalSize: revision.sizeBytes,
    sha256: revision.sha256,
    contentType: revision.contentType,
    fileName: revision.fileName,
  };
});
