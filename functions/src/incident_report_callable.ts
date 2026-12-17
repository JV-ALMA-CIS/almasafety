/**
 * What happens to an incident report between the person who reported it
 * and the Site Manager (user, 2026-12-16):
 *
 *  1. The person involved reports it themselves (`createIncident`), on the
 *     Foreman's device with their own PIN when they have no phone.
 *  2. The Foreman records the actions taken (`recordIncidentActionsTaken`),
 *     shown with the name of their own company's Safety Officer, who shares
 *     the Foreman's account (`setOwnSafetyOfficerName`).
 *  3. The company Safety Officer writes the report for the Site Manager,
 *     adds files and sends it (`saveIncidentReview`,
 *     `addIncidentAttachment`, `removeIncidentAttachment`).
 *
 * Nobody can change what the reporter or the Foreman wrote: the Safety
 * Officer's text is kept beside it, with every earlier version in the audit
 * log. None of this delays the alarm: the Site Manager is told the moment
 * an incident is reported, and may investigate at any time.
 */
import {FieldValue, Timestamp, getFirestore} from "firebase-admin/firestore";
import {CallableRequest, HttpsError, onCall} from "firebase-functions/v2/https";
import {
  EVIDENCE_FILE_TYPES, requireUploadedFile,
} from "./daily_safety_meeting_callable";
import {managersOf, notify, safetyOfficersOf} from "./notification_triggers";
import {coversSite} from "./permissions";

type Data = FirebaseFirestore.DocumentData;

const ID_RE = /^[A-Za-z0-9_-]{1,128}$/;
const MAX_TEXT = 4000;
const MAX_ACTIONS = 50;
const MAX_FILES = 30;

/**
 * @return {HttpsError} the opaque refusal.
 */
function denied(): HttpsError {
  return new HttpsError("permission-denied",
    "You do not have permission to do that.");
}

/**
 * @param {CallableRequest} request the request.
 * @param {string} field an id argument.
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
 * @param {CallableRequest} request the request.
 * @param {string} field a text argument.
 * @param {number} max the longest accepted.
 * @return {string} the trimmed text, never empty.
 */
function textArg(request: CallableRequest, field: string,
  max: number): string {
  const value = (request.data ?? {})[field];
  const text = typeof value === "string" ? value.trim() : "";
  if (!text || text.length > max) {
    throw new HttpsError("invalid-argument",
      `${field} must be 1 to ${max} characters.`);
  }
  return text;
}

interface Author {
  uid: string;
  name: string;
  role: string;
  membership: Data;
}

/**
 * The caller, as an active member with one of [roles].
 *
 * @param {CallableRequest} request the request.
 * @param {string} organizationId the organization.
 * @param {Array<string>} roles the accepted roles.
 * @return {Promise<Author>} the caller.
 */
async function requireAuthor(request: CallableRequest,
  organizationId: string, roles: string[]): Promise<Author> {
  const uid = request.auth?.uid;
  if (!uid) throw denied();
  const db = getFirestore();
  const [profile, membership] = await db.getAll(db.doc(`users/${uid}`),
    db.doc(`users/${uid}/memberships/${organizationId}`));
  const m = membership.data();
  if (profile.data()?.accountStatus !== "active" ||
    profile.data()?.platformRole === "admin" || m?.status !== "active" ||
    !roles.includes(m.role)) {
    throw denied();
  }
  return {uid, name: String(profile.data()?.name ?? uid), role: m.role,
    membership: m};
}

/**
 * Reads an incident inside a transaction, refusing one that is closed or
 * at a site the author does not cover.
 *
 * @param {FirebaseFirestore.Transaction} tx the transaction.
 * @param {string} organizationId the organization.
 * @param {string} incidentId the incident.
 * @param {Author} author the caller.
 * @return {Promise<object>} the reference and data.
 */
async function openIncident(tx: FirebaseFirestore.Transaction,
  organizationId: string, incidentId: string, author: Author
): Promise<{ref: FirebaseFirestore.DocumentReference; data: Data}> {
  const ref = getFirestore().doc(
    `organizations/${organizationId}/incidents/${incidentId}`);
  const data = (await tx.get(ref)).data();
  if (!data || !coversSite(author.membership, String(data.siteId))) {
    throw denied();
  }
  if (data.status === "closed") {
    throw new HttpsError("failed-precondition",
      "That incident has already been closed.");
  }
  return {ref, data};
}

