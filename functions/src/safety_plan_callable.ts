/**
 * R2 — the Safety Plan lifecycle.
 *
 * `organizations/{orgId}/safety_plans/{planId}` — one plan record per
 * site, holding numbered VERSIONS (`versions/{versionId}`): the original
 * plan, then amendments. A version is a candidate baseline built from
 * immutable source documents (`safety_plan_document_callable.ts`).
 *
 * WHO DOES WHAT (the five R1 roles; no new role or permission):
 *  - Admin — creates the plan record, starts versions, uploads source
 *    documents, TRANSCRIBES items, corrects them, and publishes. Admin
 *    gains no operational safety access.
 *  - Safety Officer — the INDEPENDENT review: verifies or disputes every
 *    item, raises and resolves gaps/ambiguities/conflicts, signs off the
 *    review, and alone determines whether an amendment is material.
 *  - AI — may only raise issues and flag potential amendment impacts
 *    (server-internal [recordAiSafetyPlanFindings]), and (P6) PROPOSE
 *    items and issues that the Admin adopts or rejects one by one
 *    (`ai_extraction_callable.ts`); an adopted proposal is an ordinary
 *    unverified item authored by the Admin. AI never creates items on its
 *    own and never decides.
 *  - Site Managers inspect reviewed versions and publish them; they retain
 *    operational scheduling authority. Foremen and Workers read published
 *    baselines through operational features.
 *
 * VERSION STATES: draft → inReview → reviewed → published → superseded;
 * draft/inReview/reviewed → withdrawn. The Admin changes content (documents,
 * items, corrections) only in `draft`, then SUBMITS it for the Safety
 * Officer's verification (`inReview` — shown in the Safety Officer's review
 * queue). The Safety Officer verifies, resolves issues and completes the
 * review, or RETURNS it to the Admin for changes. Reopening a `reviewed`
 * version returns it to `draft` and clears the review. Nothing is deleted.
 *
 * RE-VERIFICATION: correcting an item, or replacing the document it cites,
 * sends it AND every item beneath it back to `unverified`. An amendment
 * carries forward the verification of items nothing changed.
 *
 * OUTSTANDING GAPS: a gap may stay open into a baseline only when the
 * Safety Officer classifies it `deferredToAmendment` and it names the items
 * it affects; the activities in that scope are recorded as BLOCKED
 * (`blockedActivityItemIds`) and cannot be normally scheduled or executed
 * until an amendment resolves the gap.
 *
 * PUBLICATION: one active baseline per site. Publishing marks the previous
 * baseline `superseded` and derives the site record (creating it on the
 * first baseline, updating it from the transcribed site afterwards) in
 * ONE transaction. An original may be published after review; an amendment
 * must pass [amendmentActivation] (Safety Officer determination; material
 * ⇒ `substantiveAmendment` evidence).
 *
 * Every write appends an `audit_logs` entry in the same transaction.
 */

import {FieldValue, getFirestore, Transaction} from "firebase-admin/firestore";
import {logger} from "firebase-functions";
import {CallableRequest, HttpsError, onCall} from "firebase-functions/v2/https";
import {
  amendmentActivation,
  amendmentImpactStatus,
  assertIndependentVerifier,
  hasRoleCapability,
  requireAmendmentImpactDeterminer,
  requireContentGovernanceAdmin,
} from "./permissions";
import {
  ISSUE_RESOLUTIONS,
  ISSUE_TYPES,
  IssueSummary,
  ItemSummary,
  PARENT_TYPES,
  PLAN_ITEM_TYPES,
  PlanItemType,
  TreeItem,
  blockedActivityIds,
  deriveSiteEmergency,
  isOneOf,
  requiredString,
  reviewBlockers,
  validateCitations,
  validateItemFields,
  withDescendants,
} from "./safety_plan_model";
import {runTrackedScheduleRebase} from "./schedule_callable";
import {notifyManagersPackageReady} from
  "./safety_plan_handover_notifications";

type Data = FirebaseFirestore.DocumentData;
type Ref = FirebaseFirestore.DocumentReference;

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
 * A failed-precondition error.
 *
 * @param {string} message the message.
 * @return {HttpsError} the error.
 */
