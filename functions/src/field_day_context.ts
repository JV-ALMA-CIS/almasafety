/**
 * Shared field-day helpers (moved out of the retired legacy Safety Learning
 * module, 2026-12-02): the meeting day and a person's membership. Nothing
 * here reads or writes any learning record.
 */

import {getFirestore} from "firebase-admin/firestore";

/** Daily Safety Meetings and Pre-Start Checks are dated in this zone. */
export const MEETING_TIME_ZONE = "Africa/Nairobi";

/**
 * Today's field day as `YYYY-MM-DD` in [MEETING_TIME_ZONE].
 *
 * @param {Date} now the instant (defaults to now).
 * @return {string} the date.
 */
export function todaysMeetingDate(now: Date = new Date()): string {
  // en-CA formats a date as YYYY-MM-DD.
  return new Intl.DateTimeFormat("en-CA", {
    timeZone: MEETING_TIME_ZONE,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(now);
}

/** A person's role and sites in one organization. */
export interface FieldMembership {
  role: string | null;
  siteIds: string[];
}

/**
 * Reads [uid]'s membership of [organizationId] (role and sites).
 *
 * @param {string} organizationId the organization.
 * @param {string} uid the person.
 * @return {Promise<FieldMembership>} the membership (empty when none).
 */
export async function readMembership(
  organizationId: string,
  uid: string
): Promise<FieldMembership> {
  const data = (
    await getFirestore().doc(`users/${uid}/memberships/${organizationId}`).get()
  ).data();
  const rawSiteIds: unknown = data?.siteIds;
  return {
    role: typeof data?.role === "string" ? data.role : null,
    siteIds: Array.isArray(rawSiteIds) ?
      rawSiteIds.filter(
        (id: unknown): id is string => typeof id === "string" && id.length > 0
      ) :
      [],
  };
}
