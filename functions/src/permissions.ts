/**
 * R1 FOUNDATION — the role, capability and governance model of the
 * restructured platform.
 *
 * ROLES — exactly five; no other role, membership type or category exists
 * (stored on `users/{uid}/memberships/{organizationId}.role`, except
 * `admin`, which is a profile `platformRole`):
 *
 *  - `worker`, `foreman` — site-scoped (their membership `siteIds`).
 *  - `siteManager` — CROSS-PROJECT OPERATIONAL scope: every project and
 *    site of the organization, through an ACTIVE `siteManager` membership
 *    (decision D-1). Operational means running the work (scheduling, crews,
 *    readiness follow-up). It confers no safety-assurance capability.
 *  - `safetyOfficer` — CROSS-PROJECT INDEPENDENT SAFETY OVERSIGHT: every
 *    project and site of the organization (empty `siteIds`), for
 *    verification, Stop Work resumption, and the independent determination
 *    of whether a Safety Plan amendment materially affects safety. It
 *    confers no operational scope. The two scopes are deliberately separate
 *    types below so one can never be passed where the other is required.
 *  - `admin` — SYSTEM ADMINISTRATION plus CONTENT GOVERNANCE. It performs no
 *    operational safety action (no Stop Work, corrective-action, meeting,
 *    inspection or other site action). Its content-governance duties, held
 *    by EVERY active Admin through the role itself (no extra permission,
 *    no narrower variant):
 *      - uploads each site's Safety Plan (and substantive amendments) once
 *        the CEO/Project Manager and Quality Analyst have jointly approved
 *        it OUTSIDE the platform, recording that external evidence
 *        ([validateExternalApprovalEvidence]);
 *      - formally approves and publishes (or rejects) a video version,
 *        after its MANDATORY in-person review by the CEO/Project Manager
 *        or Quality Analyst ([validateVideoApprovalDecision]) — even if
 *        that Admin initiated the video or uploaded the plan. Only an
 *        Admin may do so; anyone else who must approve videos is given the
 *        existing Admin role.
 *  - Safety Plan AMENDMENTS: a Safety Officer independently determines
 *    materiality (AI flags are advisory only); a substantive amendment
 *    needs external joint approval evidence before activation
 *    ([amendmentActivation]).
 *
 * There is NO other approval role or permission: the CEO/Project Manager
 * and Quality Analyst approve outside the platform and are recorded as
 * evidence, not as platform approvers.
 *
 * CONFLICT OF INTEREST: nobody verifies their own work
 * ([assertIndependentVerifier]).
 */

import {HttpsError} from "firebase-functions/v2/https";
import {AppRole, SAFETY_OFFICER_ROLE} from "./account_approval";

/** Capabilities that follow from a role. */
export const ROLE_CAPABILITY_IDS = [
  // RECORD a Stop Work on the platform (anyone on site may call a stop;
  // the Foreman and/or Safety Officer record it — visitors and clients
  // have no platform workflow).
  "stopWork.record",
  // Only the Safety Officer may authorise resumption, at every severity.
  "stopWork.authorizeResumption",
  // Link a corrective action that must be verified before resumption.
  "stopWork.linkBlockingAction",
  // Independent third-party verification of site safety implementation.
  "verification.siteSafety",
  // Independently determine whether a Safety Plan amendment MATERIALLY
  // affects safety requirements, activities, hazards, controls or required
  // learning. AI may flag potential impacts; it never decides.
  "safetyPlan.determineAmendmentImpact",
] as const;
export type RoleCapability = (typeof ROLE_CAPABILITY_IDS)[number];

/**
 * The role capabilities of each role. `admin` holds none of these
 * operational/verification capabilities — its content-governance duties
 * (Safety Plan upload, video approval) come from the Admin role itself:
 * see [requireContentGovernanceAdmin].
 */
export const ROLE_CAPABILITIES: Readonly<
  Record<AppRole, readonly RoleCapability[]>
