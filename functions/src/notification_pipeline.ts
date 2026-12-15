/**
 * P2a — NOTIFICATION PIPELINE INFRASTRUCTURE (proposal v2 §S, P2a).
 *
 * A central event and delivery layer UNDERNEATH the existing notification
 * system. It changes no notification policy: every existing caller still
 * calls `createNotification` (notification_callable.ts) with the same
 * arguments, and the inbox document it writes is byte-for-byte the same
 * shape as before. What is new is the record of what happened:
 *
 * EVENT — `organizations/{org}/notification_events/{eventId}`
 *   One per `createNotification` call (each existing caller notifies one
 *   recipient per call). `eventId` is DETERMINISTIC from the organisation
 *   and the `dedupeKey` (`notification:{notificationId}`), so the same
 *   logical notification can never produce two events. Fields:
 *   organizationId, type, source {entityType, entityId}, dedupeKey,
 *   notificationId, recipientUid, channels, urgent, createdAt (server),
 *   and — once the recipient opens/clicks — `interactions`.
 *
 * DELIVERY — `organizations/{org}/notification_deliveries/{eventId}_{channel}`
 *   One per recipient per channel (deterministic id: never duplicated).
 *   Fields: organizationId, eventId, notificationId, recipientUid, channel,
 *   status, attempts, nextAttemptAt, leaseUntil, leaseId,
 *   providerMessageIds, acceptedCount, lastErrorCode, lastOutcome,
 *   createdAt, updatedAt, lastAttemptAt (server). NO email address, phone
 *   number, push token or other contact detail is ever stored here.
 *
 * Both collections are SERVER-ONLY (firestore.rules denies every client
 * read and write and excludes them from the organisation catch-all).
 *
 * PUSH STATUSES (channel "push")
 *   pending          created, not yet attempted
 *   attempted        claimed by one worker (lease) and being sent
 *   providerAccepted FCM accepted the message for ≥1 device. This is NOT
 *                    confirmed device delivery or display (G1).
 *   retrying         no device accepted; a transient failure; will retry
 *                    at nextAttemptAt
 *   failed           no device accepted; only permanent failures (terminal)
 *   deadLettered     transient failures until the attempt limit (terminal)
 *   noDevices        the recipient has no registered device (terminal —
 *                    exactly the pre-P2a behaviour: nothing is sent)
 * IN-APP status (channel "inApp"): `stored` — the inbox document was
 * written in the same transaction as the event.
 *
 * RETRY — at most PUSH_MAX_ATTEMPTS attempts; after failed attempt n the
 * next is due PUSH_BACKOFF_MS[n-1] later (1 min, 5 min, 30 min, 2 h). A
 * scheduled sweep (`retryNotificationPushes`, every 5 minutes) finds due
 * work per organisation with single-field equality queries only
 * (`status == "pending"` / `"retrying"`, and `status == "attempted"` for
 * expired leases) — no composite index — and filters `nextAttemptAt` /
 * `leaseUntil` in memory, oldest due first per organisation, organisations
 * interleaved round-robin, bounded per organisation, per run and by a time
 * budget ([interleaveDue]).
 * Every attempt first CLAIMS the delivery in a transaction (status →
 * attempted, attempts + 1, a fresh leaseId, leaseUntil = now + lease), and
 * an outcome is only written by the holder of that lease, so two workers
 * can never make the same attempt and a crashed worker's attempt becomes
 * retryable when its lease expires. Delivery is therefore AT-LEAST-ONCE: a
 * crash after FCM accepted but before the outcome was written resends.
 * Status is AGGREGATE per recipient: one accepted device makes the delivery
 * providerAccepted; `deviceCount` / `failedCount` describe the latest
 * attempt, and failed devices of a partial success are not retried.
 *
 * OPEN / CLICK (`recordNotificationInteraction`) is engagement telemetry
 * only, written server-side onto the EVENT, first-write-wins. It never
 * touches `isRead`/`readAt` and never touches any learning, briefing,
 * playback or acknowledgement record (R4): an open or click satisfies
 * nothing.
 *
 * Retention (D17) is UNDECIDED: nothing here expires or deletes records.
 */

import {createHash, randomUUID} from "crypto";
import {FieldValue, Timestamp, getFirestore} from "firebase-admin/firestore";
import * as logger from "firebase-functions/logger";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {onSchedule} from "firebase-functions/v2/scheduler";
import {demoBoundaryViolation} from "./demo_isolation";
import {
  AlertSpec,
  MAX_GROUP_ITEMS,
  MAX_ITEM_LABEL,
  alertCategoryOf,
  alertGroupId,
  isGrouped,
} from "./alert_model";
import {PushAttempt, pushToRecipient} from "./push_callable";

// ---------------------------------------------------------------------------
// Constants
// ---------------------------------------------------------------------------

