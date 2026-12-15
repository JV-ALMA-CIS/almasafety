/**
 * UPGRADE PHASE 1 — primary crews for the Weekly Planner.
 *
 * `organizations/{org}/primary_crews/{projectId}__{workerUid}` — the ONE
 * primary Foreman of a Worker on a project:
 *   {organizationId, projectId, workerUid, foremanUid | null, updatedBy,
 *    updatedAt}
 *
 * RULES
 *  - Only an active Site Manager reads or sets primary crews (the role that
 *    owns scheduling). Nobody else, including the Safety Officer and the
 *    Admin, reaches these callables.
 *  - The Worker and the Foreman must both be active and assigned to the
 *    site the Site Manager is planning; the record is kept per PROJECT
 *    (the site's project), so a Worker has one primary Foreman per project.
 *  - A crew is a planning default only: assigning an activity to a Foreman
 *    pre-fills their crew, and the Site Manager may add or remove
 *    individuals for that activity. Every schedule write still goes through
 *    `schedule_callable.ts`, which re-checks every person against the site.
 *  - Clients never read or write the collection directly: `firestore.rules`
 *    denies it by default (no rule matches it). Every change is audited.
 */

import {FieldValue, getFirestore} from "firebase-admin/firestore";
import {CallableRequest, HttpsError, onCall} from "firebase-functions/v2/https";
import {operationalScope} from "./permissions";
import {requiredString} from "./safety_plan_model";

type Data = FirebaseFirestore.DocumentData;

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

/** A document id: it is placed in document paths, so no "/" or "..". */
const ID_RE = /^[A-Za-z0-9_-]{1,128}$/;

/**
 * A document id (organization, site or person) — refused unless it is a
 * plain id, so a caller cannot steer a path to another document.
 *
 * @param {unknown} raw the value.
 * @param {string} field the argument.
 * @return {string} the id.
 */
function idValue(raw: unknown, field: string): string {
  const value = requiredString(raw, field, 128);
  if (!ID_RE.test(value)) {
    throw new HttpsError("invalid-argument", `${field} is not a valid id.`);
  }
  return value;
}

/**
 * A required id argument.
 *
 * @param {CallableRequest} request the request.
 * @param {string} field the argument.
 * @return {string} the id.
 */
function arg(request: CallableRequest, field: string): string {
  return idValue((request.data ?? {})[field], field);
}

/**
 * Authorizes an active Site Manager of [organizationId] and loads the site.
 *
 * @param {CallableRequest} request the request.
 * @param {string} organizationId the organization.
 * @param {string} siteId the site.
 * @return {Promise<object>} the caller and the site's project.
 */
async function requireSiteManager(
  request: CallableRequest,
  organizationId: string,
  siteId: string
): Promise<{uid: string; projectId: string}> {
  const uid = request.auth?.uid;
  if (!uid) throw denied();
  const db = getFirestore();
  const [profile, membership, site] = await Promise.all([
    db.doc(`users/${uid}`).get(),
    db.doc(`users/${uid}/memberships/${organizationId}`).get(),
    db.doc(`organizations/${organizationId}/sites/${siteId}`).get(),
  ]);
  if (profile.data()?.accountStatus !== "active") throw denied();
  if (operationalScope(membership.data())?.kind !== "organization" ||
    membership.data()?.role !== "siteManager") {
    throw denied();
  }
  const projectId = site.data()?.projectId;
  if (!site.exists || typeof projectId !== "string" ||
    !ID_RE.test(projectId)) {
    throw new HttpsError("not-found", "That site does not exist.");
  }
  return {uid, projectId};
}

/** One person on a site. */
interface SitePerson {
  uid: string;
  name: string;
}

/**
 * The active Foremen and Workers assigned to [siteId], sorted by name.
 *
 * @param {string} organizationId the organization.
 * @param {string} siteId the site.
 * @return {Promise<object>} the Foremen and Workers.
 */
async function sitePeople(
  organizationId: string,
  siteId: string
): Promise<{foremen: SitePerson[]; workers: SitePerson[]}> {
  const db = getFirestore();
  const memberships = await db.collectionGroup("memberships")
    .where("organizationId", "==", organizationId)
    .where("siteIds", "array-contains", siteId)
    .get();
  const foremen: SitePerson[] = [];
  const workers: SitePerson[] = [];
  for (const doc of memberships.docs) {
    const m = doc.data();
    const uid = doc.ref.parent.parent?.id;
    if (!uid || m.status !== "active") continue;
    if (m.role !== "foreman" && m.role !== "worker") continue;
    const profile = (await db.doc(`users/${uid}`).get()).data();
    if (profile?.accountStatus !== "active") continue;
    const person = {uid, name: String(profile.name ?? uid)};
    (m.role === "foreman" ? foremen : workers).push(person);
  }
  const byName = (a: SitePerson, b: SitePerson) =>
    a.name.localeCompare(b.name);
  return {foremen: foremen.sort(byName), workers: workers.sort(byName)};
}

