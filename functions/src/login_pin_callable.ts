/**
 * Signing in with a 4-digit PIN instead of email and password.
 *
 * Four digits can be guessed, and many people choose their year of birth,
 * so a PIN alone never signs anyone in. It works only on a TRUSTED DEVICE:
 * one where that person has signed in with their email and password. Such a
 * device keeps a random secret; the server keeps only its hash.
 *
 * - `setLoginPin` — the signed-in person chooses their PIN, straight after
 *   their password. The device they do it on becomes trusted.
 * - `trustPinDevice` — after a password sign-in on another device, by
 *   someone who already has a PIN: that device becomes trusted too.
 * - `signInWithPin` — device secret + PIN gives a Firebase sign-in token.
 *
 * Wrong PINs are counted per device: 5 lock it for 15 minutes, 10 mean the
 * password is needed again there. Changing the password ends PIN sign-in on
 * every device until the password is used again.
 *
 * Records: `login_pins/{uid}` and `login_pins/{uid}/devices/{deviceId}`.
 * No client can read or write them (no rule grants it). Nobody, a Foreman
 * or the Admin included, can see or set another person's PIN.
 */

import {
  createHash, randomBytes, scryptSync, timingSafeEqual,
} from "crypto";
import {getAuth} from "firebase-admin/auth";
import {
  DocumentReference, FieldValue, Timestamp, Transaction, getFirestore,
} from "firebase-admin/firestore";
import {CallableRequest, HttpsError, onCall} from "firebase-functions/v2/https";

/** How fresh the password sign-in must be to set a PIN or trust a device. */
const FRESH_PASSWORD_SECONDS = 10 * 60;
const PIN_LOCK_AFTER = 5;
const PIN_PASSWORD_AFTER = 10;
const PIN_LOCK_MINUTES = 15;
const MAX_DEVICES = 10;

/**
 * Whether a PIN is too easy: one digit repeated, or a plain run.
 *
 * @param {string} pin four digits.
 * @return {boolean} true when it must be refused.
 */
export function isObviousPin(pin: string): boolean {
  return /^(\d)\1{3}$/.test(pin) || "01234567890".includes(pin) ||
    "09876543210".includes(pin);
}

/**
 * @param {unknown} value the submitted PIN.
 * @return {string} the PIN, when it is four digits.
 */
export function pinArg(value: unknown): string {
  if (typeof value !== "string" || !/^\d{4}$/.test(value)) {
    throw new HttpsError("invalid-argument", "The PIN is 4 digits.");
  }
  return value;
}

/**
 * @param {string} pin the PIN.
 * @param {string} salt its random salt.
 * @return {Buffer} the stored form.
 */
function hashPin(pin: string, salt: string): Buffer {
  return scryptSync(pin, salt, 32);
}

/**
 * @param {string} secret a device secret (already random, so no salt).
 * @return {Buffer} the stored form.
 */
export function hashSecret(secret: string): Buffer {
  return createHash("sha256").update(secret).digest();
}

/**
 * @param {unknown} storedHex the stored hash.
 * @param {Buffer} actual the hash to compare.
 * @return {boolean} whether they match, in constant time.
 */
export function sameHash(storedHex: unknown, actual: Buffer): boolean {
  if (typeof storedHex !== "string") return false;
  const stored = Buffer.from(storedHex, "hex");
  return stored.length === actual.length && timingSafeEqual(stored, actual);
}

/**
 * A person confirms with their own PIN on somebody else's device. Wrong
 * PINs are counted per person, on all devices together: 5 lock it for 15
 * minutes, 10 need a new PIN. The caller must already have checked that
 * this device may ask for THIS person, so nobody can try PINs or lock out
 * people they have nothing to do with.
 *
 * @param {string} workerUid the person.
 * @param {unknown} value the PIN they entered.
 * @param {Function} onRight writes to make with a right PIN.
 * @return {Promise<void>} completes only when the PIN is right.
 */