export const PUSH_MAX_ATTEMPTS = 5;
/** Wait after failed attempt n (index n-1) before attempt n+1. */
export const PUSH_BACKOFF_MS = [
  60 * 1000,
  5 * 60 * 1000,
  30 * 60 * 1000,
  2 * 60 * 60 * 1000,
];
/** How long a claimed attempt is protected from other workers. */
export const PUSH_LEASE_MS = 2 * 60 * 1000;
/** Upper bound of deliveries one sweep processes per organisation. */
export const RETRY_SWEEP_LIMIT = 100;
/** Upper bound of attempts in one sweep across all organisations. */
export const RETRY_RUN_LIMIT = 500;
/** Wall-clock time one sweep may spend attempting (timeout is 120 s). */
export const RETRY_TIME_BUDGET_MS = 75 * 1000;

/**
 * FCM error codes worth retrying: the provider or network was temporarily
 * unable to take the message. Every other code is treated as permanent
 * (no retry storm on bad payloads or credentials).
 */
export const TRANSIENT_PUSH_CODES = new Set([
  "messaging/internal-error",
  "messaging/server-unavailable",
  "messaging/unavailable",
  "messaging/message-rate-exceeded",
  "messaging/device-message-rate-exceeded",
  "messaging/quota-exceeded",
  "app/network-error",
  "app/network-timeout",
  "send-exception",
]);

export type DeliveryChannel = "inApp" | "push";

// ---------------------------------------------------------------------------
// Provider adapters
// ---------------------------------------------------------------------------

/**
 * The channel adapters the pipeline knows. In-app (the Firestore inbox) and
 * push (FCM, push_callable.ts `PushAdapter`) are ACTIVE. Email and SMS are
 * INACTIVE STUBS: no provider, no credentials, no dependency, and the
 * pipeline never creates a delivery for them (D11/D12, G6/G7 undecided).
 */
export interface ChannelAdapterInfo {
  channel: string;
  active: boolean;
}

export const CHANNEL_ADAPTERS: Record<string, ChannelAdapterInfo> = {
  inApp: {channel: "inApp", active: true},
  push: {channel: "push", active: true},
  email: {channel: "email", active: false},
  sms: {channel: "sms", active: false},
};

/**
 * Inactive adapter stub for email/SMS. Always refuses; exists so the
 * adapter boundary is explicit without any provider being wired.
 *
 * @param {string} channel "email" or "sms".
 * @return {Promise<never>} always rejects.
 */
export async function sendViaInactiveChannel(channel: string): Promise<never> {
  throw new Error(`The ${channel} channel is not enabled (P2a stub).`);
}

// ---------------------------------------------------------------------------
// Identifiers and paths
// ---------------------------------------------------------------------------

const ID_RE = /^[A-Za-z0-9_-]{1,128}$/;

/**
 * The deterministic event id for [dedupeKey] within [organizationId].
 *
 * @param {string} organizationId the organisation.
 * @param {string} dedupeKey the event's dedupe key.
 * @return {string} the event id.
 */
export function notificationEventId(
  organizationId: string, dedupeKey: string
): string {
  return createHash("sha256")
    .update(`${organizationId}|${dedupeKey}`)
    .digest("hex")
    .slice(0, 40);
}

/**
 * The dedupe key of the event behind inbox notification [notificationId].
 *
 * @param {string} notificationId the inbox notification id.
 * @return {string} the dedupe key.
 */
export function notificationDedupeKey(notificationId: string): string {
  return `notification:${notificationId}`;
}

/**
 * The deterministic delivery id.
 *
 * @param {string} eventId the event.
 * @param {DeliveryChannel} channel the channel.
 * @return {string} the delivery id.
 */
export function deliveryId(eventId: string, channel: DeliveryChannel): string {
  return `${eventId}_${channel}`;
}

const eventsPath = (org: string) =>
  `organizations/${org}/notification_events`;
const deliveriesPath = (org: string) =>
  `organizations/${org}/notification_deliveries`;

// ---------------------------------------------------------------------------
// Publishing (createNotification's core)
// ---------------------------------------------------------------------------

export interface PublishParams {
  organizationId: string;
  recipientUid: string;
  type: string;
  title: string;
  message: string;
  relatedEntityType?: string;
  relatedEntityId?: string;
  route?: string;
  id?: string;
  urgent?: boolean;
  /**
   * UPGRADE PHASE 2: makes this notification an alert of category A–D
   * (alert_model.ts). Absent for plain workflow notifications, whose inbox
   * document is unchanged.
   */
  alert?: AlertSpec;
}

const alertGroupsPath = (org: string) => `organizations/${org}/alert_groups`;
const alertHistoryPath = (org: string) => `organizations/${org}/alert_history`;

/**
 * Why [recipientUid] must not receive a notification of [org], or null.
 *
 * @param {string} org the organization.
 * @param {string} recipientUid the recipient.
 * @return {Promise<string | null>} the reason, or null when allowed.
 */
