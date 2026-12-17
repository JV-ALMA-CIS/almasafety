/**
 * R3 — weekly work scheduling from the published Safety Plan baseline.
 *
 * `organizations/{org}/work_schedules/{siteId}_{weekStart}` — one week of
 * one site's work, pinned to the baseline version it was planned against.
 *   entries/{entryId}  — one scheduled activity: the baseline activity
 *     item, its days, Foreman and crew, its order, and a SNAPSHOT of the
 *     AHAs, hazards, controls and PPE that apply to it;
 *   history/{id}       — every change, with before/after and (for an
 *     issued week) its reason.
 * `organizations/{org}/briefing_requirements/{versionId}_{activityId}_{uid}`
 *   — a person who must be briefed on an activity under a baseline
 *     version before working on it (initial, changed activity, or carried
 *     forward from a superseded baseline). R4/R5 will satisfy them.
 *
 * RULES
 *  - Only an active Site Manager schedules (cross-project operational
 *    scope). Admin, Safety Officers, Foremen and Workers read only
 *    (Admin not at all).
 *  - Activities come from the site's ACTIVE published baseline. Work that
 *    is missing from it may be added by hand (kind `manual`): it has no AHA,
 *    so it is not cleared until a Safety Officer records the controls it
 *    needs (`checkManualActivity`). SUB-ACTIVITIES (`subActivities`) are
 *    names the Site Manager adds under a baseline activity; that activity's
 *    AHA, hazards and controls apply to them. A Foreman must be assigned to
 *    the site; the crew must be Workers assigned to the site. The trade is
 *    the work package's.
 *  - The Site Manager plans in one step with `scheduleWork`
 *    (`schedule_planning_callable.ts`): several activities, any dates,
 *    several Foremen. Each Foreman's crew is filled in by the server.
 *  - An activity blocked by an outstanding gap (R2
 *    `blockedActivityItemIds`) or by an active Stop Work cannot be
 *    normally scheduled, issued or executed. The ONLY exception is an
 *    URGENT MAKE-SAFE entry: one day, a mandatory reason, flagged
 *    `authorizesNormalWork: false`; it never authorises normal work and
 *    never resumes stopped work — only a Safety Officer authorises
 *    resumption (`stop_work_callable.ts`).
 *  - A week is `draft` until ISSUED. Changing or cancelling work in an
 *    ISSUED week needs a reason. ADDING work to it, and a Foreman confirming
 *    the crew, are everyday steps and do not. Everything is in `history`.
 *  - When a new baseline is published, current and future weeks are
 *    REBASED onto it ([rebaseSchedulesForBaseline]); entries for activities
 *    no longer in it become `needsReplanning`; people on new or changed
 *    activities get supplementary briefing requirements. Past weeks are
 *    never touched — they stay as historical evidence of what was planned
 *    against which baseline.
 *  - The switch-over is TRACKED on the site (`scheduleRebase`: pending →
 *    completed | failed, with attempts, audited). A Site Manager can
 *    retry it ([retryScheduleRebase]); it is idempotent. Until a week is
 *    on the site's current baseline, it cannot be issued or changed.
 *  - Dates are read in the SITE's time zone (`sites/{id}.timeZone`, IANA;
 *    default Africa/Nairobi).
 *  - UPGRADE PHASE 1 (G4): the separate Safety Officer make-safe review
 *    is RETIRED. New make-safe entries carry no review state, and
 *    [reviewMakeSafeEntry] refuses; reviews recorded before stay on their
 *    entries as history. The make-safe rules above (one day, a reason,
 *    never normal work, never resumes a Stop Work) are unchanged.
 *  - A scheduled activity is never CLEARED for execution while anyone
 *    assigned to it has a briefing requirement still `required`.
 */

import {FieldValue, getFirestore, Transaction} from "firebase-admin/firestore";
import {logger} from "firebase-functions";
import {CallableRequest, HttpsError, onCall} from "firebase-functions/v2/https";
import {
  coversSite,
  hasRoleCapability,
  operationalScope,
} from "./permissions";
import {clearedForemanCrew, sitePeople} from "./crew_callable";
import {requiredString} from "./safety_plan_model";
import {activityWorkTypeKeys} from "./activity_work_types";
import {
  reconcileForActivity,
  reconcileQuietly,
  updateVideoCoverageForBaseline,
} from "./briefing_satisfaction";
import {
  entryReviewSummary,
  entrySafetyBlocks,
  prepareSafetyReviewRebase,
} from "./safety_review_callable";
import {currentSiteMonday} from "./safety_review_model";
import {inductionBlockedUids, projectInductionStatuses} from
  "./induction_status";
import {
  ActiveStop,
  BLOCK_MESSAGES,
  BaselineItem,
  ScheduleBlock,
  activityRequirements,
  changedActivities,
  mondayOf,
  parseDay,
  requireDays,
  requireWeekStart,
  scheduleBlocks,
  siteTimeZone,
  todayInSiteZone,
  weekDays,
} from "./schedule_model";
import {crewItems} from "./crew_text";

type Data = FirebaseFirestore.DocumentData;
type Ref = FirebaseFirestore.DocumentReference;

/**
 * The opaque refusal.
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
 * A failed-precondition error.
 *
 * @param {string} message the message.
 * @return {HttpsError} the error.
 */
export function precondition(message: string): HttpsError {
  return new HttpsError("failed-precondition", message);
}

/**
 * A required string argument.
 *
 * @param {CallableRequest} request the request.
 * @param {string} field the argument.
 * @param {number} [max] the longest accepted value.
 * @return {string} the value.
 */
export function arg(
  request: CallableRequest,
  field: string,
  max = 200
): string {
  return requiredString((request.data ?? {})[field], field, max);
}

/**
 * An optional string argument; absent or blank gives null.
 *
 * @param {CallableRequest} request the request.
 * @param {string} field the argument.
 * @param {number} [max] the longest accepted value.
 * @return {string | null} the value.
 */
export function optionalArg(
  request: CallableRequest,
  field: string,
  max = 1000
): string | null {
  const value = (request.data ?? {})[field];
  if (value === undefined || value === null ||
    (typeof value === "string" && !value.trim())) {
    return null;
  }
  return requiredString(value, field, max);
}

/**
 * Authorizes an active Site Manager of [organizationId] — the only role
 * that schedules work.
 *
 * @param {CallableRequest} request the request.
 * @param {string} organizationId the organization.
 * @return {Promise<string>} the Site Manager's uid.
 */
export async function requireScheduler(
  request: CallableRequest,
  organizationId: string
): Promise<string> {
  const uid = request.auth?.uid;
  if (!uid) throw denied();
  const db = getFirestore();
  const [profile, membership] = await Promise.all([
    db.doc(`users/${uid}`).get(),
    db.doc(`users/${uid}/memberships/${organizationId}`).get(),
  ]);
  if (profile.data()?.accountStatus !== "active") throw denied();
  if (operationalScope(membership.data())?.kind !== "organization") {
    throw denied();
  }
  return uid;
}

/**
 * Authorizes a reader of [siteId]'s schedule: a Site Manager or Safety
 * Officer of the organization, or a Foreman/Worker assigned to the site.
 *
 * @param {CallableRequest} request the request.
 * @param {string} organizationId the organization.
 * @param {string} siteId the site.
 * @return {Promise<string>} the caller's uid.
 */
async function requireReader(
  request: CallableRequest,
  organizationId: string,
  siteId: string
): Promise<string> {
  const uid = request.auth?.uid;
  if (!uid) throw denied();
  const db = getFirestore();
  const [profile, membership] = await Promise.all([
    db.doc(`users/${uid}`).get(),
    db.doc(`users/${uid}/memberships/${organizationId}`).get(),
  ]);
  if (profile.data()?.accountStatus !== "active") throw denied();
  if (!coversSite(membership.data(), siteId)) throw denied();
  return uid;
}

/**
 * Loads the site, its active baseline and that version's items.
 *
 * @param {Transaction | null} tx a transaction, or null for plain reads.
 * @param {string} organizationId the organization.
 * @param {string} siteId the site.
 * @return {Promise<object>} the site, baseline and items.
 */
export async function loadBaseline(
  tx: Transaction | null,
  organizationId: string,
  siteId: string
): Promise<{site: Data; baseline: Data | null; items: BaselineItem[]}> {
  const db = getFirestore();
  const siteRef = db.doc(`organizations/${organizationId}/sites/${siteId}`);
  const site = (tx ? await tx.get(siteRef) : await siteRef.get()).data();
  if (!site) throw new HttpsError("not-found", "That site does not exist.");
  const baseline = site.activeBaseline ?? null;
  if (!baseline) return {site, baseline: null, items: []};
  const itemsRef = db.collection(`organizations/${organizationId}/` +
    `safety_plans/${baseline.planId}/versions/${baseline.versionId}/items`);
  const snapshot = tx ? await tx.get(itemsRef) : await itemsRef.get();
  return {
    site,
    baseline,
    items: snapshot.docs.map((d) => toBaselineItem(d.id, d.data())),
  };
}

/**
 * The scheduling view of one baseline item.
 *
 * @param {string} id the item id.
 * @param {Data} data the item document.
 * @return {BaselineItem} the view.
 */
function toBaselineItem(id: string, data: Data): BaselineItem {
  return {
    id,
    type: data.type,
    parentItemId: data.parentItemId ?? null,
    status: data.status,
    verificationStatus: data.verificationStatus,
    fields: data.fields ?? {},
    carriedFromVersionId: data.carriedFromVersionId ?? null,
    correctionCount: data.correctionCount ?? 0,
  };
}

/**
 * The active (stopped) Stop Work events at [siteId].
 *
 * @param {Transaction | null} tx a transaction, or null.
 * @param {string} organizationId the organization.
 * @param {string} siteId the site.
 * @return {Promise<ActiveStop[]>} the stops.
 */
export async function loadActiveStops(
  tx: Transaction | null,
  organizationId: string,
  siteId: string
): Promise<ActiveStop[]> {
  const query = getFirestore()
    .collection(`organizations/${organizationId}/stop_work_events`)
    .where("siteId", "==", siteId)
    .where("status", "==", "stopped");
  const snapshot = tx ? await tx.get(query) : await query.get();
  return snapshot.docs.map((d) => ({
    id: d.id,
    baselineActivityItemId: d.data().baselineActivityItemId ?? null,
    legacyActivityId: d.data().activityId ?? null,
  }));
}

/**
 * Throws with the block messages when [blocks] is not empty.
 *
 * @param {ScheduleBlock[]} blocks the blocks.
 */