/**
 * @param {FirebaseFirestore.Transaction} tx the transaction.
 * @param {object} entry what happened.
 */
function audit(tx: FirebaseFirestore.Transaction, entry: {
  organizationId: string; incidentId: string; siteId: string;
  actorUid: string; action: string; metadata: Data;
}): void {
  const {incidentId, ...rest} = entry;
  tx.create(getFirestore().collection("audit_logs").doc(), {...rest,
    targetCollection: "incidents", targetDocId: incidentId,
    createdAt: FieldValue.serverTimestamp()});
}

/**
 * Foreman: the name of their own company's Safety Officer, who shares this
 * account. Kept with what the account records from now on; empty removes it.
 */
export const setOwnSafetyOfficerName = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const raw = (request.data ?? {}).name;
  const name = typeof raw === "string" ? raw.trim().slice(0, 120) : "";
  const me = await requireAuthor(request, organizationId, ["foreman"]);
  const db = getFirestore();
  const batch = db.batch();
  batch.update(db.doc(`users/${me.uid}/memberships/${organizationId}`),
    {safetyOfficerName: name || null,
      updatedAt: FieldValue.serverTimestamp()});
  batch.create(db.collection("audit_logs").doc(), {
    organizationId, actorUid: me.uid, action: "foreman.safetyOfficerNamed",
    targetCollection: "users", targetDocId: me.uid,
    metadata: {before: me.membership.safetyOfficerName ?? null,
      after: name || null},
    createdAt: FieldValue.serverTimestamp()});
  await batch.commit();
  return {name: name || null};
});

/** Foreman of the site: what was done about the incident. Adds, never edits. */
export const recordIncidentActionsTaken = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const incidentId = idArg(request, "incidentId");
  const text = textArg(request, "text", MAX_TEXT);
  const me = await requireAuthor(request, organizationId, ["foreman"]);
  const incident = await getFirestore().runTransaction(async (tx) => {
    const {ref, data} = await openIncident(tx, organizationId, incidentId,
      me);
    const before: Data[] = data.actionsTaken ?? [];
    if (before.length >= MAX_ACTIONS) {
      throw new HttpsError("resource-exhausted",
        "Too many entries on this incident.");
    }
    tx.update(ref, {actionsTaken: [...before, {
      text, byUid: me.uid, byName: me.name,
      safetyOfficerName: me.membership.safetyOfficerName ?? null,
      at: Timestamp.now(),
    }], updatedAt: FieldValue.serverTimestamp(), updatedBy: me.uid});
    audit(tx, {organizationId, incidentId, siteId: data.siteId,
      actorUid: me.uid, action: "incident.actionsTaken", metadata: {text}});
    return data;
  });
  await notify([...await safetyOfficersOf(organizationId),
    // Already with the Site Manager: they must see what is new.
    ...(incident.sentToSiteManagerAt ? await managersOf(organizationId) : []),
  ], me.uid, {
    organizationId, type: "incident", relatedEntityType: "incident",
    relatedEntityId: incidentId,
    title: "Incident: actions taken",
    message: `${me.name}: ${text.slice(0, 160)}`,
  });
  return {id: incidentId};
});

/**
 * Safety Officer: the report for the Site Manager. `send` sends it (again
 * after a change); without it the text is only saved.
 */
export const saveIncidentReview = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const incidentId = idArg(request, "incidentId");
  const text = textArg(request, "text", MAX_TEXT);
  const send = (request.data ?? {}).send === true;
  const me = await requireAuthor(request, organizationId, ["safetyOfficer"]);
  const again = await getFirestore().runTransaction(async (tx) => {
    const {ref, data} = await openIncident(tx, organizationId, incidentId,
      me);
    const now = FieldValue.serverTimestamp();
    tx.update(ref, {
      officerReport: {text, byUid: me.uid, byName: me.name,
        officerTitle: me.membership.officerTitle ?? null, at: now},
      ...(send ? {sentToSiteManagerAt: now, sentToSiteManagerBy: me.uid} : {}),
      updatedAt: now, updatedBy: me.uid,
    });
    audit(tx, {organizationId, incidentId, siteId: data.siteId,
      actorUid: me.uid,
      action: send ? "incident.reviewSent" : "incident.reviewSaved",
      metadata: {before: data.officerReport?.text ?? null, after: text}});
    return Boolean(data.sentToSiteManagerAt);
  });
  if (send) {
    await notify(await managersOf(organizationId), me.uid, {
      organizationId, type: "incident", relatedEntityType: "incident",
      relatedEntityId: incidentId, urgent: true,
      title: again ? "Incident report updated" : "Incident report ready",
      message: `${me.name} has reviewed the incident and sent you the report.`,
    });
  }
  return {id: incidentId, sent: send};
});