export async function recipientBlockReason(
  org: string, recipientUid: string
): Promise<string | null> {
  const db = getFirestore();
  const [profileSnap, membershipSnap, orgSnap] = await db.getAll(
    db.doc(`users/${recipientUid}`),
    db.doc(`users/${recipientUid}/memberships/${org}`),
    db.doc(`organizations/${org}`));
  const profile = profileSnap.data();
  if (profile?.accountStatus !== "active") return "inactiveAccount";
  const isAdmin = profile.platformRole === "admin";
  if (!isAdmin && membershipSnap.data()?.status !== "active") {
    return "notAMember";
  }
  return demoBoundaryViolation(profile, orgSnap.data()) ?
    "demoBoundary" : null;
}

/**
 * Writes the inbox notification, its event and its deliveries in ONE
 * transaction, then makes the first push attempt. A fixed [params.id] that
 * already exists writes nothing and sends nothing (the pre-P2a once-only
 * semantics), even under concurrent calls.
 *
 * Validation is structural (identifier shape), then the recipient must
 * pass [recipientBlockReason]: active account, active membership (or the
 * platform Admin) and the demo boundary. A missing organisation document
 * counts as a real (non-demo) organisation.
 *
 * @param {PublishParams} params what createNotification received.
 * @return {Promise<string>} the inbox notification id.
 */