function precondition(message: string): HttpsError {
  return new HttpsError("failed-precondition", message);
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
 * Reads an optional string argument; absent or blank gives null.
 *
 * @param {CallableRequest} request the request.
 * @param {string} field the argument.
 * @param {number} [max] the longest accepted value.
 * @return {string | null} the value or null.
 */
function optionalArg(
  request: CallableRequest,
  field: string,
  max = 200
): string | null {
  const value = (request.data ?? {})[field];
  if (value === undefined || value === null ||
    (typeof value === "string" && !value.trim())) {
    return null;
  }
  return requiredString(value, field, max);
}

/** The authorized caller. */
interface Caller {
  uid: string;
  name: string | null;
}

/**
 * Loads the caller's profile and membership.
 *
 * @param {CallableRequest} request the request.
 * @param {string} organizationId the organization.
 * @return {Promise<object>} the uid, profile and membership.
 */
async function loadCaller(
  request: CallableRequest,
  organizationId: string
): Promise<{uid: string; profile?: Data; membership?: Data}> {
  const uid = request.auth?.uid;
  if (!uid) throw denied();
  const db = getFirestore();
  const [profile, membership] = await Promise.all([
    db.doc(`users/${uid}`).get(),
    db.doc(`users/${uid}/memberships/${organizationId}`).get(),
  ]);
  return {uid, profile: profile.data(), membership: membership.data()};
}

/**
 * The caller's display name.
 *
 * @param {Data | undefined} profile the caller's profile.
 * @return {string | null} the name.
 */
function nameOf(profile: Data | undefined): string | null {
  return typeof profile?.name === "string" && profile.name.trim() ?
    profile.name.trim() :
    null;
}

/**
 * Authorizes an active Admin (content governance).
 *
 * @param {CallableRequest} request the request.
 * @param {string} organizationId the organization.
 * @return {Promise<Caller>} the Admin.
 */
async function requirePlanAdmin(
  request: CallableRequest,
  organizationId: string
): Promise<Caller> {
  const {uid, profile} = await loadCaller(request, organizationId);
  try {
    requireContentGovernanceAdmin(profile);
  } catch {
    throw denied();
  }
  return {uid, name: nameOf(profile)};
}

/**
 * Authorizes an active Safety Officer of [organizationId] (independent
 * review).
 *
 * @param {CallableRequest} request the request.
 * @param {string} organizationId the organization.
 * @return {Promise<Caller>} the Safety Officer.
 */
export async function requirePlanSafetyOfficer(
  request: CallableRequest,
  organizationId: string
): Promise<Caller> {
  const {uid, profile, membership} = await loadCaller(request, organizationId);
  if (profile?.accountStatus !== "active") throw denied();
  if (!hasRoleCapability(membership, "verification.siteSafety")) {
    throw denied();
  }
  return {uid, name: nameOf(profile)};
}

/** Only an active Site Manager may release the verified package to a site. */
/**
 * @param {CallableRequest} request the authenticated callable request.
 * @param {string} organizationId the owning organization.
 * @return {Promise<Caller>} the authorized publisher.
 */
async function requirePlanPublisher(
  request: CallableRequest,
  organizationId: string
): Promise<Caller> {
  const {uid, profile, membership} = await loadCaller(request, organizationId);
  if (profile?.accountStatus !== "active" ||
    membership?.status !== "active" || membership.role !== "siteManager") {
    throw denied();
  }
  return {uid, name: nameOf(profile)};
}

/**
 * Authorizes an active Admin OR Safety Officer (raising issues).
 *
 * @param {CallableRequest} request the request.
 * @param {string} organizationId the organization.
 * @return {Promise<object>} the caller and their role.
 */
async function requireAdminOrSafetyOfficer(
  request: CallableRequest,
  organizationId: string
): Promise<Caller & {role: string}> {
  const {uid, profile, membership} = await loadCaller(request, organizationId);
  if (
    profile?.accountStatus === "active" &&
    profile?.platformRole === "admin"
  ) {
    return {uid, name: nameOf(profile), role: "admin"};
  }
  if (
    profile?.accountStatus === "active" &&
    hasRoleCapability(membership, "verification.siteSafety")
  ) {
    return {uid, name: nameOf(profile), role: "safetyOfficer"};
  }
  throw denied();
}

/**
 * Paths of a plan and its parts.
 *
 * @param {string} organizationId the organization.
 * @param {string} planId the plan.
 * @return {object} references and path helpers.
 */
export function planRefs(organizationId: string, planId: string): {
  plan: Ref;
  version: (versionId: string) => Ref;
  item: (versionId: string, itemId: string) => Ref;
  issue: (versionId: string, issueId: string) => Ref;
} {
  const plan = getFirestore()
    .doc(`organizations/${organizationId}/safety_plans/${planId}`);
  return {
    plan,
    version: (versionId) => plan.collection("versions").doc(versionId),
    item: (versionId, itemId) =>
      plan.collection("versions").doc(versionId)
        .collection("items").doc(itemId),
    issue: (versionId, issueId) =>
      plan.collection("versions").doc(versionId)
        .collection("issues").doc(issueId),
  };
}

/**
 * Adds an audit entry for a plan event to [tx].
 *
 * @param {Transaction} tx the transaction.
 * @param {object} event what happened.
 * @param {string} event.organizationId the organization.
 * @param {string} event.planId the plan.
 * @param {string | null} event.versionId the version, when relevant.
 * @param {string | null} event.actorUid who did it (null for AI).
 * @param {string} event.action the audit action.
 * @param {Record<string, unknown>} event.metadata details.
 */
export function planAudit(tx: Transaction, event: {
  organizationId: string;
  planId: string;
  versionId: string | null;
  actorUid: string | null;
  action: string;
  metadata: Record<string, unknown>;
}): void {
  tx.set(getFirestore().collection("audit_logs").doc(), {
    organizationId: event.organizationId,
    actorUid: event.actorUid,
    action: event.action,
    targetCollection: "safety_plans",
    targetDocId: event.planId,
    versionId: event.versionId,
    metadata: event.metadata,
    createdAt: FieldValue.serverTimestamp(),
  });
}

/**
 * Loads a document inside [tx], or throws not-found.
 *
 * @param {Transaction} tx the transaction.
 * @param {Ref} ref the document.
 * @param {string} what a description for the message.
 * @return {Promise<Data>} its data.
 */
export async function load(
  tx: Transaction, ref: Ref, what: string
): Promise<Data> {
  const snapshot = await tx.get(ref);
  const data = snapshot.data();
  if (!snapshot.exists || !data) {
    throw new HttpsError("not-found", `That ${what} does not exist.`);
  }
  return data;
}

/**
 * Refuses unless the version is in one of [statuses].
 *
 * @param {Data} version the version.
 * @param {string[]} statuses the allowed statuses.
 * @param {string} action what was attempted, for the message.
 */
export function requireStatus(
  version: Data,
  statuses: readonly string[],
  action: string
): void {
  if (!statuses.includes(version.status)) {
    throw precondition(
      `You can't ${action} a ${version.status} plan version.` +
        (version.status === "reviewed" ?
          " Reopen it first." :
          version.status === "inReview" ?
            " It is with the Safety Officer for review." :
            "")
    );
  }
}

// ---------------------------------------------------------------- plans

/**
 * Creates the plan record for a site. Admin only. `projectId` is OPTIONAL
 * (2026-12-02): without it, the project is established from the
 * documents' project identity when the first baseline is published, after
 * the Admin confirms it (`getPlanProjectIdentity`). `siteId` links an
 * existing site; otherwise the site is created on publication. One plan
 * per site.
 */
export const createSafetyPlan = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const projectId = optionalArg(request, "projectId");
  const title = arg(request, "title", 200);
  const siteId = optionalArg(request, "siteId");
  if (siteId && !projectId) {
    throw new HttpsError("invalid-argument",
      "Linking an existing site needs its project.");
  }
  const admin = await requirePlanAdmin(request, organizationId);

  const db = getFirestore();
  const org = `organizations/${organizationId}`;
  const ref = db.collection(`${org}/safety_plans`).doc();
  await db.runTransaction(async (tx) => {
    if (projectId) {
      const project = await load(tx, db.doc(`${org}/projects/${projectId}`),
        "project");
      if (project.organizationId !== organizationId) throw denied();
    }
    if (siteId) {
      const site = await load(tx, db.doc(`${org}/sites/${siteId}`), "site");
      if (site.projectId !== projectId) {
        throw precondition("That site belongs to a different project.");
      }
      const existing = await tx.get(db.collection(`${org}/safety_plans`)
        .where("siteId", "==", siteId).limit(1));
      if (!existing.empty) {
        throw new HttpsError(
          "already-exists",
          "That site already has a Safety Plan record."
        );
      }
    }
    tx.create(ref, {
      organizationId,
      projectId,
      siteId,
      title,
      currentVersionId: null,
      currentVersionNumber: null,
      openVersionId: null,
      versionCount: 0,
      createdBy: admin.uid,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    planAudit(tx, {organizationId, planId: ref.id, versionId: null,
      actorUid: admin.uid, action: "safetyPlan.created",
      metadata: {projectId, siteId}});
  });
  return {planId: ref.id, organizationId};
});

/**
 * Starts the next version: the `original` (first version only) or an
 * `amendment` of the current published baseline. Admin only; one open
 * (draft/reviewed) version at a time. An amendment carries forward the
 * baseline's document revisions, its active items (with their
 * verification) and its outstanding gaps (re-opened, so the Safety Officer
 * must resolve or re-defer them), plus completed AI extraction runs that
 * still have undecided proposals.
 */
export const startSafetyPlanVersion = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const planId = arg(request, "planId");
  const kind = (request.data ?? {}).kind;
  if (!isOneOf(["original", "amendment"], kind)) {
    throw new HttpsError("invalid-argument",
      "kind must be original or amendment.");
  }
  const admin = await requirePlanAdmin(request, organizationId);
  const refs = planRefs(organizationId, planId);
  const db = getFirestore();
  const versionRef = refs.plan.collection("versions").doc();

  const previousVersionId = await db.runTransaction(async (tx) => {
    const plan = await load(tx, refs.plan, "Safety Plan");
    if (plan.openVersionId) {
      throw precondition("This plan already has a version in progress.");
    }
    if (kind === "original" && plan.versionCount > 0) {
      throw precondition("The original version already exists; start an " +
        "amendment instead.");
    }
    if (kind === "amendment" && !plan.currentVersionId) {
      throw precondition("An amendment needs a published baseline.");
    }
    let documentRevisionIds: string[] = [];
    if (kind === "amendment") {
      const current = await load(tx, refs.version(plan.currentVersionId),
        "baseline");
      documentRevisionIds = (current.documentRevisionIds ?? [])
        .filter((id: string) => id);
    }
    const versionNumber = (plan.versionCount ?? 0) + 1;
    tx.create(versionRef, {
      organizationId,
      planId,
      versionNumber,
      kind,
      previousVersionId: kind === "amendment" ? plan.currentVersionId : null,
      status: "draft",
      documentRevisionIds,
      review: null,
      impact: kind === "amendment" ?
        {aiFlaggedAreas: [], determination: null} :
        null,
      approvalEvidence: null,
      outstandingGaps: [],
      createdBy: admin.uid,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    tx.update(refs.plan, {
      openVersionId: versionRef.id,
      versionCount: versionNumber,
      updatedAt: FieldValue.serverTimestamp(),
    });
    planAudit(tx, {organizationId, planId, versionId: versionRef.id,
      actorUid: admin.uid, action: "safetyPlan.versionStarted",
      metadata: {kind, versionNumber}});
    return kind === "amendment" ? plan.currentVersionId as string : null;
  });

  if (previousVersionId) {
    await carryForward(organizationId, planId, previousVersionId,
      versionRef.id);
  }
  return {planId, versionId: versionRef.id};
});

/**
 * Copies the baseline's active items, outstanding gaps and pending AI
 * extraction proposals into a new amendment draft. Item and proposal ids
 * are preserved for traceability.
 *
 * @param {string} organizationId the organization.
 * @param {string} planId the plan.
 * @param {string} fromVersionId the baseline.
 * @param {string} toVersionId the new draft.
 */
async function carryForward(
  organizationId: string,
  planId: string,
  fromVersionId: string,
  toVersionId: string
): Promise<void> {
  const refs = planRefs(organizationId, planId);
  const from = refs.version(fromVersionId);
  const [items, issues] = await Promise.all([
    from.collection("items").where("status", "==", "active").get(),
    from.collection("issues").where("resolution", "==", "deferredToAmendment")
      .get(),
  ]);
  const writer = getFirestore().bulkWriter();
  for (const doc of items.docs) {
    writer.create(refs.item(toVersionId, doc.id), {
      ...doc.data(),
      carriedFromVersionId: fromVersionId,
      correctionCount: 0,
    });
  }
  for (const doc of issues.docs) {
    const issue = doc.data();
    writer.create(refs.issue(toVersionId, doc.id), {
      ...issue,
      status: "open",
      resolution: null,
      resolutionNote: null,
      resolutionCitations: [],
      resolvedBy: null,
      resolvedAt: null,
      carriedFromVersionId: fromVersionId,
    });
  }
  await writer.close();

  // The source documents are carried forward on the version record, so
  // their completed extraction runs and proposals remain valid in this
  // draft. Copy each completed run that still has an undecided proposal,
  // together with all proposals from that run; copying the full run keeps
  // parent proposal links (including already adopted parents) intact.
  const [runs, proposals] = await Promise.all([
    from.collection("ai_extraction_runs").get(),
    from.collection("ai_proposals").get(),
  ]);
  const pendingRunIds = new Set(proposals.docs
    .filter((doc) => ["proposed", "deferred"]
      .includes(doc.data().status))
    .map((doc) => doc.data().runId as string));
  const runsToCopy = runs.docs.filter((doc) =>
    doc.data().status === "completed" && pendingRunIds.has(doc.id));
  const completedRunIds = new Set(runsToCopy.map((doc) => doc.id));
  const proposalsToCopy = proposals.docs.filter((doc) =>
    completedRunIds.has(doc.data().runId));
  const aiWriter = getFirestore().bulkWriter();
  for (const doc of runsToCopy) {
    aiWriter.create(
      refs.version(toVersionId)
        .collection("ai_extraction_runs").doc(doc.id),
      {...doc.data(), carriedFromVersionId: fromVersionId},
    );
  }
  for (const doc of proposalsToCopy) {
    aiWriter.create(
      refs.version(toVersionId).collection("ai_proposals").doc(doc.id),
      {...doc.data(), carriedFromVersionId: fromVersionId},
    );
  }
  await aiWriter.close();
}

/**
 * Withdraws a draft or reviewed version, with a reason. Admin only. It is
 * kept, not deleted.
 */
export const withdrawSafetyPlanVersion = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const planId = arg(request, "planId");
  const versionId = arg(request, "versionId");
  const reason = arg(request, "reason", 1000);
  const admin = await requirePlanAdmin(request, organizationId);
  const refs = planRefs(organizationId, planId);
  await getFirestore().runTransaction(async (tx) => {
    const plan = await load(tx, refs.plan, "Safety Plan");
    const version = await load(tx, refs.version(versionId), "plan version");
    requireStatus(version, ["draft", "inReview", "reviewed"], "withdraw");
    tx.update(refs.version(versionId), {
      status: "withdrawn",
      withdrawnBy: admin.uid,
      withdrawnAt: FieldValue.serverTimestamp(),
      withdrawalReason: reason,
      updatedAt: FieldValue.serverTimestamp(),
    });
    if (plan.openVersionId === versionId) {
      tx.update(refs.plan, {openVersionId: null,
        updatedAt: FieldValue.serverTimestamp()});
    }
    planAudit(tx, {organizationId, planId, versionId, actorUid: admin.uid,
      action: "safetyPlan.versionWithdrawn", metadata: {reason}});
  });
  return {planId, versionId, status: "withdrawn"};
});

