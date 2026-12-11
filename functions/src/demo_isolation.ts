/**
 * DEMO ISOLATION — the backend boundary between demo and real data.
 *
 * An Admin-only demonstration environment is planned. Before it exists, the
 * backend enforces the boundary it will rely on:
 *
 *  - A DEMO ORGANIZATION carries `isDemo: true` on
 *    `organizations/{organizationId}`.
 *  - A DEMO ACCOUNT carries `demoAccount: true` on `users/{uid}`.
 *
 * Neither marker is client-writable: organizations are written only by the
 * Admin SDK, and `firestore.rules` pins a self-registration to an exact key
 * set and lets a user edit only `name`/`phone`, so no one can mark
 * themselves (or un-mark themselves) as demo.
 *
 * The rule is symmetric: a demo account may belong to, and be notified by,
 * demo organizations only; a real account may belong to, and be notified
 * by, real organizations only. The platform Admin (`platformRole: admin`)
 * is the one exception: it administers both and holds no operational
 * membership.
 */

/**
 * Whether an organization document is a demo organization.
 *
 * @param {object | undefined} org the organization's data.
 * @return {boolean} true only for an explicit `isDemo: true`.
 */
export function isDemoOrganization(
  org: FirebaseFirestore.DocumentData | undefined
): boolean {
  return org?.isDemo === true;
}

/**
 * Whether a user profile is a demo account.
 *
 * @param {object | undefined} profile the profile's data.
 * @return {boolean} true only for an explicit `demoAccount: true`.
 */
export function isDemoAccount(
  profile: FirebaseFirestore.DocumentData | undefined
): boolean {
  return profile?.demoAccount === true;
}

/**
 * Why [profile] may not be linked to [org] (membership or notification),
 * or null when the link respects the demo boundary.
 *
 * @param {object | undefined} profile the user's profile data.
 * @param {object | undefined} org the organization's data.
 * @return {string | null} the reason, or null.
 */
export function demoBoundaryViolation(
  profile: FirebaseFirestore.DocumentData | undefined,
  org: FirebaseFirestore.DocumentData | undefined
): string | null {
  if (profile?.platformRole === "admin") return null;
  const demoOrg = isDemoOrganization(org);
  const demoUser = isDemoAccount(profile);
  if (demoOrg && !demoUser) {
    return "A real account cannot be linked to a demo organization.";
  }
  if (!demoOrg && demoUser) {
    return "A demo account cannot be linked to a real organization.";
  }
  return null;
}