/**
 * Safety Officer (any site) or Foreman (their site): adds an uploaded file
 * to an open incident.
 */
export const addIncidentAttachment = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const incidentId = idArg(request, "incidentId");
  const attachmentId = idArg(request, "attachmentId");
  const name = textArg(request, "name", 200);
  const storagePath = textArg(request, "storagePath", 1000);
  const downloadUrl = textArg(request, "downloadUrl", 2000);
  const fileType = textArg(request, "fileType", 100);
  const me = await requireAuthor(request, organizationId,
    ["safetyOfficer", "foreman"]);
  if (!storagePath.startsWith(
    `organizations/${organizationId}/incidents/${incidentId}/`)) {
    throw new HttpsError("failed-precondition",
      "storagePath does not belong to this incident.");
  }
  if (!EVIDENCE_FILE_TYPES.has(fileType)) {
    throw new HttpsError("invalid-argument",
      "Attachments must be PDF, picture or sound files.");
  }
  const sizeBytes = await requireUploadedFile(storagePath);
  await getFirestore().runTransaction(async (tx) => {
    const {ref, data} = await openIncident(tx, organizationId, incidentId,
      me);
    const files: Data[] = data.attachments ?? [];
    if (files.some((f) => f.id === attachmentId)) {
      throw new HttpsError("already-exists", "That file is already there.");
    }
    if (files.length >= MAX_FILES) {
      throw new HttpsError("resource-exhausted",
        `An incident can hold ${MAX_FILES} files.`);
    }
    tx.update(ref, {attachments: [...files, {
      id: attachmentId, name, storagePath, downloadUrl, fileType, sizeBytes,
      uploadedBy: me.uid, uploadedByName: me.name, uploadedAt: Timestamp.now(),
    }], updatedAt: FieldValue.serverTimestamp(), updatedBy: me.uid});
    audit(tx, {organizationId, incidentId, siteId: data.siteId,
      actorUid: me.uid, action: "incident.fileAdded",
      metadata: {attachmentId, name, storagePath}});
  });
  return {id: attachmentId};
});

/**
 * Takes a file off an incident before it is sent to the Site Manager: the
 * Safety Officer any file, a Foreman their own. The audit log keeps where
 * the file is stored.
 */
export const removeIncidentAttachment = onCall(async (request) => {
  const organizationId = idArg(request, "organizationId");
  const incidentId = idArg(request, "incidentId");
  const attachmentId = idArg(request, "attachmentId");
  const me = await requireAuthor(request, organizationId,
    ["safetyOfficer", "foreman"]);
  await getFirestore().runTransaction(async (tx) => {
    const {ref, data} = await openIncident(tx, organizationId, incidentId,
      me);
    if (data.sentToSiteManagerAt) {
      throw new HttpsError("failed-precondition",
        "The report was already sent, so its files stay.");
    }
    const files: Data[] = data.attachments ?? [];
    const file = files.find((f) => f.id === attachmentId);
    if (!file) {
      throw new HttpsError("not-found", "That file is no longer there.");
    }
    if (me.role === "foreman" && file.uploadedBy !== me.uid) throw denied();
    tx.update(ref, {attachments: files.filter((f) => f.id !== attachmentId),
      updatedAt: FieldValue.serverTimestamp(), updatedBy: me.uid});
    audit(tx, {organizationId, incidentId, siteId: data.siteId,
      actorUid: me.uid, action: "incident.fileRemoved",
      metadata: {attachmentId, name: file.name,
        storagePath: file.storagePath}});
  });
  return {id: attachmentId};
});