// ---------------------------------------------------------------- items

/**
 * Validates [parentItemId] for a new item of [type] in [tx].
 *
 * @param {Transaction} tx the transaction.
 * @param {object} refs the plan references.
 * @param {string} versionId the version.
 * @param {PlanItemType} type the new item's type.
 * @param {string | null} parentItemId the requested parent.
 */
async function requireParent(
  tx: Transaction,
  refs: ReturnType<typeof planRefs>,
  versionId: string,
  type: PlanItemType,
  parentItemId: string | null
): Promise<void> {
  const parentTypes = PARENT_TYPES[type];
  if (parentTypes.length === 0) {
    if (parentItemId) {
      throw new HttpsError("invalid-argument", "A site has no parent.");
    }
    return;
  }
  if (!parentItemId) {
    throw new HttpsError("invalid-argument",
      `A ${type} must be under a ${parentTypes.join(" or ")}.`);
  }
  const parent = await load(tx, refs.item(versionId, parentItemId),
    "parent item");
  if (!parentTypes.includes(parent.type) || parent.status !== "active") {
    throw new HttpsError("invalid-argument",
      `A ${type} must be under an active ${parentTypes.join(" or ")}.`);
  }
}

/**
 * Transcribes one item from the source. Admin only, draft only. Requires
 * the structured fields, at least one citation into this version's
 * documents, and the VERBATIM source text.
 */
export const addSafetyPlanItem = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const planId = arg(request, "planId");
  const versionId = arg(request, "versionId");
  const type = (request.data ?? {}).type;
  if (!isOneOf(PLAN_ITEM_TYPES, type)) {
    throw new HttpsError("invalid-argument",
      "type must be one of: " + PLAN_ITEM_TYPES.join(", "));
  }
  const fields = validateItemFields(type, (request.data ?? {}).fields);
  const sourceText = arg(request, "sourceText", 4000);
  const parentItemId = optionalArg(request, "parentItemId", 128);
  const admin = await requirePlanAdmin(request, organizationId);
  const refs = planRefs(organizationId, planId);

  const itemId = await getFirestore().runTransaction(async (tx) => {
    const version = await load(tx, refs.version(versionId), "plan version");
    requireStatus(version, ["draft"], "add items to");
    return addPlanItemInTx(tx, {organizationId, planId, versionId, version,
      type, fields, sourceText, citations: (request.data ?? {}).citations,
      parentItemId, createdBy: admin.uid, origin: null});
  });
  return {itemId};
});

/**
 * Creates one transcribed item inside [tx] — the SINGLE item-creation path,
 * shared by [addSafetyPlanItem] and the adoption of an AI proposal
 * (`ai_extraction_callable.ts`). The caller has already loaded [version]
 * in [tx], checked it is a draft and authorised the Admin. Validates the
 * citations against this version's documents and the parent, then creates
 * the item UNVERIFIED with [createdBy] as its author, and audits it. It
 * performs reads before its writes; the caller must not have written in
 * [tx] yet.
 *
 * @param {Transaction} tx the transaction.
 * @param {object} p the item.
 * @return {Promise<string>} the new item's id.
 */
export async function addPlanItemInTx(tx: Transaction, p: {
  organizationId: string;
  planId: string;
  versionId: string;
  version: Data;
  type: PlanItemType;
  fields: Record<string, string>;
  sourceText: string;
  citations: unknown;
  parentItemId: string | null;
  createdBy: string;
  origin: Record<string, unknown> | null;
}): Promise<string> {
  const refs = planRefs(p.organizationId, p.planId);
  const ref = refs.version(p.versionId).collection("items").doc();
  const citations = validateCitations(p.citations,
    p.version.documentRevisionIds ?? []);
  await requireParent(tx, refs, p.versionId, p.type, p.parentItemId);
  tx.create(ref, {
    type: p.type,
    parentItemId: p.parentItemId,
    fields: p.fields,
    sourceText: p.sourceText,
    citations,
    citedRevisionIds: Array.from(
      new Set(citations.map((c) => c.documentRevisionId))),
    status: "active",
    verificationStatus: "unverified",
    verifiedBy: null,
    verifiedAt: null,
    disputeNote: null,
    citationOutdated: false,
    correctionCount: 0,
    createdBy: p.createdBy,
    createdAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
    lastCorrectedBy: null,
    carriedFromVersionId: null,
    // Provenance only (e.g. an adopted AI proposal); never a status.
    ...(p.origin ? {origin: p.origin} : {}),
  });
  planAudit(tx, {organizationId: p.organizationId, planId: p.planId,
    versionId: p.versionId, actorUid: p.createdBy,
    action: "safetyPlan.itemAdded",
    metadata: {itemId: ref.id, type: p.type,
      ...(p.origin ? {origin: p.origin.kind ?? null} : {})}});
  return ref.id;
}

/**
 * Corrects an item's structured fields and/or citations. Admin only, draft
 * only, with a reason. The verbatim source text NEVER changes. The before
 * and after values are kept as a correction record, and the item returns
 * to `unverified` for the Safety Officer.
 */
export const correctSafetyPlanItem = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const planId = arg(request, "planId");
  const versionId = arg(request, "versionId");
  const itemId = arg(request, "itemId", 128);
  const reason = arg(request, "reason", 1000);
  if ((request.data ?? {}).sourceText !== undefined) {
    throw new HttpsError("invalid-argument",
      "The verbatim source text cannot be changed. Withdraw the item and " +
        "transcribe it again if it was copied wrongly.");
  }
  const admin = await requirePlanAdmin(request, organizationId);
  const refs = planRefs(organizationId, planId);
  const itemRef = refs.item(versionId, itemId);

  await getFirestore().runTransaction(async (tx) => {
    const version = await load(tx, refs.version(versionId), "plan version");
    requireStatus(version, ["draft"], "correct items in");
    const item = await load(tx, itemRef, "item");
    if (item.status !== "active") throw precondition("That item is withdrawn.");
    const data = request.data ?? {};
    const fields = data.fields === undefined ?
      item.fields :
      validateItemFields(item.type, data.fields);
    const citations = data.citations === undefined ?
      item.citations :
      validateCitations(data.citations, version.documentRevisionIds ?? []);
    if (JSON.stringify(fields) === JSON.stringify(item.fields) &&
      JSON.stringify(citations) === JSON.stringify(item.citations)) {
      throw new HttpsError("invalid-argument", "Nothing was changed.");
    }
    const tree = await loadTree(tx, refs.version(versionId));
    const dependents = Array.from(withDescendants(tree, [itemId]))
      .filter((id) => id !== itemId);
    tx.create(itemRef.collection("corrections").doc(), {
      before: {fields: item.fields, citations: item.citations},
      after: {fields, citations},
      reason,
      by: admin.uid,
      at: FieldValue.serverTimestamp(),
    });
    tx.update(itemRef, {
      fields,
      citations,
      citedRevisionIds: Array.from(new Set(
        citations.map((c: {documentRevisionId: string}) =>
          c.documentRevisionId))),
      citationOutdated: false,
      verificationStatus: "unverified",
      verifiedBy: null,
      verifiedAt: null,
      correctionCount: FieldValue.increment(1),
      lastCorrectedBy: admin.uid,
      reverificationReason: "corrected",
      updatedAt: FieldValue.serverTimestamp(),
    });
    for (const id of dependents) {
      tx.update(refs.item(versionId, id), {
        verificationStatus: "unverified",
        verifiedBy: null,
        verifiedAt: null,
        reverificationReason: "dependsOnChangedItem",
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
    planAudit(tx, {organizationId, planId, versionId, actorUid: admin.uid,
      action: "safetyPlan.itemCorrected",
      metadata: {itemId, reason, dependentCount: dependents.length}});
  });
  return {itemId, verificationStatus: "unverified"};
});

/**
 * Withdraws an item (e.g. transcribed in error), with a reason. Admin
 * only, draft only. Refused while it has active children. Kept, not
 * deleted.
 */
export const withdrawSafetyPlanItem = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const planId = arg(request, "planId");
  const versionId = arg(request, "versionId");
  const itemId = arg(request, "itemId", 128);
  const reason = arg(request, "reason", 1000);
  const admin = await requirePlanAdmin(request, organizationId);
  const refs = planRefs(organizationId, planId);
  const itemRef = refs.item(versionId, itemId);

  await getFirestore().runTransaction(async (tx) => {
    const version = await load(tx, refs.version(versionId), "plan version");
    requireStatus(version, ["draft"], "withdraw items from");
    const item = await load(tx, itemRef, "item");
    if (item.status !== "active") {
      throw precondition("That item is already withdrawn.");
    }
    const children = await tx.get(refs.version(versionId)
      .collection("items").where("parentItemId", "==", itemId)
      .where("status", "==", "active").limit(1));
    if (!children.empty) {
      throw precondition("Withdraw the items under it first.");
    }
    tx.update(itemRef, {
      status: "withdrawn",
      withdrawalReason: reason,
      withdrawnBy: admin.uid,
      updatedAt: FieldValue.serverTimestamp(),
    });
    planAudit(tx, {organizationId, planId, versionId, actorUid: admin.uid,
      action: "safetyPlan.itemWithdrawn", metadata: {itemId, reason}});
  });
  return {itemId, status: "withdrawn"};
});