export async function publishNotification(
  params: PublishParams
): Promise<string> {
  if (!ID_RE.test(params.organizationId) || !ID_RE.test(params.recipientUid)) {
    throw new Error("publishNotification: invalid organisation or recipient.");
  }
  if (params.id !== undefined && !ID_RE.test(params.id)) {
    throw new Error("publishNotification: invalid fixed id.");
  }
  const db = getFirestore();
  const org = params.organizationId;
  const collection = db.collection(`organizations/${org}/notifications`);
  const ref = params.id ? collection.doc(params.id) : collection.doc();

  // Last line of defence for EVERY notification, whoever selected the
  // recipient: an active account that belongs to this organization (or the
  // platform Admin, who governs plans without a membership), on the same
  // side of the demo boundary. Anything else is suppressed — not sent, not
  // stored — and the suppression is audited.
  const blocked = await recipientBlockReason(org, params.recipientUid);
  if (blocked) {
    await db.collection("audit_logs").add({
      organizationId: org, actorUid: null,
      action: "notification.suppressed",
      targetCollection: "notifications", targetDocId: ref.id,
      metadata: {recipientUid: params.recipientUid, type: params.type,
        reason: blocked},
      createdAt: FieldValue.serverTimestamp(),
    });
    logger.warn("Notification suppressed", {organizationId: org,
      recipientUid: params.recipientUid, type: params.type, reason: blocked});
    return ref.id;
  }
  const dedupeKey = notificationDedupeKey(ref.id);
  const eventId = notificationEventId(org, dedupeKey);
  const eventRef = db.doc(`${eventsPath(org)}/${eventId}`);
  const inAppRef = db.doc(
    `${deliveriesPath(org)}/${deliveryId(eventId, "inApp")}`);
  const pushRef = db.doc(
    `${deliveriesPath(org)}/${deliveryId(eventId, "push")}`);

  // UPGRADE PHASE 2: the alert, if this is one, and its group pointer.
  const alert = params.alert;
  const category = alert ? alertCategoryOf(alert) : null;
  if (alert && !category) {
    throw new Error("publishNotification: unknown alert kind.");
  }
  const group = alert && isGrouped(alert) ? alert.group : undefined;
  const groupRef = group ? db.doc(`${alertGroupsPath(org)}/` +
    alertGroupId(params.recipientUid, group.key)) : null;
  const item = group ? {key: group.item.key.slice(0, 200),
    label: group.item.label.slice(0, MAX_ITEM_LABEL)} : null;

  let resultId = ref.id;
  const created = await db.runTransaction(async (tx) => {
    const [existing, existingEvent, groupSnap] = await tx.getAll(
      ref, eventRef, ...(groupRef ? [groupRef] : []));
    if (existing.exists || existingEvent.exists) return false;
    const now = FieldValue.serverTimestamp();
    // GROUPING (A, C, D): fold into the recipient's open alert of this
    // group while it is still unread and unacknowledged — no new push.
    const pointer = groupSnap?.exists ? groupSnap.data() ?? {} : {};
    // Every fixed id already sent in this group (folded items never get
    // their own document, so this is what keeps a re-run from resending).
    const sentIds: string[] = Array.isArray(pointer.sentIds) ?
      pointer.sentIds : [];
    if (groupRef && group && item && groupSnap?.exists) {
      if (params.id && sentIds.includes(params.id)) {
        resultId = String(pointer.notificationId ?? ref.id);
        return false;
      }
      const openRef = typeof pointer.notificationId === "string" ?
        collection.doc(pointer.notificationId) : null;
      const open = openRef ? (await tx.get(openRef)).data() : undefined;
      if (openRef && open && open.isRead === false && open.alert &&
        open.alert.acknowledgedAt == null) {
        const items: Array<{key: string; label: string}> =
          Array.isArray(open.alert.items) ? [...open.alert.items] : [];
        if (!items.some((i) => i.key === item.key) &&
          items.length < MAX_GROUP_ITEMS) {
          items.push(item);
        }
        tx.update(openRef, {
          "title": group.title(items.length),
          "message": group.message(items.map((i) => i.label)),
          "alert.items": items,
          "alert.count": items.length,
          // Several items open the list, not one item's page.
          ...(items.length > 1 ? {relatedEntityId: null} : {}),
          "updatedAt": now,
        });
        tx.update(groupRef, {
          ...(params.id ? {sentIds: FieldValue.arrayUnion(params.id)} : {}),
          updatedAt: now,
        });
        tx.create(db.collection(alertHistoryPath(org)).doc(), {
          organizationId: org, notificationId: openRef.id,
          recipientUid: params.recipientUid, kind: alert?.kind,
          category, action: "grouped", itemKey: item.key,
          actorUid: null, at: now,
        });
        resultId = openRef.id;
        return false;
      }
    }
    tx.create(ref, {
      organizationId: org,
      recipientUid: params.recipientUid,
      type: params.type,
      title: params.title,
      message: params.message,
      relatedEntityType: params.relatedEntityType ?? null,
      relatedEntityId: params.relatedEntityId ?? null,
      ...(params.route ? {route: params.route} : {}),
      isRead: false,
      createdAt: now,
      readAt: null,
      ...(alert ? {alert: {
        category,
        kind: alert.kind,
        siteId: alert.siteId ?? null,
        projectId: alert.projectId ?? null,
        items: item ? [item] : [],
        count: item ? 1 : 0,
        open: true,
        acknowledgedAt: null,
        escalationLevel: 0,
        ...(alert.escalatedFrom ? {escalatedFrom: alert.escalatedFrom} : {}),
      }} : {}),
    });
    if (alert) {
      if (groupRef && group) {
        tx.set(groupRef, {
          organizationId: org, recipientUid: params.recipientUid,
          groupKey: group.key.slice(0, 300), notificationId: ref.id,
          sentIds: [...sentIds, ...(params.id ? [params.id] : [])]
            .slice(-200),
          createdAt: now, updatedAt: now,
        });
      }
      tx.create(db.collection(alertHistoryPath(org)).doc(), {
        organizationId: org, notificationId: ref.id,
        recipientUid: params.recipientUid, kind: alert.kind, category,
        action: "created", itemKey: item?.key ?? null,
        siteId: alert.siteId ?? null, actorUid: null, at: now,
      });
    }
    tx.create(eventRef, {
      organizationId: org,
      type: params.type,
      source: {
        entityType: params.relatedEntityType ?? null,
        entityId: params.relatedEntityId ?? null,
      },
      dedupeKey,
      notificationId: ref.id,
      recipientUid: params.recipientUid,
      channels: ["inApp", "push"],
      urgent: params.urgent === true,
      ...(alert ? {alertCategory: category, alertKind: alert.kind} : {}),
      createdAt: now,
    });
    const base = {
      organizationId: org,
      eventId,
      notificationId: ref.id,
      recipientUid: params.recipientUid,
      createdAt: now,
      updatedAt: now,
    };
    tx.create(inAppRef, {...base, channel: "inApp", status: "stored",
      attempts: 1, lastAttemptAt: now});
    tx.create(pushRef, {
      ...base,
      channel: "push",
      status: "pending",
      attempts: 0,
      nextAttemptAt: Timestamp.now(),
      leaseUntil: null,
      leaseId: null,
      providerMessageIds: [],
      acceptedCount: 0,
      // Aggregate counts of the LATEST attempt (null until one is made).
      deviceCount: null,
      failedCount: null,
      lastErrorCode: null,
      lastOutcome: null,
    });
    return true;
  });
  if (!created) return resultId;

  // Also to the recipient's phones/browsers — best effort, never throws.
  // The recipient was checked above, moments ago.
  await attemptPushDelivery(org, eventId, Date.now(), false);
  return ref.id;
}

// ---------------------------------------------------------------------------
// Push attempts
// ---------------------------------------------------------------------------

/**
 * Claims the push delivery of [eventId] for ONE attempt, if it is due.
 *
 * @param {string} org the organisation.
 * @param {string} eventId the event.
 * @param {number} nowMs the current time.
 * @return {Promise<string | null>} the lease id, or null when not claimable.
 */