> = {
  admin: [],
  worker: [],
  // Foreman: records stops and links blocking actions at ASSIGNED sites.
  foreman: ["stopWork.record", "stopWork.linkBlockingAction"],
  // Site Manager: coordinates corrective work across the operational scope
  // (links blocking actions); never records a stop or resumes work.
  siteManager: ["stopWork.linkBlockingAction"],
  safetyOfficer: [
    "stopWork.record",
    "stopWork.authorizeResumption",
    "stopWork.linkBlockingAction",
    "verification.siteSafety",
    "safetyPlan.determineAmendmentImpact",
  ],
};

/** The operational scope of an active membership. */
export type OperationalScope =
  | {kind: "organization"}
  | {kind: "sites"; siteIds: string[]};

/** The independent oversight scope of an active Safety Officer. */
export interface OversightScope {
  kind: "oversight";
}

type MembershipData = Record<string, unknown> | undefined;

/**
 * The membership's `siteIds`, keeping only strings.
 *
 * @param {MembershipData} membership a membership document.
 * @return {string[]} its site ids.
 */
function siteIdsOf(membership: MembershipData): string[] {
  const value = membership?.siteIds;
  return Array.isArray(value) ?
    value.filter((id): id is string => typeof id === "string") :
    [];
}

/**
 * Whether [membership] is ACTIVE and well-formed for its role. A
 * `safetyOfficer` membership carrying site ids is malformed and fails
 * closed, mirroring `belongsToOrganization` in `firestore.rules`.
 *
 * @param {MembershipData} membership a membership document.
 * @return {boolean} true for a usable membership.
 */
export function isActiveMembership(membership: MembershipData): boolean {
  if (!membership || membership.status !== "active") return false;
  if (
    membership.role === SAFETY_OFFICER_ROLE &&
    siteIdsOf(membership).length > 0
  ) {
    return false;
  }
  return typeof membership.role === "string" &&
    membership.role !== "admin" &&
    membership.role in ROLE_CAPABILITIES;
}

/**
 * The OPERATIONAL scope [membership] confers, or null. A Site Manager's
 * scope is the whole organization (every project and site) — through the
 * membership alone, never `managedBy`. A Safety Officer has NO operational
 * scope: see [oversightScope].
 *
 * @param {MembershipData} membership a membership document.
 * @return {OperationalScope | null} the scope, or null for none.
 */
export function operationalScope(
  membership: MembershipData
): OperationalScope | null {
  if (!isActiveMembership(membership)) return null;
  switch (membership?.role) {
  case "siteManager":
    return {kind: "organization"};
  case "foreman":
  case "worker":
    return {kind: "sites", siteIds: siteIdsOf(membership)};
  default:
    return null;
  }
}

/**
 * The independent oversight scope [membership] confers, or null. Only an
 * active, well-formed Safety Officer membership has one.
 *
 * @param {MembershipData} membership a membership document.
 * @return {OversightScope | null} the scope, or null for none.
 */
export function oversightScope(
  membership: MembershipData
): OversightScope | null {
  if (!isActiveMembership(membership)) return null;
  return membership?.role === SAFETY_OFFICER_ROLE ?
    {kind: "oversight"} :
    null;
}

/**
 * Whether [membership] covers [siteId] through either scope.
 *
 * @param {MembershipData} membership a membership document.
 * @param {string} siteId the site.
 * @return {boolean} true when the site is within the member's reach.
 */
export function coversSite(
  membership: MembershipData,
  siteId: string
): boolean {
  if (oversightScope(membership)) return true;
  const scope = operationalScope(membership);
  if (!scope) return false;
  return scope.kind === "organization" || scope.siteIds.includes(siteId);
}

/**
 * Whether an active [membership] holds role capability [capability].
 *
 * @param {MembershipData} membership a membership document.
 * @param {RoleCapability} capability the capability.
 * @return {boolean} true when held.
 */
