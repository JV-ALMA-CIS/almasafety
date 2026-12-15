/**
 * UPGRADE PHASE 3a, correction C1 — RECONCILIATION of breaks in project
 * membership (docs/ALMASAFETY_UPGRADE_PLAN.md: C1, D-1, D-2, D-10).
 *
 * ENFORCEMENT IS SYNCHRONOUS: every authoritative mutation (membership
 * creation, suspension and reinstatement, site assignment and removal, role
 * change, account suspension and reinstatement) records its break in the
 * same commit — see `induction_breaks.ts`. This trigger is only a backstop
 * for writes made OUTSIDE those paths (for example, a membership edited or
 * deleted directly in the console): it records a break for every project
 * the person left or joined, unless one at least as recent is already
 * recorded, and audits only the breaks it adds. Nothing is deleted.
 */

import {FieldPath, getFirestore, Timestamp} from "firebase-admin/firestore";
import {logger} from "firebase-functions";
import {onDocumentWritten} from "firebase-functions/v2/firestore";
import {
  InductionBreakReason,
  projectsOn,
  siteIdsOf,
  siteProjects,
} from "./induction_breaks";
import {programmeRef} from "./induction_status";

type Data = FirebaseFirestore.DocumentData;

/**
 * Records a break on every project [uid] left or joined through a
 * membership write from [before] to [after], where none at least as recent
 * exists. Idempotent: a repeated delivery adds nothing.
 *
 * @param {object} change the change.
 * @return {Promise<string[]>} the projects with a recorded break.
 */
export async function recordMembershipBreaks(change: {
  organizationId: string; uid: string; before: Data | undefined;
  after: Data | undefined; at: Date; eventId: string;
}): Promise<string[]> {
  const {organizationId, uid, before, after, at, eventId} = change;
  const db = getFirestore();
  const projects = await siteProjects(organizationId,
    [...new Set([...siteIdsOf(before), ...siteIdsOf(after)])]);
  const was = projectsOn(before, true, projects);
  const now = projectsOn(after, true, projects);
  const changed = new Map<string, InductionBreakReason>();
  const leaveReason: InductionBreakReason = !after ? "terminated" :
    after.status !== "active" ? "suspended" : "removedFromProject";
  was.forEach((p) => {
    if (!now.has(p)) changed.set(p, leaveReason);
  });
  now.forEach((p) => {
    if (!was.has(p)) changed.set(p, "joinedProject");
  });
  const recorded: string[] = [];
  for (const [projectId, reason] of [...changed].sort()) {
    const done = await db.runTransaction(async (tx) => {
      const pRef = programmeRef(organizationId, projectId);
      const programme = (await tx.get(pRef)).data();
      // No induction programme: nothing to protect. B1 snapshots only
      // people who are on the project when it first publishes.
      if (!programme) return false;
      const previous = programme.membershipBreaks?.[uid];
      const previousAt = previous instanceof Timestamp ?
        previous.toDate() : null;
      // Already recorded, synchronously (same commit time) or by an
      // earlier delivery.
      if (previousAt && previousAt.getTime() >= at.getTime()) return false;
      tx.update(pRef, new FieldPath("membershipBreaks", uid),
        Timestamp.fromDate(at));
      tx.set(db.collection("audit_logs").doc(
        `induction-break-${eventId}-${projectId}`
          .replace(/[^A-Za-z0-9_-]/g, "_").slice(0, 1500)), {
        organizationId, actorUid: "system",
        action: "induction.membershipBreak",
        targetCollection: "induction_programmes", targetDocId: projectId,
        metadata: {projectId, workerUid: uid, reason,
          cause: "reconciliation", breakAt: Timestamp.fromDate(at)},
        createdAt: Timestamp.now()});
      return true;
    });
    if (done) recorded.push(projectId);
  }
  return recorded;
}

/**
 * C1 backstop: every membership write is reconciled. Retried on failure.
 */
export const onMembershipChangedForInduction = onDocumentWritten(
  {document: "users/{uid}/memberships/{orgId}", retry: true},
  async (event) => {
    const before = event.data?.before?.data();
    const after = event.data?.after?.data();
    const at = event.time ? new Date(event.time) : new Date();
    const projects = await recordMembershipBreaks({
      organizationId: event.params.orgId, uid: event.params.uid,
      before, after, at: Number.isNaN(at.getTime()) ? new Date() : at,
      eventId: event.id ?? `${event.params.uid}-${at.getTime()}`});
    if (projects.length) {
      logger.info("Induction membership break recorded",
        {uid: event.params.uid, projects});
    }
  });