export function refuseIfBlocked(blocks: readonly ScheduleBlock[]): void {
  if (blocks.length > 0) {
    throw precondition(blocks.map((b) => BLOCK_MESSAGES[b]).join(" "));
  }
}

/**
 * Validates the Foreman and crew against the site, inside [tx]. Once the
 * site's project has project induction in enforcement, every assigned
 * person must also be cleared by it: a person who has not completed
 * induction (or owes its re-acknowledgement) cannot be scheduled until
 * they do. Urgent make-safe work is the one exemption
 * ([skipInduction]): it never authorises normal work.
 *
 * @param {Transaction} tx the transaction.
 * @param {string} organizationId the organization.
 * @param {string} siteId the site.
 * @param {string} foremanUid the Foreman.
 * @param {string[]} crewUids the crew.
 * @param {boolean} [skipInduction] urgent make-safe entries only.
 */
export async function requirePeople(
  tx: Transaction,
  organizationId: string,
  siteId: string,
  foremanUid: string | null,
  crewUids: readonly string[],
  skipInduction = false,
): Promise<void> {
  const db = getFirestore();
  const check = async (uid: string, role: string, label: string) => {
    const [profile, membership] = await Promise.all([
      tx.get(db.doc(`users/${uid}`)),
      tx.get(db.doc(`users/${uid}/memberships/${organizationId}`)),
    ]);
    const m = membership.data();
    if (profile.data()?.accountStatus !== "active" ||
      m?.status !== "active" || m?.role !== role ||
      !(Array.isArray(m?.siteIds) && m.siteIds.includes(siteId))) {
      throw new HttpsError("invalid-argument",
        `${label} must be an active ${role} assigned to this site.`);
    }
  };
  if (foremanUid) await check(foremanUid, "foreman", "The Foreman");
  await Promise.all(crewUids.map((uid) =>
    check(uid, "worker", "Each crew member")));
  if (!skipInduction) {
    const people = [...(foremanUid ? [foremanUid] : []), ...crewUids];
    if (people.length > 0) {
      const site = (await tx.get(db.doc(
        `organizations/${organizationId}/sites/${siteId}`))).data();
      const projectId = typeof site?.projectId === "string" &&
        site.projectId ? site.projectId : null;
      const blocked = await inductionBlockedUids(organizationId, projectId,
        people, new Date());
      if (blocked.length > 0) {
        throw precondition(`${blocked.length} assigned ` +
          `${blocked.length === 1 ? "person has" : "people have"}` +
          " not completed this project's induction and cannot be " +
          "scheduled until induction is complete.");
      }
    }
  }
}

/**
 * The crew argument: distinct uids, at most 100.
 *
 * @param {unknown} raw the untrusted list.
 * @return {string[]} the uids.
 */
function requireCrew(raw: unknown): string[] {
  if (raw === undefined || raw === null) return [];
  if (!Array.isArray(raw) || raw.length > 100 ||
    !raw.every((u) => typeof u === "string" && u.trim())) {
    throw new HttpsError("invalid-argument",
      "crewUids must be a list of up to 100 workers.");
  }
  return Array.from(new Set(raw as string[]));
}

/**
 * Adds a history entry to [tx].
 *
 * @param {Transaction} tx the transaction.
 * @param {Ref} scheduleRef the week.
 * @param {object} change what changed.
 * @param {string} change.kind the kind of change.
 * @param {string | null} change.entryId the entry, if any.
 * @param {string | null} change.actorUid who (null: the system).
 * @param {string | null} change.reason why.
 * @param {unknown} change.before the values before.
 * @param {unknown} change.after the values after.
 */
export function recordHistory(tx: Transaction, scheduleRef: Ref, change: {
  kind: string;
  entryId: string | null;
  actorUid: string | null;
  reason: string | null;
  before: unknown;
  after: unknown;
}): void {
  tx.create(scheduleRef.collection("history").doc(), {
    ...change,
    before: change.before ?? null,
    after: change.after ?? null,
    at: FieldValue.serverTimestamp(),
  });
}

/**
 * Adds an `audit_logs` entry to [tx].
 *
 * @param {Transaction} tx the transaction.
 * @param {object} event the event.
 * @param {string} event.organizationId the organization.
 * @param {string} event.scheduleId the week.
 * @param {string | null} event.actorUid who.
 * @param {string} event.action the action.
 * @param {Record<string, unknown>} event.metadata details.
 */
export function audit(tx: Transaction, event: {
  organizationId: string;
  scheduleId: string;
  actorUid: string | null;
  action: string;
  metadata: Record<string, unknown>;
}): void {
  tx.set(getFirestore().collection("audit_logs").doc(), {
    organizationId: event.organizationId,
    actorUid: event.actorUid,
    action: event.action,
    targetCollection: "work_schedules",
    targetDocId: event.scheduleId,
    metadata: event.metadata,
    createdAt: FieldValue.serverTimestamp(),
  });
}

/** A briefing requirement to ensure for one person. */
interface BriefingNeed {
  uid: string;
  reason: "initial" | "changedActivity" | "carriedForward";
}

/**
 * Resolves the activity's explicit work types or its parent's classification.
 *
 * @param {BaselineItem[]} items the baseline items.
 * @param {string} activityItemId the activity item id.
 * @return {string[]} normalized work-type keys.
 */
export function workTypesForActivity(
  items: readonly BaselineItem[],
  activityItemId: string
): string[] {
  const activity = items.find((item) =>
    item.id === activityItemId && item.type === "activity");
  if (!activity) return [];
  const workPackage = items.find((item) =>
    item.id === activity.parentItemId && item.type === "workPackage");
  return activityWorkTypeKeys(activity.fields, workPackage?.fields);
}

/**
 * Reads, then writes, briefing requirements for [needs] inside [tx]:
 * created when missing, otherwise linked to [entryId]. Reads first, as
 * transactions require.
 *
 * @param {Transaction} tx the transaction.
 * @param {object} scope where the briefing applies.
 * @param {string} scope.organizationId the organization.
 * @param {string} scope.siteId the site.
 * @param {string} scope.planId the plan.
 * @param {string} scope.versionId the baseline version.
 * @param {string} scope.activityItemId the activity.
 * @param {string} scope.entryId the schedule entry.
 * @param {BriefingNeed[]} needs who needs briefing, and why.
 * @return {Promise<Function>} the writes, to run after other reads.
 */
export async function prepareBriefings(tx: Transaction, scope: {
  organizationId: string;
  siteId: string;
  planId: string;
  versionId: string;
  activityItemId: string;
  entryId: string;
  workTypeKeys: string[];
}, needs: readonly BriefingNeed[]): Promise<() => void> {
  const db = getFirestore();
  const refs = needs.map((n) => db.doc(
    `organizations/${scope.organizationId}/briefing_requirements/` +
    `${scope.versionId}_${scope.activityItemId}_${n.uid}`));
  const existing = refs.length > 0 ? await tx.getAll(...refs) : [];
  return () => {
    needs.forEach((need, i) => {
      if (existing[i].exists) {
        tx.update(refs[i], {
          entryIds: FieldValue.arrayUnion(scope.entryId),
          workTypeKeys: scope.workTypeKeys,
          updatedAt: FieldValue.serverTimestamp(),
        });
      } else {
        tx.create(refs[i], {
          organizationId: scope.organizationId,
          siteId: scope.siteId,
          planId: scope.planId,
          baselineVersionId: scope.versionId,
          activityItemId: scope.activityItemId,
          workTypeKeys: scope.workTypeKeys,
          workerUid: need.uid,
          reason: need.reason,
          status: "required",
          entryIds: [scope.entryId],
          createdAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        });
      }
    });
  };
}

/**
 * Loads a schedule week inside [tx], refusing a closed one or one planned
 * against a superseded baseline that has not been rebased.
 *
 * @param {Transaction} tx the transaction.
 * @param {string} organizationId the organization.
 * @param {string} scheduleId the week.
 * @return {Promise<object>} the week and its reference.
 */
async function loadWeek(
  tx: Transaction,
  organizationId: string,
  scheduleId: string
): Promise<{ref: Ref; week: Data; site: Data; today: string}> {
  const db = getFirestore();
  const ref = db
    .doc(`organizations/${organizationId}/work_schedules/${scheduleId}`);
  const week = (await tx.get(ref)).data();
  if (!week) throw new HttpsError("not-found", "That schedule does not exist.");
  const site = (await tx.get(
    db.doc(`organizations/${organizationId}/sites/${week.siteId}`))).data();
  if (!site) throw new HttpsError("not-found", "That site does not exist.");
  const today = todayInSiteZone(new Date(), siteTimeZone(site));
  const lastDay = weekDays(week.weekStart)[6];
  if (lastDay < today) {
    throw precondition("A past week is kept as a record and cannot change.");
  }
  if (week.baselineVersionId !== site.activeBaseline?.versionId) {
    throw precondition(BLOCK_MESSAGES.supersededBaseline +
      " A Site Manager can retry it from the schedule.");
  }
  return {ref, week, site, today};
}

/** The fields of a scheduled entry that a change may alter. */
const TRACKED = ["days", "foremanUid", "crewUids", "status",
  "ganttSource", "assignmentStatus", "urgent", "subActivities"] as const;

/**
 * The tracked fields of an entry.
 *
 * @param {Data} entry the entry.
 * @return {Record<string, unknown>} the tracked values.
 */
export function tracked(entry: Data): Record<string, unknown> {
  return {...Object.fromEntries(TRACKED.map((f) => [f, entry[f] ?? null])),
    urgent: entry.urgent === true, subActivities: entry.subActivities ?? []};
}

/**
 * Why work that is not in the Safety Plan cannot go ahead: a Stop Work for
 * the whole site. (A stop naming one baseline activity cannot name it.)
 *
 * @param {ActiveStop[]} stops the site's active stops.
 * @return {ScheduleBlock[]} the blocks.
 */
export function manualBlocks(stops: readonly ActiveStop[]): ScheduleBlock[] {
  return stops.some((s) => s.baselineActivityItemId === null) ?
    ["stopWork"] : [];
}

/**
 * The sub-activities argument: up to 20 distinct short names.
 *
 * @param {unknown} raw the untrusted list.
 * @return {string[]} the names.
 */
export function requireSubActivities(raw: unknown): string[] {
  if (raw === undefined || raw === null) return [];
  if (!Array.isArray(raw) || raw.length > 20) {
    throw new HttpsError("invalid-argument",
      "Add at most 20 sub-activities.");
  }
  return Array.from(new Set(raw.map((name) =>
    requiredString(name, "A sub-activity", 120))));
}

// ------------------------------------------------------------- catalogue

