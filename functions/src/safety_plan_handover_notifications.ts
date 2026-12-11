/** Idempotent Site Manager handover notices for a reviewed Safety Plan. */
import {getFirestore} from "firebase-admin/firestore";
import * as logger from "firebase-functions/logger";
import {createNotification} from "./notification_callable";
import {eligibleRecipients} from "./notification_pipeline";

/** Notify active Site Managers that a reviewed version can be published.
 * The plan may not have a siteId until its first publication, so the
 * notification is deliberately independent of the site record.
 * @param {{organizationId: string, planId: string, versionId: string}} params
 *   the reviewed Safety Plan version.
 * @return {Promise<number>} the number of Site Managers notified.
 */
export async function notifyManagersPackageReady(params: {
  organizationId: string;
  planId: string;
  versionId: string;
}): Promise<number> {
  const db = getFirestore();
  const memberships = await db.collectionGroup("memberships")
    .where("organizationId", "==", params.organizationId).get();
  const candidates = memberships.docs.filter((doc) => {
    const data = doc.data();
    return data.status === "active" && data.role === "siteManager";
  }).map((doc) => doc.ref.parent.parent?.id)
    .filter((uid): uid is string => typeof uid === "string");
  const recipients = await eligibleRecipients(params.organizationId,
    candidates);
  const route = `/safety-plans/version?org=${encodeURIComponent(
    params.organizationId)}&plan=${encodeURIComponent(params.planId)}` +
    `&version=${encodeURIComponent(params.versionId)}`;
  let sent = 0;
  for (const recipientUid of recipients) {
    try {
      await createNotification({
        organizationId: params.organizationId,
        recipientUid,
        type: "system",
        title: "Ready for publication",
        message: "The Safety Officer verified this package. Review it and " +
          "publish it to the site.",
        relatedEntityType: "safetyPlan",
        relatedEntityId: params.planId,
        route,
        id: `safetyPlan-ready-${params.versionId}-${recipientUid}`
          .replace(/[^A-Za-z0-9_-]/g, "_").slice(0, 128),
        urgent: true,
      });
      sent++;
    } catch (error) {
      logger.error("Safety package publication notice failed", {
        organizationId: params.organizationId, planId: params.planId,
        versionId: params.versionId, recipientUid, error,
      });
    }
  }
  return sent;
}