/**
 * Who AUTHORED an item's content, for verification independence.
 * A hand-entered or corrected item is authored by its creator /
 * lastCorrectedBy. An AI proposal adopted UNCHANGED is authored by the
 * source document and the model — the decider only accepted it — so
 * their uid as `createdBy` does not block them verifying it (that
 * check against the cited page is the real review). A decider who
 * corrected fields before adoption (`editedBeforeAdoption`) or after
 * (`lastCorrectedBy`) DID author content and stays blocked.
 *
 * @param {Data} item the item document.
 * @return {Array<string | null | undefined>} the author uids.
 */
function itemAuthors(item: Data): Array<string | null | undefined> {
  const origin = item.origin as Data | undefined;
  const aiUnchanged = origin?.kind === "aiProposal" &&
    origin?.editedBeforeAdoption !== true;
  return [aiUnchanged ? null : item.createdBy, item.lastCorrectedBy];
}

/**
 * The Safety Officer's independent check of one item against its cited
 * source: `verified`, or `disputed` with a note. Draft only. Nobody
 * verifies an item they authored or corrected (see [itemAuthors]).
 */
export const verifySafetyPlanItem = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const planId = arg(request, "planId");
  const versionId = arg(request, "versionId");
  const itemId = arg(request, "itemId", 128);
  const decision = (request.data ?? {}).decision;
  if (!isOneOf(["verified", "disputed"], decision)) {
    throw new HttpsError("invalid-argument",
      "decision must be verified or disputed.");
  }
  const note = optionalArg(request, "note", 1000);
  if (decision === "disputed" && !note) {
    throw new HttpsError("invalid-argument",
      "Say what is wrong when disputing an item.");
  }
  const officer = await requirePlanSafetyOfficer(request, organizationId);
  const refs = planRefs(organizationId, planId);
  const itemRef = refs.item(versionId, itemId);

  await getFirestore().runTransaction(async (tx) => {
    const version = await load(tx, refs.version(versionId), "plan version");
    requireStatus(version, ["inReview"], "verify items in");
    const item = await load(tx, itemRef, "item");
    if (item.status !== "active") throw precondition("That item is withdrawn.");
    assertIndependentVerifier(officer.uid, itemAuthors(item));
    if (decision === "verified" && item.citationOutdated) {
      throw precondition("Its citation points to a replaced document; it " +
        "must be corrected against the new revision first.");
    }
    tx.update(itemRef, {
      verificationStatus: decision,
      verifiedBy: decision === "verified" ? officer.uid : null,
      verifiedAt: decision === "verified" ?
        FieldValue.serverTimestamp() :
        null,
      disputeNote: decision === "disputed" ? note : null,
      updatedAt: FieldValue.serverTimestamp(),
    });
    planAudit(tx, {organizationId, planId, versionId, actorUid: officer.uid,
      action: "safetyPlan.itemReviewed", metadata: {itemId, decision}});
  });
  return {itemId, verificationStatus: decision};
});

/**
 * The Safety Officer VERIFIES every remaining unverified item of a version
 * in review at once, after confirming they checked them against the cited
 * pages (`confirmChecked: true`). Exactly the per-item rules of
 * `verifySafetyPlanItem`: active items only; never an item the officer
 * authored or corrected ([itemAuthors] — an AI item the officer adopted
 * unchanged is verifiable by them); never one whose citation
 * points to a replaced document. Disputed items are left as they are.
 * What is skipped is reported. Each item is audited. Refused while an
 * advisory note has no decision ([requireNotesDecided]).
 */
export const verifyAllSafetyPlanItems = onCall({timeoutSeconds: 300},
  async (request) => {
    const organizationId = arg(request, "organizationId");
    const planId = arg(request, "planId");
    const versionId = arg(request, "versionId");
    if ((request.data ?? {}).confirmChecked !== true) {
      throw new HttpsError("invalid-argument",
        "Confirm that you checked every item against its cited page.");
    }
    const officer = await requirePlanSafetyOfficer(request, organizationId);
    const refs = planRefs(organizationId, planId);
    await requireNotesDecided(refs.version(versionId));
    const db = getFirestore();
    const items = (await refs.version(versionId).collection("items")
      .where("status", "==", "active").get()).docs
      .filter((d) => d.data().verificationStatus === "unverified");
    let verified = 0;
    const skipped: Array<{itemId: string; reason: string}> = [];
    const eligible = items.filter((d) => {
      const it = d.data();
      if (itemAuthors(it).some((uid) => uid === officer.uid)) {
        skipped.push({itemId: d.id, reason: "You entered or corrected it: " +
          "another person must verify it."});
        return false;
      }
      if (it.citationOutdated) {
        skipped.push({itemId: d.id, reason: "Its citation points to a " +
          "replaced document."});
        return false;
      }
      return true;
    });
    for (let i = 0; i < eligible.length; i += 100) {
      const chunk = eligible.slice(i, i + 100);
      await db.runTransaction(async (tx) => {
        const version = await load(tx, refs.version(versionId),
          "plan version");
        requireStatus(version, ["inReview"], "verify items in");
        const fresh = await tx.getAll(...chunk.map((d) => d.ref));
        fresh.forEach((snap) => {
          const it = snap.data();
          if (!it || it.status !== "active" ||
            it.verificationStatus !== "unverified") return;
          tx.update(snap.ref, {verificationStatus: "verified",
            verifiedBy: officer.uid,
            verifiedAt: FieldValue.serverTimestamp(), disputeNote: null,
            updatedAt: FieldValue.serverTimestamp()});
          planAudit(tx, {organizationId, planId, versionId,
            actorUid: officer.uid, action: "safetyPlan.itemReviewed",
            metadata: {itemId: snap.id, decision: "verified", bulk: true}});
          verified++;
        });
      });
    }
    return {verified, skipped: skipped.slice(0, 50),
      skippedCount: skipped.length};
  });

// --------------------------------------------------------------- issues

/**
 * The version's ADVISORY NOTES the Safety Officer has not decided yet: AI
 * findings of completed extraction runs, and open issues nobody raised
 * (`blocking: false`). They never hold the Admin back, but the Safety
 * Officer records a decision on each before verifying everything or
 * completing the review (2026-12-17).
 *
 * @param {Ref} versionRef the plan version.
 * @return {Promise<string[]>} the text of each note.
 */
export async function openAdvisoryNotes(versionRef: Ref): Promise<string[]> {
  const [runs, findings, issues] = await Promise.all([
    versionRef.collection("ai_extraction_runs")
      .where("status", "==", "completed").get(),
    versionRef.collection("ai_proposals").where("kind", "==", "finding")
      .get(),
    versionRef.collection("issues").where("status", "==", "open").get(),
  ]);
  const completed = new Set(runs.docs.map((d) => d.id));
  return [
    ...findings.docs.map((d) => d.data()).filter((p) =>
      ["proposed", "deferred"].includes(p.status) && completed.has(p.runId)),
    ...issues.docs.map((d) => d.data()).filter((i) => i.blocking === false),
  ].map((n) => String(n.description ?? "").trim() || "Advisory note");
}

/**
 * Refuses while an advisory note has no Safety Officer decision.
 *
 * @param {Ref} versionRef the plan version.
 */
async function requireNotesDecided(versionRef: Ref): Promise<void> {
  const open = (await openAdvisoryNotes(versionRef)).length;
  if (open > 0) {
    throw precondition("Write your decision on the advisory notes first " +
      `(${open} left).`);
  }
}