/**
 * What can be scheduled at a site: every activity of its published
 * baseline, with its work package, trade, requirements, and any reasons
 * it cannot be normally scheduled.
 */
export const getSiteScheduleCatalogue = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const siteId = arg(request, "siteId");
  await requireReader(request, organizationId, siteId);
  const {baseline, items} = await loadBaseline(null, organizationId, siteId);
  if (!baseline) return {baseline: null, activities: []};
  const stops = await loadActiveStops(null, organizationId, siteId);
  // Sub-activities the Site Manager has used before, per activity.
  const saved = new Map((await getFirestore().collection(
    `organizations/${organizationId}/sites/${siteId}/sub_activities`).get())
    .docs.map((d) => [d.id, d.data().names ?? []]));
  const uid = request.auth?.uid as string;
  const membership = (await getFirestore().doc(
    `users/${uid}/memberships/${organizationId}`).get()).data();
  const people = operationalScope(membership)?.kind === "organization" ?
    await sitePeople(organizationId, siteId) :
    {foremen: [], workers: []};
  return {
    people,
    baseline: {planId: baseline.planId, versionId: baseline.versionId,
      versionNumber: baseline.versionNumber},
    activities: items
      .filter((i) => i.type === "activity" && i.status === "active")
      .map((activity) => {
        const blocks = scheduleBlocks({activeBaseline: baseline, items,
          activityId: activity.id, activeStops: stops});
        return {
          activityItemId: activity.id,
          name: activity.fields.name ?? "",
          blocks,
          blockMessages: blocks.map((b) => BLOCK_MESSAGES[b]),
          subActivities: saved.get(activity.id) ?? [],
          requirements: activityRequirements(items, activity.id),
        };
      }),
  };
});

/**
 * The current Safety Plan requirements, grouped by each project and its
 * site. Admins, Site Managers and Safety Officers can see every project;
 * Foremen and Workers see only their assigned sites.
 */
export const getOrganizationPublishedPlanCatalogues = onCall(
  async (request) => {
    const organizationId = arg(request, "organizationId");
    const uid = request.auth?.uid;
    if (!uid) throw denied();
    const db = getFirestore();
    const [profileSnapshot, membershipSnapshot] = await Promise.all([
      db.doc(`users/${uid}`).get(),
      db.doc(`users/${uid}/memberships/${organizationId}`).get(),
    ]);
    const profile = profileSnapshot.data();
    const membership = membershipSnapshot.data();
    if (profile?.accountStatus !== "active") throw denied();

    let siteSnapshots: FirebaseFirestore.DocumentSnapshot[] = [];
    if (profile.platformRole === "admin" ||
        (membership?.status === "active" &&
          (membership.role === "admin" ||
            membership.role === "siteManager" ||
            hasRoleCapability(membership, "verification.siteSafety")))) {
      const sites = await db.collection(`organizations/${organizationId}/sites`)
        .where("status", "==", "active").get();
      siteSnapshots = sites.docs;
    } else if (membership?.status === "active" &&
        ["foreman", "worker"].includes(membership.role) &&
        Array.isArray(membership.siteIds)) {
      const siteIds = Array.from(new Set(membership.siteIds.filter(
        (siteId: unknown): siteId is string =>
          typeof siteId === "string" && siteId.length > 0
      )));
      for (const siteId of siteIds) {
        await requireReader(request, organizationId, siteId);
      }
      const snapshots = await Promise.all(siteIds.map((siteId) =>
        db.doc(`organizations/${organizationId}/sites/${siteId}`).get()
      ));
      siteSnapshots = snapshots.filter((site) =>
        site.exists && site.data()?.status === "active");
    } else {
      throw denied();
    }

    const projects = await Promise.all(
      siteSnapshots.map(async (siteSnapshot) => {
        const site = siteSnapshot.data() ?? {};
        const projectId = requiredString(site.projectId, "site.projectId", 128);
        const projectSnapshot = await db.doc(
          `organizations/${organizationId}/projects/${projectId}`
        ).get();
        const project = projectSnapshot.data();
        if (!projectSnapshot.exists || !project) {
          throw precondition("A site's project could not be loaded.");
        }
        const siteId = siteSnapshot.id;
        const {baseline, items} = await loadBaseline(
          null, organizationId, siteId
        );
        return {
          projectId,
          projectName: requiredString(project.name, "project.name", 200),
          siteId,
          siteName: requiredString(site.name, "site.name", 200),
          baseline: baseline ? {
            planId: baseline.planId,
            versionId: baseline.versionId,
            versionNumber: baseline.versionNumber,
          } : null,
          activities: baseline ? items
            .filter((item) => item.type === "activity" &&
              item.status === "active")
            .map((activity) => ({
              activityItemId: activity.id,
              name: activity.fields.name ?? "",
              blockMessages: [],
              requirements: activityRequirements(items, activity.id),
            })) : [],
        };
      })
    );

    projects.sort((a, b) => a.projectName.localeCompare(b.projectName) ||
      a.siteName.localeCompare(b.siteName));
    return {projects};
  }
);

// ------------------------------------------------------------------ weeks

/**
 * Opens a week's schedule for a site, pinned to its active baseline.
 * Site Manager only; the current or a future week.
 */
export const createScheduleWeek = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const siteId = arg(request, "siteId");
  const weekStart = requireWeekStart((request.data ?? {}).weekStart);
  const uid = await requireScheduler(request, organizationId);
  const scheduleId = `${siteId}_${weekStart}`;
  const ref = getFirestore()
    .doc(`organizations/${organizationId}/work_schedules/${scheduleId}`);
  await getFirestore().runTransaction(async (tx) => {
    const {site, baseline} = await loadBaseline(tx, organizationId, siteId);
    if (weekDays(weekStart)[6] <
      todayInSiteZone(new Date(), siteTimeZone(site))) {
      throw precondition("You can't schedule a week that has passed.");
    }
    if (!baseline) refuseIfBlocked(["noBaseline"]);
    if ((await tx.get(ref)).exists) {
      throw new HttpsError("already-exists", "That week is already open.");
    }
    tx.create(ref, {
      organizationId,
      siteId,
      weekStart,
      status: "draft",
      baselinePlanId: baseline?.planId,
      baselineVersionId: baseline?.versionId,
      baselineVersionNumber: baseline?.versionNumber ?? null,
      entryCount: 0,
      createdBy: uid,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    recordHistory(tx, ref, {kind: "weekCreated", entryId: null,
      actorUid: uid, reason: null, before: null,
      after: {baselineVersionId: baseline?.versionId}});
    audit(tx, {organizationId, scheduleId, actorUid: uid,
      action: "schedule.weekCreated", metadata: {siteId, weekStart}});
  });
  return {scheduleId};
});

/**
 * Issues a draft week to the crews. Every normal entry must still be
 * schedulable. From now on every change needs a reason.
 */
export const issueScheduleWeek = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const scheduleId = arg(request, "scheduleId");
  const uid = await requireScheduler(request, organizationId);
  await getFirestore().runTransaction(async (tx) => {
    const {ref, week} = await loadWeek(tx, organizationId, scheduleId);
    if (week.status !== "draft") throw precondition("Already issued.");
    const {baseline, items} = await loadBaseline(tx, organizationId,
      week.siteId);
    const stops = await loadActiveStops(tx, organizationId, week.siteId);
    const entries = await tx.get(ref.collection("entries")
      .where("status", "==", "scheduled"));
    if (entries.empty) throw precondition("Schedule some work first.");
    for (const entry of entries.docs) {
      if (typeof entry.data().foremanUid !== "string" ||
        !entry.data().foremanUid) {
        throw precondition("Assign a Foreman to every imported activity " +
          "before issuing this week.");
      }
      if (entry.data().kind === "manual") {
        refuseIfBlocked(manualBlocks(stops));
        continue;
      }
      if (entry.data().kind !== "normal") continue;
      refuseIfBlocked(scheduleBlocks({activeBaseline: baseline, items,
        activityId: entry.data().activityItemId, activeStops: stops}));
    }
    tx.update(ref, {status: "issued", issuedBy: uid,
      issuedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp()});
    recordHistory(tx, ref, {kind: "weekIssued", entryId: null, actorUid: uid,
      reason: null, before: {status: "draft"}, after: {status: "issued"}});
    audit(tx, {organizationId, scheduleId, actorUid: uid,
      action: "schedule.weekIssued", metadata: {}});
  });
  return {scheduleId, status: "issued"};
});

/**
 * Converts a completed, active-site Gantt extraction into unissued weekly
 * schedule entries. Only exact, fully verified AHA matches are populated;
 * existing or issued entries are never changed. The Site Manager assigns
 * people and issues each week through the normal schedule workflow.
 */
