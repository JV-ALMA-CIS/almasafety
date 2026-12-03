/**
 * Briefing and meeting NOTIFICATIONS (owner-authorised events for the
 * Safety Plan–driven workflow, 2026-12-02). All go through the P2a
 * pipeline (`createNotification` → in-app record + FCM push to the
 * phone's/computer's own notification area, retries, duplicate prevention
 * by fixed id) and its recipient checks (active account, active
 * membership, never the Admin).
 *
 *  - A NEW BRIEFING REQUIREMENT (a worker scheduled on an activity of the
 *    adopted Safety Plan) → that worker, once per requirement.
 *  - A VIDEO VERSION PUBLISHED → every worker who still needs a briefing it
 *    covers, once per version and requirement.
 *  - Daily (with the 06:00 Nairobi reminders), for work scheduled this or
 *    next week on the site's current baseline:
 *    · a briefing whose first scheduled day is TODAY or TOMORROW → "due"
 *      reminder for that briefing, once per briefing per day;
 *    · otherwise, outstanding briefings → one reminder per worker per day;
 *    · each Foreman with issued work TODAY whose Daily Safety Meeting is
 *      not completed → one reminder per site per day, with how many of
 *      today's crew still have briefings outstanding.
 *
 * Briefing notices are about ONE requirement (`briefingRequirement`), so a
 * tap opens that briefing (`/briefings?requirement=<id>`).
 *
 * What a notification is NOT: receiving, opening or reading one never
 * counts as watching a video, acknowledging a briefing or attending a
 * meeting — those are separate records (R4 playback/acknowledgement;
 * meeting attendance). Nothing here reads or writes them.
 */

import {getFirestore} from "firebase-admin/firestore";
import * as logger from "firebase-functions/logger";
import {onDocumentCreated, onDocumentUpdated} from
  "firebase-functions/v2/firestore";
import {createNotification} from "./notification_callable";
import {eligibleRecipients} from "./notification_pipeline";
import {
  UpcomingEntry,
  addDays,
  assignmentKey,
  assignmentKeys,
  upcomingEntries,
} from "./learning_assignments";
import {publishedVideoFor} from "./briefing_satisfaction";
import {activityWorkTypeKeys, sharesWorkType} from "./activity_work_types";
import {scheduledEntriesOn, scheduledMeetingId} from "./field_operations";
import {todaysMeetingDate} from "./field_day_context";

type Data = FirebaseFirestore.DocumentData;

/**
 * Sends one notification to each eligible recipient (never throws).
 *
 * @param {string} organizationId the organization.
 * @param {string[]} recipients the intended recipients.
 * @param {object} m the notification.
 * @return {Promise<number>} how many were created.
 */
async function send(organizationId: string, recipients: string[], m: {
  type: "safetyLearning" | "safetyMeeting";
  title: string;
  message: string;
  relatedEntityType: string;
  relatedEntityId: string;
  idPrefix: string;
}): Promise<number> {
  let uids: string[];
  try {
    uids = await eligibleRecipients(organizationId,
      [...new Set(recipients)].filter(Boolean));
  } catch (e) {
    logger.error("Could not check briefing notification recipients", e);
    return 0;
  }
  let sent = 0;
  for (const recipientUid of uids) {
    try {
      await createNotification({organizationId, recipientUid,
        type: m.type, title: m.title, message: m.message,
        relatedEntityType: m.relatedEntityType,
        relatedEntityId: m.relatedEntityId,
        id: `${m.idPrefix}-${recipientUid}`.replace(/[^A-Za-z0-9_-]/g, "_")
          .slice(0, 128)});
      sent++;
    } catch (e) {
      logger.error("Could not send a briefing notification", e);
    }
  }
  return sent;
}

/** Per-run lookups, so a reminder run reads each thing once. */
class Lookups {
  private sites = new Map<string, Data | undefined>();
  private projectNames = new Map<string, string>();
  private videos = new Map<string, Data[]>();
  private names = new Map<string, string>();
  private workTypes = new Map<string, string[]>();

  /**
   * @param {string} organizationId the organization.
   */
  constructor(private readonly organizationId: string) {}