/**
 * The primary-crew document of [workerUid] on [projectId].
 *
 * @param {string} organizationId the organization.
 * @param {string} projectId the project.
 * @param {string} workerUid the worker.
 * @return {FirebaseFirestore.DocumentReference} the reference.
 */
function crewRef(
  organizationId: string,
  projectId: string,
  workerUid: string
): FirebaseFirestore.DocumentReference {
  return getFirestore().doc(`organizations/${organizationId}/primary_crews/` +
    `${projectId}__${workerUid}`);
}

/**
 * Site Manager: the site's Foremen and Workers, with each Worker's primary
 * Foreman on the site's project (null when none is set, or when that
 * Foreman is not on this site).
 *
 * Also readable by an active FOREMAN of the site (names only): he
 * needs the list to confirm his own entry's crew
 * (`confirmScheduleCrew`). Setting primary crews stays Site-Manager
 * only.
 */
export const getSiteCrews = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const siteId = arg(request, "siteId");
  let projectId: string;
  try {
    ({projectId} = await requireSiteManager(request, organizationId,
      siteId));
  } catch (e) {
    const uid = request.auth?.uid;
    if (!uid) throw denied();
    const db = getFirestore();
    const [profile, membership, site] = await Promise.all([
      db.doc(`users/${uid}`).get(),
      db.doc(`users/${uid}/memberships/${organizationId}`).get(),
      db.doc(`organizations/${organizationId}/sites/${siteId}`).get(),
    ]);
    const m = membership.data();
    if (profile.data()?.accountStatus !== "active" ||
      m?.status !== "active" || m?.role !== "foreman" ||
      !(Array.isArray(m.siteIds) && m.siteIds.includes(siteId)) ||
      !site.exists || typeof site.data()?.projectId !== "string") {
      throw e instanceof HttpsError ? e : denied();
    }
    projectId = site.data()?.projectId as string;
  }
  const {foremen, workers} = await sitePeople(organizationId, siteId);
  const db = getFirestore();
  const records = workers.length > 0 ?
    await db.getAll(...workers.map((w) =>
      crewRef(organizationId, projectId, w.uid))) :
    [];
  const foremanIds = new Set(foremen.map((f) => f.uid));
  return {
    siteId,
    projectId,
    foremen,
    workers: workers.map((worker, i) => {
      const primary: Data | undefined = records[i]?.data();
      const foremanUid = typeof primary?.foremanUid === "string" &&
        foremanIds.has(primary.foremanUid) ? primary.foremanUid : null;
      return {...worker, primaryForemanUid: foremanUid};
    }),
  };
});

/**
 * Site Manager: sets (or clears, with `foremanUid` null) a Worker's primary
 * Foreman on the site's project. Both must be active and assigned to the
 * site. Audited. It writes ONLY the primary-crew record: no schedule entry,
 * draft or issued, is touched — an activity's crew (with its individual
 * exceptions) changes only through `updateScheduledActivity`.
 */
export const setPrimaryForeman = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const siteId = arg(request, "siteId");
  const workerUid = arg(request, "workerUid");
  const rawForeman = (request.data ?? {}).foremanUid;
  const foremanUid = rawForeman === null || rawForeman === undefined ||
    rawForeman === "" ? null : idValue(rawForeman, "foremanUid");
  const {uid, projectId} = await requireSiteManager(request, organizationId,
    siteId);
  const db = getFirestore();
  const check = async (person: string, role: string, label: string) => {
    const [profile, membership] = await Promise.all([
      db.doc(`users/${person}`).get(),
      db.doc(`users/${person}/memberships/${organizationId}`).get(),
    ]);
    const m = membership.data();
    if (profile.data()?.accountStatus !== "active" ||
      m?.status !== "active" || m?.role !== role ||
      !(Array.isArray(m?.siteIds) && m.siteIds.includes(siteId))) {
      throw new HttpsError("invalid-argument",
        `${label} must be an active ${role} assigned to this site.`);
    }
  };
  await check(workerUid, "worker", "The Worker");
  if (foremanUid) await check(foremanUid, "foreman", "The Foreman");
  const ref = crewRef(organizationId, projectId, workerUid);
  await db.runTransaction(async (tx) => {
    const before = (await tx.get(ref)).data()?.foremanUid ?? null;
    tx.set(ref, {organizationId, projectId, workerUid, foremanUid,
      updatedBy: uid, updatedAt: FieldValue.serverTimestamp()});
    tx.set(db.collection("audit_logs").doc(), {
      organizationId,
      actorUid: uid,
      action: "crew.primaryForemanSet",
      targetCollection: "primary_crews",
      targetDocId: ref.id,
      metadata: {siteId, projectId, workerUid, before, after: foremanUid},
      createdAt: FieldValue.serverTimestamp(),
    });
  });
  return {projectId, workerUid, foremanUid};
});