async function claimPush(
  org: string, eventId: string, nowMs: number
): Promise<string | null> {
  const db = getFirestore();
  const ref = db.doc(`${deliveriesPath(org)}/${deliveryId(eventId, "push")}`);
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const d = snap.data();
    if (!d) return null;
    const due = (d.nextAttemptAt as Timestamp | null)?.toMillis() ?? 0;
    const lease = (d.leaseUntil as Timestamp | null)?.toMillis() ?? 0;
    const claimable =
      ((d.status === "pending" || d.status === "retrying") && due <= nowMs) ||
      (d.status === "attempted" && lease <= nowMs);
    if (!claimable) return null;
    const attempts = (typeof d.attempts === "number" ? d.attempts : 0);
    if (attempts >= PUSH_MAX_ATTEMPTS) {
      // An expired lease on the final attempt: nothing left to try.
      tx.update(ref, {
        status: "deadLettered",
        lastOutcome: "retriesExhausted",
        leaseUntil: null,
        leaseId: null,
        updatedAt: FieldValue.serverTimestamp(),
      });
      return null;
    }
    const leaseId = randomUUID();
    tx.update(ref, {
      status: "attempted",
      attempts: attempts + 1,
      leaseId,
      leaseUntil: Timestamp.fromMillis(nowMs + PUSH_LEASE_MS),
      lastAttemptAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    return leaseId;
  });
}

/**
 * Classifies one push attempt.
 *
 * @param {PushAttempt} r the attempt.
 * @return {object} the outcome kind and the error code to record.
 */
export function classifyPushAttempt(r: PushAttempt): {
  kind: "accepted" | "noDevices" | "transient" | "permanent";
  errorCode: string | null;
} {
  if (r.noDevices) return {kind: "noDevices", errorCode: null};
  if (r.accepted > 0) return {kind: "accepted", errorCode: null};
  const codes = r.sendError ? [r.sendError] : r.errorCodes;
  const transient = codes.find((c) => TRANSIENT_PUSH_CODES.has(c));
  if (transient) return {kind: "transient", errorCode: transient};
  return {kind: "permanent", errorCode: codes[0] ?? "unknown"};
}

/**
 * Makes ONE push attempt for [eventId] if it is due and claimable, and
 * records the outcome. Never throws.
 *
 * @param {string} org the organisation.
 * @param {string} eventId the event.
 * @param {number} [nowMs] the current time (tests).
 * @param {boolean} [recheckRecipient] re-check that the recipient may still
 * be notified (a retry can run hours later, after a suspension); skipped
 * only by [publishNotification], which has just checked.
 * @return {Promise<string | null>} the resulting status, or null when no
 * attempt was made.
 */
export async function attemptPushDelivery(
  org: string, eventId: string, nowMs: number = Date.now(),
  recheckRecipient = true
): Promise<string | null> {
  try {
    const leaseId = await claimPush(org, eventId, nowMs);
    if (!leaseId) return null;
    const db = getFirestore();
    const event = await db.doc(`${eventsPath(org)}/${eventId}`).get();
    const e = event.data();
    const notification = e ?
      await db.doc(`organizations/${org}/notifications/${e.notificationId}`)
        .get() :
      null;
    const n = notification?.data();
    let result: PushAttempt;
    if (!e || !n) {
      // The content is gone: nothing can be sent.
      result = {noDevices: false, deviceCount: 0, accepted: 0,
        messageIds: [], errorCodes: ["content-missing"], sendError: null};
    } else if (recheckRecipient &&
      await recipientBlockReason(org, e.recipientUid)) {
      // No longer eligible (suspended, removed, demo boundary): a
      // permanent failure, never sent.
      result = {noDevices: false, deviceCount: 0, accepted: 0,
        messageIds: [], errorCodes: ["recipient-ineligible"],
        sendError: null};
    } else {
      result = await pushToRecipient({
        recipientUid: e.recipientUid,
        title: n.title,
        message: n.message,
        relatedEntityType: n.relatedEntityType ?? undefined,
        relatedEntityId: n.relatedEntityId ?? undefined,
        route: n.route ?? undefined,
        urgent: e.urgent === true,
        notificationId: e.notificationId,
        organizationId: org,
      });
    }
    return await recordPushOutcome(org, eventId, leaseId, result, nowMs);
  } catch (err) {
    logger.error("Push delivery attempt failed", err);
    return null;
  }
}

/**
 * Writes the outcome of the attempt holding [leaseId].
 *
 * @param {string} org the organisation.
 * @param {string} eventId the event.
 * @param {string} leaseId the claim.
 * @param {PushAttempt} result what the provider said.
 * @param {number} nowMs the attempt time.
 * @return {Promise<string | null>} the new status (null: lease lost).
 */