/**
 * Creates an issue document in [tx].
 *
 * @param {Transaction} tx the transaction.
 * @param {Ref} ref the new issue.
 * @param {object} issue its content.
 * @param {string} issue.type gap | ambiguity | conflict.
 * @param {string} issue.description what is wrong.
 * @param {string[]} issue.itemIds related items.
 * @param {unknown[]} issue.citations source citations.
 * @param {string} issue.origin manual | ai.
 * @param {string | null} issue.raisedBy who raised it (null for AI).
 */
export function createIssue(tx: Transaction, ref: Ref, issue: {
  type: string;
  description: string;
  itemIds: string[];
  citations: unknown[];
  origin: "manual" | "ai";
  raisedBy: string | null;
  /** Default true. False: an AI advisory note no person has raised. */
  blocking?: boolean;
}): void {
  tx.create(ref, {
    ...issue,
    blocking: issue.blocking !== false,
    status: "open",
    resolution: null,
    resolutionNote: null,
    resolutionCitations: [],
    resolvedBy: null,
    resolvedAt: null,
    carriedFromVersionId: null,
    createdAt: FieldValue.serverTimestamp(),
  });
}

/**
 * Validates an untrusted list of item ids.
 *
 * @param {unknown} raw the value.
 * @return {string[]} the ids.
 */
export function itemIdList(raw: unknown): string[] {
  if (raw === undefined || raw === null) return [];
  if (!Array.isArray(raw) || raw.length > 50 ||
    !raw.every((id) => typeof id === "string" && id.trim())) {
    throw new HttpsError("invalid-argument",
      "itemIds must be a list of item ids.");
  }
  return Array.from(new Set(raw as string[]));
}

/**
 * Raises a gap, ambiguity or conflict. Admin or Safety Officer, draft only.
 */
export const raiseSafetyPlanIssue = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const planId = arg(request, "planId");
  const versionId = arg(request, "versionId");
  const type = (request.data ?? {}).type;
  if (!isOneOf(ISSUE_TYPES, type)) {
    throw new HttpsError("invalid-argument",
      "type must be one of: " + ISSUE_TYPES.join(", "));
  }
  const description = arg(request, "description", 2000);
  const itemIds = itemIdList((request.data ?? {}).itemIds);
  const caller = await requireAdminOrSafetyOfficer(request, organizationId);
  const refs = planRefs(organizationId, planId);
  const ref = refs.version(versionId).collection("issues").doc();

  await getFirestore().runTransaction(async (tx) => {
    const version = await load(tx, refs.version(versionId), "plan version");
    requireStatus(version, ["draft", "inReview"], "raise issues on");
    const citations = validateCitations((request.data ?? {}).citations,
      version.documentRevisionIds ?? [], false);
    for (const itemId of itemIds) {
      await load(tx, refs.item(versionId, itemId), "item");
    }
    createIssue(tx, ref, {type, description, itemIds, citations,
      origin: "manual", raisedBy: caller.uid});
    planAudit(tx, {organizationId, planId, versionId, actorUid: caller.uid,
      action: "safetyPlan.issueRaised",
      metadata: {issueId: ref.id, type, role: caller.role}});
  });
  return {issueId: ref.id};
});

/**
 * Resolves an issue. Safety Officer only, in review only. The app sends
 * `decided` with the officer's own words and no source. A resolution never
 * adds content: `correctedFromSource` and `clarifiedFromSource` need
 * source citations; `deferredToAmendment` is for gaps only and leaves the
 * gap OUTSTANDING in the baseline; `notApplicable` needs reasons.
 */
export const resolveSafetyPlanIssue = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const planId = arg(request, "planId");
  const versionId = arg(request, "versionId");
  const issueId = arg(request, "issueId", 128);
  const resolution = (request.data ?? {}).resolution;
  if (!isOneOf(ISSUE_RESOLUTIONS, resolution)) {
    throw new HttpsError("invalid-argument",
      "resolution must be one of: " + ISSUE_RESOLUTIONS.join(", "));
  }
  const note = arg(request, "note", 2000);
  const officer = await requirePlanSafetyOfficer(request, organizationId);
  const refs = planRefs(organizationId, planId);
  const issueRef = refs.issue(versionId, issueId);

  await getFirestore().runTransaction(async (tx) => {
    const version = await load(tx, refs.version(versionId), "plan version");
    requireStatus(version, ["inReview"], "resolve issues on");
    const issue = await load(tx, issueRef, "issue");
    if (issue.status !== "open") {
      throw precondition("That issue is already resolved.");
    }
    if (resolution === "deferredToAmendment" && issue.type !== "gap") {
      throw new HttpsError("invalid-argument",
        "Only a gap can be deferred to an amendment.");
    }
    if (resolution === "deferredToAmendment" &&
      !(Array.isArray(issue.itemIds) && issue.itemIds.length > 0)) {
      throw new HttpsError("invalid-argument",
        "A deferred gap must name the items it affects, so the work in " +
          "that scope can be blocked.");
    }
    const needsSource = resolution === "correctedFromSource" ||
      resolution === "clarifiedFromSource";
    const citations = validateCitations((request.data ?? {}).citations,
      version.documentRevisionIds ?? [], needsSource);
    tx.update(issueRef, {
      status: "resolved",
      resolution,
      resolutionNote: note,
      resolutionCitations: citations,
      resolvedBy: officer.uid,
      resolvedAt: FieldValue.serverTimestamp(),
    });
    planAudit(tx, {organizationId, planId, versionId, actorUid: officer.uid,
      action: "safetyPlan.issueResolved", metadata: {issueId, resolution}});
  });
  return {issueId, status: "resolved", resolution};
});

/**
 * SERVER-INTERNAL (never a callable): records AI findings on a draft —
 * potential issues (each must cite the source) and potential amendment
 * impact areas. AI never creates items, never resolves issues and never
 * determines materiality.
 *
 * @param {object} params the findings.
 * @param {string} params.organizationId the organization.
 * @param {string} params.planId the plan.
 * @param {string} params.versionId the draft version.
 * @param {Array<object>} [params.issues] potential issues.
 * @param {unknown} [params.impactAreas] potential amendment impacts.
 * @return {Promise<string[]>} the ids of the issues raised.
 */
export async function recordAiSafetyPlanFindings(params: {
  organizationId: string;
  planId: string;
  versionId: string;
  issues?: Array<{type: unknown; description: unknown; citations: unknown;
    itemIds?: unknown}>;
  impactAreas?: unknown;
}): Promise<string[]> {
  const refs = planRefs(params.organizationId, params.planId);
  return getFirestore().runTransaction(async (tx) => {
    const version = await load(tx, refs.version(params.versionId),
      "plan version");
    requireStatus(version, ["draft", "inReview"], "record AI findings on");
    const ids: string[] = [];
    for (const finding of params.issues ?? []) {
      if (!isOneOf(ISSUE_TYPES, finding.type)) {
        throw new HttpsError("invalid-argument", "Unknown issue type.");
      }
      // An AI finding must point at the source it is about.
      const citations = validateCitations(finding.citations,
        version.documentRevisionIds ?? [], true);
      const ref = refs.version(params.versionId).collection("issues").doc();
      createIssue(tx, ref, {
        type: finding.type,
        description: requiredString(finding.description, "description", 2000),
        itemIds: itemIdList(finding.itemIds),
        citations,
        origin: "ai",
        raisedBy: null,
        // No person has decided this matters: advisory, never blocking.
        blocking: false,
      });
      ids.push(ref.id);
    }
    if (params.impactAreas !== undefined) {
      if (version.kind !== "amendment") {
        throw precondition("Impact flags apply to amendments only.");
      }
      // Validated through the shared model: advisory flags only.
      const status = amendmentImpactStatus({
        aiFlaggedAreas: params.impactAreas,
        determination: null,
      });
      tx.update(refs.version(params.versionId), {
        "impact.aiFlaggedAreas": status.aiFlaggedAreas,
        "updatedAt": FieldValue.serverTimestamp(),
      });
    }
    planAudit(tx, {organizationId: params.organizationId,
      planId: params.planId, versionId: params.versionId, actorUid: null,
      action: "safetyPlan.aiFindingsRecorded",
      metadata: {issueIds: ids,
        impactFlagged: params.impactAreas !== undefined}});
    return ids;
  });
}

// --------------------------------------------------------------- review

/**
 * Every item of a version, as a tree, inside [tx].
 *
 * @param {Transaction} tx the transaction.
 * @param {Ref} versionRef the version.
 * @return {Promise<TreeItem[]>} the items.
 */
export async function loadTree(
  tx: Transaction,
  versionRef: Ref
): Promise<TreeItem[]> {
  const items = await tx.get(versionRef.collection("items"));
  return items.docs.map((d) => ({
    id: d.id,
    type: d.data().type,
    parentItemId: d.data().parentItemId ?? null,
    status: d.data().status,
  }));
}

/**
 * Reads the summaries the review checks need.
 *
 * @param {Transaction} tx the transaction.
 * @param {Ref} versionRef the version.
 * @return {Promise<object>} the items and issues.
 */