  /**
   * The site document.
   *
   * @param {string} siteId the site.
   * @return {Promise<Data | undefined>} the site.
   */
  async site(siteId: string): Promise<Data | undefined> {
    if (!this.sites.has(siteId)) {
      this.sites.set(siteId, (await getFirestore().doc(
        `organizations/${this.organizationId}/sites/${siteId}`).get()).data());
    }
    return this.sites.get(siteId);
  }

  /**
   * The site's name, or "your site".
   *
   * @param {string} siteId the site.
   * @return {Promise<string>} the name.
   */
  async siteName(siteId: string): Promise<string> {
    const site = await this.site(siteId);
    const name = typeof site?.name === "string" && site.name ?
      site.name : "your site";
    const projectId = typeof site?.projectId === "string" ?
      site.projectId : null;
    if (!projectId) return name;
    if (!this.projectNames.has(projectId)) {
      const project = (await getFirestore().doc(
        `organizations/${this.organizationId}/projects/${projectId}`).get())
        .data();
      this.projectNames.set(projectId,
        typeof project?.name === "string" && project.name ?
          project.name : "");
    }
    const projectName = this.projectNames.get(projectId);
    return projectName ? `${projectName} · ${name}` : name;
  }

  /**
   * The activity's name in the plan version, or "Your scheduled work".
   *
   * @param {Data} r the requirement.
   * @return {Promise<string>} the name.
   */
  async activityName(r: Data): Promise<string> {
    const key = `${r.planId}/${r.baselineVersionId}/${r.activityItemId}`;
    if (!this.names.has(key)) {
      let name = "";
      try {
        const item = (await getFirestore().doc(
          `organizations/${this.organizationId}/safety_plans/${r.planId}/` +
          `versions/${r.baselineVersionId}/items/${r.activityItemId}`).get())
          .data();
        name = typeof item?.fields?.name === "string" ? item.fields.name : "";
      } catch (e) {
        logger.warn("Could not read an activity name", e);
      }
      this.names.set(key, name);
    }
    return this.names.get(key) || "Your scheduled work";
  }

  /**
   * The normalized activity work types, including legacy plan fields.
   *
   * @param {Data} r the requirement.
   * @return {Promise<string[]>} the keys.
   */
  async activityWorkTypes(r: Data): Promise<string[]> {
    if (Array.isArray(r.workTypeKeys) && r.workTypeKeys.length > 0) {
      return r.workTypeKeys;
    }
    const key = `${r.planId}/${r.baselineVersionId}/${r.activityItemId}`;
    if (!this.workTypes.has(key)) {
      const base = `organizations/${this.organizationId}/safety_plans/` +
        `${r.planId}/versions/${r.baselineVersionId}/items`;
      const activity = (await getFirestore().doc(
        `${base}/${r.activityItemId}`).get()).data();
      const packageItem = activity?.parentItemId ?
        (await getFirestore().doc(
          `${base}/${activity.parentItemId}`).get()).data() : undefined;
      this.workTypes.set(key, activity ?
        activityWorkTypeKeys(activity.fields ?? {}, packageItem?.fields) : []);
    }
    return this.workTypes.get(key) ?? [];
  }

  /**
   * The published video covering the requirement, if any.
   *
   * @param {Data} r the requirement.
   * @return {Promise<Data | undefined>} the video's published summary.
   */
  async video(r: Data): Promise<Data | undefined> {
    if (!this.videos.has(r.siteId)) {
      this.videos.set(r.siteId, (await getFirestore().collection(
        `organizations/${this.organizationId}/learning_videos`)
        .get()).docs
        .map((d) => ({id: d.id, ...d.data()})));
    }
    const workTypes = await this.activityWorkTypes(r);
    return publishedVideoFor(this.videos.get(r.siteId) ?? [],
      r.baselineVersionId, r.activityItemId, workTypes, r.siteId);
  }
}

/**
 * What to do, for a briefing that has (or has no) video yet.
 *
 * @param {boolean} hasVideo whether a published video covers it.
 * @return {string} the instruction.
 */
function instruction(hasVideo: boolean): string {
  return hasVideo ?
    "Please watch the assigned video before your scheduled work." :
    "Your Foreman will brief you before your scheduled work; then " +
      "acknowledge it in JVA Safety.";
}

