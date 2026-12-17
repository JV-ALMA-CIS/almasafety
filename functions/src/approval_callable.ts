/**
 * In-app account approval callables for JVA Safety.
 *
 * These are the callable front door to the privileged operations in
 * `account_approval.ts`. Until now the only way to approve an account was to
 * run `scripts/approve_account.ts` with service-account credentials, which
 * meant only the developer could approve anyone — too much friction for
 * ongoing use.
 *
 * Nine callables in total: `listPendingApprovals` / `approvePendingAccount` /
 * `rejectPendingAccount` review the pending queue; `listOrganizationUsers` /
 * `suspendActiveAccount` / `reinstateSuspendedAccount` manage the ACCOUNT
 * level for users who have already been reviewed (the Active Users and
 * Suspended/Rejected Users lists); `suspendMembership` / `reinstateMembership`
 * manage one MEMBERSHIP's own status, independent of the account and of the
 * person's other memberships; `addOrganizationMembership` places an
 * already-active user into an additional organization. Every one of them
 * funnels through `requireApprover`, so the authorization boundary below
 * applies to all of them identically. A tenth, `changeMembershipRole`, is
 * Admin-only and checks that directly (see its own doc comment).
 *
 * SAFETY OFFICER (`safetyOfficer`). Only an Admin may grant the role
 * (`grantableRoles`), change a membership into or out of it
 * (`changeMembershipRole`), or suspend/reinstate a Safety Officer's
 * membership or account — a Site Manager or Foreman is refused all of these
 * (see `refuseNonAdminOnSafetyOfficer`). A Safety Officer membership always
 * has an empty `siteIds`.
 *
 * MULTI-ORGANIZATION MEMBERSHIP MODEL
 *
 * A person's relationship to a given organization — role, workerType, trade,
 * siteIds, supervisorUid, and a per-org `active`/`suspended` status — lives
 * on `users/{uid}/memberships/{organizationId}`, not as scalar fields on the
 * profile, because a Site Manager or Foreman may hold more than one
 * membership at once. `accountStatus` on the profile stays the single,
 * ACCOUNT-level gate, set once at a person's first-ever approval alongside
 * their first membership document (`approveAccount` in
 * `account_approval.ts`). Because a `siteManager`/`foreman` reviewer may
 * themselves hold more than one membership, "the organization this reviewer
 * acts in" can no longer be read off a single profile field: every callable
 * here that acts within an organization requires an explicit
 * `organizationId` argument from such a reviewer, and [requireApprover]
 * verifies server-side that the caller holds an ACTIVE membership in that
 * specific organization with a role authorized for the action. `admin` is
 * unaffected — still organization-less, still "any organization, always
 * explicit" — no behavior change for Admin.
 *
 * THE APPROVAL HIERARCHY (PROJECT_CONTEXT.md §16)
 *
 * The caller's own role — `platformRole` on the profile for `admin`, or the
 * `role` on their membership document for the organization named by the
 * request otherwise (see [Approver]/[requireApprover]):
 *
 *  - `admin` may approve/assign `siteManager` (or reinstate any account) for
 *    anyone, in any organization.
 *  - `siteManager` may approve/assign `foreman` only, within the
 *    organization(s) they manage — see `organizations/{orgId}.managedBy` in
 *    `organization_callable.ts`, plus any organization they hold an active
 *    `siteManager` membership in.
 *  - `foreman` may approve/assign `worker` only, within their own assigned
 *    site(s) in the organization they are acting within (their membership's
 *    own `siteIds` intersecting the target's assigned site).
 *  - `worker` has no review authority at all.
 *
 * No one may grant a role equal to or above their own — see `grantableRoles`
 * in `account_approval.ts`, which encodes this directly: there is no entry
 * that lists its own role or anything above it.
 *
 * `admin` is the one platform-level exception to "organization-scoped
 * reviewer": it has no membership of its own to default to. When granting
 * `siteManager` (the only role an admin ever grants), `organizationId` is
 * OPTIONAL — an Admin approving a colleague they know by name typically has
 * no way to know which of possibly several organizations that person
 * operates in, so the new Site Manager is approved with no organization yet
 * and creates (or is assigned into) one afterward via `createOrganization`,
 * which creates their first membership document at that point
 * (PROJECT_CONTEXT.md §12/§16/§18). Admin MAY still supply `organizationId`
 * explicitly if they do know it (e.g. approving into an organization that
 * already exists). Every other reviewer role has its acting organization
 * resolved from an explicit `organizationId` request argument, verified
 * against a real active membership — never assumed from a stored scalar.
 *
 * WHY THE CHECK LIVES HERE AND NOT IN firestore.rules
 *
 * Approval is not a single field write — it is a conditional multi-document
 * transition (verify the target is pending, create their first membership
 * document alongside activating the profile, stamp the audit trail, disable
 * the Auth account on rejection) with an audit-log write beside it.
 * Expressing that in the rules language would mean a second, independent
 * implementation of the same authorization decision that could silently
 * drift from this one. Instead, `firestore.rules` continues to deny every
 * client write to `accountStatus`, `platformRole`, and anything under
 * `users/{uid}/memberships/{organizationId}` outright, and these callables —
 * which run on the Admin SDK and so bypass rules — are the only path
 * through.
 *
 * WHAT A REVIEWER CANNOT DO
 *
 * - Approve into, or act within, any organization other than one they
 *   actually manage/hold an authorized ACTIVE membership in — unless they
 *   are `admin`, the one role with no "own organization" to restrict them
 *   to. A `siteManager`'s managed organizations are read from `organizations`
 *   records they manage (`managedBy` array — see `organization_callable.ts`)
 *   PLUS their own active `siteManager` memberships, never from the request
 *   payload alone.
 * - Act on their own account: the target uid is compared against the
 *   caller's uid and refused if equal, before anything else runs. This is
 *   the only path in the app that can change `accountStatus`, create a
 *   membership, or toggle a membership's `status`, so this one check is what
 *   makes "cannot approve, reject, suspend, or activate yourself, and cannot
 *   change your own role or organization" true everywhere — including for
 *   the Admin.
 * - Grant a role they could not themselves hold as a reviewer. See
 *   `grantableRoles` in `account_approval.ts`.
 * - Act on an account that is not `pending` through the three review
 *   callables: re-homing an already-active user into another organization is
 *   [addOrganizationMembership] instead, and resurrecting a rejected account
 *   is not reachable from any of them.
 * - Suspend, reinstate, or list a user outside their own acting
 *   organization's scope — enforced by
 *   `requireSameOrganizationMembershipTarget` for the ACCOUNT-level
 *   callables (`listOrganizationUsers`, `suspendActiveAccount`,
 *   `reinstateSuspendedAccount`) and equivalently within
 *   `membershipStatusCallable`/`addOrganizationMembership` for the
 *   MEMBERSHIP-level ones. `admin` is exempt, as everywhere else.
 * - Learn anything from a refusal: every authorization failure returns the
 *   same opaque `permission-denied`.
 */

import {FieldValue, getFirestore} from "firebase-admin/firestore";
import {HttpsError, CallableRequest, onCall} from "firebase-functions/v2/https";
import {
  AccountStatus,
  AppRole,
  OfficerTitle,
  SAFETY_OFFICER_ROLE,
  WorkerTypeValue,
  addMembership,
  approveAccount,
  canReviewPendingAccounts,
  denyAccount,
  grantableRoles,
  isAppRole,
  isOfficerTitle,
  isWorkerType,
  reinstateAccount,
} from "./account_approval";
import {requireSafetyOversightRead} from "./safety_oversight";
import {prepareInductionBreaks} from "./induction_breaks";
import {legacyManagedByGrants} from "./legacy_managed_by";

