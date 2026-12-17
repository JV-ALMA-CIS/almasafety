/**
 * A crew member using their FOREMAN'S device, on sites where workers have
 * no phone. Signing about 40 people in and out one by one is not workable,
 * so the Foreman stays signed in and each worker identifies themselves with
 * their own 4-digit PIN.
 *
 * - `getCrewToday` — the Foreman's people today, with what each still has
 *   to do and whether they have a PIN.
 * - `startCrewSession` — a worker's PIN opens a short session for exactly
 *   that worker, on that Foreman's device, at that site.
 * - `endCrewSession` — closes it ("Done").
 * - `crewCallable` — wraps a worker callable. With `crewSession` in the
 *   request the call runs as the WORKER (all the callable's own checks of
 *   the worker still apply) and the record keeps whose device it was.
 *
 * The Foreman can never confirm for a worker: without the PIN there is no
 * session. Wrong PINs are counted per worker, across all devices: every 5
 * lock it for 15 minutes, 10 need a new PIN (chosen with the worker's own
 * password). Sessions live in `crew_sessions`, which no client can read.
 */
import {randomBytes} from "crypto";
import {FieldValue, Timestamp, getFirestore} from "firebase-admin/firestore";
import {CallableRequest, HttpsError, onCall} from "firebase-functions/v2/https";
import {foremanCrew} from "./crew_callable";
import {todaysMeetingDate} from "./field_day_context";
import {scheduledEntriesOn} from "./field_operations";
import {
  PIN_LOCK_AFTER, PIN_LOCK_MINUTES, PIN_PASSWORD_AFTER, hashPin, hashSecret,
  pinArg, sameHash,
} from "./login_pin_callable";
import {coversSite} from "./permissions";

type Data = FirebaseFirestore.DocumentData;

/** Long enough to read a briefing and answer the Pre-Start questions. */
export const CREW_SESSION_MINUTES = 20;

const ID_RE = /^[A-Za-z0-9_-]{1,128}$/;

/** Whose device a worker used, kept on what they recorded. */
export interface CrewDevice {
  foremanUid: string;
  foremanName: string;
  sessionId: string;
}

/**
 * @return {HttpsError} the opaque refusal.
 */
function denied(): HttpsError {
  return new HttpsError("permission-denied",
    "You do not have permission to do that.");
}

/**
 * @param {unknown} value an id from the client.
 * @param {string} field its argument name.
 * @return {string} the id, safe to place in a document path.
 */
function idValue(value: unknown, field: string): string {
  if (typeof value !== "string" || !ID_RE.test(value)) {
    throw new HttpsError("invalid-argument", `${field} is not a valid id.`);
  }
  return value;
}

/**
 * Authorizes an active Foreman of the site.
 *
 * @param {string | undefined} uid the caller.
 * @param {string} organizationId the organization.
 * @param {string} siteId the site.
 * @return {Promise<object>} the Foreman and the site's project.
 */
async function requireForemanAt(uid: string | undefined,
  organizationId: string, siteId: string
): Promise<{uid: string; name: string; projectId: string}> {
  if (!uid) throw denied();
  const db = getFirestore();
  const [profile, membership, site] = await db.getAll(
    db.doc(`users/${uid}`),
    db.doc(`users/${uid}/memberships/${organizationId}`),
    db.doc(`organizations/${organizationId}/sites/${siteId}`));
  const m = membership.data();
  if (profile.data()?.accountStatus !== "active" || m?.status !== "active" ||
    m.role !== "foreman" || !coversSite(m, siteId) || !site.exists) {
    throw denied();
  }
  return {uid, name: String(profile.data()?.name ?? uid),
    projectId: String(site.data()?.projectId ?? "")};
}

/**
 * The Foreman's people at the site: their crew, and anyone scheduled to
 * work under them today.
 *
 * @param {string} organizationId the organization.
 * @param {string} siteId the site.
 * @param {object} foreman the Foreman.
 * @return {Promise<Map<string, string>>} uid to name.
 */