async function recordPushOutcome(
  org: string, eventId: string, leaseId: string, result: PushAttempt,
  nowMs: number
): Promise<string | null> {
  const db = getFirestore();
  const ref = db.doc(`${deliveriesPath(org)}/${deliveryId(eventId, "push")}`);
  const {kind, errorCode} = classifyPushAttempt(result);
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const d = snap.data();
    if (!d || d.status !== "attempted" || d.leaseId !== leaseId) return null;
    const attempts = d.attempts as number;
    const update: Record<string, unknown> = {
      leaseId: null,
      leaseUntil: null,
      lastOutcome: kind,
      // Aggregate counts of THIS attempt, always overwritten (never carried
      // over). A partial success stays providerAccepted; its failed devices
      // are not retried individually.
      deviceCount: result.deviceCount,
      failedCount: Math.max(0, result.deviceCount - result.accepted),
      updatedAt: FieldValue.serverTimestamp(),
    };
    let status: string;
    if (kind === "accepted") {
      status = "providerAccepted";
      update.acceptedCount = result.accepted;
      update.providerMessageIds = result.messageIds;
      update.lastErrorCode = null;
      update.nextAttemptAt = null;
    } else if (kind === "noDevices") {
      status = "noDevices";
      update.acceptedCount = 0;
      update.nextAttemptAt = null;
    } else if (kind === "permanent") {
      status = "failed";
      update.acceptedCount = 0;
      update.lastErrorCode = errorCode;
      update.nextAttemptAt = null;
    } else if (attempts >= PUSH_MAX_ATTEMPTS) {
      status = "deadLettered";
      update.acceptedCount = 0;
      update.lastErrorCode = errorCode;
      update.lastOutcome = "retriesExhausted";
      update.nextAttemptAt = null;
    } else {
      status = "retrying";
      update.acceptedCount = 0;
      update.lastErrorCode = errorCode;
      update.nextAttemptAt = Timestamp.fromMillis(
        nowMs + PUSH_BACKOFF_MS[attempts - 1]);
    }
    update.status = status;
    tx.update(ref, update);
    return status;
  });
}

/** Options of one retry sweep (tests shorten the budget and the clock). */
export interface RetrySweepOptions {
  /** Most deliveries one organisation may take in one run. */
  perOrgLimit?: number;
  /** Most attempts in one run across all organisations. */
  runLimit?: number;
  /** Wall-clock time the run may spend making attempts. */
  timeBudgetMs?: number;
  /** The wall clock used for the budget (defaults to Date.now). */
  clock?: () => number;
}

/** One due push delivery, as the sweep orders it. */
export interface DueDelivery {
  organizationId: string;
  eventId: string;
  deliveryId: string;
  /** When it became due: nextAttemptAt, or the expired leaseUntil. */
  dueMs: number;
}

/**
 * Compares two strings for a deterministic tie-break.
 *
 * @param {string} a one.
 * @param {string} b the other.
 * @return {number} -1, 0 or 1.
 */
function byText(a: string, b: string): number {
  return a < b ? -1 : a > b ? 1 : 0;
}

/**
 * The due push deliveries of one organisation, OLDEST FIRST: by the time
 * they became due (nextAttemptAt for pending/retrying, leaseUntil for an
 * expired attempt), ties broken by delivery id — deterministic, and never
 * favouring arbitrary document ids. Single-field equality queries only.
 *
 * @param {string} org the organisation.
 * @param {number} nowMs the sweep time.
 * @return {Promise<DueDelivery[]>} every due delivery, ordered.
 */
export async function dueDeliveriesOf(
  org: string, nowMs: number
): Promise<DueDelivery[]> {
  const col = getFirestore().collection(deliveriesPath(org));
  const [pending, retrying, inFlight] = await Promise.all([
    col.where("status", "==", "pending").get(),
    col.where("status", "==", "retrying").get(),
    col.where("status", "==", "attempted").get(),
  ]);
  const millis = (v: unknown) => (v as Timestamp | null)?.toMillis() ?? 0;
  const out: DueDelivery[] = [];
  const add = (d: FirebaseFirestore.QueryDocumentSnapshot, due: number) => {
    if (due <= nowMs) {
      out.push({organizationId: org, eventId: d.data().eventId as string,
        deliveryId: d.id, dueMs: due});
    }
  };
  // A pending delivery here is one whose first attempt never ran (the
  // publishing function stopped after its transaction).
  for (const d of [...pending.docs, ...retrying.docs]) {
    add(d, millis(d.data().nextAttemptAt));
  }
  for (const d of inFlight.docs) add(d, millis(d.data().leaseUntil));
  return out.sort((a, b) => a.dueMs - b.dueMs ||
    byText(a.deliveryId, b.deliveryId));
}

/**
 * The order in which one run makes its attempts: each organisation's due
 * deliveries oldest first (capped at [perOrgLimit]), INTERLEAVED round-robin
 * across organisations, the organisation with the oldest due delivery
 * first (ties by organisation id). A large backlog in one organisation
 * takes one turn per round and can never hold the others back; the whole
 * run is capped at [runLimit]. Pure and deterministic.
 *
 * @param {Array<Array<DueDelivery>>} perOrg each organisation's due list.
 * @param {number} perOrgLimit the per-organisation cap.
 * @param {number} runLimit the run cap.
 * @return {DueDelivery[]} the run's order.
 */
export function interleaveDue(
  perOrg: DueDelivery[][], perOrgLimit: number, runLimit: number
): DueDelivery[] {
  const queues = perOrg
    .map((q) => q.slice(0, perOrgLimit))
    .filter((q) => q.length > 0)
    .sort((a, b) => a[0].dueMs - b[0].dueMs ||
      byText(a[0].organizationId, b[0].organizationId));
  const out: DueDelivery[] = [];
  for (let round = 0; out.length < runLimit; round++) {
    let any = false;
    for (const q of queues) {
      if (round < q.length && out.length < runLimit) {
        out.push(q[round]);
        any = true;
      }
    }
    if (!any) break;
  }
  return out;
}