/**
 * The single refusal returned for every authorization failure.
 *
 * Deliberately one shared, contentless error: distinguishing "you are not an
 * approver" from "your account is not active" from "you have no organization"
 * would tell an unauthorized caller which condition to attack next.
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
 * An authorized approver: their uid, role, and the ONE organization they are
 * acting within for this call.
 *
 * `organizationId` is null only for `admin`, who has no fixed organization
 * of their own — see [resolveTargetOrganization], the only place that reads
 * a caller-supplied organization at all, and only for this one role. For a
 * `siteManager`/`foreman` — who may hold several memberships — this is NOT
 * simply "their org": it is the specific organization named by the request's
 * `organizationId` argument, verified to be one they hold an ACTIVE,
 * authorized-role membership in (see [requireApprover]). A caller with two
 * memberships must therefore say which one they are acting in for every
 * call; there is no implicit "the" organization for them any more.
 *
 * `siteIds` is populated only for a `foreman` approver, whose approval
 * authority (granting `worker`) is scoped to their own assigned site(s)
 * within THIS organization rather than their whole organization — see
 * [requireApprover] and [requireGrantWithinScope].
 */
interface Approver {
  uid: string;
  role: AppRole;
  organizationId: string | null;
  siteIds: string[];
}

/**
 * Reads and validates the `organizationId` argument required of any
 * `siteManager`/`foreman` caller (who may hold several memberships and so
 * must say which organization they are acting in). Not used for `admin`,
 * who is org-less by construction — see [resolveTargetOrganization].
 *
 * @param {CallableRequest} request the incoming callable request.
 * @return {string} the requested organization id.
 */
function requireRequestOrganizationId(request: CallableRequest): string {
  const organizationId = (request.data ?? {}).organizationId;
  if (typeof organizationId !== "string" || !organizationId) {
    throw new HttpsError(
      "invalid-argument",
      "organizationId is required."
    );
  }
  return organizationId;
}

/**
 * Reads the optional `organizationId` argument, or null if absent/blank —
 * the non-throwing counterpart to [requireRequestOrganizationId], for a
 * caller (only [listPendingApprovals] today) whose review authority does
 * not need to be confined to one specific organization.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @return {string | null} the requested organization id, or null.
 */
function optionalRequestOrganizationId(
  request: CallableRequest
): string | null {
  const organizationId = (request.data ?? {}).organizationId;
  return typeof organizationId === "string" && organizationId ?
    organizationId :
    null;
}

/**
 * Loads the caller's own membership document for [organizationId], or null
 * if none exists.
 *
 * @param {string} uid the caller's own uid.
 * @param {string} organizationId the organization to check.
 * @return {Promise<Record<string, unknown> | null>} the membership data, or
 * null.
 */
async function loadOwnMembership(
  uid: string,
  organizationId: string
): Promise<Record<string, unknown> | null> {
  const snapshot = await getFirestore()
    .doc(`users/${uid}/memberships/${organizationId}`)
    .get();
  const data = snapshot.data();
  return snapshot.exists && data ? data : null;
}

/**
 * Resolves the organization(s) a `siteManager` approver manages, for
 * confining their review authority. A `siteManager` manages every
 * organization whose `organizations/{orgId}.managedBy` array contains their
 * uid, PLUS every organization they hold an active `siteManager` membership
 * in (covering a `siteManager` who was approved into an organization someone
 * else created, e.g. by an `admin`, rather than one they created themselves
 * via `createOrganization`).
 *
 * @param {string} uid the site manager's own uid.
 * @return {Promise<string[]>} the organization ids they manage.
 */
async function resolveManagedOrganizationIds(uid: string): Promise<string[]> {
  const [orgSnapshot, membershipSnapshot] = await Promise.all([
    getFirestore()
      .collection("organizations")
      .where("managedBy", "array-contains", uid)
      .get(),
    getFirestore()
      .collection(`users/${uid}/memberships`)
      .where("role", "==", "siteManager")
      .where("status", "==", "active")
      .get(),
  ]);
  const managed = new Set(membershipSnapshot.docs.map((doc) => doc.id));
  // Organizations reached ONLY through the legacy `managedBy` list are
  // still granted until its removal is approved, but logged — see
  // `legacy_managed_by.ts`.
  orgSnapshot.docs
    .filter((doc) => !managed.has(doc.id))
    .forEach((doc) => {
      if (
        legacyManagedByGrants(
          doc.id,
          doc.data(),
          uid,
          "resolveManagedOrganizationIds"
        )
      ) {
        managed.add(doc.id);
      }
    });
  return Array.from(managed);
}

/**
 * Authorizes the caller as an approver acting within a specific
 * organization, or throws.
 *
 * Every condition is checked server-side against the caller's own stored
 * profile and membership documents — nothing here trusts the request
 * payload or the client's session state, except for WHICH organization a
 * multi-membership caller (`siteManager`/`foreman`) intends to act in, which
 * is necessarily a request argument now that a caller may hold several. That
 * argument is never trusted blindly: it is used only to look up the
 * caller's OWN membership document, and the call is refused unless that
 * membership is `active` and its `role` is one authorized to review pending
 * accounts.
 *
 * `admin` is exempt from the organization argument entirely — it is not
 * scoped to any organization to begin with, and [resolveTargetOrganization]
 * is the only place its own, separate, optional `organizationId` is
 * consulted.
 *
 * A `siteManager`/`foreman` caller ordinarily MUST say which of their
 * (possibly several) memberships they are acting in — every callable here
 * except one goes on to write into, or read something scoped to, that one
 * organization. [listPendingApprovals] is the exception: the pending queue
 * itself has no organization (nobody has been assigned one yet), so it only
 * needs to confirm the caller holds SOME active, review-authorized
 * membership, not which one — [organizationRequired] lets that one caller
 * opt out of the argument requirement. When omitted, the caller may still
 * supply `organizationId` to narrow which membership is checked (relevant
 * only if that specific membership's role/status differs from another one
 * they hold); if they don't, any one active review-authorized membership
 * satisfies the check.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @param {boolean} organizationRequired whether a non-admin caller must
 * supply `organizationId`. Defaults to `true`, matching every caller except
 * [listPendingApprovals].
 * @return {Promise<Approver>} the authorized caller's uid, role and scope.
 */
async function requireApprover(
  request: CallableRequest,
  organizationRequired = true
): Promise<Approver> {
  const uid = request.auth?.uid;
  if (!uid) throw denied();

  const snapshot = await getFirestore().doc(`users/${uid}`).get();
  const profile = snapshot.data();
  if (!snapshot.exists || !profile) throw denied();
  if (profile.accountStatus !== "active") throw denied();

  if (profile.platformRole === "admin") {
    return {uid, role: "admin", organizationId: null, siteIds: []};
  }

  const organizationId = organizationRequired ?
    requireRequestOrganizationId(request) :
    optionalRequestOrganizationId(request);

  if (organizationId !== null) {
    const membership = await loadOwnMembership(uid, organizationId);
    if (!membership) throw denied();
    if (membership.status !== "active") throw denied();

    const role = membership.role;
    if (!isAppRole(role) || !canReviewPendingAccounts(role)) throw denied();

    const siteIds: string[] = Array.isArray(membership.siteIds) ?
      membership.siteIds.filter(
        (id: unknown): id is string => typeof id === "string"
      ) :
      [];

    return {uid, role, organizationId, siteIds};
  }

  // organizationRequired is false and none was supplied: fall back to any
  // one of the caller's own active, review-authorized memberships — only
  // reachable by listPendingApprovals, which does not act within a specific
  // organization at all.
  const membershipSnapshot = await getFirestore()
    .collection(`users/${uid}/memberships`)
    .where("status", "==", "active")
    .get();

  for (const doc of membershipSnapshot.docs) {
    const membership = doc.data();
    const role = membership.role;
    if (isAppRole(role) && canReviewPendingAccounts(role)) {
      const siteIds: string[] = Array.isArray(membership.siteIds) ?
        membership.siteIds.filter(
          (id: unknown): id is string => typeof id === "string"
        ) :
        [];
      return {uid, role, organizationId: doc.id, siteIds};
    }
  }

  throw denied();
}

