/**
 * UPGRADE PHASE 1 — primary crews for the Weekly Planner.
 *
 * `organizations/{org}/primary_crews/{projectId}__{workerUid}` — the ONE
 * primary Foreman of a Worker on a project:
 *   {organizationId, projectId, workerUid, foremanUid | null, updatedBy,
 *    updatedAt}
 *
 * RULES
 *  - A Site Manager reads and sets any crew. A FOREMAN reads the people of
 *    their own site and sets their OWN crew there ([setForemanCrew]), so the
 *    Site Manager never picks hundreds of Workers. A Foreman cannot take a
 *    Worker who is already in another Foreman's crew. Nobody else, including
 *    the Safety Officer and the Admin, reaches these callables.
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
import {inductionBlockedUids} from "./induction_status";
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
export async function sitePeople(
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
  const members = memberships.docs.flatMap((doc) => {
    const m = doc.data();
    const uid = doc.ref.parent.parent?.id;
    return uid && m.status === "active" &&
      (m.role === "foreman" || m.role === "worker") ? [{uid, m}] : [];
  });
  // One read for everyone: a site can have hundreds of people.
  const profiles = members.length > 0 ?
    await db.getAll(...members.map(({uid}) => db.doc(`users/${uid}`))) : [];
  for (const [i, {uid, m}] of members.entries()) {
    const profile = profiles[i].data();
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
 * Authorizes a Site Manager, or an active Foreman of the site.
 *
 * @param {CallableRequest} request the request.
 * @param {string} organizationId the organization.
 * @param {string} siteId the site.
 * @return {Promise<object>} the caller, the project and whether the caller
 * is a Foreman.
 */