/**
 * One retry sweep. Collects every organisation's due push deliveries
 * (single-field equality queries; no composite index), orders them fairly
 * ([interleaveDue]) and attempts them one by one until the run cap or the
 * time budget is reached. Whatever is left keeps its state untouched and is
 * due again next run (oldest first again). Each attempt still claims its
 * delivery under a lease ([attemptPushDelivery]), so concurrent runs never
 * make the same attempt twice, and only the lease holder writes an outcome.
 *
 * @param {number} [nowMs] the sweep time (tests).
 * @param {RetrySweepOptions} [options] limits (tests).
 * @return {Promise<object>} what the run did.
 */
export async function runNotificationRetrySweep(
  nowMs: number = Date.now(),
  options: RetrySweepOptions = {}
): Promise<{attempted: number; considered: number; stoppedByBudget: boolean;
  order: string[]}> {
  const perOrgLimit = options.perOrgLimit ?? RETRY_SWEEP_LIMIT;
  const runLimit = options.runLimit ?? RETRY_RUN_LIMIT;
  const budget = options.timeBudgetMs ?? RETRY_TIME_BUDGET_MS;
  const clock = options.clock ?? Date.now;
  const started = clock();

  const orgs = await getFirestore().collection("organizations")
    .listDocuments();
  const perOrg = await Promise.all(
    orgs.map((org) => dueDeliveriesOf(org.id, nowMs)));
  const plan = interleaveDue(perOrg, perOrgLimit, runLimit);

  let attempted = 0;
  let stoppedByBudget = false;
  const order: string[] = [];
  for (const d of plan) {
    if (clock() - started >= budget) {
      stoppedByBudget = true;
      break;
    }
    const status = await attemptPushDelivery(d.organizationId, d.eventId,
      nowMs);
    if (status !== null) {
      attempted++;
      order.push(`${d.organizationId}/${d.deliveryId}`);
    }
  }
  return {attempted, considered: plan.length, stoppedByBudget, order};
}

/**
 * Scheduled retry sweep for transient push failures (every 5 minutes). The
 * timeout leaves room beyond the run's time budget.
 */
export const retryNotificationPushes = onSchedule(
  {schedule: "every 5 minutes", timeZone: "Africa/Nairobi",
    timeoutSeconds: 120},
  async () => {
    await runNotificationRetrySweep();
  }
);

// ---------------------------------------------------------------------------
// Open / click recording
// ---------------------------------------------------------------------------

const INTERACTION_KINDS = ["opened", "clicked"] as const;
const INTERACTION_SOURCES = ["inbox", "push"] as const;
/** A device time further ahead of the server than this is rejected. */
const MAX_CLOCK_AHEAD_MS = 24 * 60 * 60 * 1000;

/**
 * Records that the CALLER opened or clicked their own notification.
 * Engagement telemetry only — written onto the server-only event,
 * first-write-wins per kind, so offline replays and retries are idempotent.
 * It never changes `isRead`/`readAt` and never touches any learning,
 * briefing, playback or acknowledgement record.
 *
 * Data: organizationId, notificationId, kinds (["opened"] or
 * ["opened", "clicked"] — one call, so an offline replay is one entry),
 * source ("inbox" | "push"), capturedAt (ISO device time, optional — kept
 * beside the server time so offline replays preserve when it happened).
 */