/**
 * The platform's default organization — the one every newly approved
 * person belongs to unless the approver deliberately chooses another
 * (e.g. the Demo organization for test accounts). Flagged on the
 * organization document itself (`isDefaultOrganization: true` — JV ALMA
 * C.I.S. in production), so rollout never needs a code change and an
 * Admin can never approve hundreds of users into the wrong place one
 * pick at a time. Null when no organization carries the flag (the
 * pre-rollout behaviour: an Admin naming no organization approves a
 * Site Manager org-less, and every other grant still requires one).
 *
 * @return {Promise<string | null>} the default organization id, or null.
 */
async function resolveDefaultOrganizationId(): Promise<string | null> {
  const snapshot = await getFirestore().collection("organizations")
    .where("isDefaultOrganization", "==", true)
    .limit(1)
    .get();
  return snapshot.empty ? null : snapshot.docs[0].id;
}

/**
 * Resolves the organization an approval targets, or null.
 *
 * For a `siteManager`/`foreman` reviewer, this is always the organization
 * they authenticated as an approver for (see [requireApprover]) — the same
 * value, never re-read from the request a second time, so there is no
 * opportunity for the organization checked at authorization time to differ
 * from the one written. `admin` has no organization of its own; it MAY
 * supply `organizationId` explicitly (e.g. to stand up a brand-new
 * organization's first Site Manager by naming an id that does not exist yet
 * — `approveAccount` creates the membership document with no separate
 * organization document required), but when it names none the platform's
 * default organization applies ([resolveDefaultOrganizationId] — JV ALMA
 * C.I.S. in production), so an Admin approving hundreds of new joiners
 * never has to pick the same organization hundreds of times. Only when
 * NO organization is flagged default does the old behaviour remain: a
 * `siteManager` grant proceeds org-less (the organization is then the
 * Site Manager's own to create afterward via `createOrganization`, not
 * the Admin's to guess — PROJECT_CONTEXT.md §12/§16/§18), and every
 * other grant still requires an organization, since only `admin` is
 * ever org-less.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @param {Approver} approver the authorized, reviewing caller.
 * @param {AppRole} role the role being granted.
 * @return {Promise<string | null>} the organization to assign, or null.
 */
async function resolveTargetOrganization(
  request: CallableRequest,
  approver: Approver,
  role: AppRole
): Promise<string | null> {
  if (approver.organizationId !== null) return approver.organizationId;

  const organizationId = (request.data ?? {}).organizationId;
  if (typeof organizationId === "string" && organizationId) {
    return organizationId;
  }
  const fallback = await resolveDefaultOrganizationId();
  if (fallback !== null) return fallback;
  if (role === "siteManager") return null;
  throw new HttpsError(
    "invalid-argument",
    "organizationId is required."
  );
}

/**
 * Reads and validates the `role` argument of the approval callable.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @param {Approver} approver the authorized, reviewing caller.
 * @return {AppRole} the validated role to assign.
 */
function targetRole(request: CallableRequest, approver: Approver): AppRole {
  const role = (request.data ?? {}).role;
  if (!isAppRole(role)) {
    throw new HttpsError("invalid-argument", "A valid role is required.");
  }
  if (!grantableRoles(approver.role).includes(role)) {
    // Same opaque refusal as every other authorization failure — a caller
    // attempting to escalate learns nothing about which roles it may grant.
    throw denied();
  }
  return role;
}

/**
 * Reads and validates the optional `workerType` argument of the approval
 * callable.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @return {WorkerTypeValue | null} the validated worker type, or null.
 */
function targetWorkerType(request: CallableRequest): WorkerTypeValue | null {
  const workerType = (request.data ?? {}).workerType;
  if (workerType === undefined || workerType === null) return null;
  if (!isWorkerType(workerType)) {
    throw new HttpsError("invalid-argument", "workerType is not recognised.");
  }
  return workerType;
}

/**
 * Reads the optional `officerTitle` argument; it applies only to a Safety
 * Officer.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @param {unknown} role the role being granted.
 * @return {OfficerTitle | null} the title, or null.
 */
function targetOfficerTitle(request: CallableRequest, role: unknown):
  OfficerTitle | null {
  const title = (request.data ?? {}).officerTitle;
  if (title === undefined || title === null) return null;
  if (role !== SAFETY_OFFICER_ROLE || !isOfficerTitle(title)) {
    throw new HttpsError("invalid-argument", "officerTitle is not valid.");
  }
  return title;
}

/**
 * Admin only: sets whether a Safety Officer is shown as the SSHO or the
 * Site Engineer. It changes no permission.
 */
export const setOfficerTitle = onCall(async (request) => {
  const actorUid = request.auth?.uid;
  if (!actorUid) throw denied();
  const db = getFirestore();
  const actor = (await db.doc(`users/${actorUid}`).get()).data();
  if (actor?.accountStatus !== "active" || actor.platformRole !== "admin") {
    throw denied();
  }
  const uid = targetUid(request);
  const organizationId = requireRequestOrganizationId(request);
  const officerTitle = targetOfficerTitle(request, SAFETY_OFFICER_ROLE);
  if (!officerTitle) {
    throw new HttpsError("invalid-argument", "officerTitle is required.");
  }
  const ref = db.doc(`users/${uid}/memberships/${organizationId}`);
  await db.runTransaction(async (transaction) => {
    const membership = (await transaction.get(ref)).data();
    if (membership?.role !== SAFETY_OFFICER_ROLE) {
      throw new HttpsError("failed-precondition",
        "Only a Safety Officer has this title.");
    }
    transaction.update(ref, {officerTitle,
      updatedAt: FieldValue.serverTimestamp()});
    transaction.set(db.collection("audit_logs").doc(), {
      organizationId, actorUid, action: "membership.officerTitleSet",
      targetCollection: "users", targetDocId: uid,
      metadata: {organizationId, officerTitle,
        previousTitle: membership.officerTitle ?? null},
      createdAt: FieldValue.serverTimestamp(),
    });
  });
  return {uid, organizationId, officerTitle};
});

/**
 * Reads and validates the optional `siteIds` argument, used when granting a
 * `worker` (or, incidentally, harmlessly ignored for other roles). Defaults
 * to an empty array.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @return {string[]} the validated site ids.
 */
function requestSiteIds(request: CallableRequest): string[] {
  const siteIds = (request.data ?? {}).siteIds;
  if (siteIds === undefined) return [];
  if (
    !Array.isArray(siteIds) ||
    !siteIds.every((id) => typeof id === "string" && id)
  ) {
    throw new HttpsError(
      "invalid-argument",
      "siteIds must be an array of ids."
    );
  }
  return siteIds;
}