export function hasRoleCapability(
  membership: MembershipData,
  capability: RoleCapability
): boolean {
  if (!isActiveMembership(membership)) return false;
  const role = membership?.role as AppRole;
  return ROLE_CAPABILITIES[role].includes(capability);
}

/**
 * Refuses a verification by someone who performed the work being
 * verified. [performedBy] lists everyone who did or claimed the work
 * (assignee, submitter); empty entries are ignored.
 *
 * @param {string} verifierUid the would-be verifier.
 * @param {Array<string | null | undefined>} performedBy who did the work.
 */
export function assertIndependentVerifier(
  verifierUid: string,
  performedBy: ReadonlyArray<string | null | undefined>
): void {
  if (performedBy.some((uid) => uid && uid === verifierUid)) {
    throw new HttpsError(
      "failed-precondition",
      "You can't verify work you carried out — another reviewer must " +
        "check it."
    );
  }
}

/**
 * Whether [profile] is an ACTIVE Admin — the only role that uploads Safety
 * Plans and formally approves/publishes videos. Every active Admin holds
 * this through the role; there is no separate grant.
 *
 * @param {Record<string, unknown> | undefined} profile a `users/{uid}` doc.
 * @return {boolean} true for an active Admin.
 */
export function isContentGovernanceAdmin(
  profile: Record<string, unknown> | undefined
): boolean {
  return profile?.accountStatus === "active" &&
    profile?.platformRole === "admin";
}

/**
 * Refuses anyone but an active Admin for a content-governance action
 * (Safety Plan upload, video approval/publication).
 *
 * @param {Record<string, unknown> | undefined} profile the caller's profile.
 */
export function requireContentGovernanceAdmin(
  profile: Record<string, unknown> | undefined
): void {
  if (!isContentGovernanceAdmin(profile)) {
    throw new HttpsError(
      "permission-denied",
      "Only an Admin can do that."
    );
  }
}

/** The two external approvers of a Safety Plan, by capacity. */
export const EXTERNAL_APPROVER_CAPACITIES = [
  "ceoOrProjectManager",
  "qualityAnalyst",
] as const;
export type ExternalApproverCapacity =
  (typeof EXTERNAL_APPROVER_CAPACITIES)[number];

/** What the recorded evidence of an external Safety Plan approval covers. */
export const SAFETY_PLAN_EVIDENCE_KINDS = [
  "original",
  "substantiveAmendment",
] as const;
export type SafetyPlanEvidenceKind =
  (typeof SAFETY_PLAN_EVIDENCE_KINDS)[number];

/** One external approver named in the evidence. */
export interface ExternalApprover {
  name: string;
  capacity: ExternalApproverCapacity;
  approvedOn: string;
}

/** Recorded evidence of a Safety Plan's external joint approval. */
export interface ExternalApprovalEvidence {
  kind: SafetyPlanEvidenceKind;
  approvers: ExternalApprover[];
  reference: string;
  note: string | null;
}

/**
 * Throws `invalid-argument` with [message].
 *
 * @param {string} message the message.
 * @return {HttpsError} the error.
 */
function invalid(message: string): HttpsError {
  return new HttpsError("invalid-argument", message);
}

/**
 * A required, trimmed, length-limited string.
 *
 * @param {unknown} raw the value.
 * @param {string} field its name, for the message.
 * @param {number} max the longest accepted value.
 * @return {string} the trimmed value.
 */
function requiredText(raw: unknown, field: string, max: number): string {
  if (typeof raw !== "string" || !raw.trim()) {
    throw invalid(`${field} is required.`);
  }
  if (raw.trim().length > max) {
    throw invalid(`${field} must be at most ${max} characters.`);
  }
  return raw.trim();
}

/**
 * An optional trimmed string; absent, null or blank gives null.
 *
 * @param {unknown} raw the value.
 * @param {string} field its name, for the message.
 * @param {number} max the longest accepted value.
 * @return {string | null} the trimmed value, or null.
 */