export const recordNotificationInteraction = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) {
    throw new HttpsError("permission-denied",
      "You do not have permission to do that.");
  }
  const data = (request.data ?? {}) as Record<string, unknown>;
  const org = data.organizationId;
  const notificationId = data.notificationId;
  const kinds = data.kinds;
  const source = data.source ?? "inbox";
  if (typeof org !== "string" || !ID_RE.test(org) ||
    typeof notificationId !== "string" || !ID_RE.test(notificationId)) {
    throw new HttpsError("invalid-argument",
      "organizationId and notificationId are required.");
  }
  if (!Array.isArray(kinds) || kinds.length === 0 || kinds.length > 2 ||
    new Set(kinds).size !== kinds.length ||
    !kinds.every((k) => typeof k === "string" &&
      (INTERACTION_KINDS as readonly string[]).includes(k))) {
    throw new HttpsError("invalid-argument",
      "kinds must be opened and/or clicked.");
  }
  if (typeof source !== "string" ||
    !(INTERACTION_SOURCES as readonly string[]).includes(source)) {
    throw new HttpsError("invalid-argument", "source must be inbox or push.");
  }
  let capturedAt: Timestamp | null = null;
  if (data.capturedAt !== undefined && data.capturedAt !== null) {
    const ms = typeof data.capturedAt === "string" ?
      Date.parse(data.capturedAt) : NaN;
    if (!Number.isFinite(ms) || ms > Date.now() + MAX_CLOCK_AHEAD_MS) {
      throw new HttpsError("invalid-argument", "capturedAt is not valid.");
    }
    capturedAt = Timestamp.fromMillis(ms);
  }

  const db = getFirestore();
  const notification = await db
    .doc(`organizations/${org}/notifications/${notificationId}`).get();
  const n = notification.data();
  if (!n || n.organizationId !== org) {
    throw new HttpsError("not-found", "That notification no longer exists.");
  }
  if (n.recipientUid !== uid) {
    throw new HttpsError("permission-denied",
      "You do not have permission to do that.");
  }
  const eventRef = db.doc(`${eventsPath(org)}/${notificationEventId(
    org, notificationDedupeKey(notificationId))}`);
  return db.runTransaction(async (tx) => {
    const event = await tx.get(eventRef);
    const e = event.data();
    // A notification created before P2a has no event: nothing to record.
    if (!e || e.recipientUid !== uid) {
      return {recorded: false, reason: "noEvent"};
    }
    const existing = (e.interactions ?? {}) as Record<string, unknown>;
    const fresh = (kinds as string[]).filter((k) => !existing[k]);
    if (fresh.length === 0) {
      return {recorded: false, alreadyRecorded: true};
    }
    const update: Record<string, unknown> = {};
    for (const k of fresh) {
      update[`interactions.${k}`] = {
        at: FieldValue.serverTimestamp(),
        capturedAt,
        source,
      };
    }
    tx.update(eventRef, update);
    return {recorded: true, kinds: fresh};
  });
});

// ---------------------------------------------------------------------------
// Recipient eligibility (Q9)
// ---------------------------------------------------------------------------

/**
 * Keeps only recipients whose USER ACCOUNT is active (`users/{uid}`
 * `accountStatus === "active"`). Every membership-based recipient helper
 * (managersOf, siteMembersAt/foremenAt, foremenAtSite, siteManagersOf,
 * stopWorkRecipients) applies this, so a pending, suspended, rejected or
 * disabled account (denyAccount sets `accountStatus` and disables the Auth
 * user together) is never notified, even with a stale active membership.
 * It narrows only: it never adds anyone. Order is preserved.
 *
 * @param {string[]} uids candidate recipients.
 * @return {Promise<string[]>} the ones with an active account.
 */
export async function withActiveAccounts(uids: string[]): Promise<string[]> {
  const unique = Array.from(new Set(uids));
  if (unique.length === 0) return [];
  const db = getFirestore();
  const profiles = await db.getAll(
    ...unique.map((uid) => db.doc(`users/${uid}`)));
  const active = new Set(profiles
    .filter((p) => p.data()?.accountStatus === "active" &&
      // The system Admin receives no operational notification (also
      // excluded by [eligibleRecipients]).
      p.data()?.platformRole !== "admin")
    .map((p) => p.id));
  return unique.filter((uid) => active.has(uid));
}

/**
 * Q9 for EVERY recipient, including those a record names directly (a
 * corrective action's assignee or assigner, a Stop Work recorder): keeps
 * only uids with
 *  1. an ACTIVE membership in [organizationId]
 *     (`users/{uid}/memberships/{organizationId}.status == "active"`),
 *  2. whose membership role is not `admin` — and whose profile is not a
 *     system Admin (`platformRole == "admin"`): the Admin receives no
 *     operational notification, including from legacy records, and
 *  3. an ACTIVE account (`users/{uid}.accountStatus == "active"`).
 * It narrows only — it never adds anyone. Order is preserved; duplicates
 * and empty values are dropped. Applied in `notify()`
 * (notification_triggers.ts) and Stop Work `notifyAll()`, the two places
 * every operational notification passes through except the crew STOP and
 * the Pre-Start STOP, whose helpers (siteManagersOf, foremenAtSite) already
 * select active non-Admin memberships and apply [withActiveAccounts].
 *
 * @param {string} organizationId the organisation.
 * @param {unknown[]} uids candidate recipients.
 * @return {Promise<string[]>} the eligible ones.
 */
export async function eligibleRecipients(
  organizationId: string, uids: unknown[]
): Promise<string[]> {
  const unique = Array.from(new Set(uids.filter(
    (u): u is string => typeof u === "string" && ID_RE.test(u))));
  if (unique.length === 0) return [];
  const db = getFirestore();
  const refs = unique.flatMap((uid) => [
    db.doc(`users/${uid}`),
    db.doc(`users/${uid}/memberships/${organizationId}`),
  ]);
  const snaps = await db.getAll(...refs);
  return unique.filter((uid, i) => {
    const profile = snaps[2 * i].data();
    const membership = snaps[2 * i + 1].data();
    return profile?.accountStatus === "active" &&
      profile?.platformRole !== "admin" &&
      membership?.status === "active" &&
      membership?.role !== "admin";
  });
}
