#!/usr/bin/env node
/**
 * JVA Safety Demo organisation provisioning + account migration
 * (standalone, dry-run by default, NOT YET EXECUTED against production).
 *
 * Preparation for the January 2027 rollout: creates a dedicated Demo
 * organisation (`organizations/{demoId}` with `isDemo: true`, per
 * functions/src/demo_isolation.ts), moves the five operational demo
 * accounts into it with their existing roles, and removes their JV ALMA
 * CIS memberships only after every Demo membership has been verified.
 *
 * Safety model (fail closed, idempotent):
 *  - Every account UID, role, profile state and membership is validated
 *    against the pinned 2026-12-12 live-inventory expectations BEFORE
 *    any write. Any mismatch aborts with no further writes.
 *  - The Demo organisation is created under an explicit, deterministic
 *    document ID. If that document already exists in ANY state other
 *    than the exact expected provisioning result, the run aborts.
 *  - JV memberships are deleted only in a later phase, after all five
 *    Demo memberships have been re-read and verified.
 *  - Both platform Admin accounts and the suspended synthetic Gemini
 *    test Admin are snapshot-compared before/after and never written.
 *  - Dry-run (default) performs reads only and prints the exact change
 *    plan. Execution requires explicit confirmation flags, a backup
 *    confirmation, and refuses to run under an emulator env var.
 *
 * Writes mirror the server-side shapes exactly:
 *  - Organisation: functions/src/organization_callable.ts
 *    `createOrganization` fields, plus `isDemo: true` (the one field no
 *    callable can set today; Admin SDK writes bypass Firestore rules
 *    just as the cleanup tool's deletions do).
 *  - Membership: functions/src/account_approval.ts `addMembership`
 *    document shape, with `siteIds: []` (no invented assignments) and
 *    workerType/trade/supervisorUid copied from the verified JV
 *    membership (all null/expected values per the live inventory).
 *
 * This script does NOT touch Auth accounts/credentials, platform roles,
 * JV ALMA CIS organisation data, projects/sites, or any operational
 * records. JV data cleanup is a separate, later operation
 * (tool/demo-cleanup/cleanup-demo-data.mjs).
 */
import {readFileSync} from 'node:fs';
import {dirname, join} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';

/** Firebase project this provisioning is authorised for. */
export const EXPECTED_PROJECT_ID = 'jva-safety';

/** The preserved production organisation (live inventory 2026-12-12). */
export const JV_ORGANIZATION_ID = 'WuRNtRXLWKSFrYVwLt4l';
export const JV_ORGANIZATION_NAME = 'JV ALMA CIS';
export const JV_ORGANIZATION_CODE = 'JV-ALMA-CIS';

/** Expected Demo organisation identity. */
export const DEMO_ORGANIZATION_NAME = 'Demo';
export const DEMO_ORGANIZATION_CODE = 'DEMO';

/**
 * The five operational accounts to migrate, pinned to the 2026-12-12
 * live inventory: uid, profile email, JV membership role and workerType.
 * Trade and supervisorUid are null for all five in the inventory and are
 * asserted null during preflight rather than trusted from this table.
 */
export const OPERATIONAL_ACCOUNTS = [
  {uid: '6tmwniD5obgbKaKFsvP4vFBYdfu1', email: 'palvin@gmail.com',
    role: 'siteManager', workerType: 'jva_employee'},
  {uid: 'UtlvD6wvvfSPaqdbxSDuvj6VTH83', email: 'marymurira7@gmail.com',
    role: 'safetyOfficer', workerType: 'jva_employee'},
  {uid: 'wIZODK7K07R2E1f1UrKo398aBnM2', email: 'vin@gmail.com',
    role: 'safetyOfficer', workerType: 'jva_employee'},
  {uid: 'yzTU3X6IQQaHsXctDfGCaDrh6I12', email: 'pal@gmail.com',
    role: 'foreman', workerType: 'contractor'},
  {uid: 'z7XQCwrzByVtrtyekHHeb1x9UCe2', email: 'pp@gmail.com',
    role: 'worker', workerType: 'subcontractor'},
];