/**
 * Reads and validates the `uid` argument of a decision callable.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @return {string} the target uid.
 */
function targetUid(request: CallableRequest): string {
  const uid = (request.data ?? {}).uid;
  if (typeof uid !== "string" || !uid) {
    throw new HttpsError("invalid-argument", "A user id is required.");
  }
  return uid;
}

/**
 * Reads and validates the optional `accountStatus` argument of
 * `listOrganizationUsers`. Defaults to `"active"` — the common case — and
 * refuses `"pending"`, which is served by `listPendingApprovals` instead.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @return {Exclude<AccountStatus, "pending">} the validated status to list.
 */
function targetListStatus(
  request: CallableRequest
): Exclude<AccountStatus, "pending"> {
  const status = (request.data ?? {}).accountStatus;
  if (status === undefined) return "active";
  if (status === "active" || status === "suspended" || status === "rejected") {
    return status;
  }
  throw new HttpsError(
    "invalid-argument",
    "accountStatus must be active, suspended or rejected."
  );
}

/**
 * Loads a target profile and confirms it is awaiting review.
 *
 * Checked here as well as inside `approveAccount` so that rejection — whose
 * underlying `denyAccount` accepts any current status, because it also serves
 * suspension of active users from the operator script — cannot be used
 * through this path to reject an already-active colleague.
 *
 * @param {string} uid the account being acted on.
 * @return {Promise<Record<string, unknown>>} the target's profile data.
 */
async function requirePendingTarget(
  uid: string
): Promise<Record<string, unknown>> {
  const snapshot = await getFirestore().doc(`users/${uid}`).get();
  const profile = snapshot.data();
  if (!snapshot.exists || !profile) {
    throw new HttpsError("not-found", "That account no longer exists.");
  }
  if (profile.accountStatus !== "pending") {
    throw new HttpsError(
      "failed-precondition",
      "That account has already been reviewed."
    );
  }
  return profile;
}

/**
 * For a `siteManager` approver granting `foreman`, confirms
 * [organizationId] is one they manage. For a `foreman` approver granting
 * `worker`, confirms the target's requested site(s) — read from the
 * `siteIds` request argument, defaulting to the approver's own first site —
 * intersect the approver's own assigned sites. `admin` and any approval
 * that is not organization/site-scoped by this hierarchy pass through
 * untouched.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @param {Approver} approver the authorized, reviewing caller.
 * @param {AppRole} role the role being granted.
 * @param {string | null} organizationId the resolved target organization,
 * or null (only possible for an `admin` approving a `siteManager` with no
 * organization yet — see [resolveTargetOrganization]).
 * @return {Promise<void>} resolves when the scope check passes.
 */
async function requireGrantWithinScope(
  request: CallableRequest,
  approver: Approver,
  role: AppRole,
  organizationId: string | null
): Promise<void> {
  if (approver.role === "admin") return;

  if (approver.role === "siteManager") {
    // Only an org-less `admin` can produce a null organizationId (see
    // [resolveTargetOrganization]); a siteManager approver always has one
    // (requireApprover refuses otherwise), so this is unreachable in
    // practice — checked explicitly rather than asserted, fail-closed.
    if (organizationId === null) throw denied();
    const managedOrgIds = await resolveManagedOrganizationIds(approver.uid);
    if (!managedOrgIds.includes(organizationId)) throw denied();
    return;
  }

  if (approver.role === "foreman" && role === "worker") {
    // A Foreman's approval authority is confined to their own assigned
    // site(s) (PROJECT_CONTEXT.md §16). requireApprover already refused a
    // Foreman with no organization; here we additionally require they have
    // at least one assigned site to approve a worker into, and that any
    // explicitly requested siteId is one of theirs.
    if (approver.siteIds.length === 0) throw denied();
    const requestedSiteId = (request.data ?? {}).siteId;
    if (requestedSiteId !== undefined) {
      if (
        typeof requestedSiteId !== "string" ||
        !approver.siteIds.includes(requestedSiteId)
      ) {
        throw denied();
      }
    }
  }
}

/**
 * Refuses a person who must never become a Safety Officer as-is: one whose
 * profile carries any `platformRole` (an `admin`, or a provisional
 * org-less `siteManager` — `organization_callable.ts`'s
 * `requireActiveCaller` still treats that marker as Site Manager standing),
 * or one listed in the organization's `managedBy` (which
 * `requireOrganizationScopedManager` honours as Site Manager authority
 * regardless of membership role). Either would leave the Safety Officer
 * holding Site Manager powers through a side door, so the grant is refused
 * and an Admin must clear that standing first, deliberately.
 *
 * @param {string} uid the person being made a Safety Officer.
 * @param {Record<string, unknown> | undefined} profile their profile.
 * @param {Record<string, unknown> | undefined} organization the target
 * organization document.
 */
function refuseIneligibleSafetyOfficer(
  uid: string,
  profile: Record<string, unknown> | undefined,
  organization: Record<string, unknown> | undefined
): void {
  if (profile?.platformRole !== undefined && profile?.platformRole !== null) {
    throw new HttpsError(
      "failed-precondition",
      "That account holds a platform role and cannot also be a Safety " +
        "Officer."
    );
  }
  const managedBy = organization?.managedBy;
  if (Array.isArray(managedBy) && managedBy.includes(uid)) {
    throw new HttpsError(
      "failed-precondition",
      "That person is listed as a manager of this organization. Remove " +
        "them as a manager before making them a Safety Officer."
    );
  }
}

/**
 * Validates a grant of the `safetyOfficer` role (via approval or a new
 * membership) beyond the hierarchy check [targetRole] already made: the
 * organization must be named and must exist, no site ids may be assigned
 * (the role's scope is the whole organization), and the person must not
 * carry another standing that would confer Site Manager authority — see
 * [refuseIneligibleSafetyOfficer].
 *
 * @param {string} uid the person being made a Safety Officer.
 * @param {string | null} organizationId the organization they join.
 * @param {string[]} siteIds the site ids the request asked to assign.
 * @return {Promise<void>} resolves when the grant may proceed.
 */
async function requireSafetyOfficerGrantable(
  uid: string,
  organizationId: string | null,
  siteIds: readonly string[]
): Promise<void> {
  if (siteIds.length > 0) {
    throw new HttpsError(
      "invalid-argument",
      "A Safety Officer covers every site in the organization, so no site " +
        "may be assigned."
    );
  }
  if (organizationId === null) {
    throw new HttpsError("invalid-argument", "organizationId is required.");
  }
  const [orgSnapshot, userSnapshot] = await Promise.all([
    getFirestore().doc(`organizations/${organizationId}`).get(),
    getFirestore().doc(`users/${uid}`).get(),
  ]);
  if (!orgSnapshot.exists) {
    throw new HttpsError("not-found", "That organization does not exist.");
  }
  refuseIneligibleSafetyOfficer(uid, userSnapshot.data(), orgSnapshot.data());
}

/**
 * Refuses a non-Admin reviewer acting on the account or membership of
 * anyone holding a `safetyOfficer` membership in ANY organization. Only an
 * Admin may suspend or reinstate a Safety Officer: a Site Manager (whose
 * projects she oversees) or a Foreman must not be able to switch her off —
 * and an ACCOUNT-level suspension would switch off every membership she
 * holds, so the check covers all of them, not just the reviewer's own
 * organization.
 *
 * @param {string} uid the account being acted on.
 * @param {Approver} approver the authorized, reviewing caller.
 * @return {Promise<void>} resolves when the action may proceed.
 */
