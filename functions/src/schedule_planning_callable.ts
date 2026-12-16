/**
 * Planning work in ONE step (2026-12-16), for a Site Manager who runs ten or
 * more projects with up to thirty Foremen.
 *
 * - `scheduleWork`: several activities, any dates from today on (in any
 *   weeks), and several Foremen at once. The server opens the weeks it
 *   needs and fills in each Foreman's crew; nobody picks Workers one by one.
 *   Each activity, Foreman and week becomes one schedule entry under the
 *   rules in `schedule_callable.ts`. What cannot be scheduled is reported
 *   with its reason and never stops the rest.
 * - `checkManualActivity`: a Safety Officer records the controls for work
 *   that is not in the Safety Plan. Until then it is shown as not cleared.
 * - `getScheduleOverview`: every site's week at a glance.
 */

import {FieldValue, getFirestore} from "firebase-admin/firestore";
import {logger} from "firebase-functions";
import {createHash} from "crypto";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {reconcileForActivity, reconcileQuietly} from "./briefing_satisfaction";
import {clearedForemanCrew, sitePeople} from "./crew_callable";
import {inductionBlockedUids} from "./induction_status";
import {createNotification} from "./notification_callable";
import {eligibleRecipients} from "./notification_pipeline";
import {safetyOfficersOf} from "./notification_triggers";
import {requiredString} from "./safety_plan_model";
import {
  arg,
  audit,
  loadActiveStops,
  loadBaseline,
  manualBlocks,
  precondition,
  prepareBriefings,
  recordHistory,
  requireOverseer,
  requirePeople,
  requireScheduler,
  requireSubActivities,
  tracked,
  workTypesForActivity,
} from "./schedule_callable";
import {
  BLOCK_MESSAGES,
  BaselineItem,
  activityRequirements,
  mondayOf,
  parseDay,
  requireWeekStart,
  scheduleBlocks,
  siteTimeZone,
  todayInSiteZone,
} from "./schedule_model";

type Data = FirebaseFirestore.DocumentData;

/** The furthest ahead work may be planned, and the most per request. */
const MAX_DAYS_AHEAD = 366;
const MAX_DAYS = 92;
const MAX_ENTRIES = 300;

/** One piece of work to plan. */
interface WorkItem {
  /** Null: work that is not in the Safety Plan. */
  activityItemId: string | null;
  name: string;
  subActivities: string[];
  foremanUids: string[];
}

/**
 * The work dates: any dates from [today] on, in any weeks.
 *
 * @param {unknown} raw the untrusted list.
 * @param {string} today today at the site.
 * @return {Map<string, string[]>} the sorted dates by their week's Monday.
 */
function requireDates(raw: unknown, today: string): Map<string, string[]> {
  if (!Array.isArray(raw) || raw.length === 0 || raw.length > MAX_DAYS) {
    throw new HttpsError("invalid-argument",
      `Choose between 1 and ${MAX_DAYS} work dates.`);
  }
  const last = (parseDay(today) as Date).getTime() +
    MAX_DAYS_AHEAD * 86400000;
  const weeks = new Map<string, string[]>();
  for (const day of [...new Set(raw)].sort()) {
    const date = parseDay(day);
    if (!date || date.getTime() > last) {
      throw new HttpsError("invalid-argument",
        "Every work date must be a real date within the next year.");
    }
    if (day < today) {
      throw new HttpsError("invalid-argument",
        "Work cannot be scheduled on a day that has passed.");
    }
    const monday = mondayOf(day);
    weeks.set(monday, [...(weeks.get(monday) ?? []), day]);
  }
  return weeks;
}

/**
 * The work to plan.
 *
 * @param {unknown} raw the untrusted list.
 * @return {WorkItem[]} the validated work.
 */