export const populateScheduleFromGantt = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const siteId = arg(request, "siteId");
  const runId = arg(request, "runId", 128);
  if (!/^[A-Za-z0-9_-]{1,128}$/.test(runId)) {
    throw new HttpsError("invalid-argument", "runId is invalid.");
  }
  const uid = await requireScheduler(request, organizationId);
  const db = getFirestore();
  const siteRef = db.doc(`organizations/${organizationId}/sites/${siteId}`);
  const site = (await siteRef.get()).data();
  const baseline = site?.activeBaseline;
  if (!site || !baseline?.planId || !baseline?.versionId ||
    !site.activeGantt?.revisionId) {
    throw precondition("The site needs an active Safety Plan and Gantt " +
      "revision before importing work.");
  }
  const runRef = siteRef.collection("gantt_import_runs").doc(runId);
  const run = (await runRef.get()).data();
  if (!run || run.status !== "completed" ||
    run.documentRevisionId !== site.activeGantt.revisionId) {
    throw precondition("Extract the current Gantt revision before importing.");
  }
  const importRef = siteRef.collection("schedule_imports").doc(runId);
  const claim = await db.runTransaction(async (tx) => {
    const current = (await tx.get(importRef)).data();
    if (current?.status === "completed") return "completed";
    if (current?.status === "processing" && current.startedAt?.toDate &&
      Date.now() - current.startedAt.toDate().getTime() < 10 * 60 * 1000) {
      return "processing";
    }
    tx.set(importRef, {organizationId, siteId, planId: baseline.planId,
      baselineVersionId: baseline.versionId, ganttRunId: runId,
      documentRevisionId: run.documentRevisionId, status: "processing",
      startedBy: uid, startedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp()}, {merge: true});
    return "claimed";
  });
  if (claim === "completed") {
    const saved = (await importRef.get()).data() ?? {};
    return {...saved, alreadyImported: true};
  }
  if (claim === "processing") {
    throw new HttpsError("aborted", "This Gantt import is already running.");
  }

  const {items} = await loadBaseline(null, organizationId, siteId);
  const stops = await loadActiveStops(null, organizationId, siteId);
  const today = todayInSiteZone(new Date(), siteTimeZone(site));
  const proposals = await runRef.collection("proposals")
    .orderBy("sequenceOrder").limit(500).get();
  const allActive = items.filter((item) => item.status === "active");
  const outcomes: Array<Record<string, unknown>> = [];
  let created = 0;
  let existing = 0;
  let unresolved = 0;
  let blocked = 0;
  let missingDates = 0;
  let pendingAssignments = 0;
  try {
    for (const proposalDoc of proposals.docs) {
      const proposal = proposalDoc.data();
      const targetName = String(proposal.subactivity || proposal.activity || "")
        .trim().toLowerCase();
      const matches = allActive.filter((item) => {
        if (item.type !== "activity" ||
          String(item.fields.name ?? "").trim().toLowerCase() !== targetName) {
          return false;
        }
        if (proposal.workPackage) {
          const parent = allActive.find((candidate) =>
            candidate.id === item.parentItemId &&
            candidate.type === "workPackage");
          if (String(parent?.fields.name ?? "").trim().toLowerCase() !==
            String(proposal.workPackage).trim().toLowerCase()) return false;
        }
        return true;
      });
      let outcome: Record<string, unknown> = {
        proposalId: proposalDoc.id, activity: proposal.activity,
      };
      if (matches.length !== 1) {
        unresolved++;
        outcome = {...outcome, status: matches.length ? "ambiguousMatch" :
          "noAhaMatch"};
      } else {
        const activity = matches[0];
        const requirements = activityRequirements(items, activity.id);
        const requirementIds = new Set([
          ...requirements.ahas.map((x) => x.id),
          ...requirements.hazards.map((x) => x.id),
          ...requirements.controls.map((x) => x.id),
        ]);
        const verified = requirementIds.size > 0 &&
          allActive.filter((x) => requirementIds.has(x.id))
            .every((x) => x.verificationStatus === "verified") &&
          requirements.hazards.length > 0 && requirements.controls.length > 0;
        const activityBlocks = scheduleBlocks({activeBaseline: baseline,
          items, activityId: activity.id, activeStops: stops});
        if (!verified || activityBlocks.length > 0) {
          blocked++;
          outcome = {...outcome, activityItemId: activity.id,
            status: "safetyReviewRequired",
            reasons: [...(!verified ? ["A verified adopted AHA with hazards " +
              "and controls is required."] : []),
            ...activityBlocks.map((b) => BLOCK_MESSAGES[b])]};
        } else if (typeof proposal.startDate !== "string" ||
          typeof proposal.endDate !== "string" ||
          !parseDay(proposal.startDate) || !parseDay(proposal.endDate)) {
          missingDates++;
          outcome = {...outcome, activityItemId: activity.id,
            status: "datesNeedReview"};
        } else {
          const start = proposal.startDate as string;
          const end = proposal.endDate as string;
          const startDate = parseDay(start) as Date;
          const endDate = parseDay(end) as Date;
          if (end < start || endDate.getTime() - startDate.getTime() >
            3650 * 86400000) {
            missingDates++;
            outcome = {...outcome, activityItemId: activity.id,
              status: "datesNeedReview"};
          } else {
            const days: string[] = [];
            for (let date = startDate; date <= endDate;
              date = new Date(date.getTime() + 86400000)) {
              const day = date.toISOString().slice(0, 10);
              if (day >= today) days.push(day);
            }
            const byWeek = new Map<string, string[]>();
            for (const day of days) {
              const monday = mondayOf(day);
              byWeek.set(monday, [...(byWeek.get(monday) ?? []), day]);
            }
            let rowCreated = 0;
            let rowExisting = 0;
            for (const [weekStart, weekDaysForActivity] of byWeek) {
              const scheduleId = `${siteId}_${weekStart}`;
              const scheduleRef = db.doc(`organizations/${organizationId}/` +
                `work_schedules/${scheduleId}`);
              const entryId = `g_${runId}_${proposalDoc.id}_${weekStart}`;
              const result = await db.runTransaction(async (tx) => {
                const freshSite = (await tx.get(siteRef)).data();
                const week = (await tx.get(scheduleRef)).data();
                if (freshSite?.activeBaseline?.versionId !==
                    baseline.versionId ||
                  freshSite?.activeGantt?.revisionId !==
                    run.documentRevisionId) {
                  throw precondition("The active baseline or Gantt revision " +
                    "changed; retry against the current source.");
                }
                const currentStops = await loadActiveStops(tx, organizationId,
                  siteId);
                refuseIfBlocked(scheduleBlocks({activeBaseline: baseline,
                  items, activityId: activity.id, activeStops: currentStops}));
                if (week && (week.status !== "draft" ||
                  week.baselineVersionId !== baseline.versionId)) {
                  return "reviewExisting";
                }
                const targetEntry = scheduleRef.collection("entries")
                  .doc(entryId);
                if ((await tx.get(targetEntry)).exists) {
                  return "alreadyImported";
                }
                const duplicate = await tx.get(scheduleRef.collection("entries")
                  .where("activityItemId", "==", activity.id)
                  .where("status", "==", "scheduled").limit(1));
                if (!duplicate.empty) return "reviewExisting";
                const priorEntryCount = Number(week?.entryCount ?? 0);
                if (!week) {
                  tx.create(scheduleRef, {organizationId, siteId, weekStart,
                    status: "draft", baselinePlanId: baseline.planId,
                    baselineVersionId: baseline.versionId,
                    baselineVersionNumber: baseline.versionNumber ?? null,
                    entryCount: 1, createdBy: uid,
                    createdAt: FieldValue.serverTimestamp(),
                    updatedAt: FieldValue.serverTimestamp()});
                  recordHistory(tx, scheduleRef, {kind: "weekCreated",
                    entryId: null, actorUid: uid,
                    reason: "Populated from the reviewed project Gantt.",
                    before: null,
                    after: {baselineVersionId: baseline.versionId}});
                }
                const entry = {organizationId, siteId, scheduleId, weekStart,
                  activityItemId: activity.id,
                  activityName: activity.fields.name ?? "",
                  kind: "normal", authorizesNormalWork: true,
                  makeSafeReason: null, makeSafeReview: null,
                  days: weekDaysForActivity, foremanUid: null, crewUids: [],
                  trade: requirements.trade, requirements,
                  ganttSource: {runId, proposalId: proposalDoc.id,
                    documentRevisionId: proposal.documentRevisionId,
                    page: proposal.page ?? null,
                    worksheet: proposal.worksheet ?? null,
                    row: proposal.row ?? null,
                    sourceText: proposal.sourceText ?? null,
                    startDate: start, endDate: end,
                    durationDays: proposal.durationDays ?? null,
                    dependencies: proposal.dependencies ?? []},
                  baselineVersionId: baseline.versionId,
                  originalBaselineVersionId: baseline.versionId,
                  sequence: priorEntryCount + 1, status: "scheduled",
                  assignmentStatus: "required", createdBy: uid,
                  createdAt: FieldValue.serverTimestamp(),
                  updatedAt: FieldValue.serverTimestamp()};
                tx.create(targetEntry, entry);
                if (week) {
                  tx.update(scheduleRef, {
                    entryCount: FieldValue.increment(1),
                    updatedAt: FieldValue.serverTimestamp()});
                }
                recordHistory(tx, scheduleRef, {kind: "ganttEntryImported",
                  entryId, actorUid: uid, reason: null, before: null,
                  after: tracked(entry)});
                audit(tx, {organizationId, scheduleId, actorUid: uid,
                  action: "schedule.ganttEntryImported",
                  metadata: {entryId, activityItemId: activity.id,
                    runId, proposalId: proposalDoc.id}});
                return "created";
              });
              if (result === "created") rowCreated++;
              else rowExisting++;
            }
            created += rowCreated;
            existing += rowExisting;
            pendingAssignments += rowCreated;
            outcome = {...outcome, activityItemId: activity.id,
              status: rowExisting > 0 ? "existingWorkNeedsReview" :
                rowCreated > 0 ? "importedNeedsAssignment" : "pastWork",
              createdEntries: rowCreated, existingEntries: rowExisting};
          }
        }
      }
      outcomes.push(outcome);
    }
    for (let offset = 0; offset < outcomes.length; offset += 400) {
      const batch = db.batch();
      outcomes.slice(offset, offset + 400).forEach((outcome) => batch.set(
        importRef.collection("rows").doc(String(outcome.proposalId)),
        outcome));
      await batch.commit();
    }
    await importRef.update({status: "completed", createdEntries: created,
      existingEntries: existing, unresolvedActivities: unresolved,
      safetyBlockedActivities: blocked, datesNeedReview: missingDates,
      pendingAssignments, proposalCount: proposals.size,
      completedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp()});
    await db.collection("audit_logs").add({organizationId, actorUid: uid,
      action: "schedule.ganttImportCompleted",
      targetCollection: "schedule_imports", targetDocId: runId,
      metadata: {siteId, runId, createdEntries: created,
        existingEntries: existing, unresolvedActivities: unresolved,
        safetyBlockedActivities: blocked, datesNeedReview: missingDates},
      createdAt: FieldValue.serverTimestamp()});
    return {status: "completed", runId, createdEntries: created,
      existingEntries: existing, unresolvedActivities: unresolved,
      safetyBlockedActivities: blocked, datesNeedReview: missingDates,
      pendingAssignments, proposalCount: proposals.size};
  } catch (error) {
    await importRef.update({status: "failed",
      failure: error instanceof Error ? error.message.slice(0, 500) :
        "Schedule import failed.", failedAt: FieldValue.serverTimestamp()});
    throw error;
  }
});

// ---------------------------------------------------------------- entries

/**
 * Schedules a baseline activity in a week. Site Manager only. A `normal`
 * entry is refused while the activity is blocked (outstanding gap, Stop
 * Work, not verified). An `urgentMakeSafe` entry — one day, mandatory
 * reason — is the only exception, and never authorises normal work.
 */
