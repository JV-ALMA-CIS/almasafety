/**
 * PUSH NOTIFICATIONS to people's phones and browsers (Firebase Cloud
 * Messaging) — the same notifications as the in-app inbox, shown by the
 * device even when the app is closed.
 *
 * Each device that allows notifications registers its token
 * (`registerPushToken`) under `users/{uid}/push_tokens/{id}`; signing out
 * removes it (`unregisterPushToken`). Both act only on the caller's own
 * account — except that a device belongs to ONE person: registering it
 * removes it from anyone else's account, so a shared phone/tablet/computer
 * never gets the previous person's notifications, even when their sign-out
 * could not reach the server. `firestore.rules` has no grant for
 * `push_tokens`, so clients can neither read nor write them directly.
 *
 * `sendPush` is called by `createNotification` after it writes the inbox
 * notification. It never throws (a push problem must not stop the inbox
 * notification or the action behind it) and removes tokens the messaging
 * service reports as no longer valid (app uninstalled, notifications
 * blocked).
 */

import {createHash} from "crypto";
import {FieldValue, getFirestore} from "firebase-admin/firestore";
import {getMessaging} from "firebase-admin/messaging";
import * as logger from "firebase-functions/logger";
import {HttpsError, onCall} from "firebase-functions/v2/https";

/**
 * The document id for [token] — a hash, so a token never appears in a
 * document path.
 *
 * @param {string} token the device token.
 * @return {string} the id.
 */
function tokenId(token: string): string {
  return createHash("sha256").update(token).digest("hex").slice(0, 40);
}

/**
 * The token argument, validated.
 *
 * @param {unknown} data the request data.
 * @return {string} the token.
 */
function requireToken(data: unknown): string {
  const token = (data as Record<string, unknown> | undefined)?.token;
  if (typeof token !== "string" || !token.trim() || token.length > 4096) {
    throw new HttpsError("invalid-argument", "token is required.");
  }
  return token.trim();
}

/** Registers (or refreshes) this device for the caller's notifications. */
export const registerPushToken = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) {
    throw new HttpsError("unauthenticated", "Please sign in again.");
  }
  const token = requireToken(request.data);
  const rawPlatform = (request.data ?? {}).platform;
  const platform =
    typeof rawPlatform === "string" ? rawPlatform.slice(0, 20) : "unknown";
  const db = getFirestore();
  const mine = db.doc(`users/${uid}/push_tokens/${tokenId(token)}`);
  // A browser goes on handing out a token after it has stopped working.
  // Saving it would look registered while no alert ever pops up, so the
  // app is told to get a new one.
  if (pushAdapter.isLive && !await pushAdapter.isLive(token)) {
    await mine.delete();
    return {registered: false, renew: true};
  }
  // The same device on anyone else's account (shared device; a sign-out
  // without signal) — it is now the caller's alone.
  const elsewhere = await db.collectionGroup("push_tokens")
    .where("token", "==", token)
    .get();
  const batch = db.batch();
  for (const doc of elsewhere.docs) {
    if (doc.ref.path !== mine.path) batch.delete(doc.ref);
  }
  batch.set(mine, {
    token,
    platform,
    lastSeenAt: FieldValue.serverTimestamp(),
  }, {merge: true});
  await batch.commit();
  return {registered: true};
});

/** Removes this device (e.g. on sign-out) from the caller's account. */
export const unregisterPushToken = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) {
    throw new HttpsError("unauthenticated", "Please sign in again.");
  }
  const token = requireToken(request.data);
  await getFirestore()
    .doc(`users/${uid}/push_tokens/${tokenId(token)}`)
    .delete();
  return {removed: true};
});

/** The page (hash route) a notification opens, by what it relates to. */
export const ROUTES: Record<string, string> = {
  correctiveAction: "/corrective-actions",
  hazard: "/hazards",
  incident: "/incidents",
  stopWork: "/stop-work",
  inspection: "/inspections",
  riskAssessment: "/risk-assessments",
  dailySafetyMeeting: "/daily-safety-meetings",
  safetyAlert: "/safety-alerts",
  briefing: "/briefings",
  safetyPlan: "/safety-plans",
};

/** A plain record id — the only thing a route may carry in its query. */
const ROUTE_ID_RE = /^[A-Za-z0-9_-]{1,200}$/;
const SAFETY_PLAN_VERSION_ROUTE_RE = new RegExp(
  "^/safety-plans/version\\?org=[A-Za-z0-9_-]{1,128}" +
  "&plan=[A-Za-z0-9_-]{1,128}&version=[A-Za-z0-9_-]{1,128}$");