function requireItems(raw: unknown): WorkItem[] {
  if (!Array.isArray(raw) || raw.length === 0 || raw.length > 50) {
    throw new HttpsError("invalid-argument",
      "Choose between 1 and 50 activities.");
  }
  return raw.map((value) => {
    const item = (value ?? {}) as Data;
    const foremen = item.foremanUids ?? [];
    if (!Array.isArray(foremen) || foremen.length > 40) {
      throw new HttpsError("invalid-argument",
        "foremanUids must be a list of up to 40 Foremen.");
    }
    const inPlan = item.activityItemId !== undefined &&
      item.activityItemId !== null;
    return {
      activityItemId: inPlan ?
        requiredString(item.activityItemId, "activityItemId", 128) : null,
      name: inPlan ? "" :
        requiredString(item.name, "The activity's name", 200),
      subActivities: requireSubActivities(item.subActivities),
      foremanUids: [...new Set(foremen.map((uid: unknown) =>
        requiredString(uid, "foremanUids", 128)))],
    };
  });
}

/**
 * Schedules several activities on several dates with several Foremen. Site
 * Manager only. Sending the same `submissionId` again adds nothing twice.
 *
 * Returns how many entries were saved and in which weeks, which of those
 * weeks the crews cannot see yet (`unpublished`), what was skipped and why,
 * and the Workers left out until they finish induction.
 */
export const scheduleWork = onCall({timeoutSeconds: 300}, async (request) => {
  const organizationId = arg(request, "organizationId");
  const siteId = arg(request, "siteId", 128);
  const submissionId = arg(request, "submissionId", 64);
  const work = requireItems((request.data ?? {}).items);
  const urgent = (request.data ?? {}).urgent === true;
  const uid = await requireScheduler(request, organizationId);
  const db = getFirestore();
  const org = `organizations/${organizationId}`;
  const {site, baseline, items} = await loadBaseline(null, organizationId,
    siteId);
  if (!baseline) throw precondition(BLOCK_MESSAGES.noBaseline);
  const weeks = requireDates((request.data ?? {}).days,
    todayInSiteZone(new Date(), siteTimeZone(site)));
  const planned = weeks.size *
    work.reduce((sum, w) => sum + Math.max(1, w.foremanUids.length), 0);
  if (planned > MAX_ENTRIES) {
    throw new HttpsError("invalid-argument", "That is too much to plan in " +
      "one go. Choose fewer activities, dates or Foremen.");
  }

  // Each Foreman once: are they cleared, and who is in their crew?
  const projectId = String(site.projectId ?? "");
  const everyone = [...new Set(work.flatMap((w) => w.foremanUids))];
  const heldBack = new Set(await inductionBlockedUids(organizationId,
    projectId || null, everyone, new Date()));
  const siteForemen = new Map((await sitePeople(organizationId, siteId))
    .foremen.map((f) => [f.uid, f.name]));
  const crews = new Map<string, string[]>();
  const leftOut = new Set<string>();
  for (const foremanUid of everyone) {
    if (heldBack.has(foremanUid) || !siteForemen.has(foremanUid)) continue;
    const crew = await clearedForemanCrew(organizationId, siteId, projectId,
      foremanUid);
    crews.set(foremanUid, crew.crewUids);
    crew.leftOut.forEach((name) => leftOut.add(name));
  }

  const skipped: Array<{activity: string; foreman: string | null;
    reason: string}> = [];
  const savedWeeks = new Set<string>();
  const briefed = new Map<string, Set<string>>();
  const unplanned = new Set<string>();
  let created = 0;

  for (const [index, item] of work.entries()) {
    const activity = items.find((i) => i.id === item.activityItemId &&
      i.type === "activity");
    const name = item.activityItemId ?
      String(activity?.fields.name ?? "") || "Activity" : item.name;
    for (const foremanUid of item.foremanUids.length > 0 ?
      item.foremanUids : [null]) {
      const foreman = foremanUid ? siteForemen.get(foremanUid) ?? null : null;
      const skip = (reason: string) => {
        if (!skipped.some((s) => s.activity === name &&
          s.foreman === foreman && s.reason === reason)) {
          skipped.push({activity: name, foreman, reason});
        }
      };
      if (foremanUid && !crews.has(foremanUid)) {
        skip(heldBack.has(foremanUid) ?
          "The Foreman must complete this project's induction first." :
          "The Foreman must be an active foreman assigned to this site.");
        continue;
      }
      const crewUids = foremanUid ? crews.get(foremanUid) ?? [] : [];
      for (const [weekStart, days] of weeks) {
        try {
          const isNew = await saveEntry({organizationId, siteId, uid,
            weekStart, days, item, name, foremanUid, crewUids, urgent,
            baselineVersionId: baseline.versionId, items,
            entryId: "p_" + createHash("sha256").update([uid, submissionId,
              index, foremanUid ?? "", weekStart].join("|"))
              .digest("hex").slice(0, 32)});
          savedWeeks.add(weekStart);
          if (!isNew) continue;
          created++;
          if (item.activityItemId) {
            const people = briefed.get(item.activityItemId) ?? new Set();
            [...(foremanUid ? [foremanUid] : []), ...crewUids]
              .forEach((person) => people.add(person));
            briefed.set(item.activityItemId, people);
          } else {
            unplanned.add(name);
          }
        } catch (error) {
          // A refusal is about this entry only; anything else stops here and
          // the same submission can safely be sent again.
          if (!(error instanceof HttpsError)) throw error;
          skip(error.message);
        }
      }
    }
    if (item.activityItemId && activity && item.subActivities.length > 0) {
      await db.doc(`${org}/sites/${siteId}/sub_activities/` +
        item.activityItemId).set({
        names: FieldValue.arrayUnion(...item.subActivities),
        updatedBy: uid, updatedAt: FieldValue.serverTimestamp()},
      {merge: true});
    }
  }
  for (const [activityItemId, people] of briefed) {
    if (people.size === 0) continue;
    await reconcileQuietly(() => reconcileForActivity(organizationId, {
      baselineVersionId: baseline.versionId, activityItemId,
      workerUids: [...people]}, {cause: "scheduled", actorUid: uid}),
    {organizationId, siteId});
  }
  if (unplanned.size > 0) {
    await askForControls(organizationId, siteId, String(site.name ?? ""),
      [...savedWeeks].sort()[0], [...unplanned], uid);
  }
  const inWeeks = [...savedWeeks].sort();
  const published = inWeeks.length > 0 ? (await db.getAll(...inWeeks.map(
    (week) => db.doc(`${org}/work_schedules/${siteId}_${week}`))))
    .map((d) => d.data()?.status === "issued") : [];
  return {created, weeks: inWeeks,
    unpublished: inWeeks.filter((_, i) => !published[i]), skipped,
    leftOut: [...leftOut].sort()};
});

