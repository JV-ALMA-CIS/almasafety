/**
 * Briefing and meeting NOTIFICATIONS (owner-authorised events for the
 * Safety Plan–driven workflow, 2026-12-02). All go through the P2a
 * pipeline (`createNotification` → in-app record + FCM push, retries,
 * duplicate prevention by fixed id) and its recipient checks (active
 * account, active membership, never the Admin).
 *
 *  - A NEW BRIEFING REQUIREMENT (a worker scheduled on an activity of the
 *    adopted Safety Plan) → that worker: "watch the approved video or be
 *    briefed in person, then acknowledge it" — once per requirement.
 *  - A VIDEO VERSION PUBLISHED → every worker who still needs the briefing
 *    for an activity it covers, under the baseline it covers — once per
 *    version and worker.
 *  - Daily (with the 06:00 Nairobi reminders):
 *    · each worker with briefings still OUTSTANDING for work scheduled
 *      this or next week → one reminder per day;
 *    · each Foreman with scheduled work TODAY whose Daily Safety Meeting is
 *      not completed → one reminder per site per day.
 *
 * What a notification is NOT: opening or reading one never counts as
 * watching a video, acknowledging a briefing or attending a meeting —
 * those are separate records (R4 playback/acknowledgement; meeting
 * attendance). Nothing here reads or writes them.
 */

import {getFirestore} from "firebase-admin/firestore";
import * as logger from "firebase-functions/logger";
import {onDocumentCreated, onDocumentUpdated} from
  "firebase-functions/v2/firestore";
import {createNotification} from "./notification_callable";
import {eligibleRecipients} from "./notification_pipeline";
import {
  assignmentKey,
  assignmentKeys,
  upcomingEntries,
} from "./learning_assignments";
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

/**
 * The activity's name in the plan version, or "your scheduled work".
 *
 * @param {string} organizationId the organization.
 * @param {Data} r the briefing requirement.
 * @return {Promise<string>} the name.
 */
async function activityName(organizationId: string, r: Data):
  Promise<string> {
  try {
    const item = (await getFirestore().doc(`organizations/${organizationId}/` +
      `safety_plans/${r.planId}/versions/${r.baselineVersionId}/items/` +
      `${r.activityItemId}`).get()).data();
    const name = item?.fields?.name;
    return typeof name === "string" && name ? name : "your scheduled work";
  } catch {
    return "your scheduled work";
  }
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
  const name = await activityName(organizationId, r);
  return send(organizationId, [r.workerUid], {
    type: "safetyLearning",
    title: "New safety briefing",
    message: `${name}: watch the approved safety video (or your Foreman ` +
      "will brief you in person), then acknowledge it yourself.",
    relatedEntityType: "briefing",
    relatedEntityId: requirementId,
    idPrefix: `brief-new-${requirementId}`,
  });
}

/**
 * A video version just PUBLISHED → workers still needing its briefing.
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
  const activities: string[] = version.activityItemIds ??
    video?.activityItemIds ?? [];
  const baselines: string[] = version.coveredBaselineVersionIds ??
    (version.briefBaselineVersionId ? [version.briefBaselineVersionId] : []);
  if (activities.length === 0 || baselines.length === 0) return 0;
  const workers = new Set<string>();
  for (const baseline of baselines.slice(0, 10)) {
    const reqs = await db.collection(`organizations/${organizationId}/` +
      "briefing_requirements")
      .where("baselineVersionId", "==", baseline)
      .where("status", "==", "required").get();
    for (const d of reqs.docs) {
      if (activities.includes(d.data().activityItemId)) {
        workers.add(String(d.data().workerUid));
      }
    }
  }
  if (workers.size === 0) return 0;
  const title = typeof video?.title === "string" && video.title ?
    video.title : "A safety video";
  return send(organizationId, [...workers], {
    type: "safetyLearning",
    title: "Safety video ready",
    message: `"${title}" is approved for your scheduled work. Watch it ` +
      "and acknowledge it yourself.",
    relatedEntityType: "briefing",
    relatedEntityId: videoId,
    idPrefix: `video-${versionId}`,
  });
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
  let sent = 0;
  for (const siteDoc of (await db.collection(`${org}/sites`).get()).docs) {
    const site = siteDoc.data();
    const baseline = site.activeBaseline?.versionId;
    // Outstanding briefings for work scheduled this or next week.
    if (baseline) {
      const {entries} = await upcomingEntries(organizationId, siteDoc.id,
        site, now);
      const assigned = assignmentKeys(entries);
      const reqs = await db.collection(`${org}/briefing_requirements`)
        .where("siteId", "==", siteDoc.id)
        .where("status", "==", "required").get();
      const outstanding = new Map<string, number>();
      for (const d of reqs.docs) {
        const r = d.data();
        if (r.baselineVersionId !== baseline) continue;
        if (!assigned.has(assignmentKey(r.baselineVersionId,
          r.activityItemId, r.workerUid))) continue;
        outstanding.set(r.workerUid, (outstanding.get(r.workerUid) ?? 0) + 1);
      }
      for (const [uid, count] of outstanding) {
        sent += await send(organizationId, [uid], {
          type: "safetyLearning",
          title: "Safety briefing still to do",
          message: `${count} safety briefing${count === 1 ? "" : "s"} for ` +
            "your scheduled work still need your acknowledgement.",
          relatedEntityType: "briefing",
          relatedEntityId: siteDoc.id,
          idPrefix: `brief-remind-${siteDoc.id}-${today}`,
        });
      }
    }
    // Today's Daily Safety Meeting, per Foreman with scheduled work.
    const todays = await scheduledEntriesOn(organizationId, siteDoc.id, today);
    for (const foremanUid of new Set(todays.map((e) => e.foremanUid))) {
      const meetingId = scheduledMeetingId(siteDoc.id, today, foremanUid);
      const meeting = (await db.doc(`${org}/daily_safety_meetings/` +
        meetingId).get()).data();
      if (meeting?.status === "completed") continue;
      sent += await send(organizationId, [foremanUid], {
        type: "safetyMeeting",
        title: "Today's Daily Safety Meeting",
        message: `Hold the meeting at ${String(site.name ?? "your site")} ` +
          "before work starts, and record attendance.",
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