export async function confirmWorkerPin(workerUid: string, value: unknown,
  onRight?: (tx: Transaction) => void): Promise<void> {
  const pin = pinArg(value);
  const db = getFirestore();
  const pinRef = db.doc(`login_pins/${workerUid}`);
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
    onRight?.(tx);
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
}

/**
 * The caller, who must have entered their password within the last minutes
 * and have a usable account.
 *
 * @param {CallableRequest} request the incoming request.
 * @return {Promise<string>} the caller's uid.
 */
async function requireFreshPassword(
  request: CallableRequest
): Promise<string> {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError("unauthenticated", "Sign in first.");
  const token = request.auth?.token;
  const age = Math.floor(Date.now() / 1000) - Number(token?.auth_time ?? 0);
  if (token?.firebase?.sign_in_provider !== "password" ||
    age > FRESH_PASSWORD_SECONDS) {
    throw new HttpsError("failed-precondition", "Enter your password again.");
  }
  if (!await hasUsableAccount(uid)) {
    throw new HttpsError("permission-denied", "Not allowed.");
  }
  return uid;
}

/**
 * @param {string} uid a person.
 * @return {Promise<boolean>} whether their account is active or waiting for
 *     approval (a waiting person only ever sees the waiting screen).
 */
async function hasUsableAccount(uid: string): Promise<boolean> {
  const status = (await getFirestore().doc(`users/${uid}`).get())
    .data()?.accountStatus;
  return status === "active" || status === "pending";
}

/**
 * Makes the caller's device trusted, keeping at most [MAX_DEVICES].
 *
 * @param {DocumentReference} pinRef the person's PIN record.
 * @return {Promise<object>} what the device must keep.
 */
async function trustDevice(
  pinRef: DocumentReference
): Promise<{deviceId: string; deviceSecret: string}> {
  const deviceSecret = randomBytes(32).toString("base64url");
  const deviceRef = pinRef.collection("devices").doc();
  await deviceRef.set({
    secretHash: hashSecret(deviceSecret).toString("hex"),
    failedAttempts: 0,
    lockedUntil: null,
    createdAt: FieldValue.serverTimestamp(),
  });
  const devices = await pinRef.collection("devices")
    .orderBy("createdAt", "desc").get();
  await Promise.all(devices.docs.slice(MAX_DEVICES)
    .map((device) => device.ref.delete()));
  return {deviceId: deviceRef.id, deviceSecret};
}

/**
 * The signed-in person chooses (or changes) their own PIN. With
 * `trustDevice: false` (a worker at their Foreman's device) the device
 * does not become one they can sign in on.
 */
export const setLoginPin = onCall(async (request) => {
  const uid = await requireFreshPassword(request);
  const pin = pinArg((request.data ?? {}).pin);
  if (isObviousPin(pin)) {
    throw new HttpsError("invalid-argument",
      "Choose a PIN that is harder to guess.");
  }
  const db = getFirestore();
  const pinRef = db.doc(`login_pins/${uid}`);
  const salt = randomBytes(16).toString("hex");
  // Devices trusted before a change start again with the new PIN.
  const oldDevices = await pinRef.collection("devices").get();
  const batch = db.batch();
  for (const device of oldDevices.docs) {
    batch.update(device.ref, {failedAttempts: 0, lockedUntil: null});
  }
  batch.set(pinRef, {
    salt,
    pinHash: hashPin(pin, salt).toString("hex"),
    updatedAt: FieldValue.serverTimestamp(),
  });
  batch.set(db.collection("audit_logs").doc(), {
    actorUid: uid, action: "loginPin.set",
    targetCollection: "users", targetDocId: uid, metadata: {},
    createdAt: FieldValue.serverTimestamp(),
  });
  await batch.commit();
  if ((request.data ?? {}).trustDevice === false) return {saved: true};
  return trustDevice(pinRef);
});