async function refuseNonAdminOnSafetyOfficer(
  uid: string,
  approver: Approver
): Promise<void> {
  if (approver.role === "admin") return;
  const snapshot = await getFirestore()
    .collection(`users/${uid}/memberships`)
    .where("role", "==", SAFETY_OFFICER_ROLE)
    .limit(1)
    .get();
  if (!snapshot.empty) throw denied();
}

/** A pending account as shown in the approvals inbox. */
interface PendingAccount {
  uid: string;
  name: string;
  email: string;
  phone: string | null;
  createdAt: string | null;
}

/**
 * Lists the accounts awaiting review.
 *
 * Pending accounts have no `organizationId` yet — nobody has decided which
 * organization they belong to, which is precisely what is being asked. The
 * queue is therefore a shared inbox across reviewers rather than an
 * org-scoped list, and `requireApprover`'s role check is the whole of what
 * keeps it private. The projection is deliberately narrow: only what the
 * approval decision needs is returned, never the whole document.
 */
export const listPendingApprovals = onCall(async (request) => {
  await requireApprover(request, false);

  const snapshot = await getFirestore()
    .collection("users")
    .where("accountStatus", "==", "pending")
    .get();

  const accounts: PendingAccount[] = snapshot.docs.map((doc) => {
    const data = doc.data();
    const createdAt = data.createdAt;
    return {
      uid: doc.id,
      name: typeof data.name === "string" ? data.name : "",
      email: typeof data.email === "string" ? data.email : "",
      phone: typeof data.phone === "string" ? data.phone : null,
      createdAt: createdAt?.toDate ?
        createdAt.toDate().toISOString() :
        null,
    };
  });

  return {accounts};
});

/**
 * Approves a pending account into an organization, assigning the requested
 * role and worker type.
 *
 * For every reviewer except `admin`, the organization is the caller's own,
 * read from their profile — there is no parameter for it. `admin` has no
 * organization of its own and must supply `organizationId` explicitly (see
 * [resolveTargetOrganization]). `role` is required and validated against
 * what the caller's own role is authorized to grant (see [grantableRoles]),
 * further scoped by [requireGrantWithinScope]; `workerType` is optional.
 */
export const approvePendingAccount = onCall(async (request) => {
  const approver = await requireApprover(request);
  const uid = targetUid(request);

  // Checked before reading the role/workerType/organizationId arguments so a
  // self-approval attempt is refused uniformly regardless of payload shape.
  if (uid === approver.uid) {
    throw new HttpsError(
      "failed-precondition",
      "You cannot act on your own account."
    );
  }

  const role = targetRole(request, approver);
  const workerType = targetWorkerType(request);
  const organizationId =
    await resolveTargetOrganization(request, approver, role);

  const siteIds = requestSiteIds(request);

  await requirePendingTarget(uid);
  await requireGrantWithinScope(request, approver, role, organizationId);
  if (role === SAFETY_OFFICER_ROLE) {
    await requireSafetyOfficerGrantable(uid, organizationId, siteIds);
  }
  await approveAccount({
    uid,
    organizationId,
    role,
    workerType,
    siteIds,
    approvedBy: approver.uid,
    officerTitle: targetOfficerTitle(request, role),
  });

  return {uid, accountStatus: "active", role, organizationId};
});

/**
 * Rejects a pending account.
 *
 * Rejection is a status, not a deletion: the profile is retained and the
 * Firebase Auth account disabled by `denyAccount`.
 */
export const rejectPendingAccount = onCall(async (request) => {
  const approver = await requireApprover(request);
  const uid = targetUid(request);

  if (uid === approver.uid) {
    throw new HttpsError(
      "failed-precondition",
      "You cannot act on your own account."
    );
  }

  await requirePendingTarget(uid);
  await denyAccount({uid, status: "rejected", actorUid: approver.uid});

  return {uid, accountStatus: "rejected"};
});

/**
 * Loads a target's membership document within the reviewer's ONE acting
 * organization (`approver.organizationId`) and confirms the reviewer is
 * authorized to act on it there — i.e. the target actually has a membership
 * in that organization, and (for `siteManager`/`foreman`) the reviewer's own
 * scope covers it. `admin` is exempt, exactly as it is everywhere else: it
 * has no organization to be confined to, and may act on any target uid.
 *
 * Approval (`requirePendingTarget`) never needed this: a pending account has
 * no membership yet, so there is nothing to match.
 *
 * @param {string} uid the account being acted on.
 * @param {Approver} approver the authorized, reviewing caller, already
 * resolved to the one organization they are acting within.
 * @return {Promise<Record<string, unknown>>} the target's membership data,
 * or an empty object for `admin` (who is not organization-scoped).
 */
async function requireSameOrganizationMembershipTarget(
  uid: string,
  approver: Approver
): Promise<Record<string, unknown>> {
  if (approver.role === "admin") return {};
  if (approver.organizationId === null) throw denied();

  const membership = await loadOwnMembershipOf(uid, approver.organizationId);
  if (!membership) {
    throw new HttpsError("not-found", "That membership does not exist.");
  }

  // Only an Admin may suspend/reinstate a Safety Officer — see
  // [refuseNonAdminOnSafetyOfficer]. Checked before any role-specific
  // branch so no reviewer shape can reach one.
  await refuseNonAdminOnSafetyOfficer(uid, approver);

  if (approver.role === "siteManager") {
    const managedOrgIds = await resolveManagedOrganizationIds(approver.uid);
    if (!managedOrgIds.includes(approver.organizationId)) throw denied();
    return membership;
  }

  if (approver.role === "foreman") {
    // A Foreman may only act on accounts within their own site(s), within
    // the organization they are acting in.
    const targetSiteIds: string[] = Array.isArray(membership.siteIds) ?
      membership.siteIds.filter(
        (id: unknown): id is string => typeof id === "string"
      ) :
      [];
    const sharesSite = targetSiteIds.some((id) =>
      approver.siteIds.includes(id));
    if (!sharesSite) throw denied();
    return membership;
  }

  throw denied();
}

/**
 * Loads uid's own membership document for [organizationId] — the same shape
 * as [loadOwnMembership], but named distinctly since here it is the TARGET's
 * membership being loaded, not the caller's own.
 *
 * @param {string} uid the target account's uid.
 * @param {string} organizationId the organization to check.
 * @return {Promise<Record<string, unknown> | null>} the membership data, or
 * null.
 */
async function loadOwnMembershipOf(
  uid: string,
  organizationId: string
): Promise<Record<string, unknown> | null> {
  return loadOwnMembership(uid, organizationId);
}

/** A row in `listOrganizationUsers` — one person, one organization. */
interface OrganizationUserRow {
  uid: string;
  name: string;
  email: string;
  phone: string | null;
  accountStatus: string;
  organizationId: string;
  role: string | null;
  workerType: string | null;
  officerTitle: string | null;
  trade: string | null;
  siteIds: string[];
  membershipStatus: string;
  createdAt: string | null;
}