/**
 * The page a push opens. A briefing requirement opens THAT briefing
 * (`/briefings?requirement=<id>`); everything else its list.
 *
 * @param {string | null | undefined} type the related entity type.
 * @param {string | null | undefined} id the related entity id.
 * @param {string | null | undefined} route a validated direct route.
 * @return {string} the route.
 */
export function pushRoute(type?: string | null, id?: string | null,
  route?: string | null): string {
  if (route && SAFETY_PLAN_VERSION_ROUTE_RE.test(route)) {
    return route;
  }
  if (type === "dailyBriefing") {
    return id && ROUTE_ID_RE.test(id) ?
      `/briefings?dailyBriefing=${id}` : "/briefings";
  }
  if (type === "briefingRequirement") {
    return id && ROUTE_ID_RE.test(id) ?
      `/briefings?requirement=${id}` : "/briefings";
  }
  return (type && ROUTES[type]) || "/notifications";
}

/**
 * Error codes meaning a token will never work again. NOT
 * `messaging/invalid-argument`: that is also the answer to a message that is
 * too long, and one such message removed every device it was sent to.
 */
export const DEAD_TOKEN_CODES = new Set([
  "messaging/registration-token-not-registered",
  "messaging/invalid-registration-token",
]);

/** The most of a message a pop-up carries; the whole text is in the app. */
export const MAX_PUSH_BODY = 240;

/**
 * The start of [message], short enough for a pop-up. The push service
 * refuses anything over 4 KB.
 *
 * @param {string} message the notification's text.
 * @return {string} the pop-up's text.
 */
export function pushBody(message: string): string {
  const body = message.replace(/\n{2,}/g, "\n").trim();
  if (body.length <= MAX_PUSH_BODY) return body;
  return body.slice(0, MAX_PUSH_BODY).replace(/\s+\S*$/, "") + "…";
}

/** The push content for one recipient — same as before P2a. */
export interface PushContent {
  recipientUid: string;
  title: string;
  message: string;
  relatedEntityType?: string | null;
  /** The record it is about (a briefing requirement opens that briefing). */
  relatedEntityId?: string | null;
  route?: string | null;
  /** Stays on a computer's screen until clicked (incidents, serious
   * alerts) instead of fading away. Never louder — same sound as any other.
   */
  urgent?: boolean;
  /** P2a: lets the app record that THIS notification was opened. */
  notificationId?: string;
  organizationId?: string;
}

/** One device's result from the push provider. */
export interface PushTokenResult {
  success: boolean;
  messageId?: string;
  errorCode?: string;
}

/**
 * P2a PROVIDER ADAPTER for push. Production uses FCM ([fcmPushAdapter]);
 * tests substitute a local adapter ([setPushAdapterForTesting]). An
 * adapter only TRANSMITS: it never stores tokens and never decides
 * delivery status. Provider acceptance is NOT device receipt.
 */
export interface PushAdapter {
  send(tokens: string[], content: PushContent): Promise<PushTokenResult[]>;
  /** Whether [token] still works. Sends nothing to the device. */
  isLive?(token: string): Promise<boolean>;
}

