/**
 * P6 — AI extraction of a Safety Plan version into REVIEWABLE PROPOSALS.
 *
 * Records (server-only; no client rule exists for them, so the plan
 * subtree's default denial applies):
 *   organizations/{org}/safety_plans/{planId}/versions/{versionId}/
 *     ai_extraction_runs/{runId}   — one per request (idempotent)
 *     ai_proposals/{proposalId}    — one per proposed item or finding
 *
 * WHO: running an extraction is Admin only (content governance), on a
 * DRAFT version. TRIAGE (read/adopt/reject/defer) is the Admin OR the
 * organization's Safety Officer (`requireProposalTriager`): the officer
 * is the knowledgeable role that sorts the exceptions extraction
 * leaves, so the Admin who only uploaded the documents need not judge
 * safety content. The decider is recorded on every proposal.
 *
 * WHAT AI NEVER DOES: create items on its own, verify, approve, publish,
 * resolve an issue, fill a gap or decide materiality. A proposal becomes
 * content only when a person ADOPTS it — through the single
 * item-creation path (`addPlanItemInTx`) as an ordinary UNVERIFIED item
 * authored by the decider, with provenance `origin.kind = "aiProposal"`.
 * Adopting a finding raises an ordinary review issue (origin "ai",
 * raised by the decider). Either triager may also REJECT a proposal
 * (optional reason) or DEFER it (a reason
 * is required; it stays undecided and can later be adopted or rejected). A
 * version cannot be submitted for review while any ITEM proposal is
 * undecided — proposed or deferred. Findings are advisory (extraction
 * uncertainty, source inconsistency, source-stated incompleteness) and
 * never block adoption or submission; the Safety Officer records a decision
 * on each (`decideSafetyPlanAdvisoryNote`) before verifying everything.
 *
 * TRANSMISSION: only through `ai_extraction_provider.ts`, behind its gate
 * (G6/G7 not cleared ⇒ nothing is sent).
 */

import {createHash} from "crypto";
import {FieldValue, Timestamp, getFirestore} from "firebase-admin/firestore";
import {getStorage} from "firebase-admin/storage";
import {logger} from "firebase-functions";
import {CallableRequest, HttpsError, onCall} from "firebase-functions/v2/https";
import {
  AI_PERMITTED_DOCUMENT_ROLES,
  AI_SUPPORTED_TYPES,
  ExtractionDocument,
  assertTransmittable,
  MAX_INLINE_BYTES,
  PROMPT_VERSION,
  PROVIDER_ERROR_CODES,
  ProviderError,
  currentProvider,
  extractionGate,
} from "./ai_extraction_provider";
import {extractInParts} from "./ai_extraction_parts";
import {
  EXTRACTED_TYPES,
  ExtractedType,
  SentDocument,
} from "./ai_extraction_model";
import {
  AI_EXTRACTION_FUNCTION_REGION_PARAM,
  aiExtractionDeployEnabled,
  aiExtractionParams,
  functionRegionProblem,
  runtimeConfigProblem,
} from "./ai_runtime_config";
import {hasRoleCapability, requireContentGovernanceAdmin} from "./permissions";
import {
  addPlanItemInTx,
  createIssue,
  load,
  moveDraftToReview,
  planAudit,
  planRefs,
  requirePlanSafetyOfficer,
  requireStatus,
} from "./safety_plan_callable";
import {
  PARENT_TYPES,
  PlanItemType,
  requiredString,
  validateCitations,
  validateItemFields,
} from "./safety_plan_model";

type Data = FirebaseFirestore.DocumentData;

/** A run still "running" after this long is treated as abandoned. */
export const RUN_STALE_MS = 15 * 60 * 1000;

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
 * A required string argument.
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
 * An optional string argument (absent or blank ⇒ null).
 *
 * @param {CallableRequest} request the request.
 * @param {string} field the argument.
 * @param {number} max the longest accepted value.
 * @return {string | null} the value.
 */
function optionalArg(
  request: CallableRequest, field: string, max: number
): string | null {
  const v = (request.data ?? {})[field];
  if (v === undefined || v === null || (typeof v === "string" && !v.trim())) {
    return null;
  }
  return requiredString(v, field, max);
}

/**
 * Authorises an active Admin.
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
 * Who decides a proposal, and while the version is in which states: the
 * Admin in draft; the Safety Officer also during their own review, so an
 * item that still needs its place never sends the plan back.
 */
interface Triager {
  uid: string;
  statuses: readonly string[];
}

/**
 * Authorises whoever may TRIAGE proposals (read them, adopt, reject or
 * defer): an active Admin, or the organization's Safety Officer — the
 * knowledgeable role that sorts the few exceptions the extraction
 * leaves, so the Admin who only uploaded the documents is not asked to
 * judge safety content. Running an extraction stays Admin only (it
 * sends documents to Gemini and spends the run budget). The decider's
 * uid is recorded on every proposal either way.
 *
 * @param {CallableRequest} request the request.
 * @param {string} organizationId the organization.
 * @return {Promise<Triager>} the caller and when they may decide.
 */