function optionalText(raw: unknown, field: string, max: number):
  string | null {
  if (raw === undefined || raw === null) return null;
  if (typeof raw === "string" && !raw.trim()) return null;
  return requiredText(raw, field, max);
}

/**
 * A `yyyy-MM-dd` calendar date not after [now]'s date.
 *
 * @param {unknown} raw the value.
 * @param {string} field its name, for the message.
 * @param {Date} now the current time.
 * @return {string} the validated date.
 */
function pastOrTodayDate(raw: unknown, field: string, now: Date): string {
  const value = requiredText(raw, field, 10);
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value);
  const parsed = match ?
    new Date(Date.UTC(+match[1], +match[2] - 1, +match[3])) :
    null;
  if (!parsed || parsed.toISOString().slice(0, 10) !== value) {
    throw invalid(`${field} must be yyyy-MM-dd.`);
  }
  if (value > now.toISOString().slice(0, 10)) {
    throw invalid(`${field} cannot be in the future.`);
  }
  return value;
}

/**
 * Validates and normalises the EVIDENCE of a Safety Plan's (or substantive
 * amendment's) EXTERNAL JOINT approval by the CEO/Project Manager AND the
 * Quality Analyst, recorded by the Admin who uploads the plan. It is a
 * record of an approval given outside the platform — no platform user
 * approves the plan.
 *
 * Requires: `kind` (`original` | `substantiveAmendment`, identical rules);
 * exactly two approvers — one `ceoOrProjectManager` and one
 * `qualityAnalyst`, different people — each with a name and a `yyyy-MM-dd`
 * approval date not in the future; and a `reference` to the signed
 * approval. `note` is optional.
 *
 * @param {unknown} value the untrusted evidence.
 * @param {Date} [now] the current time, for the future-date check.
 * @return {ExternalApprovalEvidence} the validated evidence.
 */
export function validateExternalApprovalEvidence(
  value: unknown,
  now: Date = new Date()
): ExternalApprovalEvidence {
  if (!value || typeof value !== "object") {
    throw invalid("Approval evidence is required.");
  }
  const input = value as Record<string, unknown>;
  if (!(SAFETY_PLAN_EVIDENCE_KINDS as readonly unknown[]).includes(
    input.kind
  )) {
    throw invalid(
      "kind must be one of: " + SAFETY_PLAN_EVIDENCE_KINDS.join(", ")
    );
  }
  if (!Array.isArray(input.approvers) || input.approvers.length !== 2) {
    throw invalid(
      "Joint approval needs exactly two approvers: the CEO/Project " +
        "Manager and the Quality Analyst."
    );
  }
  const approvers = input.approvers.map((raw, index) => {
    const approver = (raw ?? {}) as Record<string, unknown>;
    const label = `approvers[${index}]`;
    if (!(EXTERNAL_APPROVER_CAPACITIES as readonly unknown[]).includes(
      approver.capacity
    )) {
      throw invalid(
        `${label}.capacity must be one of: ` +
          EXTERNAL_APPROVER_CAPACITIES.join(", ")
      );
    }
    return {
      name: requiredText(approver.name, `${label}.name`, 120),
      capacity: approver.capacity as ExternalApproverCapacity,
      approvedOn: pastOrTodayDate(
        approver.approvedOn, `${label}.approvedOn`, now
      ),
    };
  });
  const capacities = new Set(approvers.map((a) => a.capacity));
  if (capacities.size !== 2) {
    throw invalid(
      "Joint approval needs the CEO/Project Manager AND the Quality " +
        "Analyst."
    );
  }
  if (approvers[0].name.toLowerCase() === approvers[1].name.toLowerCase()) {
    throw invalid(
      "The CEO/Project Manager and the Quality Analyst must be different " +
        "people."
    );
  }
  return {
    kind: input.kind as SafetyPlanEvidenceKind,
    approvers,
    reference: requiredText(input.reference, "reference", 200),
    note: optionalText(input.note, "note", 1000),
  };
}