async function loadSummaries(tx: Transaction, versionRef: Ref): Promise<{
  items: ItemSummary[];
  issues: IssueSummary[];
}> {
  const [items, issues] = await Promise.all([
    tx.get(versionRef.collection("items")),
    tx.get(versionRef.collection("issues")),
  ]);
  return {
    items: items.docs.map((d) => ({
      id: d.id,
      type: d.data().type,
      parentItemId: d.data().parentItemId ?? null,
      status: d.data().status,
      verificationStatus: d.data().verificationStatus,
    })),
    issues: issues.docs.map((d) => ({
      id: d.id,
      type: d.data().type,
      status: d.data().status,
      resolution: d.data().resolution ?? null,
      description: typeof d.data().description === "string" ?
        d.data().description : "",
      blocking: d.data().blocking !== false,
    })),
  };
}

/**
 * The Safety Officer signs off the independent review: every active item
 * verified, a single site, an intact hierarchy and no open issue. Draft →
 * reviewed.
 */
export const completeSafetyPlanReview = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const planId = arg(request, "planId");
  const versionId = arg(request, "versionId");
  const note = optionalArg(request, "note", 2000);
  const officer = await requirePlanSafetyOfficer(request, organizationId);
  const refs = planRefs(organizationId, planId);
  const versionRef = refs.version(versionId);

  await requireNotesDecided(versionRef);
  await getFirestore().runTransaction(async (tx) => {
    const version = await load(tx, versionRef, "plan version");
    requireStatus(version, ["inReview"], "complete the review of");
    const {items, issues} = await loadSummaries(tx, versionRef);
    const blockers = reviewBlockers({
      documentCount: (version.documentRevisionIds ?? []).length,
      items,
      issues,
    });
    if (blockers.length > 0) {
      throw precondition("The review cannot be completed yet: " +
        blockers.slice(0, 5).join(" ") +
        (blockers.length > 5 ? ` (+${blockers.length - 5} more)` : ""));
    }
    tx.update(versionRef, {
      status: "reviewed",
      review: {by: officer.uid, byName: officer.name,
        at: FieldValue.serverTimestamp(), note},
      updatedAt: FieldValue.serverTimestamp(),
    });
    planAudit(tx, {organizationId, planId, versionId, actorUid: officer.uid,
      action: "safetyPlan.reviewCompleted", metadata: {}});
  });
  return {versionId, status: "reviewed"};
});

/**
 * Submits a draft for the Safety Officer's verification. Admin only. It
 * then appears in the Safety Officer's review queue; content is locked
 * until the Safety Officer completes the review or returns it.
 */
export const submitSafetyPlanForReview = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const planId = arg(request, "planId");
  const versionId = arg(request, "versionId");
  const admin = await requirePlanAdmin(request, organizationId);
  await moveDraftToReview(organizationId, planId, versionId, admin.uid,
    "safetyPlan.submittedForReview", true);
  return {versionId, status: "inReview"};
});

/**
 * The SAFETY OFFICER starts review of a draft (draft → inReview), so adopted
 * items can be verified. Undecided AI proposals remain outside the
 * transcribed items being reviewed. Once in review the Admin can no longer
 * edit; the Safety Officer can return it.
 */
export const startSafetyPlanReview = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const planId = arg(request, "planId");
  const versionId = arg(request, "versionId");
  const officer = await requirePlanSafetyOfficer(request, organizationId);
  await moveDraftToReview(organizationId, planId, versionId, officer.uid,
    "safetyPlan.reviewStartedBySafetyOfficer", true);
  return {versionId, status: "inReview"};
});

/**
 * Moves a draft version into review (shared by the Admin's submit and the
 * Safety Officer's start), after the readiness checks. The Admin's submit
 * requires all AI proposals to be decided; the Safety Officer can review
 * adopted items while undecided proposals remain outside the item list.
 *
 * @param {string} organizationId the organization.
 * @param {string} planId the plan.
 * @param {string} versionId the version.
 * @param {string} actorUid who moves it.
 * @param {string} action the audit action.
 * @param {boolean} allowUnresolvedAiProposals whether only adopted items
 * can enter the Safety Officer's review.
 */
export async function moveDraftToReview(organizationId: string, planId: string,
  versionId: string, actorUid: string, action: string,
  allowUnresolvedAiProposals = false): Promise<void> {
  const refs = planRefs(organizationId, planId);
  await getFirestore().runTransaction(async (tx) => {
    const version = await load(tx, refs.version(versionId), "plan version");
    requireStatus(version, ["draft"], "submit");
    if ((version.documentRevisionIds ?? []).length === 0) {
      throw precondition("Upload the source documents first.");
    }
    const items = await tx.get(refs.version(versionId).collection("items")
      .where("status", "==", "active").limit(1));
    if (items.empty) throw precondition("Transcribe the plan first.");
    if (!allowUnresolvedAiProposals) {
      // Only undecided ITEM proposals block: an AI finding is an advisory
      // note about the source, never a reason to hold the plan back.
      const undecided = await tx.get(refs.version(versionId)
        .collection("ai_proposals")
        .where("kind", "==", "item")
        .where("status", "in", ["proposed", "deferred"]).limit(1));
      if (!undecided.empty) {
        throw precondition(
          "Adopt or reject every AI item proposal first (deferred ones too).");
      }
    }
    tx.update(refs.version(versionId), {
      status: "inReview",
      submittedForReviewBy: actorUid,
      submittedForReviewAt: FieldValue.serverTimestamp(),
      returnedReason: null,
      updatedAt: FieldValue.serverTimestamp(),
    });
    planAudit(tx, {organizationId, planId, versionId, actorUid,
      action, metadata: {}});
  });
}

/**
 * Returns a version under review to the Admin for changes, with a reason.
 * Safety Officer only. inReview → draft.
 */
export const returnSafetyPlanToAdmin = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const planId = arg(request, "planId");
  const versionId = arg(request, "versionId");
  const reason = arg(request, "reason", 2000);
  const officer = await requirePlanSafetyOfficer(request, organizationId);
  const refs = planRefs(organizationId, planId);
  await getFirestore().runTransaction(async (tx) => {
    const version = await load(tx, refs.version(versionId), "plan version");
    requireStatus(version, ["inReview"], "return");
    tx.update(refs.version(versionId), {
      status: "draft",
      returnedReason: reason,
      returnedBy: officer.uid,
      returnedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    planAudit(tx, {organizationId, planId, versionId, actorUid: officer.uid,
      action: "safetyPlan.returnedToAdmin", metadata: {reason}});
  });
  return {versionId, status: "draft"};
});

/**
 * Reopens a reviewed version for changes, with a reason. Admin only. The
 * Safety Officer's review is cleared and must be completed again.
 */
export const reopenSafetyPlanVersion = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const planId = arg(request, "planId");
  const versionId = arg(request, "versionId");
  const reason = arg(request, "reason", 1000);
  const admin = await requirePlanAdmin(request, organizationId);
  const refs = planRefs(organizationId, planId);
  await getFirestore().runTransaction(async (tx) => {
    const version = await load(tx, refs.version(versionId), "plan version");
    requireStatus(version, ["reviewed"], "reopen");
    tx.update(refs.version(versionId), {
      status: "draft",
      review: null,
      updatedAt: FieldValue.serverTimestamp(),
    });
    planAudit(tx, {organizationId, planId, versionId, actorUid: admin.uid,
      action: "safetyPlan.versionReopened", metadata: {reason}});
  });
  return {versionId, status: "draft"};
});

/**
 * The Safety Officer's independent determination of whether an AMENDMENT
 * materially affects safety requirements, activities, hazards, controls or
 * required learning. AI flags stay advisory. Draft or reviewed.
 */
export const determineSafetyPlanAmendmentImpact = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const planId = arg(request, "planId");
  const versionId = arg(request, "versionId");
  const note = optionalArg(request, "note", 2000);
  const {uid, profile, membership} = await loadCaller(request, organizationId);
  if (profile?.accountStatus !== "active") throw denied();
  try {
    requireAmendmentImpactDeterminer(membership);
  } catch {
    throw denied();
  }
  const refs = planRefs(organizationId, planId);

  const result = await getFirestore().runTransaction(async (tx) => {
    const version = await load(tx, refs.version(versionId), "plan version");
    if (version.kind !== "amendment") {
      throw precondition("Only an amendment has an impact determination.");
    }
    requireStatus(version, ["inReview", "reviewed"], "assess");
    const status = amendmentImpactStatus({
      aiFlaggedAreas: version.impact?.aiFlaggedAreas ?? [],
      determination: {
        materiallyAffectsSafety: (request.data ?? {}).materiallyAffectsSafety,
        affectedAreas: (request.data ?? {}).affectedAreas,
      },
    });
    tx.update(refs.version(versionId), {
      "impact.determination": {
        materiallyAffectsSafety: status.materiallyAffectsSafety,
        affectedAreas: status.affectedAreas,
        note,
        by: uid,
        at: FieldValue.serverTimestamp(),
      },
      "updatedAt": FieldValue.serverTimestamp(),
    });
    planAudit(tx, {organizationId, planId, versionId, actorUid: uid,
      action: "safetyPlan.amendmentImpactDetermined",
      metadata: {materiallyAffectsSafety: status.materiallyAffectsSafety,
        affectedAreas: status.affectedAreas,
        aiFlaggedAreas: status.aiFlaggedAreas}});
    return status;
  });
  return {versionId, materiallyAffectsSafety: result.materiallyAffectsSafety,
    affectedAreas: result.affectedAreas};
});