async function requireProposalTriager(
  request: CallableRequest, organizationId: string): Promise<Triager> {
  const uid = request.auth?.uid;
  if (!uid) throw denied();
  const db = getFirestore();
  const [profile, membership] = await Promise.all([
    db.doc(`users/${uid}`).get(),
    db.doc(`users/${uid}/memberships/${organizationId}`).get(),
  ]);
  try {
    requireContentGovernanceAdmin(profile.data());
    return {uid, statuses: ["draft"]};
  } catch {
    // Not an Admin: fall through to the Safety Officer check.
  }
  if (profile.data()?.accountStatus === "active" &&
    hasRoleCapability(membership.data(), "verification.siteSafety")) {
    return {uid, statuses: ["draft", "inReview"]};
  }
  throw denied();
}

/**
 * The version's extraction collections.
 *
 * @param {string} org the organization.
 * @param {string} planId the plan.
 * @param {string} versionId the version.
 * @return {object} the references.
 */
function aiRefs(org: string, planId: string, versionId: string) {
  const version = planRefs(org, planId).version(versionId);
  return {
    version,
    runs: version.collection("ai_extraction_runs"),
    proposals: version.collection("ai_proposals"),
  };
}

/** A source document revision of a version. */
interface Revision {
  documentId: string;
  documentRevisionId: string;
  title: string;
  role: string;
  fileName: string;
  contentType: string;
  sizeBytes: number;
  sha256: string;
  storagePath: string;
}

/**
 * The current document revisions of a version.
 *
 * @param {string} org the organization.
 * @param {string} planId the plan.
 * @param {string[]} revisionIds the version's revision ids.
 * @return {Promise<Revision[]>} the revisions, in the version's order.
 */
async function versionRevisions(
  org: string, planId: string, revisionIds: string[]
): Promise<Revision[]> {
  const planRef = planRefs(org, planId).plan;
  const documents = await planRef.collection("documents").get();
  const found = new Map<string, Revision>();
  for (const d of documents.docs) {
    const revisions = await d.ref.collection("revisions").get();
    for (const r of revisions.docs) {
      if (!revisionIds.includes(r.id)) continue;
      const v = r.data();
      found.set(r.id, {
        documentId: d.id, documentRevisionId: r.id,
        title: String(d.data().title ?? v.fileName ?? "Document"),
        role: String(d.data().role ?? "other"),
        fileName: String(v.fileName ?? ""), contentType: String(v.contentType),
        sizeBytes: Number(v.sizeBytes ?? 0), sha256: String(v.sha256),
        storagePath: String(v.storagePath),
      });
    }
  }
  return revisionIds.map((id) => found.get(id))
    .filter((r): r is Revision => r !== undefined);
}

/**
 * Whether extraction may run here, and the version's runs and proposals.
 * Admin or the organization's Safety Officer (triage read access).
 */
export const getSafetyPlanAiExtraction = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const planId = arg(request, "planId");
  const versionId = arg(request, "versionId");
  await requireProposalTriager(request, organizationId);
  const refs = aiRefs(organizationId, planId, versionId);
  const [version, runs, proposals] = await Promise.all([
    refs.version.get(), refs.runs.get(), refs.proposals.get(),
  ]);
  if (!version.exists) {
    throw new HttpsError("not-found", "That plan version does not exist.");
  }
  const millis = (v: unknown) => (v as Timestamp | null)?.toMillis() ?? 0;
  const runList = runs.docs.map((d) => ({id: d.id, ...d.data()}))
    .sort((a, b) => millis((b as Data).startedAt) -
      millis((a as Data).startedAt));
  const completed = new Set(runList
    .filter((r) => (r as Data).status === "completed").map((r) => r.id));
  const gate = extractionGate();
  return {
    gate: {enabled: gate.enabled, reason: gate.reason,
      message: gate.message},
    // P15: the region runSafetyPlanAiExtraction is pinned to, so the app
    // calls it there; null when not (validly) configured — never a
    // default region.
    runRegion: functionRegionProblem(
      process.env[AI_EXTRACTION_FUNCTION_REGION_PARAM]) === null ?
      process.env[AI_EXTRACTION_FUNCTION_REGION_PARAM] : null,
    versionStatus: version.data()?.status ?? null,
    runs: runList.map((r) => {
      const d = r as Data;
      return {
        runId: r.id, status: d.status, model: d.model ?? null,
        promptVersion: d.promptVersion ?? null,
        startedAtMs: millis(d.startedAt) || null,
        completedAtMs: millis(d.completedAt) || null,
        documents: d.documents ?? [], skippedDocuments:
          d.skippedDocuments ?? [], counts: d.counts ?? null,
        dropped: d.dropped ?? [], truncated: d.truncated === true,
        warnings: d.warnings ?? [],
        errorCode: d.errorCode ?? null, errorMessage: d.errorMessage ?? null,
      };
    }),
    proposals: proposals.docs
      .filter((d) => completed.has(d.data().runId))
      .map((d) => {
        const p = d.data();
        return {
          proposalId: d.id, runId: p.runId, order: p.order, kind: p.kind,
          type: p.type ?? null, issueType: p.issueType ?? null,
          category: p.category ?? null,
          fields: p.fields ?? null, description: p.description ?? null,
          sourceText: p.sourceText ?? null, citation: p.citation,
          flags: p.flags ?? [], parentProposalId: p.parentProposalId ?? null,
          relatedProposalIds: p.relatedProposalIds ?? [],
          status: p.status, adoptedItemId: p.adoptedItemId ?? null,
          adoptedIssueId: p.adoptedIssueId ?? null,
          rejectReason: p.rejectReason ?? null,
          deferReason: p.deferReason ?? null,
          decision: p.decision ?? null,
          decidedByName: p.decidedByName ?? null,
          decidedBy: p.decidedBy ?? null,
          editedBeforeAdoption: p.editedBeforeAdoption === true,
        };
      })
      .sort((a, b) => (a.runId === b.runId ? a.order - b.order :
        a.runId < b.runId ? -1 : 1)),
  };
});