async function peopleOf(organizationId: string, siteId: string,
  foreman: {uid: string; projectId: string}): Promise<Map<string, string>> {
  const db = getFirestore();
  const [crew, entries] = await Promise.all([
    foremanCrew(organizationId, siteId, foreman.projectId, foreman.uid),
    scheduledEntriesOn(organizationId, siteId, todaysMeetingDate()),
  ]);
  const people = new Map(crew.map((p) => [p.uid, p.name]));
  const scheduled = [...new Set(entries
    .filter((e) => e.foremanUid === foreman.uid)
    .flatMap((e) => e.crewUids))].filter((uid) => uid && !people.has(uid));
  if (scheduled.length > 0) {
    const profiles = await db.getAll(
      ...scheduled.map((uid) => db.doc(`users/${uid}`)));
    const memberships = await db.getAll(...scheduled.map((uid) =>
      db.doc(`users/${uid}/memberships/${organizationId}`)));
    scheduled.forEach((uid, i) => {
      const m = memberships[i].data();
      if (profiles[i].data()?.accountStatus === "active" &&
        m?.status === "active" && m.role === "worker" &&
        coversSite(m, siteId)) {
        people.set(uid, String(profiles[i].data()?.name ?? uid));
      }
    });
  }
  return people;
}

/** The Foreman's people today and what each still has to do. */
export const getCrewToday = onCall(async (request) => {
  const data = request.data ?? {};
  const organizationId = idValue(data.organizationId, "organizationId");
  const siteId = idValue(data.siteId, "siteId");
  const foreman = await requireForemanAt(request.auth?.uid, organizationId,
    siteId);
  const people = [...await peopleOf(organizationId, siteId, foreman)]
    .sort((a, b) => a[1].localeCompare(b[1]));
  const date = todaysMeetingDate();
  const db = getFirestore();
  if (people.length === 0) return {date, workers: []};
  const [pins, checks, briefings] = await Promise.all([
    db.getAll(...people.map(([uid]) => db.doc(`login_pins/${uid}`))),
    db.getAll(...people.map(([uid]) => db.doc(
      `organizations/${organizationId}/pre_start_checks/${uid}_${date}`))),
    db.collection(`organizations/${organizationId}/sites/${siteId}/` +
      "daily_briefings").where("day", "==", date).get(),
  ]);
  const published = briefings.docs.map((d) => d.data())
    .filter((b) => b.status === "published");
  return {date, workers: people.map(([uid, name], i) => ({
    uid, name, hasPin: pins[i].exists,
    briefingsToConfirm: published.filter((b) =>
      b.recipients?.includes(uid) && !b.acknowledgedBy?.includes(uid)).length,
    preStartOutcome: checks[i].data()?.outcome ?? null,
  }))};
});

/** A worker enters their own PIN on their Foreman's device. */
export const startCrewSession = onCall(async (request) => {
  const data = request.data ?? {};
  const organizationId = idValue(data.organizationId, "organizationId");
  const siteId = idValue(data.siteId, "siteId");
  const workerUid = idValue(data.workerUid, "workerUid");
  const pin = pinArg(data.pin);
  const foreman = await requireForemanAt(request.auth?.uid, organizationId,
    siteId);
  const workerName = (await peopleOf(organizationId, siteId, foreman))
    .get(workerUid);
  if (workerName === undefined) throw denied();

  const db = getFirestore();
  const pinRef = db.doc(`login_pins/${workerUid}`);
  const sessionRef = db.collection("crew_sessions").doc();
  const secret = randomBytes(32).toString("base64url");
  const expiresAt = Date.now() + CREW_SESSION_MINUTES * 60 * 1000;
  // One transaction per try, so tries sent together are still counted.
  const result = await db.runTransaction(async (tx) => {
    const stored = (await tx.get(pinRef)).data();
    const failed: number = stored?.crewFailedAttempts ?? 0;
    if (!stored || failed >= PIN_PASSWORD_AFTER) return "noPin";
    const lockedUntil = (stored.crewLockedUntil as Timestamp | null)
      ?.toMillis();
    if (lockedUntil && lockedUntil > Date.now()) return "locked";
    if (!sameHash(stored.pinHash, hashPin(pin, stored.salt))) {
      const now = failed + 1;
      tx.update(pinRef, {
        crewFailedAttempts: now,
        crewLockedUntil: now === PIN_LOCK_AFTER ?
          Timestamp.fromMillis(Date.now() + PIN_LOCK_MINUTES * 60 * 1000) :
          null,
      });
      if (now >= PIN_PASSWORD_AFTER) return "noPin";
      return now === PIN_LOCK_AFTER ? "locked" : "wrong";
    }
    tx.update(pinRef, {crewFailedAttempts: 0, crewLockedUntil: null});
    tx.create(sessionRef, {
      organizationId, siteId, workerUid, foremanUid: foreman.uid,
      secretHash: hashSecret(secret).toString("hex"),
      startedAt: FieldValue.serverTimestamp(),
      expiresAt: Timestamp.fromMillis(expiresAt), endedAt: null,
    });
    tx.create(db.collection("audit_logs").doc(), {
      organizationId, actorUid: workerUid, action: "crewSession.started",
      targetCollection: "crew_sessions", targetDocId: sessionRef.id, siteId,
      metadata: {foremanUid: foreman.uid, confirmedWith: "pin"},
      createdAt: FieldValue.serverTimestamp(),
    });
    return "ok";
  });
  if (result === "locked") {
    throw new HttpsError("resource-exhausted",
      "Too many wrong PINs. Wait 15 minutes.", {reason: "locked"});
  }
  if (result === "wrong") {
    throw new HttpsError("permission-denied", "That PIN is not right.",
      {reason: "wrong-pin"});
  }
  if (result === "noPin") {
    throw new HttpsError("failed-precondition",
      "This person must choose a new PIN first.", {reason: "no-pin"});
  }
  return {id: sessionRef.id, secret, workerUid, name: workerName, expiresAt};
});