// ---------------------------------------------------------- publication

/** The project identity the documents give (site item fields). */
interface ProjectIdentity {
  name: string;
  code: string | null;
  client: string | null;
}

/**
 * The project identity recorded on the site item, or null without a name.
 *
 * @param {Record<string, string>} fields the site item's fields.
 * @return {ProjectIdentity | null} the identity.
 */
function projectIdentityOf(fields: Record<string, string>):
  ProjectIdentity | null {
  const name = (fields.projectName ?? "").trim();
  if (!name) return null;
  return {name, code: (fields.projectCode ?? "").trim() || null,
    client: (fields.client ?? "").trim() || null};
}

/** How the Admin settles the project of a plan created from documents. */
type ProjectDecision = {kind: "create"} | {kind: "link"; projectId: string};

/**
 * Validates a project decision (absent: null).
 *
 * @param {unknown} raw the untrusted value.
 * @return {ProjectDecision | null} the decision.
 */
function readProjectDecision(raw: unknown): ProjectDecision | null {
  if (raw === undefined || raw === null) return null;
  const d = raw as Record<string, unknown>;
  if (d.kind === "create") return {kind: "create"};
  if (d.kind === "link" && typeof d.projectId === "string" &&
    /^[A-Za-z0-9_-]{1,128}$/.test(d.projectId)) {
    return {kind: "link", projectId: d.projectId};
  }
  throw new HttpsError("invalid-argument",
    "projectDecision must be {kind: \"create\"} or {kind: \"link\", " +
      "projectId}.");
}

/**
 * Existing projects with the same name (case-insensitive) or code.
 *
 * @param {Transaction | null} tx a transaction, or null to read directly.
 * @param {string} org the organization path.
 * @param {ProjectIdentity} identity the identity.
 * @return {Promise<Array<{id: string, name: string, code: string}>>}
 *     the likely duplicates.
 */
async function findProjectDuplicates(tx: Transaction | null, org: string,
  identity: ProjectIdentity):
  Promise<Array<{id: string; name: string; code: string}>> {
  const query = getFirestore().collection(`${org}/projects`);
  const snap = tx ? await tx.get(query) : await query.get();
  const norm = (v: unknown) => String(v ?? "").trim().toLowerCase();
  return snap.docs
    .filter((d) => norm(d.data().name) === norm(identity.name) ||
      (identity.code !== null && norm(d.data().code) === norm(identity.code)))
    .map((d) => ({id: d.id, name: String(d.data().name ?? ""),
      code: String(d.data().code ?? "")}));
}

/**
 * The project a version would establish (plans created from documents):
 * the documents' identity and any existing project that looks the same.
 * Admin only; reads only.
 */
export const getPlanProjectIdentity = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const planId = arg(request, "planId");
  const versionId = arg(request, "versionId");
  try {
    await requirePlanAdmin(request, organizationId);
  } catch {
    await requirePlanPublisher(request, organizationId);
    const candidate = await planRefs(organizationId, planId).version(versionId)
      .get();
    if (candidate.data()?.status !== "reviewed") throw denied();
  }
  const refs = planRefs(organizationId, planId);
  const plan = (await refs.plan.get()).data();
  if (!plan) throw new HttpsError("not-found", "That plan does not exist.");
  if (plan.projectId) {
    return {needsDecision: false, projectId: plan.projectId,
      identity: null, duplicates: []};
  }
  const sites = await refs.version(versionId).collection("items")
    .where("type", "==", "site").where("status", "==", "active").get();
  const identity = sites.size === 1 ?
    projectIdentityOf(sites.docs[0].data().fields ?? {}) : null;
  const duplicates = identity ? await findProjectDuplicates(null,
    `organizations/${organizationId}`, identity) : [];
  return {needsDecision: true, projectId: null, identity, duplicates};
});

/**
 * Publishes a reviewed version as the site's ONE active baseline. Site
 * Manager only. In one transaction: checks amendment activation requirements,
 * marks the previous baseline superseded, and derives the site record from
 * the transcribed site item (creating it on the first baseline).
 */
export const publishSafetyPlanVersion = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const planId = arg(request, "planId");
  const versionId = arg(request, "versionId");
  const publisher = await requirePlanPublisher(request, organizationId);
  const projectDecision = readProjectDecision(
    (request.data ?? {}).projectDecision);
  const refs = planRefs(organizationId, planId);
  const db = getFirestore();
  const org = `organizations/${organizationId}`;

  const result = await db.runTransaction(async (tx) => {
    const plan = await load(tx, refs.plan, "Safety Plan");
    const versionRef = refs.version(versionId);
    const version = await load(tx, versionRef, "plan version");
    requireStatus(version, ["reviewed"], "publish");

    if (version.kind === "amendment") {
      const impact = amendmentImpactStatus({
        aiFlaggedAreas: version.impact?.aiFlaggedAreas ?? [],
        determination: version.impact?.determination ?? null,
      });
      const activation = amendmentActivation({
        impact,
      });
      if (!activation.canActivate) throw precondition(activation.reason ?? "");
      if (plan.currentVersionId !== version.previousVersionId) {
        throw precondition("The baseline changed since this amendment " +
          "started.");
      }
    }

    const [siteItems, emergencyItems, deferredGaps, tree] = await Promise.all([
      tx.get(versionRef.collection("items")
        .where("type", "==", "site").where("status", "==", "active")),
      tx.get(versionRef.collection("items")
        .where("type", "==", "emergencyInfo").where("status", "==", "active")),
      tx.get(versionRef.collection("issues")
        .where("resolution", "==", "deferredToAmendment")),
      loadTree(tx, versionRef),
    ]);
    if (siteItems.size !== 1) {
      throw precondition("Exactly one site must be transcribed.");
    }
    const siteFields = siteItems.docs[0].data().fields as
      Record<string, string>;
    // The project: the plan's own, or — first publication of a plan
    // created from its documents — established from the documents'
    // project identity, as the Admin explicitly confirmed it.
    let projectId: string = plan.projectId ?? "";
    let newProject: Record<string, unknown> | null = null;
    let projectRef: Ref | null = null;
    if (!plan.projectId) {
      const identity = projectIdentityOf(siteFields);
      if (!identity) {
        throw precondition("The documents' project name is not recorded: " +
          "add it to the site item (from the Safety Plan) before " +
          "publishing.");
      }
      if (!projectDecision) {
        throw precondition("Confirm the project first: create it from " +
          "the documents, or link this plan to an existing project.");
      }
      if (projectDecision.kind === "link") {
        const linked = await load(tx,
          db.doc(`${org}/projects/${projectDecision.projectId}`), "project");
        if (linked.organizationId !== organizationId) throw denied();
        projectId = projectDecision.projectId;
      } else {
        const duplicates = await findProjectDuplicates(tx, org, identity);
        if (duplicates.length > 0) {
          throw new HttpsError("already-exists",
            "A project with this name or code already exists: link to it " +
              "instead of creating a duplicate.");
        }
        projectRef = db.collection(`${org}/projects`).doc();
        projectId = projectRef.id;
        newProject = {
          organizationId,
          name: identity.name,
          code: identity.code ?? "",
          ...(identity.client ? {client: identity.client} : {}),
          status: "active",
          derivedFrom: {planId, versionId,
            siteItemId: siteItems.docs[0].id},
        };
      }
    }
    const previous = plan.currentVersionId ?
      await load(tx, refs.version(plan.currentVersionId), "baseline") :
      null;

    let siteRef: Ref;
    let existingSite: Data | undefined;
    if (plan.siteId) {
      siteRef = db.doc(`${org}/sites/${plan.siteId}`);
      existingSite = (await tx.get(siteRef)).data();
    } else {
      siteRef = db.collection(`${org}/sites`).doc();
    }
    const siteExists = existingSite !== undefined;

    const outstandingGaps = deferredGaps.docs.map((d) => ({
      issueId: d.id,
      description: d.data().description,
      itemIds: d.data().itemIds ?? [],
    }));
    const blockedActivityItemIds = blockedActivityIds(tree,
      outstandingGaps.flatMap((g) => g.itemIds as string[]));
    const emergency = emergencyItems.size === 1 ?
      {
        ...deriveSiteEmergency(
          emergencyItems.docs[0].data().fields as Record<string, string>),
        derivedFrom: {planId, versionId,
          itemId: emergencyItems.docs[0].id},
      } :
      null;
    const now = FieldValue.serverTimestamp();
    // R3: the schedule switch-over this publication requires.
    const scheduleRebase = {status: "pending", targetVersionId: versionId,
      requestedAt: now, attempts: 0};
    const activeBaseline = {
      planId,
      versionId,
      versionNumber: version.versionNumber,
      outstandingGapCount: outstandingGaps.length,
      blockedActivityItemIds,
      publishedAt: now,
    };

    // ---- writes
    if (previous) {
      tx.update(refs.version(plan.currentVersionId), {
        status: "superseded",
        supersededAt: now,
        supersededByVersionId: versionId,
        updatedAt: now,
      });
    }
    tx.update(versionRef, {
      status: "published",
      publishedBy: publisher.uid,
      publishedAt: now,
      siteId: siteRef.id,
      outstandingGaps,
      blockedActivityItemIds,
      // The site's emergency information before this publication replaced
      // it with the derived one — kept, never discarded.
      previousSiteEmergency: existingSite?.emergency ?? null,
      updatedAt: now,
    });
    if (projectRef && newProject) {
      tx.create(projectRef, {...newProject, createdAt: now,
        createdBy: publisher.uid, updatedAt: now, updatedBy: publisher.uid});
      planAudit(tx, {organizationId, planId, versionId, actorUid: publisher.uid,
        action: "safetyPlan.projectEstablished",
        metadata: {projectId, name: newProject.name}});
    } else if (!plan.projectId) {
      planAudit(tx, {organizationId, planId, versionId, actorUid: publisher.uid,
        action: "safetyPlan.projectLinked", metadata: {projectId}});
    }
    tx.update(refs.plan, {
      projectId,
      siteId: siteRef.id,
      currentVersionId: versionId,
      currentVersionNumber: version.versionNumber,
      openVersionId: null,
      updatedAt: now,
    });
    const derived = {
      name: siteFields.name,
      ...(siteFields.code !== undefined ? {code: siteFields.code} : {}),
      ...(siteFields.location !== undefined ?
        {location: siteFields.location} :
        {}),
      ...(siteFields.description !== undefined ?
        {description: siteFields.description} :
        {}),
    };
    if (siteExists) {
      tx.update(siteRef, {...derived, emergency, activeBaseline,
        scheduleRebase, updatedAt: now, updatedBy: publisher.uid});
    } else {
      tx.create(siteRef, {
        organizationId,
        projectId,
        code: "",
        location: null,
        description: null,
        ...derived,
        emergency,
        status: "active",
        activeBaseline,
        scheduleRebase,
        createdAt: now,
        createdBy: publisher.uid,
        updatedAt: now,
        updatedBy: publisher.uid,
      });
    }
    planAudit(tx, {organizationId, planId, versionId, actorUid: publisher.uid,
      action: "safetyPlan.published",
      metadata: {siteId: siteRef.id, siteCreated: !siteExists,
        supersededVersionId: plan.currentVersionId ?? null,
        outstandingGapCount: outstandingGaps.length,
        blockedActivityCount: blockedActivityItemIds.length,
        emergencyDerived: emergency !== null}});
    return {siteId: siteRef.id};
  });
  // R3: rebase the site's current and future weeks onto the new baseline
  // (past weeks are never touched). TRACKED on the site as
  // `scheduleRebase` (set to `pending` in the publication transaction) and
  // audited; a failure never undoes the publication, leaves the affected
  // weeks locked, and a Site Manager can retry it (`retryScheduleRebase`).
  try {
    await runTrackedScheduleRebase({organizationId, siteId: result.siteId,
      actorUid: null});
  } catch (error) {
    logger.error("schedule rebase failed", {organizationId, planId,
      versionId, error: String(error)});
  }
  return {planId, versionId, status: "published", siteId: result.siteId};
});