/** Platform Admins: boundary-exempt, no memberships, never written. */
export const ADMIN_UIDS = [
  'EK2jEV8ZQRfyfSyKH9W134ThO7D3', // infojvalmacis@gmail.com
  'NSiK8X3eT3bZC2PoXj3PJEGwXXf1', // palvin.almacis@gmail.com
];

/** Suspended synthetic Gemini test Admin (2026-12-02): never touched. */
export const SYNTHETIC_TEST_ADMIN_UID = 'DkqMWiYyRVQQArB83rolDU1LIik1';

function stableStringify(value) {
  if (value === null || typeof value !== 'object') {
    return JSON.stringify(value) ?? 'null';
  }
  if (Array.isArray(value)) {
    return `[${value.map(stableStringify).join(',')}]`;
  }
  const keys = Object.keys(value).sort();
  return `{${keys.map((k) => `${JSON.stringify(k)}:${stableStringify(value[k])}`).join(',')}}`;
}

function fail(message) {
  throw new Error(message);
}

async function getDoc(db, path) {
  const snap = await db.doc(path).get();
  return snap.exists ? (snap.data() ?? {}) : null;
}

async function listMemberships(db, uid) {
  const snap = await db.collection(`users/${uid}/memberships`).get();
  const out = new Map();
  for (const doc of snap.docs) out.set(doc.id, doc.data() ?? {});
  return out;
}

/**
 * Validates the pinned expectations for one operational account against
 * its current profile + memberships. Returns the observed state.
 * Throws on ANY unexpected condition (fail closed).
 */
function validateOperationalAccount(expected, profile, memberships, demoId) {
  const {uid} = expected;
  if (!profile) fail(`Operational account ${uid} has no profile; aborting.`);
  if (profile.email !== expected.email) {
    fail(`Account ${uid} email drift: expected ${expected.email}, ` +
      `found ${profile.email ?? 'absent'}; aborting.`);
  }
  if (profile.accountStatus !== 'active') {
    fail(`Account ${uid} accountStatus is "${profile.accountStatus}", ` +
      `expected "active"; aborting.`);
  }
  if (profile.platformRole) {
    fail(`Account ${uid} unexpectedly carries platformRole ` +
      `"${profile.platformRole}"; aborting.`);
  }
  if (profile.demoAccount !== undefined && profile.demoAccount !== true) {
    fail(`Account ${uid} demoAccount is ${JSON.stringify(profile.demoAccount)}; ` +
      `expected absent or true; aborting.`);
  }
  for (const orgId of memberships.keys()) {
    if (orgId !== JV_ORGANIZATION_ID && orgId !== demoId) {
      fail(`Account ${uid} has an unexpected membership in organisation ` +
        `${orgId}; aborting.`);
    }
  }
  const jv = memberships.get(JV_ORGANIZATION_ID) ?? null;
  if (jv) {
    if (jv.role !== expected.role) {
      fail(`Account ${uid} JV role is "${jv.role}", expected ` +
        `"${expected.role}"; aborting.`);
    }
    if (jv.status !== 'active') {
      fail(`Account ${uid} JV membership status is "${jv.status}"; aborting.`);
    }
    if ((jv.workerType ?? null) !== expected.workerType) {
      fail(`Account ${uid} JV workerType drift; aborting.`);
    }
    if ((jv.trade ?? null) !== null || (jv.supervisorUid ?? null) !== null) {
      fail(`Account ${uid} JV membership has unexpected trade/` +
        `supervisorUid; aborting (inventory expects null).`);
    }
  }
  const demo = memberships.get(demoId) ?? null;
  if (demo) validateDemoMembership(expected, demo);
  if (!jv && !demo) {
    fail(`Account ${uid} has neither a JV nor a Demo membership; ` +
      `unexpected state, aborting.`);
  }
  return {profile, jvMembership: jv, demoMembership: demo};
}