/** A formal video decision recorded by an Admin. */
export const VIDEO_DECISIONS = ["approved", "rejected"] as const;
export type VideoDecision = (typeof VIDEO_DECISIONS)[number];

/** Who reviewed the video in person before the Admin recorded it. */
export interface InPersonVideoReview {
  reviewerName: string;
  capacity: ExternalApproverCapacity;
  /** ISO-8601 date-time of the in-person review, never in the future. */
  reviewedAt: string;
}

/** The validated request part of a formal video decision. */
export interface VideoApprovalDecision {
  videoId: string;
  versionId: string;
  versionNumber: number;
  decision: VideoDecision;
  inPersonReview: InPersonVideoReview;
  /** Required for a rejection; always null for an approval. */
  rejectionReason: string | null;
  note: string | null;
}

/** How far ahead of the server clock a review time may be (clock skew). */
const REVIEW_TIME_SKEW_MS = 5 * 60 * 1000;

/**
 * Validates a formal video decision before an Admin records it. The record
 * written in R4 adds, from the trusted server side only, the ACTUAL Admin
 * (`decidedBy` = the caller's uid, and their name) and the server
 * timestamp (`decidedAt`) — any such field in the request is ignored.
 *
 * Any active Admin may decide, INCLUDING the Admin who initiated the
 * video's generation or uploaded the underlying Safety Plan: the
 * independent check is the mandatory in-person review, not the Admin.
 *
 * Requires, for BOTH `approved` and `rejected`:
 *  - the EXACT version: `videoId`, `versionId`, positive integer
 *    `versionNumber`;
 *  - the `inPersonReview` that preceded it: reviewer name, capacity
 *    (`ceoOrProjectManager` | `qualityAnalyst` — EITHER suffices) and
 *    `reviewedAt` (ISO-8601 date-time with timezone, not in the future).
 * A `rejected` decision also requires a `rejectionReason`; an `approved`
 * one may not carry one. Approval makes that version publishable; the Admin
 * then publishes it as a separate step (`publishVideoVersion`, R4).
 *
 * @param {unknown} value the untrusted decision.
 * @param {Date} [now] the current time, for the review-time check.
 * @return {VideoApprovalDecision} the validated decision.
 */
export function validateVideoApprovalDecision(
  value: unknown,
  now: Date = new Date()
): VideoApprovalDecision {
  if (!value || typeof value !== "object") {
    throw invalid("A video decision is required.");
  }
  const input = value as Record<string, unknown>;
  const versionNumber = input.versionNumber;
  if (
    typeof versionNumber !== "number" ||
    !Number.isInteger(versionNumber) ||
    versionNumber < 1
  ) {
    throw invalid("versionNumber must be a positive whole number.");
  }
  if (!(VIDEO_DECISIONS as readonly unknown[]).includes(input.decision)) {
    throw invalid("decision must be one of: " + VIDEO_DECISIONS.join(", "));
  }
  const decision = input.decision as VideoDecision;

  const review = input.inPersonReview;
  if (!review || typeof review !== "object" || Array.isArray(review)) {
    throw invalid(
      "Every decision must record the in-person review by the CEO/Project " +
        "Manager or Quality Analyst."
    );
  }
  const r = review as Record<string, unknown>;
  if (!(EXTERNAL_APPROVER_CAPACITIES as readonly unknown[]).includes(
    r.capacity
  )) {
    throw invalid(
      "inPersonReview.capacity must be one of: " +
        EXTERNAL_APPROVER_CAPACITIES.join(", ")
    );
  }
  const reviewedAtRaw = requiredText(
    r.reviewedAt, "inPersonReview.reviewedAt", 40
  );
  // A full date-time WITH a timezone, so the moment is unambiguous.
  const isoDateTime =
    /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d{1,3})?)?(Z|[+-]\d{2}:\d{2})$/;
  const reviewedAt = new Date(reviewedAtRaw);
  if (!isoDateTime.test(reviewedAtRaw) || Number.isNaN(reviewedAt.getTime())) {
    throw invalid(
      "inPersonReview.reviewedAt must be an ISO-8601 date-time with a " +
        "timezone, e.g. 2026-11-25T14:30:00+03:00."
    );
  }
  if (reviewedAt.getTime() > now.getTime() + REVIEW_TIME_SKEW_MS) {
    throw invalid("inPersonReview.reviewedAt cannot be in the future.");
  }
  const inPersonReview: InPersonVideoReview = {
    reviewerName: requiredText(
      r.reviewerName, "inPersonReview.reviewerName", 120
    ),
    capacity: r.capacity as ExternalApproverCapacity,
    reviewedAt: reviewedAt.toISOString(),
  };

  const rejectionReason = optionalText(
    input.rejectionReason, "rejectionReason", 1000
  );
  if (decision === "rejected" && !rejectionReason) {
    throw invalid("A rejection must give its rejectionReason.");
  }
  if (decision === "approved" && rejectionReason) {
    throw invalid("An approval does not take a rejectionReason.");
  }

  return {
    videoId: requiredText(input.videoId, "videoId", 128),
    versionId: requiredText(input.versionId, "versionId", 128),
    versionNumber,
    decision,
    inPersonReview,
    rejectionReason,
    note: optionalText(input.note, "note", 1000),
  };
}