// ---------------------------------------------------------- read models

/**
 * Counts and readiness of one version, computed on the server so the app
 * never re-implements the rules.
 *
 * @param {string} organizationId the organization.
 * @param {string} planId the plan.
 * @param {string} versionId the version.
 * @return {Promise<object>} the summary.
 */
async function versionSummary(
  organizationId: string,
  planId: string,
  versionId: string
): Promise<Record<string, unknown>> {
  const refs = planRefs(organizationId, planId);
  const versionRef = refs.version(versionId);
  const [plan, version, items, issues] = await Promise.all([
    refs.plan.get(),
    versionRef.get(),
    versionRef.collection("items").get(),
    versionRef.collection("issues").get(),
  ]);
  const v = version.data();
  if (!v) {
    throw new HttpsError("not-found", "That plan version does not exist.");
  }
  const active = items.docs.map((d) => d.data()).filter((i) =>
    i.status === "active");
  const count = (status: string) =>
    active.filter((i) => i.verificationStatus === status).length;
  const openIssues = issues.docs.filter((d) => d.data().status === "open" &&
    d.data().blocking !== false);
  const advisoryIssues = issues.docs.filter((d) =>
    d.data().status === "open" && d.data().blocking === false);
  const notes = await openAdvisoryNotes(versionRef);
  const summaries = await getFirestore().runTransaction(async (tx) =>
    loadSummaries(tx, versionRef));
  const reviewReadiness = reviewBlockers({
    documentCount: (v.documentRevisionIds ?? []).length,
    items: summaries.items,
    issues: summaries.issues,
  });
  if (notes.length > 0) {
    reviewReadiness.push(`Open advisory notes: ${notes.length} for the ` +
      "Safety Officer to decide.");
  }

  const publishBlockers: string[] = [];
  if (v.status !== "reviewed") {
    publishBlockers.push("The Safety Officer has not completed the review.");
  }
  if (v.kind === "amendment") {
    const activation = amendmentActivation({
      impact: amendmentImpactStatus({
        aiFlaggedAreas: v.impact?.aiFlaggedAreas ?? [],
        determination: v.impact?.determination ?? null,
      }),
    });
    if (!activation.canActivate && activation.reason) {
      publishBlockers.push(activation.reason);
    }
  }
  return {
    planId,
    planTitle: plan.data()?.title ?? null,
    versionId,
    versionNumber: v.versionNumber,
    kind: v.kind,
    status: v.status,
    items: {
      active: active.length,
      unverified: count("unverified"),
      disputed: count("disputed"),
      verified: count("verified"),
      citationOutdated: active.filter((i) => i.citationOutdated).length,
    },
    openIssues: openIssues.length,
    advisoryIssues: advisoryIssues.length,
    advisoryNotes: notes.length,
    // A taste of them for the Safety Officer's dashboard.
    advisoryNoteTexts: notes.slice(0, 3).map((n) => n.slice(0, 200)),
    documents: (v.documentRevisionIds ?? []).length,
    awaitingImpactDetermination:
      v.kind === "amendment" && !v.impact?.determination,
    approvalEvidenceRecorded: Boolean(v.approvalEvidence),
    reviewBlockers: reviewReadiness,
    publishBlockers,
    returnedReason: v.returnedReason ?? null,
  };
}

/**
 * The summary of one version for an Admin, Safety Officer or the Site
 * Manager of a reviewed version awaiting publication.
 */
export const getSafetyPlanVersionSummary = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const planId = arg(request, "planId");
  const versionId = arg(request, "versionId");
  try {
    await requireAdminOrSafetyOfficer(request, organizationId);
  } catch {
    await requirePlanPublisher(request, organizationId);
    if ((await planRefs(organizationId, planId).version(versionId).get())
      .data()?.status !== "reviewed") throw denied();
  }
  return versionSummary(organizationId, planId, versionId);
});

/**
 * The Safety Officer's REVIEW QUEUE: every plan version awaiting their
 * verification (`inReview`), and drafts with adopted items the Admin has
 * not sent on (some may still need their place chosen) unless the officer
 * returned them — plus, for an Admin, every draft and reviewed versions
 * awaiting publication.
 */
export const getSafetyPlanReviewQueue = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const caller = await requireAdminOrSafetyOfficer(request, organizationId);
  const plans = await getFirestore()
    .collection(`organizations/${organizationId}/safety_plans`)
    .where("openVersionId", "!=", null)
    .get();
  const officer = caller.role === "safetyOfficer";
  const entries = [];
  for (const plan of plans.docs) {
    const summary = await versionSummary(organizationId, plan.id,
      plan.data().openVersionId);
    const wanted = officer ? summary.status === "inReview" ||
      (summary.status === "draft" && !summary.returnedReason &&
        ((summary.items as Data)?.active ?? 0) > 0) :
      ["draft", "inReview", "reviewed"].includes(summary.status as string);
    if (wanted) entries.push(summary);
  }
  return {entries};
});

/** Site Manager's publication inbox: reviewed versions remain visible even
 * if the handover notification was delayed or missed. Authorization is the
 * same active Site Manager gate used by publication itself. */
export const getSafetyPlanPublicationQueue = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  await requirePlanPublisher(request, organizationId);
  const plans = await getFirestore()
    .collection(`organizations/${organizationId}/safety_plans`)
    .where("openVersionId", "!=", null)
    .get();
  const entries = [];
  for (const plan of plans.docs) {
    const versionId = plan.data().openVersionId;
    if (typeof versionId !== "string") continue;
    const summary = await versionSummary(organizationId, plan.id, versionId);
    if (summary.status === "reviewed") {
      entries.push(summary);
      // Reconcile a missed status-trigger notification while the manager is
      // viewing the publication inbox. The deterministic notification id
      // makes this safe to repeat.
      try {
        await notifyManagersPackageReady({organizationId, planId: plan.id,
          versionId});
      } catch (error) {
        logger.error("Could not reconcile publication handover notice", {
          organizationId, planId: plan.id, versionId, error,
        });
      }
    }
  }
  return {entries};
});