/** Asserts an existing Demo membership exactly matches expectations. */
function validateDemoMembership(expected, demo) {
  const {uid} = expected;
  const problems = [];
  if (demo.role !== expected.role) problems.push(`role=${demo.role}`);
  if (demo.status !== 'active') problems.push(`status=${demo.status}`);
  if ((demo.workerType ?? null) !== expected.workerType) {
    problems.push(`workerType=${demo.workerType ?? null}`);
  }
  if ((demo.trade ?? null) !== null) problems.push(`trade=${demo.trade}`);
  if ((demo.supervisorUid ?? null) !== null) {
    problems.push(`supervisorUid=${demo.supervisorUid}`);
  }
  const siteIds = demo.siteIds ?? [];
  if (!Array.isArray(siteIds) || siteIds.length !== 0) {
    problems.push(`siteIds=${JSON.stringify(siteIds)}`);
  }
  if (problems.length) {
    fail(`Account ${uid} existing Demo membership is unexpected ` +
      `(${problems.join(', ')}); aborting.`);
  }
}

/**
 * Reads and validates the full current state. Returns
 * {changes, snapshots} where changes is the exact ordered write plan
 * (empty entries for already-provisioned state on an idempotent rerun)
 * and snapshots pins profiles/memberships for final verification.
 */