/**
 * Runs allowed per organization per UTC day (`AI_EXTRACTION_DAILY_RUN_LIMIT`,
 * default 25; a hard application limit — a billing budget only alerts).
 *
 * @return {number} the limit.
 */
export function dailyRunLimit(): number {
  const n = Number(process.env.AI_EXTRACTION_DAILY_RUN_LIMIT ?? "25");
  return Number.isInteger(n) && n > 0 && n <= 1000 ? n : 25;
}

/**
 * Runs AI extraction on a DRAFT version's source documents. Admin only.
 * Requires a client `requestId` (8–64 of [A-Za-z0-9_-]); repeating it
 * returns the same run. Refused while another run is in progress, and
 * whenever the transmission gate is closed (before anything is read).
 *
 * @param {CallableRequest} request the call.
 * @return {Promise<object>} the run's outcome.
 */
async function runExtraction(request: CallableRequest) {
  const organizationId = arg(request, "organizationId");
  const planId = arg(request, "planId");
  const versionId = arg(request, "versionId");
  const requestId = (request.data ?? {}).requestId;
  if (typeof requestId !== "string" ||
    !/^[A-Za-z0-9_-]{8,64}$/.test(requestId)) {
    throw new HttpsError("invalid-argument",
      "requestId must be 8-64 letters, digits, '-' or '_'.");
  }
  const uid = await requireAdmin(request);

  // P15: refuse unless deployed with its dedicated identity and pinned
  // region — checked even with a test provider, before anything is read.
  const configProblem = runtimeConfigProblem();
  if (configProblem) {
    throw new HttpsError("failed-precondition", configProblem);
  }

  const gate = extractionGate();
  if (!gate.enabled) {
    throw new HttpsError("failed-precondition",
      gate.message ?? "AI extraction is switched off.");
  }

  const db = getFirestore();
  const refs = aiRefs(organizationId, planId, versionId);
  const runId = createHash("sha256")
    .update(`${organizationId}|${planId}|${versionId}|${requestId}`)
    .digest("hex").slice(0, 40);
  const runRef = refs.runs.doc(runId);

  // Cost control: at most [dailyRunLimit] runs per organization per UTC
  // day, counted in a server-only document (no client rule matches it).
  const day = new Date().toISOString().slice(0, 10);
  const usageRef = db.doc(
    `organizations/${organizationId}/ai_extraction_usage/${day}`);
  const limit = dailyRunLimit();

  const started = await db.runTransaction(async (tx) => {
    const existing = await tx.get(runRef);
    if (existing.exists) return {existing: existing.data() as Data};
    const usage = (await tx.get(usageRef)).data();
    if ((usage?.runs ?? 0) >= limit) {
      throw new HttpsError("resource-exhausted",
        `The daily limit of ${limit} AI extractions has been reached. ` +
          "Try again tomorrow, or ask for the limit to be raised.");
    }
    const version = await load(tx, refs.version, "plan version");
    requireStatus(version, ["draft"], "run AI extraction on");
    const running = await tx.get(
      refs.runs.where("status", "==", "running"));
    const now = Date.now();
    for (const r of running.docs) {
      const at = (r.data().startedAt as Timestamp | null)?.toMillis() ?? 0;
      if (now - at < RUN_STALE_MS) {
        throw new HttpsError("failed-precondition",
          "An extraction is already running for this version.");
      }
      tx.update(r.ref, {status: "failed", errorCode: "abandoned",
        errorMessage: "The run stopped before it finished.",
        completedAt: FieldValue.serverTimestamp()});
    }
    tx.create(runRef, {
      status: "running", requestedBy: uid, requestId,
      startedAt: FieldValue.serverTimestamp(), completedAt: null,
      provider: "gemini", model: null, promptVersion: PROMPT_VERSION,
      // Where it is processed and which approval allowed that region
      // (null for the local test provider).
      region: process.env.GEMINI_LOCATION ?? null,
      regionApprovalRef: process.env.GEMINI_REGION_APPROVAL_REF ?? null,
      documents: [], skippedDocuments: [], counts: null, dropped: [],
      truncated: false, errorCode: null, errorMessage: null,
      responseSha256: null, usage: null,
    });
    tx.set(usageRef, {day, runs: FieldValue.increment(1),
      updatedAt: FieldValue.serverTimestamp()}, {merge: true});
    planAudit(tx, {organizationId, planId, versionId, actorUid: uid,
      action: "safetyPlan.aiExtractionStarted", metadata: {runId}});
    return {existing: null, revisionIds:
      (version.documentRevisionIds ?? []) as string[]};
  });
  if (started.existing) {
    return {runId, status: started.existing.status, alreadyRequested: true};
  }

  const startedMs = Date.now();
  // One structured line per run for monitoring (log-based metrics): never
  // any document content, prompt or answer.
  const metric = (outcome: string, extra: Record<string, unknown> = {}) =>
    logger.info("aiExtraction.run", {metric: "aiExtraction", outcome,
      organizationId, runId, model: process.env.GEMINI_MODEL ?? null,
      region: process.env.GEMINI_LOCATION ?? null,
      latencyMs: Date.now() - startedMs, ...extra});
  const fail = async (code: string, message: string) => {
    await runRef.update({status: "failed", errorCode: code,
      errorMessage: message, latencyMs: Date.now() - startedMs,
      completedAt: FieldValue.serverTimestamp()});
    metric("failed", {errorCode: code});
    return {runId, status: "failed", errorCode: code, errorMessage: message};
  };

  try {
    // Choose the documents: supported types, intact, within the budget.
    const revisions = await versionRevisions(organizationId, planId,
      started.revisionIds ?? []);
    const sent: Array<Revision & {bytes: Buffer}> = [];
    const skipped: Array<Record<string, unknown>> = [];
    let budget = MAX_INLINE_BYTES;
    const bucket = getStorage().bucket();
    for (const r of revisions) {
      const base = {documentId: r.documentId,
        documentRevisionId: r.documentRevisionId, title: r.title};
      // Gantt files are read only by the dedicated schedule extraction
      // path; never send programme tables through the safety-content schema.
      if (r.role === "gantt") {
        skipped.push({...base, reason: "dedicatedGanttExtraction",
          note: "Run Gantt schedule extraction from the Work Schedule " +
            "review queue."});
        continue;
      }
      // Scope first: a document of a role that may not be sent is never
      // even read from Storage (approval evidence, drawings, other and
      // unknown roles).
      if (!AI_PERMITTED_DOCUMENT_ROLES.has(r.role)) {
        skipped.push({...base, reason: "roleNotPermitted",
          note: `Documents of role "${r.role}" are never sent to Gemini.`});
        continue;
      }
      if (!AI_SUPPORTED_TYPES.has(r.contentType)) {
        skipped.push({...base, reason: "unsupportedType",
          note: `${r.contentType} cannot be read by Gemini; transcribe ` +
            "it manually."});
        continue;
      }
      if (r.sizeBytes > budget) {
        skipped.push({...base, reason: "tooLarge",
          note: "Too large for one extraction run; transcribe it " +
            "manually or run it separately."});
        continue;
      }
      const [bytes] = await bucket.file(r.storagePath).download();
      if (createHash("sha256").update(bytes).digest("hex") !== r.sha256) {
        skipped.push({...base, reason: "integrityCheckFailed",
          note: "The stored file does not match its recorded SHA-256."});
        continue;
      }
      budget -= bytes.length;
      sent.push({...r, bytes});
    }
    const docsMeta = sent.map((r, i) => ({index: i + 1,
      documentId: r.documentId, documentRevisionId: r.documentRevisionId,
      title: r.title, role: r.role, contentType: r.contentType,
      sha256: r.sha256}));
    // The Safety Plan and its AHA are processed together: say so when one
    // of them is missing (the run still proposes what the others state).
    const warnings: string[] = [];
    if (!sent.some((r) => r.role === "aha")) warnings.push("noAhaDocument");
    if (!sent.some((r) => r.role === "safetyPlan")) {
      warnings.push("noSafetyPlanDocument");
    }
    await runRef.update({documents: docsMeta, skippedDocuments: skipped,
      warnings});
    if (sent.length === 0) {
      return await fail("noSupportedDocuments",
        "No document of this version can be sent for extraction.");
    }

    const provider = currentProvider();
    const documents: ExtractionDocument[] = sent.map((r, i) => ({
      index: i + 1, title: r.title, role: r.role, fileName: r.fileName,
      contentType: r.contentType, bytes: r.bytes}));
    const sentDocs: SentDocument[] = docsMeta.map((d) => ({index: d.index,
      documentId: d.documentId, documentRevisionId: d.documentRevisionId,
      title: d.title}));
    // Checked again immediately before transmission.
    try {
      assertTransmittable(documents);
    } catch (e) {
      const code = e instanceof ProviderError ? e.code : "unavailable";
      return await fail(code, PROVIDER_ERROR_CODES[code] ??
        PROVIDER_ERROR_CODES.unavailable);
    }
    // One call per document, concurrently, plus the cross-check.
    const outcome = await extractInParts(provider, documents, sentDocs);
    if (outcome.failure) {
      await runRef.update({parts: outcome.parts});
      return await fail(outcome.failure.code, outcome.failure.message);
    }
    const normalized = outcome.normalized;
    const result = {model: outcome.model ?? process.env.GEMINI_MODEL ??
      "unknown", usage: outcome.usage};
    if (outcome.warnings.length > 0) {
      warnings.push(...outcome.warnings);
      await runRef.update({warnings, parts: outcome.parts});
    } else {
      await runRef.update({parts: outcome.parts});
    }

    // Write the proposals (several batches), then complete the run: a
    // run's proposals are shown and adoptable only once it completed.
    const idOf = (i: number, kind: "i" | "f") =>
      `${runId.slice(0, 20)}-${kind}${String(i).padStart(4, "0")}`;
    const idByRef = new Map(normalized.items.map((p, i) =>
      [p.ref, idOf(i, "i")]));
    const writes: Array<[string, Record<string, unknown>]> = [];
    normalized.items.forEach((p, i) => writes.push([idOf(i, "i"), {
      runId, order: i, kind: "item", type: p.type, ref: p.ref,
      parentProposalId: p.parentRef ? idByRef.get(p.parentRef) ?? null :
        null,
      fields: p.fields, sourceText: p.sourceText, citation: p.citation,
      flags: p.flags, status: "proposed", model: result.model,
      promptVersion: PROMPT_VERSION, createdAt: FieldValue.serverTimestamp(),
    }]));
    normalized.findings.forEach((f, i) => writes.push([idOf(i, "f"), {
      runId, order: 100000 + i, kind: "finding", category: f.category,
      issueType: f.issueType,
      description: f.description, citation: f.citation,
      relatedProposalIds: f.relatedRefs.map((r) => idByRef.get(r))
        .filter((x): x is string => typeof x === "string"),
      flags: [], status: "proposed", model: result.model,
      promptVersion: PROMPT_VERSION, createdAt: FieldValue.serverTimestamp(),
    }]));
    for (let i = 0; i < writes.length; i += 400) {
      const batch = db.batch();
      for (const [id, data] of writes.slice(i, i + 400)) {
        batch.set(refs.proposals.doc(id), data);
      }
      await batch.commit();
    }
    const counts = {items: normalized.items.length,
      findings: normalized.findings.length,
      dropped: normalized.dropped.length,
      // Genuine flags only: the informational AI-classification
      // confirmations on nearly every control are not extraction errors.
      flagged: normalized.items.filter((p) =>
        p.flags.some((f) => f.type !== "aiClassification")).length};
    await db.runTransaction(async (tx) => {
      tx.update(runRef, {
        status: "completed", completedAt: FieldValue.serverTimestamp(),
        model: result.model, counts,
        dropped: normalized.dropped.slice(0, 50),
        truncated: normalized.truncated,
        responseSha256: outcome.responseSha256,
        usage: result.usage,
        latencyMs: Date.now() - startedMs,
      });
      planAudit(tx, {organizationId, planId, versionId, actorUid: uid,
        action: "safetyPlan.aiExtractionCompleted",
        metadata: {runId, model: result.model, ...counts}});
    });
    metric("completed", {promptTokens: result.usage?.promptTokens ?? null,
      outputTokens: result.usage?.outputTokens ?? null,
      items: counts.items, findings: counts.findings,
      dropped: counts.dropped});
    return {runId, status: "completed", counts};
  } catch (e) {
    logger.error("AI extraction failed", e);
    const code = e instanceof ProviderError ? e.code : "internal";
    const message = code === "internal" ?
      "An unexpected server error interrupted extraction. An administrator " +
        "can review the secure diagnostic for this run." :
      PROVIDER_ERROR_CODES[code] ?? PROVIDER_ERROR_CODES.unavailable;
    return await fail(code, message);
  }
}