/**
 * Lists the users belonging to the reviewer's ONE acting organization (or,
 * for `admin`, every organization), optionally narrowed to one
 * `accountStatus`.
 *
 * This is the read side of user management: the approvals inbox
 * (`listPendingApprovals`) only ever returns `pending` accounts, so the
 * Active Users / Suspended & Rejected Users lists need their own query. It
 * is now a query over the `memberships` collection group rather than
 * `users` directly, since role/workerType/siteIds live there — a person
 * with two memberships in different organizations shows up once per
 * organization they belong to (never twice for the same organization),
 * each row carrying that organization's own role/status. `accountStatus`
 * (account-level) still defaults to `"active"` when omitted, but a person
 * whose account itself is not that status is filtered out after the join
 * back to their profile — membership `status` and account `accountStatus`
 * are independent, and this list is scoped by the account-level field, to
 * match its historical meaning ("who is in the active/suspended/rejected
 * account queue"), with `membershipStatus` returned alongside for the
 * per-organization state.
 */
export const listOrganizationUsers = onCall(async (request) => {
  // PHASE 2 (Safety Officer): a narrow, READ-ONLY path, taken only when the
  // caller's own membership in the requested organization is a Safety
  // Officer one. It lists ACTIVE accounts of THAT organization only, with
  // phone numbers withheld (names, roles and sites are what oversight
  // screens need), and is fully re-validated by requireSafetyOversightRead.
  // It confers none of the reviewer powers below — the Safety Officer
  // remains unable to approve, suspend or reinstate anyone.
  const requestedOrganizationId = optionalRequestOrganizationId(request);
  const callerUid = request.auth?.uid;
  if (requestedOrganizationId !== null && callerUid) {
    const ownMembership = await loadOwnMembership(
      callerUid,
      requestedOrganizationId
    );
    if (ownMembership?.role === SAFETY_OFFICER_ROLE) {
      await requireSafetyOversightRead(request, requestedOrganizationId);
      if (targetListStatus(request) !== "active") throw denied();
      return {
        users: await organizationUserRows(
          requestedOrganizationId,
          "active",
          {includePhone: false}
        ),
      };
    }
  }

  const approver = await requireApprover(request);
  const status = targetListStatus(request);
  return {
    users: await organizationUserRows(approver.organizationId, status, {
      includePhone: true,
    }),
  };
});

/**
 * Builds [listOrganizationUsers]'s rows: every membership of
 * [organizationId] (or of every organization, when null — Admin only),
 * joined to its profile and narrowed to profiles whose `accountStatus` is
 * [status].
 *
 * @param {string | null} organizationId the organization to list, or null
 * for every organization.
 * @param {string} status the account status to keep.
 * @param {object} options projection options.
 * @param {boolean} options.includePhone whether to return phone numbers.
 * @return {Promise<OrganizationUserRow[]>} the rows.
 */
async function organizationUserRows(
  organizationId: string | null,
  status: Exclude<AccountStatus, "pending">,
  options: {includePhone: boolean}
): Promise<OrganizationUserRow[]> {
  let query: FirebaseFirestore.Query = getFirestore().collectionGroup(
    "memberships"
  );
  if (organizationId !== null) {
    query = query.where("organizationId", "==", organizationId);
  }
  const membershipSnapshot = await query.get();

  const rows: OrganizationUserRow[] = [];
  await Promise.all(membershipSnapshot.docs.map(async (doc) => {
    // Collection-group membership docs live at
    // users/{uid}/memberships/{organizationId}; the owning uid is the
    // parent-of-parent segment.
    const uid = doc.ref.parent.parent?.id;
    if (!uid) return;

    const membership = doc.data();
    const organizationId = typeof membership.organizationId === "string" ?
      membership.organizationId :
      doc.id;

    const userSnapshot = await getFirestore().doc(`users/${uid}`).get();
    const profile = userSnapshot.data();
    if (!userSnapshot.exists || !profile) return;
    if (profile.accountStatus !== status) return;

    rows.push({
      uid,
      name: typeof profile.name === "string" ? profile.name : "",
      email: typeof profile.email === "string" ? profile.email : "",
      phone: options.includePhone && typeof profile.phone === "string" ?
        profile.phone :
        null,
      accountStatus: status,
      organizationId,
      role: typeof membership.role === "string" ? membership.role : null,
      workerType: typeof membership.workerType === "string" ?
        membership.workerType :
        null,
      officerTitle: isOfficerTitle(membership.officerTitle) ?
        membership.officerTitle : null,
      trade: typeof membership.trade === "string" ? membership.trade : null,
      siteIds: Array.isArray(membership.siteIds) ?
        membership.siteIds.filter((id: unknown) => typeof id === "string") :
        [],
      membershipStatus: typeof membership.status === "string" ?
        membership.status :
        "active",
      createdAt: profile.createdAt?.toDate ?
        profile.createdAt.toDate().toISOString() :
        null,
    });
  }));

  return rows;
}

/**
 * Suspends an active account, withdrawing its operational access without
 * deleting it. ACCOUNT-level: this touches `accountStatus` alone, not any
 * individual membership's own `status` — see [suspendMembership] for the
 * per-organization equivalent.
 *
 * Confined to the reviewer's own acting organization (see
 * [requireSameOrganizationMembershipTarget]) and, like every other decision
 * callable, refuses a reviewer acting on their own account — an Admin
 * cannot suspend themselves any more than a Site Manager can.
 */
export const suspendActiveAccount = onCall(async (request) => {
  const approver = await requireApprover(request);
  const uid = targetUid(request);

  if (uid === approver.uid) {
    throw new HttpsError(
      "failed-precondition",
      "You cannot act on your own account."
    );
  }

  const userSnapshot = await getFirestore().doc(`users/${uid}`).get();
  const profile = userSnapshot.data();
  if (!userSnapshot.exists || !profile) {
    throw new HttpsError("not-found", "That account no longer exists.");
  }
  await requireSameOrganizationMembershipTarget(uid, approver);
  if (profile.accountStatus !== "active") {
    throw new HttpsError(
      "failed-precondition",
      "Only an active account can be suspended."
    );
  }

  await denyAccount({uid, status: "suspended", actorUid: approver.uid});

  return {uid, accountStatus: "suspended"};
});

/**
 * Restores a suspended account to `active`. ACCOUNT-level, mirroring
 * [suspendActiveAccount] — does not touch any individual membership's own
 * `status`; see [reinstateMembership] for that.
 *
 * Confined to the reviewer's own acting organization and refuses
 * self-action, for the same reasons as [suspendActiveAccount].
 */
export const reinstateSuspendedAccount = onCall(async (request) => {
  const approver = await requireApprover(request);
  const uid = targetUid(request);

  if (uid === approver.uid) {
    throw new HttpsError(
      "failed-precondition",
      "You cannot act on your own account."
    );
  }

  await requireSameOrganizationMembershipTarget(uid, approver);
  await reinstateAccount({uid, actorUid: approver.uid});

  return {uid, accountStatus: "active"};
});

/**
 * Toggles one membership's own `status` field between `active` and
 * `suspended`, leaving `accountStatus` and every other membership the
 * person holds completely untouched. This is the per-organization
 * counterpart to suspendActiveAccount/reinstateSuspendedAccount: a manager
 * can withdraw a Foreman's access to just THIS organization without
 * touching their access to any other organization they also belong to.
 *
 * @param {string} newStatus the status to set: "active" or "suspended".
 * @return {object} the shared onCall implementation behind both
 * `suspendMembership` and `reinstateMembership`.
 */