/**
 * Saves one activity with one Foreman in one week, opening the week when
 * needed.
 *
 * @param {object} p the entry.
 * @return {Promise<boolean>} false when this submission already saved it.
 */
async function saveEntry(p: {
  organizationId: string;
  siteId: string;
  uid: string;
  weekStart: string;
  days: string[];
  item: WorkItem;
  name: string;
  foremanUid: string | null;
  crewUids: string[];
  urgent: boolean;
  baselineVersionId: string;
  /** That version's items; a published version never changes. */
  items: BaselineItem[];
  entryId: string;
}): Promise<boolean> {
  const {organizationId, siteId, uid, weekStart, item, foremanUid} = p;
  const scheduleId = `${siteId}_${weekStart}`;
  const ref = getFirestore().doc(
    `organizations/${organizationId}/work_schedules/${scheduleId}`);
  return getFirestore().runTransaction(async (tx) => {
    const entryRef = ref.collection("entries").doc(p.entryId);
    const [weekSnapshot, existing] = await tx.getAll(ref, entryRef);
    if (existing.exists) return false;
    const week = weekSnapshot.data();
    const items = p.items;
    const baseline = (await tx.get(getFirestore().doc(
      `organizations/${organizationId}/sites/${siteId}`))).data()
      ?.activeBaseline;
    if (!baseline || baseline.versionId !== p.baselineVersionId ||
      (week && week.baselineVersionId !== baseline.versionId)) {
      throw precondition(BLOCK_MESSAGES.supersededBaseline);
    }
    const stops = await loadActiveStops(tx, organizationId, siteId);
    const blocks = item.activityItemId ?
      scheduleBlocks({activeBaseline: baseline, items,
        activityId: item.activityItemId, activeStops: stops}) :
      manualBlocks(stops);
    if (blocks.length > 0) {
      throw precondition(blocks.map((b) => BLOCK_MESSAGES[b]).join(" "));
    }
    const kind = item.activityItemId ? "normal" : "manual";
    const same = JSON.stringify([...item.subActivities].sort());
    const entries = await tx.get(ref.collection("entries")
      .where("status", "==", "scheduled"));
    const repeated = entries.docs.map((d) => d.data()).find((e) =>
      e.kind === kind &&
      (item.activityItemId ? e.activityItemId === item.activityItemId :
        String(e.activityName).toLowerCase() === p.name.toLowerCase()) &&
      (e.foremanUid ?? null) === foremanUid &&
      JSON.stringify([...(e.subActivities ?? [])].sort()) === same &&
      p.days.some((day) => e.days.includes(day)));
    if (repeated) {
      throw new HttpsError("already-exists",
        "Already scheduled with this Foreman on " +
        p.days.filter((day) => repeated.days.includes(day)).join(", ") + ".");
    }
    await requirePeople(tx, organizationId, siteId, foremanUid, p.crewUids);
    const people = [...(foremanUid ? [foremanUid] : []), ...p.crewUids];
    const writeBriefings = item.activityItemId && people.length > 0 ?
      await prepareBriefings(tx, {organizationId, siteId,
        planId: baseline.planId, versionId: baseline.versionId,
        activityItemId: item.activityItemId, entryId: p.entryId,
        workTypeKeys: workTypesForActivity(items, item.activityItemId),
      }, people.map((u) => ({uid: u, reason: "initial" as const}))) : null;

    const now = FieldValue.serverTimestamp();
    if (week) {
      tx.update(ref, {entryCount: FieldValue.increment(1), updatedAt: now});
    } else {
      tx.create(ref, {organizationId, siteId, weekStart, status: "draft",
        baselinePlanId: baseline.planId,
        baselineVersionId: baseline.versionId,
        baselineVersionNumber: baseline.versionNumber ?? null,
        entryCount: 1, createdBy: uid, createdAt: now, updatedAt: now});
      recordHistory(tx, ref, {kind: "weekCreated", entryId: null,
        actorUid: uid, reason: null, before: null,
        after: {baselineVersionId: baseline.versionId}});
      audit(tx, {organizationId, scheduleId, actorUid: uid,
        action: "schedule.weekCreated", metadata: {siteId, weekStart}});
    }
    const requirements = activityRequirements(items,
      item.activityItemId ?? "");
    const entry = {
      organizationId, siteId, scheduleId, weekStart,
      activityItemId: item.activityItemId,
      activityName: p.name,
      subActivities: item.subActivities,
      urgent: p.urgent,
      kind,
      authorizesNormalWork: true,
      manualReason: null,
      manualCheck: null,
      makeSafeReason: null,
      makeSafeReview: null,
      days: p.days,
      foremanUid,
      crewUids: p.crewUids,
      assignmentStatus: foremanUid ? "assigned" : "required",
      trade: requirements.trade,
      requirements,
      ganttSource: null,
      baselineVersionId: baseline.versionId,
      originalBaselineVersionId: baseline.versionId,
      sequence: Number(week?.entryCount ?? 0) + 1,
      status: "scheduled",
      createdBy: uid,
      createdAt: now,
      updatedAt: now,
    };
    tx.create(entryRef, entry);
    writeBriefings?.();
    recordHistory(tx, ref, {
      kind: kind === "manual" ? "manualEntryScheduled" : "entryScheduled",
      entryId: p.entryId, actorUid: uid, reason: null, before: null,
      after: {...tracked(entry), addedAfterIssue: week?.status === "issued"}});
    audit(tx, {organizationId, scheduleId, actorUid: uid,
      action: kind === "manual" ? "schedule.manualActivityScheduled" :
        "schedule.activityScheduled",
      metadata: {entryId: p.entryId, activityItemId: item.activityItemId,
        kind, urgent: p.urgent}});
    return true;
  });
}