/**
 * The deployed callable — ONLY when the deploy switch is on
 * (`AI_EXTRACTION_DEPLOY=enabled`, ai_runtime_config.ts). Otherwise
 * undefined: not exported, not deployed, and its parameters not declared.
 */
export const runSafetyPlanAiExtraction = aiExtractionDeployEnabled() ?
  onCall(
    {
      memory: "1GiB",
      timeoutSeconds: 540,
      // P15: this callable ONLY runs as its dedicated identity, in its
      // pinned region — deploy parameters with no default (see
      // ai_runtime_config.ts). Every other function is unchanged.
      serviceAccount: aiExtractionParams().serviceAccount,
      region: aiExtractionParams().region,
    },
    runExtraction
  ) :
  undefined;

/**
 * Loads a proposal that is still undecided, inside [tx], and checks its run
 * completed.
 *
 * @param {FirebaseFirestore.Transaction} tx the transaction.
 * @param {FirebaseFirestore.DocumentReference} ref the proposal.
 * @param {FirebaseFirestore.CollectionReference} runs the runs.
 * @return {Promise<Data>} the proposal.
 */
async function undecidedProposal(
  tx: FirebaseFirestore.Transaction,
  ref: FirebaseFirestore.DocumentReference,
  runs: FirebaseFirestore.CollectionReference
): Promise<Data> {
  const proposal = await load(tx, ref, "proposal");
  // A DEFERRED proposal is still undecided: it may be adopted or rejected.
  if (proposal.status !== "proposed" && proposal.status !== "deferred") {
    throw new HttpsError("failed-precondition",
      `That proposal was already ${proposal.status}.`);
  }
  const run = (await tx.get(runs.doc(proposal.runId))).data();
  if (run?.status !== "completed") {
    throw new HttpsError("failed-precondition",
      "That proposal's extraction run did not complete.");
  }
  return proposal;
}