/**
 * A new briefing requirement → its worker.
 *
 * @param {string} organizationId the organization.
 * @param {string} requirementId the requirement.
 * @param {Data} r the requirement.
 * @return {Promise<number>} how many were sent.
 */
export async function briefingRequirementCreated(organizationId: string,
  requirementId: string, r: Data): Promise<number> {
  if (r.status !== "required" || typeof r.workerUid !== "string") return 0;
  const lookups = new Lookups(organizationId);
  const [activity, site, video] = await Promise.all([
    lookups.activityName(r), lookups.siteName(r.siteId), lookups.video(r)]);
  return send(organizationId, [r.workerUid], {
    type: "safetyLearning",
    title: "New safety briefing assigned",
    message: `${activity} — ${site}. ${instruction(video !== undefined)}`,
    relatedEntityType: "briefingRequirement",
    relatedEntityId: requirementId,
    idPrefix: `brief-new-${requirementId}`,
  });
}

/**
 * A video version just PUBLISHED → each requirement it now covers that is
 * still required.
 *
 * @param {string} organizationId the organization.
 * @param {string} videoId the video.
 * @param {string} versionId the version.
 * @param {Data} version the version (after the change).
 * @return {Promise<number>} how many were sent.
 */
export async function videoVersionPublished(organizationId: string,
  videoId: string, versionId: string, version: Data): Promise<number> {
  const db = getFirestore();
  const video = (await db.doc(`organizations/${organizationId}/` +
    `learning_videos/${videoId}`).get()).data();
  if (!video || video.published?.versionId !== versionId) return 0;
  const activities: string[] = version.activityItemIds ??
    video?.activityItemIds ?? [];
  const baselines: string[] = version.coveredBaselineVersionIds ??
    (version.briefBaselineVersionId ? [version.briefBaselineVersionId] : []);
  const lookups = new Lookups(organizationId);
  const title = typeof video?.title === "string" && video.title ?
    video.title : "A safety video";
  let sent = 0;
  const requirements = await db.collection(`organizations/${organizationId}/` +
    "briefing_requirements").where("status", "==", "required").get();
  for (const d of requirements.docs) {
    const r = d.data();
    const direct = activities.includes(r.activityItemId) &&
      baselines.includes(r.baselineVersionId) &&
      r.siteId === video.siteId;
    const shared = typeof version.sharedWorkTypeApprovedBy === "string" &&
      sharesWorkType(version.sharedWorkTypeKeys ?? [],
        await lookups.activityWorkTypes(r));
    if (!direct && !shared) continue;
    sent += await send(organizationId, [String(r.workerUid)], {
      type: "safetyLearning",
      title: "Safety video ready to watch",
      message: `${title} — ${await lookups.siteName(r.siteId)}. ` +
        instruction(true),
      relatedEntityType: "briefingRequirement",
      relatedEntityId: d.id,
      idPrefix: `video-${versionId}-${d.id}`,
    });
  }
  return sent;
}

/**
 * The first scheduled day (from today on) of [uid] on the requirement's
 * activity, or null.
 *
 * @param {UpcomingEntry[]} entries the site's upcoming entries.
 * @param {Data} r the requirement.
 * @return {string | null} the day.
 */
function firstDay(entries: UpcomingEntry[], r: Data): string | null {
  const days = entries
    .filter((e) => e.activityItemId === r.activityItemId &&
      e.baselineVersionId === r.baselineVersionId &&
      e.people.includes(r.workerUid))
    .flatMap((e) => e.days).sort();
  return days[0] ?? null;
}

/**
 * The daily briefing and meeting reminders for one organization.
 *
 * @param {string} organizationId the organization.
 * @param {Date} now the time of the run.
 * @return {Promise<number>} how many were sent.
 */