function membershipStatusCallable(newStatus: "active" | "suspended") {
  return onCall(async (request) => {
    const approver = await requireApprover(request);
    const uid = targetUid(request);

    if (uid === approver.uid) {
      throw new HttpsError(
        "failed-precondition",
        "You cannot act on your own account."
      );
    }
    let organizationId: string;
    if (approver.role === "admin") {
      // Admin is not organization-scoped, so it must name the membership's
      // organization explicitly. Admin's membership-status authority is
      // deliberately limited to SAFETY OFFICER memberships (the one role
      // only an Admin may suspend/reinstate): every other target is still
      // refused for Admin exactly as before this role existed, so no
      // existing permission is widened here.
      organizationId = requireRequestOrganizationId(request);
      const membership = await loadOwnMembershipOf(uid, organizationId);
      if (!membership) {
        throw new HttpsError("not-found", "That membership does not exist.");
      }
      if (membership.role !== SAFETY_OFFICER_ROLE) throw denied();
    } else {
      if (approver.organizationId === null) throw denied();
      organizationId = approver.organizationId;
      // Also refuses any non-Admin acting on a Safety Officer — see
      // [refuseNonAdminOnSafetyOfficer].
      await requireSameOrganizationMembershipTarget(uid, approver);
    }

    const membershipRef = getFirestore().doc(
      `users/${uid}/memberships/${organizationId}`
    );
    // C1/D-2: suspending ends induction clearance on the membership's
    // projects and reinstating starts a new stint, in the same commit.
    const before = (await membershipRef.get()).data();
    const breaks = await prepareInductionBreaks({
      organizationId, uid, actorUid: approver.uid,
      cause: `membership.${newStatus}`, before,
      after: before && {...before, status: newStatus},
    });
    const batch = getFirestore().batch();
    breaks.apply(batch);
    batch.update(membershipRef, {
      status: newStatus,
      updatedAt: FieldValue.serverTimestamp(),
    });
    await batch.commit();

    await getFirestore().collection("audit_logs").add({
      organizationId,
      actorUid: approver.uid,
      action: `membership.${newStatus}`,
      targetDocId: uid,
      targetCollection: "users",
      metadata: {organizationId},
      createdAt: FieldValue.serverTimestamp(),
    });

    return {
      uid,
      organizationId,
      membershipStatus: newStatus,
    };
  });
}

/**
 * Suspends the caller's target's membership in the caller's acting
 * organization only. See [membershipStatusCallable].
 */
export const suspendMembership = membershipStatusCallable("suspended");

/**
 * Reinstates the caller's target's membership in the caller's acting
 * organization only. See [membershipStatusCallable].
 */
export const reinstateMembership = membershipStatusCallable("active");

/**
 * Places an ALREADY-ACTIVE user into an additional organization: creates one
 * more `users/{uid}/memberships/{organizationId}` document, without
 * touching `accountStatus` or any of their other memberships.
 *
 * Same authorization shape as the org-assignment step of
 * `approvePendingAccount` — the reviewer must hold an active,
 * authorized-role membership in the target organization (see
 * [requireApprover]/[requireGrantWithinScope]) — but the target is an
 * existing active uid rather than a pending one. Refuses with
 * `already-exists` if a membership already exists for that uid+organization,
 * rather than silently overwriting it (see `addMembership` in
 * `account_approval.ts`).
 */
export const addOrganizationMembership = onCall(async (request) => {
  const approver = await requireApprover(request);
  const uid = targetUid(request);

  if (uid === approver.uid) {
    throw new HttpsError(
      "failed-precondition",
      "You cannot act on your own account."
    );
  }

  const role = targetRole(request, approver);
  const workerType = targetWorkerType(request);
  const organizationId =
    await resolveTargetOrganization(request, approver, role);
  if (organizationId === null) {
    throw new HttpsError("invalid-argument", "organizationId is required.");
  }

  const userSnapshot = await getFirestore().doc(`users/${uid}`).get();
  const profile = userSnapshot.data();
  if (!userSnapshot.exists || !profile) {
    throw new HttpsError("not-found", "That account no longer exists.");
  }
  if (profile.accountStatus !== "active") {
    throw new HttpsError(
      "failed-precondition",
      "Only an active account can be placed into another organization."
    );
  }

  const existing = await loadOwnMembershipOf(uid, organizationId);
  if (existing) {
    throw new HttpsError(
      "already-exists",
      "That user already has a membership in that organization."
    );
  }

  const siteIds = requestSiteIds(request);
  await requireGrantWithinScope(request, approver, role, organizationId);
  if (role === SAFETY_OFFICER_ROLE) {
    await requireSafetyOfficerGrantable(uid, organizationId, siteIds);
  }
  await addMembership({
    uid,
    organizationId,
    role,
    workerType,
    siteIds,
    approvedBy: approver.uid,
  });

  return {uid, organizationId, role};
});

/**
 * Places every already-created ACTIVE user into one more organization —
 * platform Admin only, one call for the whole user base.
 *
 * Built for the rollout shape of this platform: test accounts are
 * created once (in the Demo organization), and at go-live the same
 * people — and every future joiner, who lands in the default
 * organization at approval time (see [resolveTargetOrganization]) —
 * must belong to the production organization (JV ALMA C.I.S.) without
 * an Admin hand-placing hundreds of accounts one by one. Each user
 * keeps the role and worker type they already hold in their source
 * membership (the default organization's membership when they have one,
 * else any active membership); sites are never copied across
 * organizations — `siteIds` starts empty and is assigned afterwards
 * through the usual site-assignment flow. Platform admins hold no
 * memberships by design and are skipped, as are suspended/rejected
 * accounts, people already in the target organization, and people with
 * no active membership anywhere to copy a role from. A copied
 * Safety Officer grant that someone is ineligible for (see
 * [refuseIneligibleSafetyOfficer]) is skipped and counted, never
 * silently forced. Every placement goes through [addMembership], so
 * each is audited exactly like a one-by-one placement.
 *
 * Request: `{organizationId}`. Returns the per-category counts.
 */
export const addAllActiveUsersToOrganization = onCall(async (request) => {
  const actorUid = request.auth?.uid;
  if (!actorUid) throw denied();
  const db = getFirestore();
  const actorSnapshot = await db.doc(`users/${actorUid}`).get();
  const actor = actorSnapshot.data();
  if (!actorSnapshot.exists || !actor) throw denied();
  if (actor.accountStatus !== "active") throw denied();
  if (actor.platformRole !== "admin") throw denied();

  const organizationId = requireRequestOrganizationId(request);
  const organizationSnapshot =
    await db.doc(`organizations/${organizationId}`).get();
  if (!organizationSnapshot.exists) {
    throw new HttpsError("not-found", "That organization does not exist.");
  }

  const defaultOrganizationId = await resolveDefaultOrganizationId();
  const activeUsers = await db.collection("users")
    .where("accountStatus", "==", "active")
    .get();

  let added = 0;
  let alreadyMembers = 0;
  let skippedPlatformAdmins = 0;
  let skippedNoActiveMembership = 0;
  let skippedIneligibleSafetyOfficers = 0;

  for (const userDoc of activeUsers.docs) {
    const uid = userDoc.id;
    if (uid === actorUid) continue;
    const profile = userDoc.data();
    if (profile.platformRole !== undefined &&
        profile.platformRole !== null) {
      skippedPlatformAdmins++;
      continue;
    }
    const memberships = await db.collection(`users/${uid}/memberships`)
      .get();
    if (memberships.docs.some((doc) => doc.id === organizationId)) {
      alreadyMembers++;
      continue;
    }
    const active = memberships.docs
      .map((doc) => ({id: doc.id, data: doc.data()}))
      .filter((m) => m.data.status === "active" && isAppRole(m.data.role));
    if (active.length === 0) {
      skippedNoActiveMembership++;
      continue;
    }
    const source = active.find((m) => m.id === defaultOrganizationId) ??
      active[0];
    const role = source.data.role as AppRole;
    const workerType = isWorkerType(source.data.workerType) ?
      source.data.workerType :
      null;
    const trade = typeof source.data.trade === "string" ?
      source.data.trade :
      null;
    if (role === SAFETY_OFFICER_ROLE) {
      try {
        await requireSafetyOfficerGrantable(uid, organizationId, []);
      } catch {
        skippedIneligibleSafetyOfficers++;
        continue;
      }
    }
    await addMembership({
      uid,
      organizationId,
      role,
      workerType,
      trade,
      siteIds: [],
      approvedBy: actorUid,
    });
    added++;
  }

  return {organizationId, added, alreadyMembers, skippedPlatformAdmins,
    skippedNoActiveMembership, skippedIneligibleSafetyOfficers};
});