/**
 * Asks the Safety Officers for the controls of work that is not in the
 * Safety Plan. Best effort: the work is saved either way and shows as not
 * cleared until they answer.
 *
 * @param {string} organizationId the organization.
 * @param {string} siteId the site.
 * @param {string} siteName its name.
 * @param {string} weekStart the first week concerned.
 * @param {string[]} names the work.
 * @param {string} actorUid the Site Manager.
 */
async function askForControls(organizationId: string, siteId: string,
  siteName: string, weekStart: string, names: string[], actorUid: string
): Promise<void> {
  try {
    const officers = await eligibleRecipients(organizationId,
      (await safetyOfficersOf(organizationId)).filter((u) => u !== actorUid));
    await Promise.all(officers.map((recipientUid) => createNotification({
      organizationId, recipientUid, type: "riskAssessment",
      title: `Work without an AHA: ${siteName}`.slice(0, 140),
      message: `${names.join(", ")}\nThis is not in the Safety Plan. Set ` +
        "its controls in This Week on Site before it starts.",
      relatedEntityType: "workSchedule",
      relatedEntityId: `${siteId}_${weekStart}`,
    })));
  } catch (error) {
    logger.error("Could not ask for an unplanned activity's controls",
      {organizationId, siteId, error: String(error)});
  }
}

