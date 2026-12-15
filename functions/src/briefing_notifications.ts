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
 *  - Twice daily at 07:00 and 19:00 Nairobi, one digest per assigned worker
 *    or foreman for their outstanding current-week activities, dates, and
 *    linked video titles; tapping opens the Briefings feature.
 *    · each Foreman with issued work TODAY whose Daily Safety Meeting is
 *      not completed → one reminder per site per day, with how many of
 *      today's crew still have briefings outstanding.
 *
 * A newly created briefing notice opens its individual requirement;
 * scheduled-work digests open the assigned Briefings list.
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
import {onSchedule} from "firebase-functions/v2/scheduler";
import {createNotification} from "./notification_callable";
import {AlertSpec, listMessage} from "./alert_model";
import {eligibleRecipients} from "./notification_pipeline";
import {
  assignmentKey,
  assignmentKeys,
  upcomingEntries,
} from "./learning_assignments";
import {mondayOf} from "./schedule_model";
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
  /** UPGRADE PHASE 2: the alert (category D), when this is one. */
  alert?: AlertSpec;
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
          .slice(0, 128),
        alert: m.alert});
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
    const videos = this.videos.get(r.siteId) ?? [];
    const published = publishedVideoFor(videos,
      r.baselineVersionId, r.activityItemId, workTypes, r.siteId);
    if (!published) return undefined;
    const source = videos.find((video) => video.id === published.videoId);
    return {...published,
      title: typeof source?.title === "string" && source.title ?
        source.title : "Safety video"};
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
  // Scheduled activity briefings are delivered by the Nairobi 07:00/19:00
  // daily pipeline after Safety Officer publication. Do not send a second,
  // immediate notification when work is staged earlier in the week.
  if (Array.isArray(r.entryIds) && r.entryIds.length > 0) return 0;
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
    // UPGRADE PHASE 2 (D): new activity assignments are added to the
    // worker's unread notice instead of one notification each.
    alert: {kind: "briefingAssigned",
      siteId: typeof r.siteId === "string" ? r.siteId : null,
      group: {
        key: "briefingAssigned",
        item: {key: requirementId, label: `${activity} — ${site}`},
        title: (count) => count === 1 ? "New safety briefing assigned" :
          `${count} new safety briefings assigned`,
        message: (labels) => labels.length === 1 ?
          `${labels[0]}. ${instruction(video !== undefined)}` :
          `${listMessage(labels)}
Open Briefings in JVA Safety before ` +
          "your scheduled work.",
      }},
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
      // UPGRADE PHASE 2 (D): a revised (newly published) instruction; one
      // notice per worker per video version, listing every briefing it
      // now covers.
      alert: {kind: "videoRevised",
        siteId: typeof r.siteId === "string" ? r.siteId : null,
        group: {
          key: `videoRevised:${versionId}`,
          item: {key: d.id, label: await lookups.activityName(r)},
          title: () => "Safety video ready to watch",
          message: (labels) => `${title} — ${instruction(true)}
` +
            listMessage(labels),
        }},
    });
  }
  return sent;
}

/**
 * The daily briefing and meeting reminders for one organization.
 *
 * @param {string} organizationId the organization.
 * @param {Date} now the time of the run.
 * @param {"morning" | "evening"} slot the reminder window.
 * @return {Promise<number>} how many were sent.
 */