/** Areas a Safety Plan amendment may materially affect. */
export const AMENDMENT_IMPACT_AREAS = [
  "safetyRequirements",
  "activities",
  "hazards",
  "controls",
  "requiredLearning",
] as const;
export type AmendmentImpactArea = (typeof AMENDMENT_IMPACT_AREAS)[number];

/** The state of an amendment's materiality determination. */
export interface AmendmentImpactStatus {
  /** True once a Safety Officer has determined it. */
  determined: boolean;
  /** The Safety Officer's finding; null until determined. */
  materiallyAffectsSafety: boolean | null;
  /** The areas the Safety Officer found affected; [] until determined. */
  affectedAreas: AmendmentImpactArea[];
  /** AI-flagged potential impacts — advisory only, never the decision. */
  aiFlaggedAreas: AmendmentImpactArea[];
}

/**
 * Validates a list of impact areas.
 *
 * @param {unknown} value the untrusted list.
 * @param {string} field its name, for the message.
 * @return {AmendmentImpactArea[]} the validated, de-duplicated areas.
 */
function impactAreas(value: unknown, field: string): AmendmentImpactArea[] {
  if (value === undefined || value === null) return [];
  if (
    !Array.isArray(value) ||
    !value.every((v) =>
      (AMENDMENT_IMPACT_AREAS as readonly unknown[]).includes(v))
  ) {
    throw invalid(
      `${field} must be a list of: ` + AMENDMENT_IMPACT_AREAS.join(", ")
    );
  }
  return AMENDMENT_IMPACT_AREAS.filter((a) => value.includes(a));
}

/**
 * The materiality status of a Safety Plan amendment. AI flags are kept as
 * ADVISORY input only: however many areas AI flags, the amendment stays
 * UNDETERMINED until a Safety Officer records a determination, and the
 * Safety Officer's finding alone is the result (it may differ from the
 * flags in either direction).
 *
 * @param {object} params the inputs.
 * @param {unknown} [params.aiFlaggedAreas] AI-flagged potential impacts.
 * @param {object | null} [params.determination] the Safety Officer's
 * determination, when one has been recorded.
 * @return {AmendmentImpactStatus} the status.
 */