export async function buildPlan(deps, options) {
  const {db} = deps;
  const {demoOrganizationId, approvedBy} = options;
  if (!ADMIN_UIDS.includes(approvedBy)) {
    fail(`--approved-by ${approvedBy} is not one of the two known ` +
      `platform Admin UIDs; aborting.`);
  }
  if (!/^[A-Za-z0-9_-]+$/.test(demoOrganizationId) ||
      demoOrganizationId === JV_ORGANIZATION_ID) {
    fail(`Invalid Demo organisation ID "${demoOrganizationId}"; aborting.`);
  }

  const changes = [];
  const snapshots = {profiles: {}, memberships: {}};

  // --- JV organisation must exist and be the real (non-demo) org. ---
  const jvOrg = await getDoc(db, `organizations/${JV_ORGANIZATION_ID}`);
  if (!jvOrg) fail(`JV organisation ${JV_ORGANIZATION_ID} not found; aborting.`);
  if (jvOrg.isDemo === true) {
    fail(`JV organisation ${JV_ORGANIZATION_ID} is marked demo; ` +
      `refusing to treat it as the production org.`);
  }
  if (jvOrg.name !== JV_ORGANIZATION_NAME || jvOrg.code !== JV_ORGANIZATION_CODE) {
    fail(`JV organisation identity drift (name="${jvOrg.name}", ` +
      `code="${jvOrg.code}"); aborting.`);
  }
  snapshots.jvOrganization = stableStringify(jvOrg);

  // --- Demo organisation: absent (create) or exact expected state. ---
  const demoOrgPath = `organizations/${demoOrganizationId}`;
  const demoOrg = await getDoc(db, demoOrgPath);
  if (!demoOrg) {
    changes.push({
      action: 'createDemoOrganization', path: demoOrgPath,
      detail: {name: DEMO_ORGANIZATION_NAME, code: DEMO_ORGANIZATION_CODE,
        status: 'active', isDemo: true, managedBy: [],
        createdBy: approvedBy},
    });
  } else {
    const problems = [];
    if (demoOrg.isDemo !== true) problems.push(`isDemo=${demoOrg.isDemo ?? 'absent'}`);
    if (demoOrg.name !== DEMO_ORGANIZATION_NAME) problems.push(`name=${demoOrg.name}`);
    if (demoOrg.code !== DEMO_ORGANIZATION_CODE) problems.push(`code=${demoOrg.code}`);
    if (demoOrg.status !== 'active') problems.push(`status=${demoOrg.status}`);
    if (!ADMIN_UIDS.includes(demoOrg.createdBy)) {
      problems.push(`createdBy=${demoOrg.createdBy ?? 'absent'}`);
    }
    if (problems.length) {
      fail(`Demo organisation ${demoOrganizationId} already exists in an ` +
        `unexpected state (${problems.join(', ')}); aborting without writes.`);
    }
    const orgRef = db.doc(demoOrgPath);
    if (typeof orgRef.listCollections === 'function') {
      for (const coll of await orgRef.listCollections()) {
        const docs = await coll.get();
        if (docs.docs.length > 0) {
          fail(`Demo organisation ${demoOrganizationId} has unexpected ` +
            `documents under subcollection "${coll.id}"; aborting.`);
        }
      }
    }
    changes.push({action: 'verifyDemoOrganization', path: demoOrgPath,
      detail: 'already exists in expected state; no write'});
  }

  // --- Untouchables: both Admins + suspended synthetic test Admin. ---
  const untouchables = [
    ...ADMIN_UIDS.map((uid) => ({uid, platformRole: 'admin', accountStatus: 'active'})),
    {uid: SYNTHETIC_TEST_ADMIN_UID, platformRole: 'admin', accountStatus: 'suspended'},
  ];
  for (const expected of untouchables) {
    const profile = await getDoc(db, `users/${expected.uid}`);
    if (!profile) fail(`Untouchable account ${expected.uid} profile missing; aborting.`);
    if (profile.platformRole !== expected.platformRole ||
        profile.accountStatus !== expected.accountStatus) {
      fail(`Untouchable account ${expected.uid} state drift ` +
        `(platformRole=${profile.platformRole}, ` +
        `accountStatus=${profile.accountStatus}); aborting.`);
    }
    const memberships = await listMemberships(db, expected.uid);
    if (memberships.size !== 0) {
      fail(`Untouchable account ${expected.uid} unexpectedly has ` +
        `${memberships.size} membership(s); aborting.`);
    }
    snapshots.profiles[expected.uid] = stableStringify(profile);
    snapshots.memberships[expected.uid] = stableStringify({});
  }

  // --- Optional Auth cross-check (enabled flags / existence). ---
  if (deps.auth) {
    const listed = await deps.auth.listUsers();
    const byUid = new Map(listed.users.map((u) => [u.uid, u]));
    for (const expected of OPERATIONAL_ACCOUNTS) {
      const u = byUid.get(expected.uid);
      if (!u) fail(`Auth account ${expected.uid} missing; aborting.`);
      if (u.disabled) fail(`Auth account ${expected.uid} is disabled; aborting.`);
      if (u.email && u.email !== expected.email) {
        fail(`Auth account ${expected.uid} email drift; aborting.`);
      }
    }
    for (const uid of ADMIN_UIDS) {
      const u = byUid.get(uid);
      if (!u || u.disabled) fail(`Admin account ${uid} missing/disabled; aborting.`);
    }
    const synthetic = byUid.get(SYNTHETIC_TEST_ADMIN_UID);
    if (!synthetic || synthetic.disabled !== true) {
      fail(`Synthetic test Admin is not in the expected disabled state; ` +
        `aborting.`);
    }
    snapshots.authUids = listed.users.map((u) => u.uid).sort();
  }

  // --- Operational accounts: validate, then plan per-account writes. ---
  for (const expected of OPERATIONAL_ACCOUNTS) {
    const {uid} = expected;
    const profile = await getDoc(db, `users/${uid}`);
    const memberships = await listMemberships(db, uid);
    const state = validateOperationalAccount(expected, profile, memberships,
      demoOrganizationId);
    snapshots.profiles[uid] = stableStringify(profile);
    snapshots.memberships[uid] = stableStringify(
      Object.fromEntries([...memberships.entries()].sort()));

    if (profile.demoAccount !== true) {
      changes.push({action: 'markDemoAccount', path: `users/${uid}`,
        detail: {demoAccount: true}});
    }
    if (!state.demoMembership) {
      const jv = state.jvMembership;
      changes.push({action: 'createDemoMembership',
        path: `users/${uid}/memberships/${demoOrganizationId}`,
        detail: {organizationId: demoOrganizationId, role: expected.role,
          workerType: jv.workerType ?? null, trade: jv.trade ?? null,
          siteIds: [], supervisorUid: jv.supervisorUid ?? null,
          status: 'active', approvedBy}});
    } else {
      changes.push({action: 'verifyDemoMembership',
        path: `users/${uid}/memberships/${demoOrganizationId}`,
        detail: 'already exists in expected state; no write'});
    }
  }

  return {changes, snapshots};
}