export const scheduleActivity = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const scheduleId = arg(request, "scheduleId");
  const kind = (request.data ?? {}).kind ?? "normal";
  if (kind !== "normal" && kind !== "urgentMakeSafe" && kind !== "manual") {
    throw new HttpsError("invalid-argument",
      "kind must be normal, urgentMakeSafe or manual.");
  }
  const isManual = kind === "manual";
  const activityItemId = isManual ?
    optionalArg(request, "activityItemId", 128) :
    arg(request, "activityItemId", 128);
  const manualName = optionalArg(request, "activityName", 200);
  if (isManual && !manualName) {
    throw new HttpsError("invalid-argument",
      "A manual activity needs its name.");
  }
  const foremanUid = optionalArg(request, "foremanUid", 128);
  let crewUids = requireCrew((request.data ?? {}).crewUids);
  let leftOut: string[] = [];
  const reason = optionalArg(request, "reason");
  const ganttRunId = optionalArg(request, "ganttRunId", 128);
  const ganttProposalId = optionalArg(request, "ganttProposalId", 128);
  if ((ganttRunId === null) !== (ganttProposalId === null)) {
    throw new HttpsError("invalid-argument",
      "Both Gantt source identifiers must be provided together.");
  }
  if ((ganttRunId && !/^[A-Za-z0-9_-]{1,128}$/.test(ganttRunId)) ||
    (ganttProposalId && !/^[A-Za-z0-9_-]{1,128}$/.test(ganttProposalId))) {
    throw new HttpsError("invalid-argument", "Gantt source id is invalid.");
  }
  if (isManual && (ganttRunId || ganttProposalId)) {
    throw new HttpsError("invalid-argument",
      "A manual activity has no Gantt source.");
  }
  const uid = await requireScheduler(request, organizationId);
  const db = getFirestore();
  // The server fills in the Foreman's crew, leaving out (and naming) anyone
  // induction still holds back rather than refusing the whole activity.
  if ((request.data ?? {}).crewFromForeman === true && foremanUid) {
    const siteId = scheduleId.slice(0, -11);
    const site = (await db.doc(
      `organizations/${organizationId}/sites/${siteId}`).get()).data();
    if (typeof site?.projectId === "string") {
      ({crewUids, leftOut} = await clearedForemanCrew(organizationId, siteId,
        site.projectId, foremanUid));
    }
  }

  const created = await db.runTransaction(async (tx) => {
    const {ref, week, today} = await loadWeek(tx, organizationId,
      scheduleId);
    const days = requireDays((request.data ?? {}).days, week.weekStart,
      today);
    const {site, baseline, items} = await loadBaseline(tx, organizationId,
      week.siteId);
    let ganttSource: Record<string, unknown> | null = null;
    if (ganttRunId && ganttProposalId) {
      if (!baseline?.planId || !baseline.versionId) {
        throw precondition("The site has no published baseline " +
          "for Gantt data.");
      }
      const siteRunRef = db.doc(`organizations/${organizationId}/sites/` +
        `${week.siteId}/gantt_import_runs/${ganttRunId}`);
      const versionRunRef = db.doc(`organizations/${organizationId}/` +
        `safety_plans/${baseline.planId}/versions/${baseline.versionId}/` +
        `gantt_import_runs/${ganttRunId}`);
      const activeGantt = site.activeGantt?.revisionId ?
        site.activeGantt : null;
      const runRef = activeGantt ? siteRunRef : versionRunRef;
      const proposalRef = runRef.collection("proposals").doc(ganttProposalId);
      const runDoc = (await tx.get(runRef)).data();
      const proposal = (await tx.get(proposalRef)).data();
      const activity = items.find((item) => item.id === activityItemId);
      if (!runDoc || runDoc.status !== "completed" || !proposal ||
        proposal.status !== "proposed" || !activity ||
        (activeGantt && runDoc.documentRevisionId !==
          activeGantt.revisionId) ||
        String(proposal.activity ?? "").trim().toLowerCase() !==
          String(activity.fields.name ?? "").trim().toLowerCase()) {
        throw precondition("That Gantt proposal does not match this " +
          "published activity.");
      }
      const start = typeof proposal.startDate === "string" ?
        proposal.startDate : null;
      const end = typeof proposal.endDate === "string" ?
        proposal.endDate : null;
      if (!start || !end || days.some((day) => day < start || day > end)) {
        throw precondition("The selected work dates do not match the " +
          "Gantt proposal. Review its source dates first.");
      }
      ganttSource = {runId: ganttRunId, proposalId: ganttProposalId,
        documentRevisionId: proposal.documentRevisionId ?? null,
        page: proposal.page ?? null, worksheet: proposal.worksheet ?? null,
        row: proposal.row ?? null, durationDays: proposal.durationDays ?? null,
        dependencies: proposal.dependencies ?? [],
        sourceText: proposal.sourceText ?? null};
    }
    const stops = await loadActiveStops(tx, organizationId, week.siteId);
    const baselineActivityId = activityItemId ?? "";
    const blocks = scheduleBlocks({activeBaseline: baseline, items,
      activityId: baselineActivityId, activeStops: stops});
    if (isManual) {
      // Not in the Safety Plan, so only a site-wide stop applies. It stays
      // uncleared until a Safety Officer records its controls.
      refuseIfBlocked(manualBlocks(stops));
    } else if (kind === "normal") {
      refuseIfBlocked(blocks);
    } else {
      // Make-safe: never outside the baseline, never unverified content.
      refuseIfBlocked(blocks.filter((b) =>
        b !== "outstandingGap" && b !== "stopWork"));
      if (!foremanUid) {
        throw new HttpsError("invalid-argument",
          "Urgent make-safe work needs an assigned Foreman.");
      }
      if (!reason) {
        throw new HttpsError("invalid-argument",
          "An urgent make-safe entry needs its reason.");
      }
      if (days.length !== 1) {
        throw new HttpsError("invalid-argument",
          "An urgent make-safe entry covers a single day.");
      }
    }
    const duplicate = isManual ? null : await tx.get(ref.collection("entries")
      .where("activityItemId", "==", activityItemId)
      .where("status", "==", "scheduled")
      .where("kind", "==", kind).limit(1));
    if (duplicate && !duplicate.empty) {
      throw new HttpsError("already-exists",
        "That activity is already scheduled this week; change it instead.");
    }
    await requirePeople(tx, organizationId, week.siteId, foremanUid,
      crewUids, kind === "urgentMakeSafe");
    const entryRef = ref.collection("entries").doc();
    const assignedPeople = [...(foremanUid ? [foremanUid] : []), ...crewUids];
    let writeBriefings: (() => void) | undefined;
    if (assignedPeople.length > 0 && !isManual) {
      writeBriefings = await prepareBriefings(tx, {
        organizationId, siteId: week.siteId, planId: baseline?.planId,
        versionId: baseline?.versionId, activityItemId: baselineActivityId,
        entryId: entryRef.id,
        workTypeKeys: workTypesForActivity(items, baselineActivityId),
      }, assignedPeople.map((u) => ({uid: u, reason: "initial" as const})));
    }

    const requirements = activityRequirements(items,
      activityItemId ?? "");
    const activity = items.find((i) => i.id === activityItemId);
    const entry = {
      organizationId,
      siteId: week.siteId,
      scheduleId,
      weekStart: week.weekStart,
      activityItemId: isManual ? null : activityItemId,
      activityName: isManual ? manualName : activity?.fields.name ?? "",
      kind,
      authorizesNormalWork: kind !== "urgentMakeSafe",
      manualReason: isManual ? reason : null,
      makeSafeReason: kind === "urgentMakeSafe" ? reason : null,
      // UPGRADE PHASE 1 (G4): the separate make-safe review is retired.
      makeSafeReview: null,
      days,
      foremanUid,
      crewUids,
      assignmentStatus: foremanUid ? "assigned" : "required",
      trade: requirements.trade,
      requirements,
      ganttSource,
      baselineVersionId: baseline?.versionId,
      originalBaselineVersionId: baseline?.versionId,
      sequence: (week.entryCount ?? 0) + 1,
      status: "scheduled",
      createdBy: uid,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    };
    tx.create(entryRef, entry);
    tx.update(ref, {entryCount: FieldValue.increment(1),
      updatedAt: FieldValue.serverTimestamp()});
    writeBriefings?.();
    recordHistory(tx, ref, {kind: isManual ? "manualEntryScheduled" :
      kind === "normal" ? "entryScheduled" : "makeSafeRecorded",
    entryId: entryRef.id,
    actorUid: uid, reason, before: null, after: tracked(entry)});
    audit(tx, {organizationId, scheduleId, actorUid: uid,
      action: isManual ? "schedule.manualActivityScheduled" :
        kind === "normal" ?
          "schedule.activityScheduled" :
          "schedule.makeSafeRecorded",
      metadata: {entryId: entryRef.id, activityItemId, kind}});
    return {entryId: entryRef.id, versionId: baseline?.versionId as string,
      people: isManual ? [] : assignedPeople};
  });
  // R4: settle the new requirements against existing evidence (e.g. a
  // video already acknowledged). Left `required` on failure — the safe side.
  // Manual activities have no baseline requirements to settle.
  if (activityItemId) {
    await reconcileQuietly(() => reconcileForActivity(organizationId, {
      baselineVersionId: created.versionId, activityItemId,
      workerUids: created.people}, {cause: "scheduled", actorUid: uid}),
    {organizationId, scheduleId});
  }
  return {scheduleId, entryId: created.entryId, leftOut};
});

/**
 * Changes an entry's days, Foreman, crew, sub-activities or urgency. Site
 * Manager only; a reason is needed once the week is issued. A blocked
 * activity's entry can only be cancelled, not changed.
 */