export function amendmentImpactStatus(params: {
  aiFlaggedAreas?: unknown;
  determination?: {
    materiallyAffectsSafety: unknown;
    affectedAreas?: unknown;
  } | null;
}): AmendmentImpactStatus {
  const aiFlaggedAreas = impactAreas(params.aiFlaggedAreas, "aiFlaggedAreas");
  const determination = params.determination;
  if (!determination) {
    return {
      determined: false,
      materiallyAffectsSafety: null,
      affectedAreas: [],
      aiFlaggedAreas,
    };
  }
  if (typeof determination.materiallyAffectsSafety !== "boolean") {
    throw invalid("materiallyAffectsSafety must be true or false.");
  }
  const affectedAreas = impactAreas(
    determination.affectedAreas, "affectedAreas"
  );
  if (determination.materiallyAffectsSafety && affectedAreas.length === 0) {
    throw invalid("Name at least one affected area for a material impact.");
  }
  if (!determination.materiallyAffectsSafety && affectedAreas.length > 0) {
    throw invalid("A non-material amendment has no affected areas.");
  }
  return {
    determined: true,
    materiallyAffectsSafety: determination.materiallyAffectsSafety,
    affectedAreas,
    aiFlaggedAreas,
  };
}

/** Whether a Safety Plan amendment may be activated, and why not. */
export interface AmendmentActivation {
  canActivate: boolean;
  /** True when the Safety Officer determined a material impact. */
  substantive: boolean | null;
  reason: string | null;
}

/**
 * Whether a Safety Plan amendment may be ACTIVATED.
 *
 *  - Until a Safety Officer has determined its impact it cannot be
 *    activated, whatever AI has flagged.
 *  - An amendment the Safety Officer determined to MATERIALLY affect
 *    safety requirements, activities, hazards, controls or required
 *    learning is SUBSTANTIVE: it needs valid external joint CEO/Project
 *    Manager AND Quality Analyst approval evidence of kind
 *    `substantiveAmendment` before activation.
 *  - An amendment the Safety Officer determined NOT material needs no
 *    external approval evidence to be activated.
 *
 * @param {object} params the inputs.
 * @param {AmendmentImpactStatus} params.impact from [amendmentImpactStatus].
 * @param {unknown} [params.approvalEvidence] the recorded external
 * approval evidence, if any.
 * @param {Date} [params.now] the current time, for evidence dates.
 * @return {AmendmentActivation} the activation decision.
 */
export function amendmentActivation(params: {
  impact: AmendmentImpactStatus;
  approvalEvidence?: unknown;
  now?: Date;
}): AmendmentActivation {
  const {impact} = params;
  if (!impact.determined) {
    return {
      canActivate: false,
      substantive: null,
      reason:
        "A Safety Officer must first determine whether the amendment " +
        "materially affects safety.",
    };
  }
  if (!impact.materiallyAffectsSafety) {
    return {canActivate: true, substantive: false, reason: null};
  }
  if (params.approvalEvidence === undefined ||
    params.approvalEvidence === null) {
    return {
      canActivate: false,
      substantive: true,
      reason:
        "A substantive amendment needs the CEO/Project Manager and " +
        "Quality Analyst's external joint approval before activation.",
    };
  }
  const evidence = validateExternalApprovalEvidence(
    params.approvalEvidence, params.now
  );
  if (evidence.kind !== "substantiveAmendment") {
    return {
      canActivate: false,
      substantive: true,
      reason:
        "The recorded approval evidence must be for this substantive " +
        "amendment, not the original plan.",
    };
  }
  return {canActivate: true, substantive: true, reason: null};
}

/**
 * Refuses anyone but an active, well-formed Safety Officer membership for
 * recording an amendment-impact determination. AI, Admins, Site Managers,
 * Foremen and Workers never make this determination.
 *
 * @param {Record<string, unknown> | undefined} membership the caller's
 * membership in the plan's organization.
 */
export function requireAmendmentImpactDeterminer(
  membership: Record<string, unknown> | undefined
): void {
  if (
    !hasRoleCapability(membership, "safetyPlan.determineAmendmentImpact")
  ) {
    throw new HttpsError(
      "permission-denied",
      "Only a Safety Officer can determine an amendment's impact."
    );
  }
}