/** Re-reads and asserts every Demo membership matches expectations. */
async function verifyDemoMemberships(db, options) {
  for (const expected of OPERATIONAL_ACCOUNTS) {
    const demo = await getDoc(db,
      `users/${expected.uid}/memberships/${options.demoOrganizationId}`);
    if (!demo) fail(`Verification failed: Demo membership missing for ${expected.uid}.`);
    if (demo.organizationId !== options.demoOrganizationId) {
      fail(`Verification failed: Demo membership organizationId drift for ${expected.uid}.`);
    }
    validateDemoMembership(expected, demo);
    const profile = await getDoc(db, `users/${expected.uid}`);
    if (!profile || profile.demoAccount !== true) {
      fail(`Verification failed: ${expected.uid} not marked demoAccount.`);
    }
  }
}

/**
 * Final-state verification: Demo memberships correct, JV memberships
 * gone, untouchables byte-identical, JV organisation byte-identical,
 * operational profiles changed only in demoAccount/updatedAt.
 */
async function verifyFinalState(deps, options, snapshots, beforeProfilesRaw) {
  const {db} = deps;
  await verifyDemoMemberships(db, options);
  for (const expected of OPERATIONAL_ACCOUNTS) {
    const {uid} = expected;
    const jv = await getDoc(db, `users/${uid}/memberships/${JV_ORGANIZATION_ID}`);
    if (jv) fail(`Verification failed: JV membership still present for ${uid}.`);
    const after = await getDoc(db, `users/${uid}`);
    const before = beforeProfilesRaw[uid];
    const strip = (p) => stableStringify({...p, demoAccount: undefined, updatedAt: undefined});
    if (strip(after) !== strip(before)) {
      fail(`Verification failed: profile for ${uid} changed beyond ` +
        `demoAccount/updatedAt.`);
    }
  }
  const jvOrgAfter = await getDoc(db, `organizations/${JV_ORGANIZATION_ID}`);
  if (stableStringify(jvOrgAfter) !== snapshots.jvOrganization) {
    fail('Verification failed: JV organisation document changed.');
  }
  for (const uid of [...ADMIN_UIDS, SYNTHETIC_TEST_ADMIN_UID]) {
    const profile = await getDoc(db, `users/${uid}`);
    if (stableStringify(profile) !== snapshots.profiles[uid]) {
      fail(`Verification failed: untouchable account ${uid} changed.`);
    }
    const memberships = await listMemberships(db, uid);
    if (memberships.size !== 0) {
      fail(`Verification failed: untouchable account ${uid} gained memberships.`);
    }
  }
  if (deps.auth && snapshots.authUids) {
    const listed = await deps.auth.listUsers();
    const after = listed.users.map((u) => u.uid).sort();
    if (stableStringify(after) !== stableStringify(snapshots.authUids)) {
      fail('Verification failed: Auth uid set changed.');
    }
  }
}

/**
 * Orchestration. Dry-run (default) validates and reports the exact
 * change plan; it performs NO writes. Execution creates/verifies the
 * Demo organisation, marks accounts, creates Demo memberships, proves
 * them, and only then deletes JV memberships.
 */