export const updateScheduledActivity = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const scheduleId = arg(request, "scheduleId");
  const entryId = arg(request, "entryId", 128);
  const reason = optionalArg(request, "reason");
  const data = request.data ?? {};
  const uid = await requireScheduler(request, organizationId);

  const changed = await getFirestore().runTransaction(async (tx) => {
    const {ref, week, today} = await loadWeek(tx, organizationId,
      scheduleId);
    const entryRef = ref.collection("entries").doc(entryId);
    const entry = (await tx.get(entryRef)).data();
    if (!entry) throw new HttpsError("not-found", "That entry is gone.");
    if (entry.status !== "scheduled") {
      throw precondition("Only scheduled work can be changed.");
    }
    if (entry.kind !== "normal" && entry.kind !== "manual") {
      throw precondition("A make-safe entry can only be cancelled.");
    }
    const {baseline, items} = await loadBaseline(tx, organizationId,
      week.siteId);
    const stops = await loadActiveStops(tx, organizationId, week.siteId);
    if (entry.kind !== "manual") {
      refuseIfBlocked(scheduleBlocks({activeBaseline: baseline, items,
        activityId: entry.activityItemId, activeStops: stops}));
    }
    // Days already worked stay on the entry, so it can be changed midweek.
    const worked = (entry.days as string[]).filter((day) => day < today);
    const days = data.days === undefined ? entry.days :
      [...worked, ...requireDays(Array.isArray(data.days) ?
        data.days.filter((day: unknown) => !worked.includes(day as string)) :
        data.days, week.weekStart, today)];
    const foremanUid = data.foremanUid === undefined ?
      (typeof entry.foremanUid === "string" && entry.foremanUid ?
        entry.foremanUid : null) :
      (data.foremanUid === null || data.foremanUid === "" ? null :
        requiredString(data.foremanUid, "foremanUid", 128));
    const crewUids = data.crewUids === undefined ? entry.crewUids :
      requireCrew(data.crewUids);
    await requirePeople(tx, organizationId, week.siteId, foremanUid,
      crewUids);
    const urgent = data.urgent === undefined ? entry.urgent === true :
      data.urgent === true;
    const subActivities = data.subActivities === undefined ?
      entry.subActivities ?? [] : requireSubActivities(data.subActivities);
    const before = tracked(entry);
    const after = {...before, days, foremanUid, crewUids, urgent,
      subActivities, assignmentStatus: foremanUid ? "assigned" : "required"};
    if (JSON.stringify(before) === JSON.stringify(after)) {
      throw new HttpsError("invalid-argument", "Nothing was changed.");
    }
    // Marking work urgent changes nothing that was published.
    if (week.status === "issued" && !reason &&
      JSON.stringify({...before, urgent}) !== JSON.stringify(after)) {
      throw new HttpsError("invalid-argument",
        "This week has been issued: give the reason for the change.");
    }
    const previous = new Set([entry.foremanUid, ...(entry.crewUids ?? [])]
      .filter((person): person is string => typeof person === "string" &&
        person.length > 0));
    const recipients = [...(foremanUid ? [foremanUid] : []), ...crewUids];
    const added = recipients.filter((u) => !previous.has(u));
    let writeBriefings: (() => void) | undefined;
    if (added.length > 0 && entry.kind !== "manual") {
      writeBriefings = await prepareBriefings(tx, {
        organizationId, siteId: week.siteId, planId: baseline?.planId,
        versionId: entry.baselineVersionId,
        activityItemId: entry.activityItemId, entryId,
        workTypeKeys: workTypesForActivity(items, entry.activityItemId),
      }, added.map((u) => ({uid: u, reason: "initial" as const})));
    }
    // New steps in work with no AHA need the Safety Officer's controls again.
    const recheck = entry.kind === "manual" &&
      JSON.stringify(before.subActivities) !== JSON.stringify(subActivities);
    tx.update(entryRef, {days, foremanUid, crewUids, urgent, subActivities,
      ...(recheck ? {manualCheck: null} : {}),
      assignmentStatus: foremanUid ? "assigned" : "required",
      updatedAt: FieldValue.serverTimestamp()});
    writeBriefings?.();
    recordHistory(tx, ref, {kind: "entryChanged", entryId, actorUid: uid,
      reason, before, after});
    audit(tx, {organizationId, scheduleId, actorUid: uid,
      action: "schedule.activityChanged", metadata: {entryId, reason}});
    return {versionId: entry.baselineVersionId as string,
      activityItemId: entry.activityItemId as string, added};
  });
  if (changed.added.length > 0 && changed.activityItemId) {
    await reconcileQuietly(() => reconcileForActivity(organizationId, {
      baselineVersionId: changed.versionId,
      activityItemId: changed.activityItemId, workerUids: changed.added},
    {cause: "scheduled", actorUid: uid}), {organizationId, scheduleId});
  }
  return {scheduleId, entryId};
});

/**
 * The entry's own FOREMAN (or the Site Manager) confirms or adjusts
 * its crew: the Site Manager picks the Foreman while planning —
 * never forty crew names — and the Foreman finalises who of his
 * people actually does the work. Only the crew can change here:
 * days, Foreman and activity are untouched. A reason is optional, even on
 * an issued week: this is the Foreman's ordinary job. People added get their
 * briefings prepared exactly as a Site Manager change prepares them.
 */
export const confirmScheduleCrew = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const scheduleId = arg(request, "scheduleId");
  const entryId = arg(request, "entryId", 128);
  const crewUids = requireCrew((request.data ?? {}).crewUids);
  const reason = optionalArg(request, "reason");
  const uid = request.auth?.uid;
  if (!uid) throw denied();
  const db = getFirestore();
  const [profile, membership] = await Promise.all([
    db.doc(`users/${uid}`).get(),
    db.doc(`users/${uid}/memberships/${organizationId}`).get(),
  ]);
  if (profile.data()?.accountStatus !== "active") throw denied();
  const member = membership.data();
  const isScheduler =
    operationalScope(member)?.kind === "organization";
  const changed = await db.runTransaction(async (tx) => {
    const {ref, week} = await loadWeek(tx, organizationId, scheduleId);
    const entryRef = ref.collection("entries").doc(entryId);
    const entry = (await tx.get(entryRef)).data();
    if (!entry) throw new HttpsError("not-found", "That entry is gone.");
    const isOwnForeman = member?.status === "active" &&
      member.role === "foreman" && entry.foremanUid === uid &&
      Array.isArray(member.siteIds) &&
      member.siteIds.includes(week.siteId);
    if (!isScheduler && !isOwnForeman) throw denied();
    if (entry.status !== "scheduled") {
      throw precondition("Only scheduled work can be changed.");
    }
    if (entry.kind === "urgentMakeSafe") {
      throw precondition("A make-safe entry can only be cancelled.");
    }
    const {baseline, items} = await loadBaseline(tx, organizationId,
      week.siteId);
    const foremanUid = typeof entry.foremanUid === "string" &&
      entry.foremanUid ? entry.foremanUid : null;
    await requirePeople(tx, organizationId, week.siteId, foremanUid,
      crewUids);
    const before = tracked(entry);
    const after = {...before, crewUids};
    if (JSON.stringify(before) === JSON.stringify(after)) {
      throw new HttpsError("invalid-argument", "Nothing was changed.");
    }
    const previous = new Set([entry.foremanUid, ...(entry.crewUids ?? [])]
      .filter((p): p is string => typeof p === "string" && p.length > 0));
    const added = crewUids.filter((u) => !previous.has(u));
    let writeBriefings: (() => void) | undefined;
    if (added.length > 0 && entry.kind !== "manual") {
      writeBriefings = await prepareBriefings(tx, {
        organizationId, siteId: week.siteId, planId: baseline?.planId,
        versionId: entry.baselineVersionId,
        activityItemId: entry.activityItemId, entryId,
        workTypeKeys: workTypesForActivity(items, entry.activityItemId),
      }, added.map((u) => ({uid: u, reason: "initial" as const})));
    }
    tx.update(entryRef, {crewUids,
      updatedAt: FieldValue.serverTimestamp()});
    writeBriefings?.();
    recordHistory(tx, ref, {kind: "crewConfirmed", entryId, actorUid: uid,
      reason, before, after});
    audit(tx, {organizationId, scheduleId, actorUid: uid,
      action: "schedule.crewConfirmed", metadata: {entryId, reason}});
    return {versionId: entry.baselineVersionId as string,
      activityItemId: entry.activityItemId as string, added};
  });
  if (changed.added.length > 0 && changed.activityItemId) {
    await reconcileQuietly(() => reconcileForActivity(organizationId, {
      baselineVersionId: changed.versionId,
      activityItemId: changed.activityItemId, workerUids: changed.added},
    {cause: "scheduled", actorUid: uid}), {organizationId, scheduleId});
  }
  return {scheduleId, entryId};
});

/** Cancels an entry, with a reason. Site Manager only. Kept, not deleted. */
export const cancelScheduledActivity = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const scheduleId = arg(request, "scheduleId");
  const entryId = arg(request, "entryId", 128);
  const reason = arg(request, "reason", 1000);
  const uid = await requireScheduler(request, organizationId);
  await getFirestore().runTransaction(async (tx) => {
    const {ref} = await loadWeek(tx, organizationId, scheduleId);
    const entryRef = ref.collection("entries").doc(entryId);
    const entry = (await tx.get(entryRef)).data();
    if (!entry) throw new HttpsError("not-found", "That entry is gone.");
    if (entry.status === "cancelled") throw precondition("Already cancelled.");
    tx.update(entryRef, {status: "cancelled", cancelledBy: uid,
      cancelledAt: FieldValue.serverTimestamp(), cancellationReason: reason,
      updatedAt: FieldValue.serverTimestamp()});
    recordHistory(tx, ref, {kind: "entryCancelled", entryId, actorUid: uid,
      reason, before: tracked(entry),
      after: {...tracked(entry), status: "cancelled"}});
    audit(tx, {organizationId, scheduleId, actorUid: uid,
      action: "schedule.activityCancelled", metadata: {entryId, reason}});
  });
  return {scheduleId, entryId, status: "cancelled"};
});

/**
 * Puts the week's scheduled entries in a new order. Site Manager only;
 * `orderedEntryIds` must list every scheduled entry exactly once; a reason
 * is needed once the week is issued.
 */
export const resequenceSchedule = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const scheduleId = arg(request, "scheduleId");
  const reason = optionalArg(request, "reason");
  const ordered = (request.data ?? {}).orderedEntryIds;
  const uid = await requireScheduler(request, organizationId);
  await getFirestore().runTransaction(async (tx) => {
    const {ref, week} = await loadWeek(tx, organizationId, scheduleId);
    if (week.status === "issued" && !reason) {
      throw new HttpsError("invalid-argument",
        "This week has been issued: give the reason for the change.");
    }
    const entries = await tx.get(ref.collection("entries")
      .where("status", "==", "scheduled"));
    const ids = entries.docs.map((d) => d.id).sort();
    if (!Array.isArray(ordered) ||
      JSON.stringify([...ordered].sort()) !== JSON.stringify(ids)) {
      throw new HttpsError("invalid-argument",
        "orderedEntryIds must list every scheduled entry exactly once.");
    }
    const before = entries.docs
      .sort((a, b) => a.data().sequence - b.data().sequence)
      .map((d) => d.id);
    (ordered as string[]).forEach((id, index) => {
      tx.update(ref.collection("entries").doc(id), {sequence: index + 1,
        updatedAt: FieldValue.serverTimestamp()});
    });
    recordHistory(tx, ref, {kind: "resequenced", entryId: null,
      actorUid: uid, reason, before, after: ordered});
    audit(tx, {organizationId, scheduleId, actorUid: uid,
      action: "schedule.resequenced", metadata: {reason}});
  });
  return {scheduleId};
});

// -------------------------------------------------------------- execution

/**
 * Whether one scheduled entry may be EXECUTED as normal work today, from
 * the CURRENT baseline and Stop Work state. A make-safe entry is never
 * normal work. Readable by the site's Foremen and Workers, Site Managers
 * and Safety Officers.
 */
