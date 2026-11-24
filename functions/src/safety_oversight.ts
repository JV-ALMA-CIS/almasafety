/**
 * Safety Officer READ authorization (Phase 2).
 *
 * A `safetyOfficer` oversees safety across EVERY project and site of the
 * one organization they belong to. This module answers exactly one
 * question — "may this caller READ organization-wide safety information in
 * [organizationId] as a Safety Officer?" — and is used ONLY by read-only
 * callables (`getSiteActivities`, `getSiteCrewPreStartChecks`,
 * `getCrewLearningRecords`, `listOrganizationUsers`'s read path). It must
 * never gate a write, approval, assignment, verification or closure: those
 * keep their own, unchanged authorization.
 *
 * The check mirrors `isOrgWideSafetyReader` in `firestore.rules`:
 *  - the caller is identified by `request.auth.uid` only;
 *  - their profile exists and `accountStatus == 'active'`;
 *  - they hold a membership document for [organizationId] (the
 *    organization they are asking about — so another tenant, where they
 *    hold none, is refused) whose `status == 'active'`;
 *  - its `role` is exactly `safetyOfficer`;
 *  - its `siteIds` is empty (or absent) — for this role "no sites" means
 *    the whole organization; a non-empty list is malformed and refused.
 * Physical site assignment is never consulted, and `managedBy` is never an
 * alternative path.
 */

import {getFirestore} from "firebase-admin/firestore";
import {HttpsError} from "firebase-functions/v2/https";
import type {CallableRequest} from "firebase-functions/v2/https";
import {SAFETY_OFFICER_ROLE} from "./account_approval";

/**
 * The single opaque refusal, matching every other callable.
 *
 * @return {HttpsError} permission-denied.
 */
function denied(): HttpsError {
  return new HttpsError(
    "permission-denied",
    "You do not have permission to do that."
  );
}

/**
 * Whether an already-loaded membership document is a VALID, ACTIVE Safety
 * Officer membership. For callables that have already loaded and verified
 * the caller's active profile and their membership in the organization
 * named by the request.
 *
 * @param {Record<string, unknown> | undefined} membership the caller's own
 * membership document for the organization in question.
 * @return {boolean} true only for an active `safetyOfficer` membership with
 * no site ids.
 */
export function isSafetyOversightMembership(
  membership: Record<string, unknown> | undefined
): boolean {
  if (!membership) return false;
  if (membership.status !== "active") return false;
  if (membership.role !== SAFETY_OFFICER_ROLE) return false;
  const siteIds = membership.siteIds;
  if (siteIds === undefined || siteIds === null) return true;
  return Array.isArray(siteIds) && siteIds.length === 0;
}

/**
 * Authorizes the caller as a Safety Officer READER of [organizationId], or
 * throws `permission-denied`. See this module's header for every
 * condition. Do not use for anything but reads.
 *
 * @param {CallableRequest} request the incoming callable request.
 * @param {string} organizationId the organization being read.
 * @return {Promise<string>} the authorized caller's uid.
 */
export async function requireSafetyOversightRead(
  request: CallableRequest,
  organizationId: string
): Promise<string> {
  const uid = request.auth?.uid;
  if (!uid) throw denied();

  const db = getFirestore();
  const [profileSnapshot, membershipSnapshot] = await Promise.all([
    db.doc(`users/${uid}`).get(),
    db.doc(`users/${uid}/memberships/${organizationId}`).get(),
  ]);
  const profile = profileSnapshot.data();
  if (!profileSnapshot.exists || !profile) throw denied();
  if (profile.accountStatus !== "active") throw denied();
  if (!isSafetyOversightMembership(membershipSnapshot.data())) throw denied();
  return uid;
}
