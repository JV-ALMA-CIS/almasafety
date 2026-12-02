/**
 * R1 — the LEGACY `organizations/{orgId}.managedBy` fallback, isolated.
 *
 * The approved model (D-1) gives a Site Manager cross-project operational
 * scope through an ACTIVE `siteManager` membership alone — see
 * `operationalScope` in `permissions.ts`. `managedBy` is an older second
 * path to the same authority. It is NOT removed yet: the approved plan
 * requires PROOF that every real Site Manager holds an active membership
 * first, and that proof needs production data this phase may not access.
 *
 * So, until removal is approved:
 *  - every grant that succeeds ONLY because of `managedBy` is logged with
 *    the marker [LEGACY_MANAGED_BY_MARKER], so production logs show whether
 *    anyone still depends on it; and
 *  - [findManagedByWithoutActiveMembership] reports every `managedBy` entry
 *    lacking an active `siteManager` membership. An empty report (plus no
 *    marker in the logs) is the evidence that removal is safe. It is
 *    read-only and is run through `scripts/check_managed_by_readiness.ts`
 *    — locally against the emulator; never against production without
 *    approval.
 */

import {getFirestore} from "firebase-admin/firestore";
import {logger} from "firebase-functions";

/** The log marker for an access grant that relied on `managedBy` alone. */
export const LEGACY_MANAGED_BY_MARKER = "LEGACY_MANAGED_BY_FALLBACK";

/**
 * The string uids in an organization document's `managedBy`.
 *
 * @param {Record<string, unknown> | undefined} organization the document.
 * @return {string[]} the uids.
 */
export function managedByOf(
  organization: Record<string, unknown> | undefined
): string[] {
  const value = organization?.managedBy;
  return Array.isArray(value) ?
    value.filter((id): id is string => typeof id === "string") :
    [];
}

/**
 * Whether [uid] is listed in [organization]'s legacy `managedBy`. Call it
 * ONLY after the membership check has failed: a true result is a grant
 * through the legacy path, and is logged as such.
 *
 * @param {string} organizationId the organization's id.
 * @param {Record<string, unknown> | undefined} organization its document.
 * @param {string} uid the caller.
 * @param {string} context where the check is made, for the log.
 * @return {boolean} true when the legacy list grants access.
 */
export function legacyManagedByGrants(
  organizationId: string,
  organization: Record<string, unknown> | undefined,
  uid: string,
  context: string
): boolean {
  const granted = managedByOf(organization).includes(uid);
  if (granted) {
    logger.warn(LEGACY_MANAGED_BY_MARKER, {organizationId, uid, context});
  }
  return granted;
}

/** One `managedBy` entry with no active `siteManager` membership behind it. */
export interface ManagedByGap {
  organizationId: string;
  uid: string;
  /** The membership's role/status when one exists, for the report. */
  membershipRole: string | null;
  membershipStatus: string | null;
}

/**
 * Every `managedBy` entry, across all organizations, whose uid does NOT
 * hold an active `siteManager` membership in that organization. Read-only.
 *
 * @return {Promise<ManagedByGap[]>} the gaps; empty when removal is safe.
 */
export async function findManagedByWithoutActiveMembership():
  Promise<ManagedByGap[]> {
  const db = getFirestore();
  const organizations = await db.collection("organizations").get();
  const gaps: ManagedByGap[] = [];
  for (const organization of organizations.docs) {
    for (const uid of managedByOf(organization.data())) {
      const membership = (
        await db.doc(`users/${uid}/memberships/${organization.id}`).get()
      ).data();
      if (
        membership?.role === "siteManager" &&
        membership?.status === "active"
      ) {
        continue;
      }
      gaps.push({
        organizationId: organization.id,
        uid,
        membershipRole:
          typeof membership?.role === "string" ? membership.role : null,
        membershipStatus:
          typeof membership?.status === "string" ? membership.status : null,
      });
    }
  }
  return gaps;
}