export const getScheduledActivityStatus = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const scheduleId = arg(request, "scheduleId");
  const entryId = arg(request, "entryId", 128);
  const db = getFirestore();
  const weekRef = db.doc(
    `organizations/${organizationId}/work_schedules/${scheduleId}`);
  const week = (await weekRef.get()).data();
  if (!week) throw new HttpsError("not-found", "That schedule does not exist.");
  await requireReader(request, organizationId, week.siteId);
  const entry = (await weekRef.collection("entries").doc(entryId).get())
    .data();
  if (!entry) throw new HttpsError("not-found", "That entry is gone.");
  const {site, baseline, items} = await loadBaseline(null, organizationId,
    week.siteId);
  const stops = await loadActiveStops(null, organizationId, week.siteId);
  return entryStatus(organizationId, scheduleId, entry, entryId, baseline,
    items, stops, currentSiteMonday(site), projectOf(site));
});

/**
 * Whether [entry] is CLEARED for execution as normal work now: scheduled,
 * normal (not make-safe), on the current baseline, not blocked, with
 * no assigned person's briefing still `required`, and (UPGRADE PHASE 3a)
 * every assigned person cleared by project induction.
 *
 * @param {string} organizationId the organization.
 * @param {string} scheduleId the entry's week.
 * @param {Data} entry the entry.
 * @param {string} entryId its id.
 * @param {Data | null} baseline the site's active baseline.
 * @param {BaselineItem[]} items that version's items.
 * @param {ActiveStop[]} stops the site's active stops.
 * @param {string} currentMonday the site's current Monday (site time zone).
 * @param {string | null} projectId the site's project (UPGRADE PHASE 3a).
 * @return {Promise<object>} the status.
 */
async function entryStatus(
  organizationId: string,
  scheduleId: string,
  entry: Data,
  entryId: string,
  baseline: Data | null,
  items: BaselineItem[],
  stops: ActiveStop[],
  currentMonday: string,
  projectId: string | null = null
): Promise<Record<string, unknown>> {
  const isManual = entry.kind === "manual";
  const blocks: ScheduleBlock[] = isManual ? manualBlocks(stops) :
    scheduleBlocks({activeBaseline: baseline,
      items, activityId: entry.activityItemId, activeStops: stops});
  if (entry.baselineVersionId !== baseline?.versionId) {
    blocks.push("supersededBaseline");
  }
  // P1 (D1): the Safety Officer's review — part of this SINGLE clearance
  // calculation; a displayed status, not field enforcement.
  blocks.push(...await entrySafetyBlocks(organizationId, scheduleId,
    entryId, entry, currentMonday));
  const people: string[] = [entry.foremanUid, ...(entry.crewUids ?? [])]
    .filter((uid): uid is string => typeof uid === "string" && uid.length > 0);
  const required = await getFirestore()
    .collection(`organizations/${organizationId}/briefing_requirements`)
    .where("baselineVersionId", "==", entry.baselineVersionId)
    .where("activityItemId", "==", entry.activityItemId)
    .where("status", "==", "required")
    .get();
  const outstandingBriefings = required.docs
    .map((d) => d.data().workerUid as string)
    .filter((uid) => people.includes(uid))
    .sort();
  // UPGRADE PHASE 3a (P3-1, B1, B2): project induction — its own check.
  // Not inducted, re-acknowledgement due or expired → "Not inducted – Not
  // cleared"; awaiting sign-off is shown but never blocks. Publishing a
  // week stays allowed (provisional assignment).
  const induction = projectId ? await projectInductionStatuses(
    organizationId, projectId, [...new Set(people)].sort(), new Date()) :
    new Map<string, string>();
  const notInducted = [...induction.entries()]
    .filter(([, s]) => s === "notInducted" || s === "reAcknowledgementDue" ||
      s === "expired")
    .map(([uid, status]) => ({uid, status}));
  const awaitingInductionSignOff = [...induction.entries()]
    .filter(([, s]) => s === "awaitingSignOff").map(([uid]) => uid);
  const reasons = [
    ...blocks.map((b) => BLOCK_MESSAGES[b]),
    ...(typeof entry.foremanUid === "string" && entry.foremanUid ? [] :
      ["A Foreman must be assigned before this week can be issued."]),
    ...(entry.status === "scheduled" ? [] : [`It is ${entry.status}.`]),
    ...(entry.kind === "urgentMakeSafe" ?
      ["It is an urgent make-safe entry, not normal work."] : []),
    ...(isManual && !entry.manualCheck ?
      ["This work is not in the Safety Plan. The Safety Officer must set " +
        "its controls before it starts."] : []),
    ...(outstandingBriefings.length === 0 ? [] :
      [`${outstandingBriefings.length} assigned ` +
        `${outstandingBriefings.length === 1 ? "person has" : "people have"}` +
        " a briefing still outstanding."]),
    ...(notInducted.length === 0 ? [] :
      [`${notInducted.length} assigned ` +
        `${notInducted.length === 1 ? "person is" : "people are"}` +
        " not inducted on this project (Not inducted – Not cleared)."]),
  ];
  return {
    entryId,
    executable: reasons.length === 0,
    makeSafeOnly: entry.kind === "urgentMakeSafe",
    blocks,
    outstandingBriefings,
    notInducted,
    awaitingInductionSignOff,
    reasons,
  };
}

/**
 * UPGRADE PHASE 3a: the project of [site], or null.
 *
 * @param {Data | undefined | null} site the site.
 * @return {string | null} the project id.
 */
function projectOf(site: Data | undefined | null): string | null {
  return typeof site?.projectId === "string" && site.projectId ?
    site.projectId : null;
}

// ------------------------------------------------------------- rebasing

/**
 * SERVER-INTERNAL (called after `publishSafetyPlanVersion`): rebases the
 * site's CURRENT and FUTURE weeks onto the newly published baseline.
 * Past weeks are never touched. For each scheduled entry:
 *  - activity still in the baseline → pinned to the new version, its
 *    requirement snapshot refreshed; if the activity is NEW or CHANGED in
 *    this version, its people get `changedActivity` briefing requirements,
 *    otherwise their requirements are CARRIED FORWARD to the new version;
 *  - activity no longer in it → `needsReplanning`.
 * Every rebase is in the week's history.
 *
 * @param {object} params the publication.
 * @param {string} params.organizationId the organization.
 * @param {string} params.siteId the site.
 * @return {Promise<object>} how many weeks and entries changed.
 */
export async function rebaseSchedulesForBaseline(params: {
  organizationId: string;
  siteId: string;
}): Promise<{weeks: number; rebased: number; needsReplanning: number}> {
  const db = getFirestore();
  const {organizationId, siteId} = params;
  const siteRef = db.doc(`organizations/${organizationId}/sites/${siteId}`);
  const siteData = (await siteRef.get()).data();
  const monday = mondayOf(todayInSiteZone(new Date(),
    siteTimeZone(siteData)));
  const weeks = await db
    .collection(`organizations/${organizationId}/work_schedules`)
    .where("siteId", "==", siteId)
    .where("weekStart", ">=", monday)
    .get();
  const {baseline, items} = await loadBaseline(null, organizationId, siteId);
  if (!baseline) return {weeks: 0, rebased: 0, needsReplanning: 0};
  const {added, changed} = changedActivities(items);
  const newOrChanged = new Set([...added, ...changed]);
  const activeActivities = new Set(items
    .filter((i) => i.type === "activity" && i.status === "active")
    .map((i) => i.id));

  let weekCount = 0;
  let rebased = 0;
  let needsReplanning = 0;
  for (const weekDoc of weeks.docs) {
    if (weekDoc.data().baselineVersionId === baseline.versionId) continue;
    weekCount++;
    const previousVersionId = weekDoc.data().baselineVersionId;
    const entries = await weekDoc.ref.collection("entries")
      .where("status", "==", "scheduled").get();
    for (const entryDoc of entries.docs) {
      const entry = entryDoc.data();
      // Idempotent: an entry already moved by an earlier attempt is kept.
      if (entry.baselineVersionId === baseline.versionId) continue;
      await db.runTransaction(async (tx) => {
        const people: string[] = [entry.foremanUid, ...entry.crewUids]
          .filter((person): person is string => typeof person === "string" &&
            person.length > 0);
        if (entry.kind === "manual") {
          // Never was in a Safety Plan: it simply moves with its week.
          tx.update(entryDoc.ref, {baselineVersionId: baseline.versionId,
            updatedAt: FieldValue.serverTimestamp()});
          return;
        }
        if (!activeActivities.has(entry.activityItemId)) {
          tx.update(entryDoc.ref, {status: "needsReplanning",
            updatedAt: FieldValue.serverTimestamp()});
          recordHistory(tx, weekDoc.ref, {kind: "needsReplanning",
            entryId: entryDoc.id, actorUid: null,
            reason: "The activity is not in the new baseline.",
            before: {baselineVersionId: previousVersionId},
            after: {baselineVersionId: baseline.versionId}});
          needsReplanning++;
          return;
        }
        const reason = newOrChanged.has(entry.activityItemId) ?
          "changedActivity" as const :
          "carriedForward" as const;
        const writeBriefings = await prepareBriefings(tx, {
          organizationId, siteId, planId: baseline.planId,
          versionId: baseline.versionId,
          activityItemId: entry.activityItemId, entryId: entryDoc.id,
          workTypeKeys: workTypesForActivity(items, entry.activityItemId),
        }, people.map((u) => ({uid: u, reason})));
        // P1 (D2): re-open or carry forward the Safety Officer's review in
        // the same transaction as the re-base.
        const writeReview = await prepareSafetyReviewRebase(tx, {
          organizationId, scheduleId: weekDoc.id, entryId: entryDoc.id,
          entry, newBaselineVersionId: baseline.versionId,
          r3ChangedActivity: reason === "changedActivity", items});
        tx.update(entryDoc.ref, {
          baselineVersionId: baseline.versionId,
          requirements: activityRequirements(items, entry.activityItemId),
          rebasedFromVersionIds: FieldValue.arrayUnion(previousVersionId),
          updatedAt: FieldValue.serverTimestamp(),
        });
        writeBriefings();
        writeReview();
        recordHistory(tx, weekDoc.ref, {kind: "baselineRebased",
          entryId: entryDoc.id, actorUid: null,
          reason: reason === "changedActivity" ?
            "The activity is new or changed in the new baseline; its people " +
              "need a supplementary briefing." :
            "The activity is unchanged in the new baseline.",
          before: {baselineVersionId: previousVersionId},
          after: {baselineVersionId: baseline.versionId}});
        rebased++;
      });
      if (entry.kind === "manual") continue;
      // R4: carried-forward requirements may already be met by a video
      // whose content is unchanged in the new baseline.
      await reconcileQuietly(() => reconcileForActivity(organizationId, {
        baselineVersionId: baseline.versionId,
        activityItemId: entry.activityItemId,
        workerUids: [entry.foremanUid, ...(entry.crewUids ?? [])]
          .filter((person): person is string => typeof person === "string" &&
            person.length > 0)},
      {cause: "baselineRebased", actorUid: null}),
      {organizationId, siteId});
    }
    await weekDoc.ref.update({
      baselinePlanId: baseline.planId,
      baselineVersionId: baseline.versionId,
      baselineVersionNumber: baseline.versionNumber ?? null,
      rebasedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
  }
  logger.info("schedules rebased", {organizationId, siteId, weeks: weekCount,
    rebased, needsReplanning});
  return {weeks: weekCount, rebased, needsReplanning};
}

/**
 * Runs the schedule switch-over for [siteId] and RECORDS its outcome on
 * the site (`scheduleRebase`) with an audit entry: `completed`, or
 * `failed` with the error (then re-thrown). Safe to run again.
 *
 * @param {object} params what to run.
 * @param {string} params.organizationId the organization.
 * @param {string} params.siteId the site.
 * @param {string | null} params.actorUid who asked (null: publication).
 * @return {Promise<object>} the rebase result.
 */
export async function runTrackedScheduleRebase(params: {
  organizationId: string;
  siteId: string;
  actorUid: string | null;
}): Promise<{weeks: number; rebased: number; needsReplanning: number}> {
  const db = getFirestore();
  const siteRef = db.doc(
    `organizations/${params.organizationId}/sites/${params.siteId}`);
  const target = (await siteRef.get()).data()?.activeBaseline?.versionId ??
    null;
  const record = async (status: string, extra: Record<string, unknown>) => {
    const batch = db.batch();
    batch.update(siteRef, {
      "scheduleRebase.status": status,
      "scheduleRebase.targetVersionId": target,
      "scheduleRebase.attempts": FieldValue.increment(1),
      "scheduleRebase.lastAttemptAt": FieldValue.serverTimestamp(),
      "scheduleRebase.lastAttemptBy": params.actorUid,
      "scheduleRebase.error": extra.error ?? null,
    });
    batch.set(db.collection("audit_logs").doc(), {
      organizationId: params.organizationId,
      actorUid: params.actorUid,
      action: status === "completed" ?
        "schedule.rebaseCompleted" :
        "schedule.rebaseFailed",
      targetCollection: "sites",
      targetDocId: params.siteId,
      metadata: {targetVersionId: target, ...extra},
      createdAt: FieldValue.serverTimestamp(),
    });
    await batch.commit();
  };
  try {
    // R4: first decide which approved videos are still accurate for the
    // new baseline, so carried-forward requirements can use them.
    const videos = await updateVideoCoverageForBaseline(params);
    const result = await rebaseSchedulesForBaseline(params);
    await record("completed", {...result, videos});
    return result;
  } catch (error) {
    await record("failed", {error: String(error).slice(0, 500)});
    throw error;
  }
}

/**
 * Retries the schedule switch-over for a site after a failure (or to
 * confirm it). Site Manager only. Audited; idempotent.
 */
export const retryScheduleRebase = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const siteId = arg(request, "siteId");
  const uid = await requireScheduler(request, organizationId);
  try {
    const result = await runTrackedScheduleRebase({organizationId, siteId,
      actorUid: uid});
    return {siteId, status: "completed", ...result};
  } catch (error) {
    throw new HttpsError("internal",
      "The schedule switch-over failed again; it has been recorded. " +
        "Please try later.");
  }
});