/**
 * ADOPTS one proposal. Admin or Safety Officer, draft only. An item
 * proposal becomes an ordinary UNVERIFIED item authored by the decider
 * (they may correct its fields, citations and source text first, and
 * must choose a parent when none is resolved — the knowledgeable triage
 * the Admin who only uploaded the documents should not have to make).
 * For a finding proposal, adopting is a PERSON'S decision to raise the
 * advisory note as an open (blocking) review issue.
 */
export const adoptSafetyPlanAiProposal = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const planId = arg(request, "planId");
  const versionId = arg(request, "versionId");
  const proposalId = arg(request, "proposalId", 128);
  const data = (request.data ?? {}) as Record<string, unknown>;
  const parentItemId = optionalArg(request, "parentItemId", 128);
  const {uid, statuses} = await requireProposalTriager(request,
    organizationId);
  return adoptProposal({organizationId, planId, versionId, proposalId,
    data, parentItemId, uid, statuses});
});

/**
 * Adopts one proposal (the single and the bulk adoption share it).
 *
 * @param {object} a the adoption.
 * @return {Promise<object>} the proposal and its new item or issue.
 */
async function adoptProposal(a: {organizationId: string; planId: string;
  versionId: string; proposalId: string; data: Record<string, unknown>;
  parentItemId: string | null; uid: string; statuses: readonly string[]}):
  Promise<Record<string, unknown>> {
  const {organizationId, planId, versionId, proposalId, data, parentItemId,
    uid, statuses} = a;
  const db = getFirestore();
  const refs = aiRefs(organizationId, planId, versionId);
  const proposalRef = refs.proposals.doc(proposalId);

  return db.runTransaction(async (tx) => {
    const version = await load(tx, refs.version, "plan version");
    requireStatus(version, statuses, "adopt proposals into");
    const proposal = await undecidedProposal(tx, proposalRef, refs.runs);
    const citations = data.citations ?? [{
      documentRevisionId: proposal.citation.documentRevisionId,
      page: proposal.citation.page, section: proposal.citation.section}];

    if (proposal.kind === "finding") {
      const description = data.description === undefined ?
        proposal.description :
        requiredString(data.description, "description", 2000);
      // Related items: the adopted items of its related proposals.
      const related = await Promise.all(
        (proposal.relatedProposalIds ?? []).map((id: string) =>
          tx.get(refs.proposals.doc(id))));
      const itemIds = related.map((s) => s.data()?.adoptedItemId)
        .filter((x): x is string => typeof x === "string");
      const issueRef = refs.version.collection("issues").doc();
      const valid = validateCitations(citations,
        version.documentRevisionIds ?? [], true);
      // A person chose to raise this note: that decision makes it a
      // blocking review issue (the AI alone never does).
      createIssue(tx, issueRef, {type: proposal.issueType, description,
        itemIds, citations: valid, origin: "ai", raisedBy: uid,
        blocking: true});
      tx.update(proposalRef, {status: "adopted", adoptedIssueId: issueRef.id,
        decidedBy: uid, decidedAt: FieldValue.serverTimestamp()});
      planAudit(tx, {organizationId, planId, versionId, actorUid: uid,
        action: "safetyPlan.aiProposalAdopted",
        metadata: {proposalId, issueId: issueRef.id, kind: "finding"}});
      return {proposalId, issueId: issueRef.id};
    }

    const type = proposal.type as ExtractedType;
    if (!(EXTRACTED_TYPES as readonly string[]).includes(type)) {
      throw new HttpsError("failed-precondition", "Unknown proposal type.");
    }
    const edited = data.fields !== undefined ||
      data.citations !== undefined || data.sourceText !== undefined;
    const fields = validateItemFields(type as PlanItemType,
      data.fields ?? proposal.fields);
    const sourceText = data.sourceText === undefined ? proposal.sourceText :
      requiredString(data.sourceText, "sourceText", 4000);

    // The parent: chosen by the Admin, the adopted parent proposal, or —
    // for what hangs directly under the site (work package, emergency
    // arrangements) — the version's one active site item. A site has no
    // parent, and a version has exactly one site.
    let parent = parentItemId;
    const underSite = type === "workPackage" || type === "emergencyInfo";
    const activeSites = async () => (await tx.get(refs.version
      .collection("items").where("type", "==", "site"))).docs
      .filter((d) => d.data().status === "active");
    if (!parent && proposal.parentProposalId) {
      const parentProposal = (await tx.get(
        refs.proposals.doc(proposal.parentProposalId))).data();
      parent = parentProposal?.status === "adopted" ?
        parentProposal.adoptedItemId ?? null : null;
    }
    if (type === "site") {
      if ((await activeSites()).length > 0) {
        throw new HttpsError("failed-precondition",
          "This version already has a site item: correct it from this " +
            "proposal instead, or reject the proposal.");
      }
      parent = null;
    } else if (!parent && underSite) {
      const active = await activeSites();
      if (active.length !== 1) {
        throw new HttpsError("failed-precondition",
          "Adopt the site first (or choose which site this belongs to).");
      }
      parent = active[0].id;
    }
    const parentUnresolved = (proposal.flags ?? []).some(
      (flag: {type?: string}) => flag.type === "parentUnresolved");
    if (!parent && !proposal.parentProposalId && !parentUnresolved &&
      type !== "site") {
      const parentTypes = PARENT_TYPES[type as PlanItemType];
      const candidateGroups = await Promise.all(parentTypes.map(
        async (parentType) => {
          const items = await tx.get(refs.version.collection("items")
            .where("type", "==", parentType));
          return items.docs.filter((item) =>
            item.data().status === "active");
        }));
      const candidates = candidateGroups.flat();
      if (parentTypes.length === 1 && candidates.length === 1) {
        parent = candidates[0].id;
      } else if (candidates.length > 1 ||
        (parentTypes.length > 1 && candidates.length > 0)) {
        throw new HttpsError("failed-precondition",
          `This ${type} could belong to more than one active ` +
          `${parentTypes.join(" or ")}. Choose the correct parent.`);
      }
    }
    if (!parent && type !== "site") {
      throw new HttpsError("failed-precondition",
        "No active parent can be determined. Adopt its parent proposal or " +
        "create the required parent item first.");
    }

    const itemId = await addPlanItemInTx(tx, {organizationId, planId,
      versionId, version, type: type as PlanItemType, fields, sourceText,
      citations, parentItemId: parent, createdBy: uid,
      origin: {kind: "aiProposal", provider: "gemini", runId: proposal.runId,
        proposalId, model: proposal.model ?? null,
        promptVersion: proposal.promptVersion ?? null,
        editedBeforeAdoption: edited}});
    tx.update(proposalRef, {status: "adopted", adoptedItemId: itemId,
      editedBeforeAdoption: edited, decidedBy: uid,
      decidedAt: FieldValue.serverTimestamp()});
    planAudit(tx, {organizationId, planId, versionId, actorUid: uid,
      action: "safetyPlan.aiProposalAdopted",
      metadata: {proposalId, itemId, kind: "item", type, edited}});
    return {proposalId, itemId};
  });
}