async function requireCrewReader(
  request: CallableRequest,
  organizationId: string,
  siteId: string
): Promise<{uid: string; projectId: string; isForeman: boolean}> {
  try {
    return {...await requireSiteManager(request, organizationId, siteId),
      isForeman: false};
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
    return {uid, projectId: site.data()?.projectId as string,
      isForeman: true};
  }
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
  const {projectId} = await requireCrewReader(request, organizationId,
    siteId);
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

/**
 * The crew of [foremanUid] for work at [siteId]: the active Workers of the
 * site whose primary Foreman they are.
 *
 * @param {string} organizationId the organization.
 * @param {string} siteId the site.
 * @param {string} projectId the site's project.
 * @param {string} foremanUid the Foreman.
 * @return {Promise<Array<object>>} the Workers, by uid and name.
 */
export async function foremanCrew(organizationId: string, siteId: string,
  projectId: string, foremanUid: string): Promise<SitePerson[]> {
  const db = getFirestore();
  const records = await db
    .collection(`organizations/${organizationId}/primary_crews`)
    .where("foremanUid", "==", foremanUid)
    .where("projectId", "==", projectId).get();
  const uids = records.docs.map((d) => String(d.data().workerUid));
  if (uids.length === 0) return [];
  const [profiles, memberships] = await Promise.all([
    db.getAll(...uids.map((uid) => db.doc(`users/${uid}`))),
    db.getAll(...uids.map((uid) =>
      db.doc(`users/${uid}/memberships/${organizationId}`))),
  ]);
  return uids.map((uid, i) => ({uid, profile: profiles[i].data(),
    m: memberships[i].data()}))
    .filter(({profile, m}) => profile?.accountStatus === "active" &&
      m?.status === "active" && m.role === "worker" &&
      Array.isArray(m.siteIds) && m.siteIds.includes(siteId))
    .map(({uid, profile}) => ({uid, name: String(profile?.name ?? uid)}))
    .sort((a, b) => a.uid < b.uid ? -1 : 1);
}

/**
 * [foremanCrew] without the Workers project induction still holds back,
 * who are named in `leftOut` instead of stopping the whole crew.
 *
 * @param {string} organizationId the organization.
 * @param {string} siteId the site.
 * @param {string} projectId the site's project.
 * @param {string} foremanUid the Foreman.
 * @return {Promise<object>} the crew's uids and the names left out.
 */
export async function clearedForemanCrew(organizationId: string,
  siteId: string, projectId: string, foremanUid: string
): Promise<{crewUids: string[]; leftOut: string[]}> {
  const crew = await foremanCrew(organizationId, siteId, projectId,
    foremanUid);
  const blocked = new Set(await inductionBlockedUids(organizationId,
    projectId, crew.map((p) => p.uid), new Date()));
  return {
    crewUids: crew.filter((p) => !blocked.has(p.uid)).map((p) => p.uid),
    leftOut: crew.filter((p) => blocked.has(p.uid)).map((p) => p.name),
  };
}

/**
 * Sets a Foreman's whole crew at a site in one go: the Workers listed join
 * it, and that Foreman's Workers at this site who are not listed leave it.
 * The Site Manager for any Foreman; a Foreman for their own crew only, and
 * never with a Worker of another Foreman. Scheduled work is not touched.
 */
export const setForemanCrew = onCall(async (request) => {
  const organizationId = arg(request, "organizationId");
  const siteId = arg(request, "siteId");
  const foremanUid = arg(request, "foremanUid");
  const raw = (request.data ?? {}).workerUids;
  if (!Array.isArray(raw) || raw.length > 100) {
    throw new HttpsError("invalid-argument",
      "workerUids must be a list of up to 100 workers.");
  }
  const wanted = new Set(raw.map((uid) => idValue(uid, "workerUids")));
  const {uid, projectId, isForeman} = await requireCrewReader(request,
    organizationId, siteId);
  if (isForeman && foremanUid !== uid) throw denied();
  const {foremen, workers} = await sitePeople(organizationId, siteId);
  if (!foremen.some((f) => f.uid === foremanUid)) {
    throw new HttpsError("invalid-argument",
      "The Foreman must be an active foreman assigned to this site.");
  }
  const names = new Map(workers.map((w) => [w.uid, w.name]));
  if ([...wanted].some((person) => !names.has(person))) {
    throw new HttpsError("invalid-argument",
      "Each Worker must be an active worker assigned to this site.");
  }
  const activeForemen = new Set(foremen.map((f) => f.uid));
  const db = getFirestore();
  return db.runTransaction(async (tx) => {
    const refs = workers.map((w) =>
      crewRef(organizationId, projectId, w.uid));
    const records = refs.length > 0 ? await tx.getAll(...refs) : [];
    const added: string[] = [];
    const removed: string[] = [];
    const taken: string[] = [];
    workers.forEach((w, i) => {
      const current = records[i].data()?.foremanUid ?? null;
      if (wanted.has(w.uid) && current !== foremanUid) {
        if (isForeman && current && activeForemen.has(current)) {
          taken.push(w.name);
        }
        added.push(w.uid);
      } else if (!wanted.has(w.uid) && current === foremanUid) {
        removed.push(w.uid);
      }
    });
    if (taken.length > 0) {
      throw new HttpsError("failed-precondition",
        `Already in another Foreman's crew: ${taken.join(", ")}. Ask the ` +
          "Site Manager to move them.");
    }
    for (const [uids, value] of [[added, foremanUid], [removed, null]] as
      Array<[string[], string | null]>) {
      for (const workerUid of uids) {
        tx.set(crewRef(organizationId, projectId, workerUid), {organizationId,
          projectId, workerUid, foremanUid: value, updatedBy: uid,
          updatedAt: FieldValue.serverTimestamp()});
      }
    }
    if (added.length + removed.length > 0) {
      tx.set(db.collection("audit_logs").doc(), {
        organizationId, actorUid: uid, action: "crew.foremanCrewSet",
        targetCollection: "primary_crews", targetDocId: foremanUid,
        metadata: {siteId, projectId, foremanUid, added, removed},
        createdAt: FieldValue.serverTimestamp(),
      });
    }
    return {foremanUid, crewCount: wanted.size, added: added.length,
      removed: removed.length};
  });
});