/**
 * After a password sign-in: if the person has a PIN, this device may use it
 * from now on. Without a PIN nothing is stored.
 */
export const trustPinDevice = onCall(async (request) => {
  const uid = await requireFreshPassword(request);
  const pinRef = getFirestore().doc(`login_pins/${uid}`);
  if (!(await pinRef.get()).exists) return {hasPin: false};
  return {hasPin: true, ...await trustDevice(pinRef)};
});

/**
 * @return {HttpsError} the answer when the device is not (or no longer)
 *     trusted; it never says why.
 */
function passwordNeeded(): HttpsError {
  return new HttpsError("failed-precondition",
    "Sign in with your email and password.", {reason: "password-needed"});
}

/**
 * Signs in on a trusted device. Runs as the Firebase Admin service account,
 * which is the one allowed to sign Firebase sign-in tokens.
 */
export const signInWithPin = onCall({
  serviceAccount: "firebase-adminsdk-fbsvc@",
}, async (request) => {
  const data = request.data ?? {};
  const pin = pinArg(data.pin);
  const {uid, deviceId, deviceSecret} = data;
  for (const id of [uid, deviceId, deviceSecret]) {
    if (typeof id !== "string" || !/^[\w-]{1,128}$/.test(id)) {
      throw passwordNeeded();
    }
  }
  const db = getFirestore();
  const pinRef = db.doc(`login_pins/${uid}`);
  const deviceRef = pinRef.collection("devices").doc(deviceId);
  const secretHash = hashSecret(deviceSecret);

  // One transaction per try, so tries sent together are still counted.
  const outcome = await db.runTransaction(async (transaction) => {
    const [pinDoc, deviceDoc] = await transaction.getAll(pinRef, deviceRef);
    const stored = pinDoc.data();
    const device = deviceDoc.data();
    if (!stored || !device || !sameHash(device.secretHash, secretHash)) {
      return {result: "password"} as const;
    }
    const failed: number = device.failedAttempts ?? 0;
    if (failed >= PIN_PASSWORD_AFTER) return {result: "password"} as const;
    const lockedUntil = (device.lockedUntil as Timestamp | null)?.toMillis();
    if (lockedUntil && lockedUntil > Date.now()) {
      return {result: "locked"} as const;
    }
    if (!sameHash(stored.pinHash, hashPin(pin, stored.salt))) {
      const now = failed + 1;
      transaction.update(deviceRef, {
        failedAttempts: now,
        lockedUntil: now === PIN_LOCK_AFTER ?
          Timestamp.fromMillis(Date.now() + PIN_LOCK_MINUTES * 60 * 1000) :
          null,
      });
      if (now >= PIN_PASSWORD_AFTER) return {result: "password"} as const;
      return {result: now === PIN_LOCK_AFTER ? "locked" : "wrong"} as const;
    }
    transaction.update(deviceRef, {
      failedAttempts: 0, lockedUntil: null,
      lastUsedAt: FieldValue.serverTimestamp(),
    });
    return {result: "ok",
      trustedAt: (device.createdAt as Timestamp).toMillis()} as const;
  });

  if (outcome.result === "locked") {
    throw new HttpsError("resource-exhausted",
      "Too many wrong PINs. Wait 15 minutes, or use your password.",
      {reason: "locked"});
  }
  if (outcome.result === "wrong") {
    throw new HttpsError("permission-denied", "That PIN is not right.",
      {reason: "wrong-pin"});
  }
  if (outcome.result !== "ok") throw passwordNeeded();

  // A changed password (or an ended session) needs the password once more.
  const user = await getAuth().getUser(uid).catch(() => null);
  const validSince = user?.tokensValidAfterTime ?
    new Date(user.tokensValidAfterTime).getTime() : 0;
  if (!user || user.disabled || outcome.trustedAt < validSince ||
    !await hasUsableAccount(uid)) {
    throw passwordNeeded();
  }
  return {token: await getAuth().createCustomToken(uid)};
});