export async function remindBriefingsAndMeetings(organizationId: string,
  now: Date, slot: "morning" | "evening" = "morning"): Promise<number> {
  const db = getFirestore();
  const org = `organizations/${organizationId}`;
  const today = todaysMeetingDate(now);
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
      const {today: siteToday, entries} = await upcomingEntries(
        organizationId, siteDoc.id, site, now);
      const weekId = `${siteDoc.id}_${mondayOf(siteToday)}`;
      const weekEntries = entries.filter((entry) =>
        entry.scheduleId === weekId &&
        entry.baselineVersionId === baseline);
      const assigned = assignmentKeys(weekEntries);
      const reqs = await db.collection(`${org}/briefing_requirements`)
        .where("siteId", "==", siteDoc.id)
        .where("status", "==", "required").get();
      const reminders = new Map<string, Map<string, {
        name: string; days: Set<string>; videoTitle: string;
      }>>();
      for (const d of reqs.docs) {
        const r = d.data();
        if (r.baselineVersionId !== baseline) continue;
        if (!assigned.has(assignmentKey(r.baselineVersionId,
          r.activityItemId, r.workerUid))) continue;
        outstandingWorkers.add(r.workerUid);
        const matchingEntries = weekEntries.filter((entry) =>
          entry.activityItemId === r.activityItemId &&
          entry.baselineVersionId === r.baselineVersionId &&
          entry.people.includes(r.workerUid));
        if (matchingEntries.length === 0) continue;
        const video = await lookups.video(r);
        const byActivity = reminders.get(r.workerUid) ?? new Map();
        const existing = byActivity.get(r.activityItemId);
        const dates = new Set(matchingEntries.flatMap((entry) => entry.days));
        byActivity.set(r.activityItemId, {
          name: matchingEntries[0].activityName ||
            await lookups.activityName(r),
          days: new Set([...(existing?.days ?? []), ...dates]),
          videoTitle: video?.title ?? "Foreman in-person briefing",
        });
        reminders.set(r.workerUid, byActivity);
      }
      for (const [uid, activities] of reminders) {
        const lines = [...activities.values()].map((activity) => {
          const dates = [...activity.days].sort().map((day) => {
            const date = new Date(`${day}T12:00:00Z`);
            return new Intl.DateTimeFormat("en-GB", {
              timeZone: "UTC", weekday: "short", day: "numeric",
              month: "short",
            }).format(date);
          }).join(", ");
          return `${activity.name} (${dates}): ${activity.videoTitle}`;
        });
        const shown = lines.slice(0, 5);
        const more = lines.length > shown.length ?
          `; and ${lines.length - shown.length} more activity` +
            `${lines.length - shown.length === 1 ? "" : "ies"}` : "";
        sent += await send(organizationId, [uid], {
          type: "safetyLearning",
          title: "JVA Safety · Videos for this week's work",
          message: `${siteName}: ${shown.join("; ")}${more}. ` +
            "Open Briefings in JVA Safety to watch before work.",
          relatedEntityType: "briefing",
          relatedEntityId: siteDoc.id,
          idPrefix: `week-videos-${siteDoc.id}-${siteToday}-${slot}`,
          // UPGRADE PHASE 2 (D): outstanding briefings — already one digest
          // per person per site per run.
          alert: {kind: "briefingsOutstanding", siteId: siteDoc.id},
        });
      }
    }
    // The Daily Safety Meeting is a pre-work reminder, so send it at 07:00.
    if (slot !== "morning") continue;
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
        idPrefix: `meeting-remind-${siteDoc.id}-${today}-${slot}`,
        alert: {kind: "meetingReminder", siteId: siteDoc.id},
      });
    }
  }
  return sent;
}

/** Sends briefing and video reminders at 07:00 and 19:00 Nairobi time. */
export const sendBriefingReminders = onSchedule(
  {schedule: "0 7,19 * * *", timeZone: "Africa/Nairobi"},
  async () => {
    const db = getFirestore();
    const organizations = await db.collection("organizations").get();
    const now = new Date();
    const hour = Number(new Intl.DateTimeFormat("en-GB", {
      timeZone: "Africa/Nairobi", hour: "2-digit", hourCycle: "h23",
    }).format(now));
    const slot = hour < 12 ? "morning" : "evening";
    for (const org of organizations.docs) {
      try {
        await remindBriefingsAndMeetings(org.id, now, slot);
      } catch (e) {
        logger.error(`Briefing reminders failed for ${org.id}`, e);
      }
    }
  }
);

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