export async function runProvision(deps, options) {
  if (!options.projectId) fail('--firebase-project is required.');
  if (!options.demoOrganizationId) {
    fail('--demo-organization-id is required.');
  }
  if (!options.approvedBy) fail('--approved-by is required.');
  if (deps.serviceProjectId &&
      deps.serviceProjectId !== options.projectId) {
    fail(`Credential project ${deps.serviceProjectId} != ` +
      `--firebase-project ${options.projectId}; refusing.`);
  }
  if (process.env.FIRESTORE_EMULATOR_HOST && !options.allowEmulator) {
    fail('FIRESTORE_EMULATOR_HOST is set; refusing non-emulator execution.');
  }

  const plan = await buildPlan(deps, options);
  if (!options.execute) {
    return {mode: 'dry-run', changes: plan.changes, snapshots: plan.snapshots};
  }

  if (options.confirmProjectId !== EXPECTED_PROJECT_ID ||
      options.projectId !== EXPECTED_PROJECT_ID) {
    fail('Execution is restricted to --firebase-project ' +
      `${EXPECTED_PROJECT_ID} with matching confirmation; refusing.`);
  }
  if (options.confirmDemoOrganizationId !== options.demoOrganizationId) {
    fail('Confirmation Demo organisation ID does not match; refusing.');
  }
  if (options.confirmJvOrganizationId !== JV_ORGANIZATION_ID) {
    fail(`Confirmation JV organisation ID must be ${JV_ORGANIZATION_ID}; refusing.`);
  }
  if (!options.backupConfirmed) {
    fail('Backup is mandatory before membership writes: pass --backup ' +
      'to confirm a verified backup exists.');
  }

  const {db} = deps;
  const ts = deps.timestamp();
  const performed = [];
  const beforeProfilesRaw = {};
  for (const expected of OPERATIONAL_ACCOUNTS) {
    beforeProfilesRaw[expected.uid] =
      await getDoc(db, `users/${expected.uid}`);
  }

  // Phase A+B: Demo organisation, demoAccount flags, Demo memberships.
  for (const change of plan.changes) {
    if (change.action === 'createDemoOrganization') {
      await db.doc(change.path).set({
        name: DEMO_ORGANIZATION_NAME, code: DEMO_ORGANIZATION_CODE,
        status: 'active', isDemo: true, managedBy: [],
        createdBy: options.approvedBy, updatedBy: options.approvedBy,
        createdAt: ts, updatedAt: ts,
      });
      performed.push(change);
    } else if (change.action === 'markDemoAccount') {
      await db.doc(change.path).update({demoAccount: true, updatedAt: ts});
      performed.push(change);
    } else if (change.action === 'createDemoMembership') {
      await db.doc(change.path).set({
        organizationId: options.demoOrganizationId, role: change.detail.role,
        workerType: change.detail.workerType, trade: change.detail.trade,
        siteIds: [], supervisorUid: change.detail.supervisorUid,
        status: 'active', approvedAt: ts, approvedBy: options.approvedBy,
        createdAt: ts, updatedAt: ts,
      });
      performed.push(change);
    }
  }

  // Phase C: prove every Demo membership before touching JV memberships.
  await verifyDemoMemberships(db, options);

  // Phase D: remove JV memberships (only now).
  for (const expected of OPERATIONAL_ACCOUNTS) {
    const path = `users/${expected.uid}/memberships/${JV_ORGANIZATION_ID}`;
    if (await getDoc(db, path)) {
      await db.doc(path).delete();
      performed.push({action: 'deleteJvMembership', path,
        detail: {organizationId: JV_ORGANIZATION_ID}});
    }
  }

  // Phase E: final verification.
  await verifyFinalState(deps, options, plan.snapshots, beforeProfilesRaw);

  return {mode: 'execute', changes: plan.changes, performed,
    snapshots: plan.snapshots};
}

