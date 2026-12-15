/**
 * UPGRADE PHASE 3a, correction C1 and decision D-10 — records a BREAK in
 * project membership SYNCHRONOUSLY, in the same commit as the change that
 * causes it, so a Pre-Start GO never depends on a trigger having run
 * (docs/ALMASAFETY_UPGRADE_PLAN.md: C1, D-1, D-2, D-10).
 *
 * A person is ON a project while their account is active, their membership
 * of the project's organization is `active`, and one of its `siteIds`
 * belongs to the project. Every authoritative mutation of those facts calls
 * [prepareInductionBreaks] with the before and after state and applies the
 * returned writes to its own batch or transaction:
 *  - LEAVING a project (membership suspended or ended, removed from every
 *    project site, account suspended) is a break;
 *  - JOINING a project the person was not on (membership created or
 *    reinstated, site assigned, account reinstated) is also recorded as a
 *    break, so clearance from an earlier stint can never come back, even if
 *    the leave happened outside these paths.
 * A break is `membershipBreaks.{uid}` = the commit time, on the project's
 * induction programme (only where one exists). [effectiveInductionStatus]
 * ignores any clearance given at or before it. Nothing is deleted.
 */

import {
  DocumentData,
  DocumentReference,
  FieldPath,
  FieldValue,
  getFirestore,
} from "firebase-admin/firestore";
import {programmeRef} from "./induction_status";

type Data = DocumentData;

/** A batch or transaction the break writes are added to. */
export interface BreakWriter {
  update(ref: DocumentReference, field: FieldPath, value: unknown): unknown;
  set(ref: DocumentReference, data: Data): unknown;
}

/** Why a break was recorded. */
export type InductionBreakReason = "suspended" | "terminated" |
  "removedFromProject" | "accountSuspended" | "joinedProject";

/** The writes for a membership change, to apply in the same commit. */
export interface PreparedBreaks {
  /** Projects (with an induction programme) that get a break. */
  projects: string[];
  apply(writer: BreakWriter): void;
}

const NO_BREAKS: PreparedBreaks = {projects: [], apply: () => undefined};

/**
 * The membership's site ids.
 *
 * @param {Data | undefined} membership the membership.
 * @return {string[]} the site ids.
 */
export function siteIdsOf(membership: Data | undefined): string[] {
  const raw = membership?.siteIds;
  return Array.isArray(raw) ? raw.filter((s: unknown): s is string =>
    typeof s === "string" && s.length > 0) : [];
}

/**
 * The project of each of [siteIds] in [organizationId].
 *
 * @param {string} organizationId the organization.
 * @param {string[]} siteIds the sites.
 * @return {Promise<Map<string, string>>} site id → project id.
 */
export async function siteProjects(organizationId: string,
  siteIds: string[]): Promise<Map<string, string>> {
  const out = new Map<string, string>();
  if (siteIds.length === 0) return out;
  const db = getFirestore();
  const sites = await db.getAll(...siteIds.map((id) =>
    db.doc(`organizations/${organizationId}/sites/${id}`)));
  sites.forEach((s) => {
    const projectId = s.data()?.projectId;
    if (typeof projectId === "string" && projectId) {
      out.set(s.id, projectId);
    }
  });
  return out;
}

/**
 * The projects [membership] puts its holder on: none unless both the
 * membership and the account are active.
 *
 * @param {Data | undefined} membership the membership.
 * @param {boolean} accountActive whether the account is active.
 * @param {Map<string, string>} projects site id → project id.
 * @return {Set<string>} the project ids.
 */
export function projectsOn(membership: Data | undefined,
  accountActive: boolean, projects: Map<string, string>): Set<string> {
  const out = new Set<string>();
  if (!accountActive || !membership || membership.status !== "active") {
    return out;
  }
  for (const siteId of siteIdsOf(membership)) {
    const projectId = projects.get(siteId);
    if (projectId) out.add(projectId);
  }
  return out;
}

/**
 * Works out the breaks a membership or account change causes, reading
 * sites and programmes now, and returns the writes to add to the change's
 * own batch or transaction.
 *
 * @param {object} change the change.
 * @return {Promise<PreparedBreaks>} the writes.
 */
export async function prepareInductionBreaks(change: {
  organizationId: string; uid: string; actorUid: string; cause: string;
  before: Data | undefined; after: Data | undefined;
  accountActiveBefore?: boolean; accountActiveAfter?: boolean;
}): Promise<PreparedBreaks> {
  const {organizationId, uid, before, after} = change;
  const projects = await siteProjects(organizationId,
    [...new Set([...siteIdsOf(before), ...siteIdsOf(after)])]);
  const was = projectsOn(before, change.accountActiveBefore ?? true,
    projects);
  const now = projectsOn(after, change.accountActiveAfter ?? true, projects);
  const changed = new Map<string, InductionBreakReason>();
  const leaveReason: InductionBreakReason =
    change.accountActiveAfter === false ? "accountSuspended" :
      !after ? "terminated" :
        after.status !== "active" ? "suspended" : "removedFromProject";
  was.forEach((p) => {
    if (!now.has(p)) changed.set(p, leaveReason);
  });
  now.forEach((p) => {
    if (!was.has(p)) changed.set(p, "joinedProject");
  });
  if (changed.size === 0) return NO_BREAKS;
  const ids = [...changed.keys()].sort();
  const programmes = await getFirestore().getAll(...ids.map((p) =>
    programmeRef(organizationId, p)));
  const withProgramme = ids.filter((_, i) => programmes[i].exists);
  if (withProgramme.length === 0) return NO_BREAKS;
  return {
    projects: withProgramme,
    apply: (writer) => {
      const db = getFirestore();
      for (const projectId of withProgramme) {
        writer.update(programmeRef(organizationId, projectId),
          new FieldPath("membershipBreaks", uid),
          FieldValue.serverTimestamp());
        writer.set(db.collection("audit_logs").doc(), {
          organizationId, actorUid: change.actorUid,
          action: "induction.membershipBreak",
          targetCollection: "induction_programmes", targetDocId: projectId,
          metadata: {projectId, workerUid: uid,
            reason: changed.get(projectId), cause: change.cause},
          createdAt: FieldValue.serverTimestamp()});
      }
    },
  };
}

/**
 * D-10: the breaks an ACCOUNT status change causes across every
 * organization and project the person is a member of.
 *
 * @param {object} change the change.
 * @return {Promise<PreparedBreaks>} the writes.
 */
export async function prepareAccountInductionBreaks(change: {
  uid: string; actorUid: string; cause: string;
  accountActiveBefore: boolean; accountActiveAfter: boolean;
}): Promise<PreparedBreaks> {
  const memberships = await getFirestore()
    .collection(`users/${change.uid}/memberships`).get();
  const prepared = await Promise.all(memberships.docs.map((m) =>
    prepareInductionBreaks({organizationId: m.id, uid: change.uid,
      actorUid: change.actorUid, cause: change.cause, before: m.data(),
      after: m.data(), accountActiveBefore: change.accountActiveBefore,
      accountActiveAfter: change.accountActiveAfter})));
  return {
    projects: prepared.flatMap((p) => p.projects),
    apply: (writer) => prepared.forEach((p) => p.apply(writer)),
  };
}