export async function remindBriefingsAndMeetings(organizationId: string,
  now: Date): Promise<number> {
  const db = getFirestore();
  const org = `organizations/${organizationId}`;
  const today = todaysMeetingDate(now);
  const tomorrow = addDays(today, 1);
  const lookups = new Lookups(organizationId);
  let sent = 0;
  for (const siteDoc of (await db.collection(`${org}/sites`).get()).docs) {
    const site = siteDoc.data();
    const siteName = typeof site.name === "string" && site.name ?
      site.name : "your site";
    const baseline = site.activeBaseline?.versionId;
    // Who still has briefings outstanding (for the Foreman's summary).
    const outstandingWorkers = new Set<string>();
    if (baseline) {
      const {entries} = await upcomingEntries(organizationId, siteDoc.id,
        site, now);
      const assigned = assignmentKeys(entries);
      const reqs = await db.collection(`${org}/briefing_requirements`)
        .where("siteId", "==", siteDoc.id)
        .where("status", "==", "required").get();
      const general = new Map<string, number>();
      for (const d of reqs.docs) {
        const r = d.data();
        if (r.baselineVersionId !== baseline) continue;
        if (!assigned.has(assignmentKey(r.baselineVersionId,
          r.activityItemId, r.workerUid))) continue;
        outstandingWorkers.add(r.workerUid);
        const day = firstDay(entries, r);
        if (day === today || day === tomorrow) {
          const when = day === today ? "today" : "tomorrow";
          const video = await lookups.video(r);
          sent += await send(organizationId, [r.workerUid], {
            type: "safetyLearning",
            title: `Safety briefing due ${when}`,
            message: `${await lookups.activityName(r)} — ${siteName}. ` +
              `Your work starts ${when}. ${instruction(video !== undefined)}`,
            relatedEntityType: "briefingRequirement",
            relatedEntityId: d.id,
            idPrefix: `brief-due-${d.id}-${today}`,
          });
        } else {
          general.set(r.workerUid, (general.get(r.workerUid) ?? 0) + 1);
        }
      }
      for (const [uid, count] of general) {
        sent += await send(organizationId, [uid], {
          type: "safetyLearning",
          title: "Safety briefing still to do",
          message: `${count} safety briefing${count === 1 ? "" : "s"} at ` +
            `${siteName} still need${count === 1 ? "s" : ""} your ` +
            "acknowledgement before your scheduled work.",
          relatedEntityType: "briefing",
          relatedEntityId: siteDoc.id,
          idPrefix: `brief-remind-${siteDoc.id}-${today}`,
        });
      }
    }
    // Today's Daily Safety Meeting, per Foreman with issued work today.
    const todays = await scheduledEntriesOn(organizationId, siteDoc.id, today);
    const foremen = new Set(todays.map((e) => e.foremanUid).filter(Boolean));
    for (const foremanUid of foremen) {
      const meetingId = scheduledMeetingId(siteDoc.id, today, foremanUid);
      const meeting = (await db.doc(`${org}/daily_safety_meetings/` +
        meetingId).get()).data();
      if (meeting?.status === "completed") continue;
      const crew = new Set(todays.filter((e) => e.foremanUid === foremanUid)
        .flatMap((e) => e.crewUids));
      const pending = [...crew].filter((u) => outstandingWorkers.has(u)).length;
      const status = crew.size === 0 ? "" : pending === 0 ?
        " Every crew member's briefings are complete." :
        ` ${pending} of ${crew.size} crew still have briefings outstanding.`;
      sent += await send(organizationId, [foremanUid], {
        type: "safetyMeeting",
        title: "Today's Daily Safety Meeting",
        message: `${siteName}: hold the meeting before work starts and ` +
          `record attendance.${status}`,
        relatedEntityType: "dailySafetyMeeting",
        relatedEntityId: meetingId,
        idPrefix: `meeting-remind-${siteDoc.id}-${today}`,
      });
    }
  }
  return sent;
}

export const onBriefingRequirementCreated = onDocumentCreated(
  "organizations/{orgId}/briefing_requirements/{id}",
  async (event) => {
    const data = event.data?.data();
    if (data) {
      await briefingRequirementCreated(event.params.orgId, event.params.id,
        data);
    }
  }
);

export const onVideoVersionPublished = onDocumentUpdated(
  "organizations/{orgId}/learning_videos/{videoId}/video_versions/" +
    "{versionId}",
  async (event) => {
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    if (before && after && before.status !== "published" &&
      after.status === "published") {
      await videoVersionPublished(event.params.orgId, event.params.videoId,
        event.params.versionId, after);
    }
  }
);
