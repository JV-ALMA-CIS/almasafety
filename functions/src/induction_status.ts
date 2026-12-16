/**
 * UPGRADE PHASE 3a — a person's PROJECT INDUCTION status, for the checks
 * that read it (Pre-Start GO, schedule clearance). Read-only; depends only
 * on Firestore and `induction_model.ts`, so those modules don't pull in the
 * induction workflow (`induction_callable.ts`).
 */

import {getFirestore, Timestamp} from "firebase-admin/firestore";
import {
  EffectiveInductionStatus,
  InductionBlock,
  ProgrammeState,
  RecordState,
  asDate,
  effectiveInductionStatus,
  inductionBlock,
} from "./induction_model";

type Data = FirebaseFirestore.DocumentData;

/**
 * The programme document of [projectId].
 *
 * @param {string} organizationId the organization.
 * @param {string} projectId the project.
 * @return {FirebaseFirestore.DocumentReference} the reference.
 */
export function programmeRef(organizationId: string, projectId: string):
  FirebaseFirestore.DocumentReference {
  return getFirestore().doc(`organizations/${organizationId}/` +
    `induction_programmes/${projectId}`);
}

/**
 * The induction record of [uid] on [projectId].
 *
 * @param {string} organizationId the organization.
 * @param {string} projectId the project.
 * @param {string} uid the person.
 * @return {FirebaseFirestore.DocumentReference} the reference.
 */
export function recordRef(organizationId: string, projectId: string,
  uid: string): FirebaseFirestore.DocumentReference {
  return getFirestore().doc(`organizations/${organizationId}/` +
    `induction_records/${projectId}__${uid}`);
}

/**
 * A record's data as the rules see it.
 *
 * @param {Data | undefined} data the record.
 * @return {RecordState | null} the state.
 */
export function recordState(data: Data | undefined): RecordState | null {
  if (!data) return null;
  const validUntil = data.validUntil instanceof Timestamp ?
    data.validUntil.toDate() : null;
  // C1: when the CURRENT clearance was given — an acknowledgement for
  // "inducted", the Site Manager's sign-off for "grandfathered".
  const clearedAt = data.status === "grandfathered" ?
    asDate(data.signedOffAt) : asDate(data.inductedAt ?? data.signedOffAt);
  return {status: String(data.status), versionId: data.versionId ?? null,
    validUntil, clearedAt};
}

/**
 * [uid]'s effective induction status and block on [projectId].
 *
 * @param {string} organizationId the organization.
 * @param {string} projectId the project.
 * @param {string} uid the person.
 * @param {Date} now the time.
 * @return {Promise<object>} the status and block.
 */
export async function projectInductionStatus(
  organizationId: string, projectId: string, uid: string, now: Date
): Promise<{status: EffectiveInductionStatus; block: InductionBlock | null}> {
  const [programme, record] = await Promise.all([
    programmeRef(organizationId, projectId).get(),
    recordRef(organizationId, projectId, uid).get(),
  ]);
  const status = effectiveInductionStatus(
    programme.data() as ProgrammeState | undefined,
    recordState(record.data()), uid, now);
  return {status, block: inductionBlock(status)};
}

/**
 * The effective statuses of several people on [projectId] (one programme
 * read, one batched record read).
 *
 * @param {string} organizationId the organization.
 * @param {string} projectId the project.
 * @param {string[]} uids the people.
 * @param {Date} now the time.
 * @return {Promise<Map<string, EffectiveInductionStatus>>} by person.
 */
export async function projectInductionStatuses(
  organizationId: string, projectId: string, uids: string[], now: Date
): Promise<Map<string, EffectiveInductionStatus>> {
  const db = getFirestore();
  const out = new Map<string, EffectiveInductionStatus>();
  if (uids.length === 0) return out;
  const programme = (await programmeRef(organizationId, projectId).get())
    .data() as ProgrammeState | undefined;
  if (!programme?.enforcementStartedAt) {
    uids.forEach((u) => out.set(u, "notApplicable"));
    return out;
  }
  const records = await db.getAll(...uids.map((u) =>
    recordRef(organizationId, projectId, u)));
  uids.forEach((u, i) => out.set(u, effectiveInductionStatus(programme,
    recordState(records[i].data()), u, now)));
  return out;
}

/**
 * The people among [uids] who may NOT be assigned work on [projectId]
 * because project induction blocks them (not inducted, re-acknowledgement
 * due, or expired). Empty when the project has no induction programme in
 * enforcement, when [projectId] is null, or when nobody is blocked.
 * Awaiting sign-off never blocks (B1).
 *
 * @param {string} organizationId the organization.
 * @param {string | null} projectId the project, or null.
 * @param {string[]} uids the people.
 * @param {Date} now the time.
 * @return {Promise<string[]>} the blocked uids, in input order.
 */
export async function inductionBlockedUids(
  organizationId: string, projectId: string | null, uids: string[],
  now: Date,
): Promise<string[]> {
  if (!projectId || uids.length === 0) return [];
  const statuses = await projectInductionStatuses(organizationId, projectId,
    uids, now);
  return uids.filter((u) =>
    inductionBlock(statuses.get(u) ?? "notApplicable") !== null);
}