/**
 * Safety Officer: records the controls for work that is not in the Safety
 * Plan, which clears it. The crew sees the controls with the work.
 */
export const checkManualActivity = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const scheduleId = arg(request, "scheduleId");
  const entryId = arg(request, "entryId", 128);
  const controls = arg(request, "controls", 2000);
  const uid = await requireOverseer(request, organizationId);
  const db = getFirestore();
  const byName = (await db.doc(`users/${uid}`).get()).data()?.name ?? null;
  const ref = db.doc(
    `organizations/${organizationId}/work_schedules/${scheduleId}`);
  await db.runTransaction(async (tx) => {
    const entryRef = ref.collection("entries").doc(entryId);
    const entry = (await tx.get(entryRef)).data();
    if (!entry) throw new HttpsError("not-found", "That entry is gone.");
    if (entry.kind !== "manual" || entry.status !== "scheduled") {
      throw precondition("Only scheduled work that is not in the Safety " +
        "Plan needs this.");
    }
    tx.update(entryRef, {manualCheck: {controls, byUid: uid, byName,
      at: FieldValue.serverTimestamp()},
    updatedAt: FieldValue.serverTimestamp()});
    recordHistory(tx, ref, {kind: "manualEntryChecked", entryId,
      actorUid: uid, reason: null,
      before: {controls: entry.manualCheck?.controls ?? null},
      after: {controls}});
    audit(tx, {organizationId, scheduleId, actorUid: uid,
      action: "schedule.manualActivityChecked", metadata: {entryId}});
  });
  return {scheduleId, entryId};
});

/**
 * Site Manager: every active site's week — published, draft or not started,
 * how much work is in it and how much still needs a Foreman.
 */
export const getScheduleOverview = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const weekStart = requireWeekStart((request.data ?? {}).weekStart);
  await requireScheduler(request, organizationId);
  const org = getFirestore().doc(`organizations/${organizationId}`);
  const [sites, weeks] = await Promise.all([
    org.collection("sites").where("status", "==", "active").get(),
    org.collection("work_schedules").where("weekStart", "==", weekStart).get(),
  ]);
  const bySite = new Map(weeks.docs.map((d) => [d.data().siteId, d]));
  return {weekStart, sites: await Promise.all(sites.docs.map(async (site) => {
    const week = bySite.get(site.id);
    const entries = week ? (await week.ref.collection("entries")
      .where("status", "==", "scheduled").get()).docs.map((d) => d.data()) :
      [];
    return {
      siteId: site.id,
      status: week?.data().status ?? "notStarted",
      hasPlan: Boolean(site.data().activeBaseline?.versionId),
      activities: entries.length,
      needForeman: entries.filter((e) => !e.foremanUid).length,
      urgent: entries.filter((e) => e.urgent === true).length,
      work: entries.map((e) => ({
        name: String(e.activityName ?? ""), days: e.days ?? [],
        urgent: e.urgent === true, needsForeman: !e.foremanUid,
      })).sort((a, b) => a.name.localeCompare(b.name)),
    };
  }))};
});