/** The order a person adopts item proposals in (parents first). */
const ADOPT_ORDER = ["site", "emergencyInfo", "workPackage", "activity",
  "aha", "hazard", "control"];

/**
 * ADOPTS EVERY UNDECIDED PROPOSAL of the version's completed runs, as
 * proposed — Admin only, draft only, with exactly the rules of adopting one
 * (parents first: site, work packages, activities, AHAs, hazards,
 * controls). AI findings are NOT adopted in bulk: they stay advisory
 * notes that never block, unless a person raises one. Deferred
 * proposals are left for the Admin. What cannot be adopted (no resolvable
 * parent, a second site, …) is skipped and reported, never forced. Adopted
 * items stay UNVERIFIED until the Safety Officer verifies them. When
 * several proposed sites disagree (any genuine flag), NO site is adopted
 * in bulk — the Admin adopts the correct site individually first, so
 * proposal order alone never chooses a project identity.
 *
 * `submit: true` (an Admin adopting everything) also hands the package to
 * the Safety Officer here, so a slow connection cannot lose that step: as
 * soon as the site is in the draft. What was skipped and the advisory notes
 * go with it; the Safety Officer places and decides them.
 */
export const adoptAllSafetyPlanAiProposals = onCall(
  {timeoutSeconds: 540},
  async (request) => {
    const organizationId = arg(request, "organizationId");
    const planId = arg(request, "planId");
    const versionId = arg(request, "versionId");
    const itemType = optionalArg(request, "type", 64);
    if (
      itemType &&
      !(EXTRACTED_TYPES as readonly string[]).includes(itemType)
    ) {
      throw new HttpsError("invalid-argument", "Unknown proposal type.");
    }
    const {uid, statuses} = await requireProposalTriager(request,
      organizationId);
    const refs = aiRefs(organizationId, planId, versionId);
    const version = (await refs.version.get()).data();
    if (!version || !statuses.includes(version.status)) {
      throw new HttpsError("failed-precondition",
        "Proposals can only be adopted into a draft version.");
    }
    const completed = new Set((await refs.runs
      .where("status", "==", "completed").get()).docs.map((d) => d.id));
    const allOpen = (await refs.proposals.where("status", "==", "proposed")
      .get()).docs.filter((d) => completed.has(d.data().runId));
    const byId = new Map(allOpen.map((doc) => [doc.id, doc]));
    // AI findings are advisory notes: bulk adoption never turns them into
    // review issues. A person raises one individually if it matters.
    const itemsOnly = allOpen.filter((doc) => doc.data().kind !== "finding");
    const selected = itemType ? itemsOnly.filter((doc) =>
      doc.data().type === itemType) : itemsOnly;
    // Include only the proposal ancestors needed by selected proposals. This
    // lets an AHA bulk action adopt its linked activity/work-package parents
    // first without adopting unrelated Safety Plan proposals.
    const selectedIds = new Set(selected.map((doc) => doc.id));
    const addAncestors = (doc: FirebaseFirestore.QueryDocumentSnapshot) => {
      let parentId = doc.data().parentProposalId as string | null;
      while (parentId && !selectedIds.has(parentId)) {
        const parent = byId.get(parentId);
        if (!parent) break;
        selectedIds.add(parent.id);
        parentId = parent.data().parentProposalId as string | null;
      }
    };
    for (const doc of selected) addAncestors(doc);
    const open = [...selectedIds].flatMap((id) => {
      const proposal = byId.get(id);
      return proposal?.data().status === "proposed" ? [proposal] : [];
    });
    const rank = (d: FirebaseFirestore.QueryDocumentSnapshot) =>
      d.data().kind === "finding" ? ADOPT_ORDER.length :
        Math.max(0, ADOPT_ORDER.indexOf(d.data().type));
    open.sort((x, y) => rank(x) - rank(y) ||
      (x.data().order ?? 0) - (y.data().order ?? 0));
    // Several proposed sites that disagree (any genuine flag) are a
    // person's decision, never bulk adoption's by proposal order: skip
    // every site proposal here. Adopting the correct site individually
    // is the explicit human choice. Mirrored by the panel's
    // eligibility rule (`canonicalSiteProposalId` / `bulkAdoptable`).
    const proposedSites = allOpen.filter((doc) =>
      doc.data().kind !== "finding" && doc.data().type === "site");
    const ambiguousSites = proposedSites.length > 1 &&
      proposedSites.some((doc) =>
        ((doc.data().flags ?? []) as Array<{type?: string}>)
          .some((f) => f.type !== "aiClassification"));
    let adopted = 0;
    const skipped: Array<{proposalId: string; reason: string}> = [];
    for (const d of open) {
      try {
        if (ambiguousSites && d.data().kind !== "finding" &&
          d.data().type === "site") {
          throw new HttpsError("failed-precondition",
            "Several site proposals disagree. Adopt the correct site " +
            "individually first; reject the duplicates.");
        }
        await adoptProposal({organizationId, planId, versionId,
          proposalId: d.id, data: {}, parentItemId: null, uid, statuses});
        adopted++;
      } catch (e) {
        skipped.push({proposalId: d.id,
          reason: e instanceof HttpsError ? e.message : "Could not adopt."});
      }
    }
    let submitted = false;
    const byAdmin = !statuses.includes("inReview");
    if ((request.data ?? {}).submit === true && byAdmin && !itemType) {
      const site = await refs.version.collection("items")
        .where("type", "==", "site").where("status", "==", "active")
        .limit(1).get();
      if (!site.empty) {
        await moveDraftToReview(organizationId, planId, versionId, uid,
          "safetyPlan.submittedForReview", true);
        submitted = true;
      }
    }
    return {adopted, skipped: skipped.slice(0, 50),
      skippedCount: skipped.length, submitted};
  });