export function parseArgs(argv) {
  const out = {execute: false, backupConfirmed: false, allowEmulator: false};
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    const next = () => argv[(i += 1)];
    switch (arg) {
      case '--firebase-project': out.projectId = next(); break;
      case '--demo-organization-id': out.demoOrganizationId = next(); break;
      case '--approved-by': out.approvedBy = next(); break;
      case '--confirm-firebase-project': out.confirmProjectId = next(); break;
      case '--confirm-demo-organization-id':
        out.confirmDemoOrganizationId = next(); break;
      case '--confirm-jv-organization-id':
        out.confirmJvOrganizationId = next(); break;
      case '--execute': out.execute = true; break;
      case '--backup': out.backupConfirmed = true; break;
      case '--allow-emulator': out.allowEmulator = true; break;
      case '--help': case '-h': out.help = true; break;
      default: throw new Error(`Unknown argument: ${arg}`);
    }
  }
  return out;
}

const HELP = `Usage (dry-run is the default and writes nothing):
  node tool/demo-provisioning/provision-demo-org.mjs \\
    --firebase-project jva-safety \\
    --demo-organization-id <DEMO_ORG_ID> \\
    --approved-by <ADMIN_UID>

Execution (only after reviewing a dry-run plan and taking a verified
backup; creates the Demo org, migrates the five operational accounts,
then deletes their JV memberships):
  ...same flags... --execute --backup \\
    --confirm-firebase-project jva-safety \\
    --confirm-demo-organization-id <DEMO_ORG_ID> \\
    --confirm-jv-organization-id ${JV_ORGANIZATION_ID}

The script never touches Auth credentials, platform roles, either Admin
account, or the suspended synthetic Gemini test Admin. It does not
delete any JV operational data (see tool/demo-cleanup/).
`;

async function loadAdmin() {
  try {
    return await import('firebase-admin');
  } catch {
    const here = dirname(fileURLToPath(import.meta.url));
    const fallback = join(here, '..', '..', 'functions', 'node_modules',
      'firebase-admin', 'lib', 'index.js');
    return import(pathToFileURL(fallback).href);
  }
}

async function main(argv) {
  const options = parseArgs(argv);
  if (options.help) {
    process.stdout.write(HELP);
    return 0;
  }
  if (!options.projectId || !options.demoOrganizationId ||
      !options.approvedBy) {
    process.stderr.write(`Missing required flags.\n${HELP}`);
    return 2;
  }
  const admin = (await loadAdmin()).default;
  let serviceProjectId = process.env.GOOGLE_CLOUD_PROJECT ?? null;
  const credsPath = process.env.GOOGLE_APPLICATION_CREDENTIALS;
  if (credsPath) {
    try {
      serviceProjectId =
        JSON.parse(readFileSync(credsPath, 'utf8')).project_id ??
        serviceProjectId;
    } catch {
      // ADC may be user credentials; the explicit project flag applies.
    }
  }
  admin.initializeApp({projectId: options.projectId});
  const deps = {
    db: admin.firestore(),
    auth: admin.auth(),
    serviceProjectId,
    timestamp: () => admin.firestore.FieldValue.serverTimestamp(),
  };

  process.stdout.write(
    `Target project=${options.projectId} ` +
    `demoOrganization=${options.demoOrganizationId} ` +
    `jvOrganization=${JV_ORGANIZATION_ID} ` +
    `approvedBy=${options.approvedBy} ` +
    `mode=${options.execute ? 'EXECUTE (--backup required)' : 'dry-run'}\n`);
  const result = await runProvision(deps, options);
  process.stdout.write(`${JSON.stringify(
    {mode: result.mode, changes: result.changes,
     performed: result.performed ?? null}, null, 2)}\n`);
  return 0;
}

const invokedAsScript = process.argv[1] &&
  fileURLToPath(import.meta.url) === process.argv[1];
if (invokedAsScript) {
  main(process.argv.slice(2)).then(
    (code) => process.exit(code),
    (err) => {
      process.stderr.write(`${err?.stack ?? err}\n`);
      process.exit(1);
    });
}