/**
 * The session named in a request, when it is the caller's own, still open
 * and for this organization and site.
 *
 * @param {CallableRequest} request the request.
 * @return {Promise<object>} the session.
 */
async function requireSession(request: CallableRequest
): Promise<{id: string; data: Data}> {
  const data = request.data ?? {};
  const given = data.crewSession as Data;
  const id = idValue(given?.id, "crewSession");
  const snapshot = await getFirestore().doc(`crew_sessions/${id}`).get();
  const session = snapshot.data();
  if (!session || session.foremanUid !== request.auth?.uid ||
    session.organizationId !== data.organizationId ||
    (data.siteId !== undefined && session.siteId !== data.siteId) ||
    typeof given.secret !== "string" ||
    !sameHash(session.secretHash, hashSecret(given.secret))) {
    throw denied();
  }
  if (session.endedAt !== null || session.expiresAt.toMillis() < Date.now()) {
    throw new HttpsError("failed-precondition",
      "Enter your PIN again.", {reason: "crew-session-over"});
  }
  return {id, data: session};
}

/** "Done": the session cannot be used any more. */
export const endCrewSession = onCall(async (request) => {
  const {id} = await requireSession(request);
  await getFirestore().doc(`crew_sessions/${id}`)
    .update({endedAt: FieldValue.serverTimestamp()});
  return {ended: true};
});

/**
 * A worker's callable that also works on their Foreman's device.
 *
 * @param {Function} handler the callable. `device` is null when the person
 *     is signed in themselves; otherwise the request is already the
 *     worker's.
 * @return {object} the callable function.
 */
export function crewCallable<R>(
  handler: (request: CallableRequest, device: CrewDevice | null) => Promise<R>
) {
  return onCall(async (request) => {
    if ((request.data ?? {}).crewSession === undefined) {
      return handler(request, null);
    }
    const {id, data} = await requireSession(request);
    const foreman = await requireForemanAt(request.auth?.uid,
      data.organizationId, data.siteId);
    const asWorker = {...request, auth: {uid: data.workerUid,
      token: {uid: data.workerUid}}} as unknown as CallableRequest;
    return handler(asWorker, {foremanUid: foreman.uid,
      foremanName: foreman.name, sessionId: id});
  });
}

/**
 * What a record keeps about the device: nothing when the person used their
 * own.
 *
 * @param {CrewDevice | null} device the Foreman's device.
 * @return {Data} the fields to add.
 */
export function deviceFields(device: CrewDevice | null): Data {
  return device ? {onForemanDevice: {...device, confirmedWith: "pin"}} : {};
}