/**
 * The roles [changeMembershipRole] may move a membership between. `admin`
 * is never among them: it is a platform role held on the profile, never on
 * a membership, and only the operator script can grant it.
 */
const ROLE_CHANGE_ROLES: readonly AppRole[] = [
  "siteManager",
  "foreman",
  "worker",
  SAFETY_OFFICER_ROLE,
];

/**
 * Changes the `role` on ONE existing membership — Admin only.
 *
 * SCOPE (deliberately narrow for this milestone): only a change INTO or OUT
 * OF `safetyOfficer` is accepted — e.g. `foreman -> safetyOfficer` or
 * `safetyOfficer -> siteManager`. Any other transition (e.g.
 * `worker -> foreman`) is refused with `invalid-argument`, so this callable
 * opens no new general-purpose promotion path for any other role.
 *
 * Request: `{uid, organizationId, role}` (optional `siteIds`, which must be
 * absent or empty — this callable never assigns sites).
 *
 * Authorization and validation, all server-side:
 *  - the caller is identified only by `request.auth.uid`, and must have an
 *    `active` profile with `platformRole == 'admin'`;
 *  - a caller may not change their own membership;
 *  - the organization and the target's membership in it must exist —
 *    this callable never creates a membership, moves anyone between
 *    organizations, or touches organization ownership (`managedBy`);
 *  - making someone a Safety Officer refuses a target with a platform role
 *    or listed in the organization's `managedBy`, and always writes
 *    `siteIds: []` — see [refuseIneligibleSafetyOfficer].
 *
 * Every other membership field (status, workerType, trade, supervisorUid,
 * approvedAt/By, createdAt) is preserved. Leaving the Safety Officer role
 * keeps `siteIds` empty; sites are assigned afterwards through the usual
 * site-assignment flow.
 *
 * The membership update and its `membership.roleChanged` audit entry are
 * written in ONE transaction: either both land or neither does, so a
 * failed change can never leave an audit record claiming success.
 */
export const changeMembershipRole = onCall(async (request) => {
  const actorUid = request.auth?.uid;
  if (!actorUid) throw denied();

  const db = getFirestore();
  const actorSnapshot = await db.doc(`users/${actorUid}`).get();
  const actor = actorSnapshot.data();
  if (!actorSnapshot.exists || !actor) throw denied();
  if (actor.accountStatus !== "active") throw denied();
  if (actor.platformRole !== "admin") throw denied();

  const uid = targetUid(request);
  if (uid === actorUid) {
    throw new HttpsError(
      "failed-precondition",
      "You cannot act on your own account."
    );
  }
  const organizationId = requireRequestOrganizationId(request);

  const newRole = (request.data ?? {}).role;
  if (!isAppRole(newRole) || !ROLE_CHANGE_ROLES.includes(newRole)) {
    throw new HttpsError("invalid-argument", "A valid role is required.");
  }
  if (requestSiteIds(request).length > 0) {
    throw new HttpsError(
      "invalid-argument",
      newRole === SAFETY_OFFICER_ROLE ?
        "A Safety Officer covers every site in the organization, so no " +
          "site may be assigned." :
        "Changing a role does not assign sites."
    );
  }

  const userRef = db.doc(`users/${uid}`);
  const membershipRef = db.doc(`users/${uid}/memberships/${organizationId}`);
  const organizationRef = db.doc(`organizations/${organizationId}`);
  const auditRef = db.collection("audit_logs").doc();

  const result = await db.runTransaction(async (transaction) => {
    const [organizationSnapshot, userSnapshot, membershipSnapshot] =
      await Promise.all([
        transaction.get(organizationRef),
        transaction.get(userRef),
        transaction.get(membershipRef),
      ]);
    if (!organizationSnapshot.exists) {
      throw new HttpsError("not-found", "That organization does not exist.");
    }
    if (!userSnapshot.exists) {
      throw new HttpsError("not-found", "That account no longer exists.");
    }
    const membership = membershipSnapshot.data();
    if (!membershipSnapshot.exists || !membership) {
      throw new HttpsError("not-found", "That membership does not exist.");
    }

    const previousRole: unknown = membership.role;
    if (!isAppRole(previousRole) || !ROLE_CHANGE_ROLES.includes(previousRole)) {
      throw new HttpsError(
        "failed-precondition",
        "That membership's current role cannot be changed here."
      );
    }
    if (previousRole === newRole) {
      throw new HttpsError(
        "failed-precondition",
        "That membership already has that role."
      );
    }
    if (
      previousRole !== SAFETY_OFFICER_ROLE &&
      newRole !== SAFETY_OFFICER_ROLE
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Only changes into or out of the Safety Officer role are supported."
      );
    }
    if (newRole === SAFETY_OFFICER_ROLE) {
      refuseIneligibleSafetyOfficer(
        uid,
        userSnapshot.data(),
        organizationSnapshot.data()
      );
    }

    const previousSiteIds: string[] = Array.isArray(membership.siteIds) ?
      membership.siteIds.filter(
        (id: unknown): id is string => typeof id === "string"
      ) :
      [];
    const newSiteIds = newRole === SAFETY_OFFICER_ROLE ? [] : previousSiteIds;
    // C1: a change that clears the person's sites takes them off those
    // projects; the induction break commits with it.
    const breaks = await prepareInductionBreaks({
      organizationId, uid, actorUid, cause: "membership.roleChanged",
      before: membership, after: {...membership, siteIds: newSiteIds},
    });
    breaks.apply(transaction);

    transaction.update(membershipRef, {
      role: newRole,
      siteIds: newSiteIds,
      // A title belongs to the Safety Officer role; the Admin sets it.
      officerTitle: null,
      roleChangedAt: FieldValue.serverTimestamp(),
      roleChangedBy: actorUid,
      updatedAt: FieldValue.serverTimestamp(),
    });
    transaction.set(auditRef, {
      organizationId,
      actorUid,
      action: "membership.roleChanged",
      targetCollection: "users",
      targetDocId: uid,
      metadata: {
        organizationId,
        targetUid: uid,
        previousRole,
        newRole,
        previousSiteIds,
        newSiteIds,
        actorName: typeof actor.name === "string" ? actor.name : null,
        actorEmail: typeof actor.email === "string" ? actor.email : null,
      },
      createdAt: FieldValue.serverTimestamp(),
    });

    return {previousRole, newRole};
  });

  return {
    uid,
    organizationId,
    previousRole: result.previousRole,
    role: result.newRole,
    auditLogId: auditRef.id,
  };
});