// ------------------------------------------------------ make-safe review

/**
 * Every urgent make-safe record in the organization, with any review
 * recorded before the separate review was retired (UPGRADE PHASE 1, G4).
 * Safety Officer only; no longer used by the app.
 */
export const listMakeSafeRecords = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  await requireOverseer(request, organizationId);
  const snapshot = await getFirestore().collectionGroup("entries")
    .where("organizationId", "==", organizationId)
    .where("kind", "==", "urgentMakeSafe")
    .get();
  return {
    records: snapshot.docs.map((d) => {
      const e = d.data();
      return {
        scheduleId: e.scheduleId,
        entryId: d.id,
        siteId: e.siteId,
        weekStart: e.weekStart,
        activityItemId: e.activityItemId,
        activityName: e.activityName,
        days: e.days,
        reason: e.makeSafeReason,
        status: e.status,
        review: e.makeSafeReview ?? null,
      };
    }),
  };
});

/**
 * RETIRED (UPGRADE PHASE 1, G4): the separate Safety Officer review of a
 * make-safe record. Callers are still authorized first (so other roles
 * keep the opaque refusal); a Safety Officer is then told it is retired.
 * Nothing is written. Reviews recorded before stay on their entries.
 */
export const reviewMakeSafeEntry = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  await requireOverseer(request, organizationId);
  throw precondition("The separate make-safe review has been retired. " +
    "Raise any concern through a hazard, corrective action or Stop Work.");
});

// ----------------------------------------------------------- week view

/**
 * One site-week as the app shows it: the week (or null), its entries with
 * their SERVER-computed clearance status and outstanding briefings, the
 * names of the people on them, and the site's switch-over state. A Site
 * Manager or Safety Officer sees every entry; a Foreman or Worker only the
 * entries they are on.
 */
export const getScheduleWeekView = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const siteId = arg(request, "siteId");
  const weekStart = requireWeekStart((request.data ?? {}).weekStart);
  const uid = await requireReader(request, organizationId, siteId);
  const db = getFirestore();
  const membership = (await db.doc(
    `users/${uid}/memberships/${organizationId}`).get()).data();
  const crewOnly = membership?.role === "foreman" ||
    membership?.role === "worker";
  const {site, baseline, items} = await loadBaseline(null, organizationId,
    siteId);
  const timeZone = siteTimeZone(site);
  const currentMonday = currentSiteMonday(site);
  const weekRef = db.doc(`organizations/${organizationId}/work_schedules/` +
    `${siteId}_${weekStart}`);
  const week = (await weekRef.get()).data() ?? null;
  const stops = await loadActiveStops(null, organizationId, siteId);
  const entryDocs = week ?
    (await weekRef.collection("entries").get()).docs :
    [];
  const [reviewDocs, findingDocs] = week && !crewOnly ?
    await Promise.all([
      weekRef.collection("safety_reviews").get().then((s) => s.docs),
      weekRef.collection("safety_findings").get().then((s) => s.docs),
    ]) :
    [[], []];
  const entries = [];
  const people = new Set<string>();
  for (const doc of entryDocs) {
    const e = doc.data();
    const onIt = [e.foremanUid, ...(e.crewUids ?? [])]
      .filter((person): person is string => typeof person === "string" &&
        person.length > 0);
    if (crewOnly && !onIt.includes(uid)) continue;
    onIt.forEach((p) => people.add(p));
    const status = await entryStatus(organizationId, weekRef.id, e, doc.id,
      baseline, items, stops, currentMonday, projectOf(site));
    entries.push({
      entryId: doc.id,
      activityItemId: e.activityItemId,
      activityName: e.activityName,
      kind: e.kind,
      authorizesNormalWork: e.authorizesNormalWork === true,
      makeSafeReason: e.makeSafeReason ?? null,
      makeSafeReview: e.makeSafeReview ?? null,
      manualReason: e.manualReason ?? null,
      manualCheck: e.manualCheck ?
        {controls: e.manualCheck.controls, byName: e.manualCheck.byName} :
        null,
      urgent: e.urgent === true,
      subActivities: e.subActivities ?? [],
      days: e.days,
      sequence: e.sequence,
      foremanUid: e.foremanUid,
      crewUids: e.crewUids ?? [],
      trade: e.trade ?? null,
      requirements: crewOnly && e.requirements ? {...e.requirements,
        hazards: crewItems(e.requirements.hazards ?? []),
        controls: crewItems(e.requirements.controls ?? [])} :
        e.requirements ?? null,
      baselineVersionId: e.baselineVersionId,
      status: e.status,
      cancellationReason: e.cancellationReason ?? null,
      clearance: status,
      // P1: the review state for Site Managers and Safety Officers only;
      // crews see just the displayed clearance reasons.
      ...(crewOnly ? {} : {safetyReview: await entryReviewSummary({
        organizationId, scheduleId: weekRef.id, entryId: doc.id, entry: e,
        currentMonday,
        review: reviewDocs.find((r) => r.id === doc.id)?.data(),
        findings: findingDocs.filter((f) => f.data().entryId === doc.id)
          .map((f) => f.data())})}),
    });
  }
  entries.sort((a, b) => (a.sequence ?? 0) - (b.sequence ?? 0));
  const names: Record<string, string> = {};
  const profiles = people.size > 0 ?
    await db.getAll(...Array.from(people).map((p) => db.doc(`users/${p}`))) :
    [];
  for (const profile of profiles) {
    names[profile.id] = profile.data()?.name ?? profile.id;
  }
  return {
    siteId,
    weekStart,
    timeZone,
    today: todayInSiteZone(new Date(), timeZone),
    days: weekDays(weekStart),
    week: week ?
      {scheduleId: weekRef.id, status: week.status,
        baselineVersionId: week.baselineVersionId,
        baselineVersionNumber: week.baselineVersionNumber ?? null,
        onCurrentBaseline: week.baselineVersionId === baseline?.versionId} :
      null,
    currentBaseline: baseline ?
      {versionId: baseline.versionId,
        versionNumber: baseline.versionNumber ?? null} :
      null,
    scheduleRebase: site.scheduleRebase ?? null,
    canSchedule: operationalScope(membership)?.kind === "organization",
    entries,
    names,
  };
});

/**
 * Authorizes an active Safety Officer of [organizationId].
 *
 * @param {CallableRequest} request the request.
 * @param {string} organizationId the organization.
 * @return {Promise<string>} the uid.
 */
export async function requireOverseer(
  request: CallableRequest,
  organizationId: string
): Promise<string> {
  const uid = request.auth?.uid;
  if (!uid) throw denied();
  const db = getFirestore();
  const [profile, membership] = await Promise.all([
    db.doc(`users/${uid}`).get(),
    db.doc(`users/${uid}/memberships/${organizationId}`).get(),
  ]);
  if (profile.data()?.accountStatus !== "active") throw denied();
  if (!hasRoleCapability(membership.data(), "verification.siteSafety")) {
    throw denied();
  }
  return uid;
}