/** REJECTS one proposal (optional reason). Admin/Safety Officer, draft only. */
export const rejectSafetyPlanAiProposal = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const planId = arg(request, "planId");
  const versionId = arg(request, "versionId");
  const proposalId = arg(request, "proposalId", 128);
  const reason = optionalArg(request, "reason", 1000);
  const {uid, statuses} = await requireProposalTriager(request,
    organizationId);
  const refs = aiRefs(organizationId, planId, versionId);
  const proposalRef = refs.proposals.doc(proposalId);
  await getFirestore().runTransaction(async (tx) => {
    const version = await load(tx, refs.version, "plan version");
    requireStatus(version, statuses, "decide proposals on");
    await undecidedProposal(tx, proposalRef, refs.runs);
    tx.update(proposalRef, {status: "rejected", rejectReason: reason,
      decidedBy: uid, decidedAt: FieldValue.serverTimestamp()});
    planAudit(tx, {organizationId, planId, versionId, actorUid: uid,
      action: "safetyPlan.aiProposalRejected", metadata: {proposalId}});
  });
  return {proposalId, status: "rejected"};
});

/**
 * The Safety Officer's DECISION on one advisory note, in their own words.
 * Nothing in the plan changes; who decided and when is kept with the note.
 * Safety Officer only, draft or in review.
 */