/** The FCM adapter — the exact message P2a inherited, per token. */
export const fcmPushAdapter: PushAdapter = {
  async isLive(token) {
    if (process.env.FIRESTORE_EMULATOR_HOST) return true;
    try {
      // A dry run: checked by the service, never delivered.
      await getMessaging().send({token, data: {check: "1"}}, true);
      return true;
    } catch (e) {
      const code = String((e as {code?: unknown})?.code ?? "");
      // This tiny message is valid, so here an invalid argument IS the
      // token. Anything else (e.g. the network) says nothing about it.
      return !(DEAD_TOKEN_CODES.has(code) ||
        code === "messaging/invalid-argument");
    }
  },
  async send(tokens, content) {
    const route = pushRoute(content.relatedEntityType,
      content.relatedEntityId, content.route);
    const project = process.env.GCLOUD_PROJECT ?? "jva-safety";
    const link = `https://${project}.web.app/#${route}`;
    const response = await getMessaging().sendEachForMulticast({
      tokens,
      notification: {title: content.title, body: pushBody(content.message)},
      data: {
        route,
        urgent: content.urgent ? "1" : "0",
        // P2a: identifies the notification for open/click evidence.
        ...(content.notificationId ?
          {notificationId: content.notificationId} : {}),
        ...(content.organizationId ?
          {organizationId: content.organizationId} : {}),
      },
      webpush: {
        // Without this a resting phone may hold the pop-up back.
        headers: {Urgency: "high"},
        // Clicks are handled in web/firebase-messaging-sw.js (opens the
        // page on whichever address the app is used from); this link is
        // only the fallback.
        fcmOptions: {link},
        notification: {
          icon: "/icons/Icon-192.png",
          badge: "/favicon.png",
          ...(content.urgent ? {requireInteraction: true} : {}),
        },
      },
      // The "Safety alerts" channel (android/.../MainActivity.kt): pops up
      // as a banner with the phone's own default sound — nothing custom.
      android: {
        priority: "high",
        notification: {
          channelId: "safety_alerts",
          icon: "ic_notification",
          color: "#0B4F6C",
        },
      },
    });
    return response.responses.map((r) => ({
      success: r.success,
      messageId: r.messageId,
      errorCode: r.error?.code,
    }));
  },
};

let pushAdapter: PushAdapter = fcmPushAdapter;

/**
 * TESTS ONLY: replaces the push adapter (null restores FCM).
 *
 * @param {PushAdapter | null} adapter the adapter.
 */
export function setPushAdapterForTesting(adapter: PushAdapter | null): void {
  pushAdapter = adapter ?? fcmPushAdapter;
}

/** What one push attempt to one recipient produced. */
export interface PushAttempt {
  /** No registered device: nothing was sent. */
  noDevices: boolean;
  /** Registered devices this attempt was sent to (0 with no device). */
  deviceCount: number;
  /** Devices the provider ACCEPTED (not proof of receipt or display). */
  accepted: number;
  messageIds: string[];
  /** Error codes of the devices that were not accepted. */
  errorCodes: string[];
  /** The whole send failed before any per-device result (network etc.). */
  sendError: string | null;
}

/**
 * Pushes [content] to every device the recipient has registered, removing
 * tokens the provider reports as permanently dead — the behaviour P2a
 * inherited. Never throws. Tokens never leave this function.
 *
 * @param {PushContent} content the notification.
 * @return {Promise<PushAttempt>} the outcome.
 */
export async function pushToRecipient(content: PushContent):
  Promise<PushAttempt> {
  try {
    const db = getFirestore();
    const tokens = await db
      .collection(`users/${content.recipientUid}/push_tokens`)
      .get();
    if (tokens.empty) {
      return {noDevices: true, deviceCount: 0, accepted: 0, messageIds: [],
        errorCodes: [], sendError: null};
    }
    const docs = tokens.docs;
    let results: PushTokenResult[];
    try {
      results = await pushAdapter.send(
        docs.map((d) => d.data().token as string), content);
    } catch (e) {
      logger.error("Push notification failed", e);
      const code = (e as {code?: unknown})?.code;
      return {noDevices: false, deviceCount: docs.length, accepted: 0,
        messageIds: [], errorCodes: [],
        sendError: typeof code === "string" ? code : "send-exception"};
    }
    const dead = results
      .map((r, i) => (!r.success && DEAD_TOKEN_CODES.has(r.errorCode ?? "")) ?
        docs[i].ref :
        null)
      .filter((ref) => ref !== null);
    await Promise.all(dead.map((ref) => ref.delete()));
    return {
      noDevices: false,
      deviceCount: docs.length,
      accepted: results.filter((r) => r.success).length,
      messageIds: results.filter((r) => r.success && r.messageId)
        .map((r) => r.messageId as string),
      errorCodes: results.filter((r) => !r.success)
        .map((r) => r.errorCode ?? "unknown"),
      sendError: null,
    };
  } catch (e) {
    logger.error("Push notification failed", e);
    // The device count is unknown here (the token read itself failed).
    return {noDevices: false, deviceCount: 0, accepted: 0, messageIds: [],
      errorCodes: [], sendError: "send-exception"};
  }
}

/**
 * Pushes a notification to every device [recipientUid] has registered.
 * Never throws. Kept with its original signature and result.
 *
 * @param {PushContent} params the notification.
 * @return {Promise<number>} how many devices accepted it.
 */
export async function sendPush(params: PushContent): Promise<number> {
  return (await pushToRecipient(params)).accepted;
}