export const decideSafetyPlanAdvisoryNote = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const planId = arg(request, "planId");
  const versionId = arg(request, "versionId");
  const proposalId = arg(request, "proposalId", 128);
  const decision = arg(request, "decision", 2000);
  const officer = await requirePlanSafetyOfficer(request, organizationId);
  const refs = aiRefs(organizationId, planId, versionId);
  const proposalRef = refs.proposals.doc(proposalId);
  await getFirestore().runTransaction(async (tx) => {
    const version = await load(tx, refs.version, "plan version");
    requireStatus(version, ["draft", "inReview"], "decide notes on");
    const note = await undecidedProposal(tx, proposalRef, refs.runs);
    if (note.kind !== "finding") {
      throw new HttpsError("failed-precondition",
        "That is a plan item, not an advisory note.");
    }
    tx.update(proposalRef, {status: "decided", decision,
      decidedBy: officer.uid, decidedByName: officer.name,
      decidedAt: FieldValue.serverTimestamp()});
    planAudit(tx, {organizationId, planId, versionId, actorUid: officer.uid,
      action: "safetyPlan.advisoryNoteDecided",
      metadata: {proposalId, decision}});
  });
  return {proposalId, status: "decided"};
});

/**
 * DEFERS one proposal: the decider needs more information before
 * deciding (a reason is required). It stays undecided — a deferred
 * ITEM proposal still blocks submission — and can be adopted or
 * rejected later. Admin/Safety Officer, draft only. Deferring an
 * already deferred proposal updates the reason (audited).
 */
export const deferSafetyPlanAiProposal = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const planId = arg(request, "planId");
  const versionId = arg(request, "versionId");
  const proposalId = arg(request, "proposalId", 128);
  const reason = arg(request, "reason", 1000);
  const {uid, statuses} = await requireProposalTriager(request,
    organizationId);
  const refs = aiRefs(organizationId, planId, versionId);
  const proposalRef = refs.proposals.doc(proposalId);
  await getFirestore().runTransaction(async (tx) => {
    const version = await load(tx, refs.version, "plan version");
    requireStatus(version, statuses, "decide proposals on");
    await undecidedProposal(tx, proposalRef, refs.runs);
    tx.update(proposalRef, {status: "deferred", deferReason: reason,
      deferredBy: uid, deferredAt: FieldValue.serverTimestamp()});
    planAudit(tx, {organizationId, planId, versionId, actorUid: uid,
      action: "safetyPlan.aiProposalDeferred",
      metadata: {proposalId, reason}});
  });
  return {proposalId, status: "deferred"};
});
