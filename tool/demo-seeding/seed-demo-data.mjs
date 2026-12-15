#!/usr/bin/env node
/**
 * JVA Safety Demo seeding (post-migration): creates/verifies the Demo
 * project and, when a site already exists, assigns it to the Foreman
 * and Worker Demo memberships. Standalone, dry-run by default, NOT YET
 * EXECUTED against any environment.
 *
 * Run ONLY after tool/demo-provisioning/provision-demo-org.mjs has
 * migrated the five operational accounts into the Demo organisation.
 * This script validates that post-migration state fail-closed before
 * any write:
 *  - Demo organisation exists with `isDemo: true`;
 *  - each operational account is `demoAccount: true`, active, holds an
 *    active Demo membership with its pinned role/workerType, and holds
 *    NO remaining JV ALMA CIS membership;
 *  - Safety Officer and Site Manager memberships carry empty `siteIds`
 *    (org-wide scope — enforced server-side by
 *    `requireSafetyOfficerSiteIds`); only Foreman/Worker memberships
 *    may gain site ids, and only the single seeded site;
 *  - the Demo project (deterministic ID) is absent, or already exists
 *    in the exact expected shape; anything else aborts.
 *
 * Deliberately NOT done here: creating a site document. In this
 * codebase sites originate only from publishing an approved Safety
 * Plan (`SITES_FROM_SAFETY_PLAN`, organization_callable.ts) — the Demo
 * site must be produced by that real flow (upload a demo Safety Plan
 * in the app and publish it), after which this script can be rerun
 * with `--site-id` to assign it. Bypassing that governance from an
 * operator script would make Demo testing diverge from production.
 *
 * Writes mirror `createOrganization`/`createProject` document shapes
 * (organization_callable.ts). No Auth, profile, role, JV organisation,
 * rules, or configuration changes. Idempotent: correct existing state
 * is verified and skipped, never overwritten.
 */
import {readFileSync} from 'node:fs';
import {dirname, join} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';

import {
  ADMIN_UIDS,
  JV_ORGANIZATION_CODE,
  JV_ORGANIZATION_ID,
  JV_ORGANIZATION_NAME,
  OPERATIONAL_ACCOUNTS,
} from '../demo-provisioning/provision-demo-org.mjs';

export const EXPECTED_PROJECT_ID = 'jva-safety';
export const DEFAULT_DEMO_PROJECT_NAME = 'Demo Project';
export const DEFAULT_DEMO_PROJECT_CODE = 'DEMO-PROJECT';

/** Roles whose memberships carry site assignments (site-scoped). */
const SITE_SCOPED_ROLES = new Set(['foreman', 'worker']);

function fail(message) {
  throw new Error(message);
}

async function getDoc(db, path) {
  const snap = await db.doc(path).get();
  return snap.exists ? (snap.data() ?? {}) : null;
}

/**
 * Validates post-migration state and builds the exact write plan.
 * Read-only; throws on any unexpected condition.
 */
export async function buildSeedPlan(deps, options) {
  const {db} = deps;
  const {demoOrganizationId, demoProjectId, siteId, approvedBy} = options;
  if (!ADMIN_UIDS.includes(approvedBy)) {
    fail(`--approved-by ${approvedBy} is not one of the two known ` +
      `platform Admin UIDs; aborting.`);
  }
  if (!/^[A-Za-z0-9_-]+$/.test(demoProjectId)) {
    fail(`Invalid Demo project ID "${demoProjectId}"; aborting.`);
  }
  const projectName = options.projectName ?? DEFAULT_DEMO_PROJECT_NAME;
  const projectCode = options.projectCode ?? DEFAULT_DEMO_PROJECT_CODE;

  const changes = [];

  // Demo organisation must exist and be a demo org.
  const demoOrg = await getDoc(db, `organizations/${demoOrganizationId}`);
  if (!demoOrg) {
    fail(`Demo organisation ${demoOrganizationId} not found; run the ` +
      `provisioning migration first. Aborting.`);
  }
  if (demoOrg.isDemo !== true) {
    fail(`Organisation ${demoOrganizationId} is not marked isDemo:true; ` +
      `refusing to seed a non-demo organisation.`);
  }
  if (demoOrg.status !== 'active') {
    fail(`Demo organisation status is "${demoOrg.status}"; aborting.`);
  }

  // JV organisation identity (read-only sanity; never written).
  const jvOrg = await getDoc(db, `organizations/${JV_ORGANIZATION_ID}`);
  if (!jvOrg || jvOrg.name !== JV_ORGANIZATION_NAME ||
      jvOrg.code !== JV_ORGANIZATION_CODE || jvOrg.isDemo === true) {
    fail(`JV organisation ${JV_ORGANIZATION_ID} identity drift; aborting.`);
  }

  // Optional pre-existing site (created via Safety Plan publish flow).
  if (siteId) {
    const site = await getDoc(db,
      `organizations/${demoOrganizationId}/sites/${siteId}`);
    if (!site) {
      fail(`Site ${siteId} not found under the Demo organisation; sites ` +
        `are created by publishing an approved Safety Plan in the app. ` +
        `Aborting (this script never creates site documents).`);
    }
    if (site.organizationId !== demoOrganizationId ||
        site.projectId !== demoProjectId || site.status !== 'active') {
      fail(`Site ${siteId} is not an active site of project ` +
        `${demoProjectId} in the Demo organisation; aborting.`);
    }
    changes.push({action: 'verifySite',
      path: `organizations/${demoOrganizationId}/sites/${siteId}`,
      detail: 'existing site verified; no write'});
  }

  // Demo project: create, or verify exact expected state.
  const projectPath =
    `organizations/${demoOrganizationId}/projects/${demoProjectId}`;
  const project = await getDoc(db, projectPath);
  if (!project) {
    changes.push({action: 'createDemoProject', path: projectPath,
      detail: {organizationId: demoOrganizationId, name: projectName,
        code: projectCode, status: 'active', createdBy: approvedBy}});
  } else {
    const problems = [];
    if (project.organizationId !== demoOrganizationId) {
      problems.push(`organizationId=${project.organizationId}`);
    }
    if (project.name !== projectName) problems.push(`name=${project.name}`);
    if (project.code !== projectCode) problems.push(`code=${project.code}`);
    if (project.status !== 'active') problems.push(`status=${project.status}`);
    if (!ADMIN_UIDS.includes(project.createdBy)) {
      problems.push(`createdBy=${project.createdBy ?? 'absent'}`);
    }
    if (problems.length) {
      fail(`Demo project ${demoProjectId} already exists in an unexpected ` +
        `state (${problems.join(', ')}); aborting without writes.`);
    }
    changes.push({action: 'verifyDemoProject', path: projectPath,
      detail: 'already exists in expected state; no write'});
  }

  // Operational accounts: post-migration state + site assignment plan.
  for (const expected of OPERATIONAL_ACCOUNTS) {
    const {uid} = expected;
    const profile = await getDoc(db, `users/${uid}`);
    if (!profile) fail(`Operational account ${uid} profile missing; aborting.`);
    if (profile.accountStatus !== 'active' || profile.platformRole ||
        profile.demoAccount !== true) {
      fail(`Account ${uid} is not in migrated demo state ` +
        `(accountStatus=${profile.accountStatus}, ` +
        `platformRole=${profile.platformRole ?? 'absent'}, ` +
        `demoAccount=${profile.demoAccount ?? 'absent'}); run the ` +
        `provisioning migration first. Aborting.`);
    }
    const membershipPath =
      `users/${uid}/memberships/${demoOrganizationId}`;
    const membership = await getDoc(db, membershipPath);
    if (!membership) {
      fail(`Account ${uid} has no Demo membership; run the provisioning ` +
        `migration first. Aborting.`);
    }
    if (membership.role !== expected.role ||
        (membership.workerType ?? null) !== expected.workerType ||
        membership.status !== 'active') {
      fail(`Account ${uid} Demo membership drift (role=${membership.role}, ` +
        `workerType=${membership.workerType ?? null}, ` +
        `status=${membership.status}); aborting.`);
    }
    const jvMembership = await getDoc(db,
      `users/${uid}/memberships/${JV_ORGANIZATION_ID}`);
    if (jvMembership) {
      fail(`Account ${uid} still holds a JV membership; the provisioning ` +
        `migration is incomplete. Aborting.`);
    }
    const siteIds = membership.siteIds ?? [];
    if (!SITE_SCOPED_ROLES.has(expected.role)) {
      if (!Array.isArray(siteIds) || siteIds.length !== 0) {
        fail(`Account ${uid} (${expected.role}) unexpectedly carries ` +
          `siteIds ${JSON.stringify(siteIds)}; aborting.`);
      }
      continue;
    }
    const expectedSiteIds = siteId ? [siteId] : [];
    const matches = Array.isArray(siteIds) &&
      siteIds.length === expectedSiteIds.length &&
      siteIds.every((s, i) => s === expectedSiteIds[i]);
    if (!matches && siteIds.length > 0) {
      fail(`Account ${uid} Demo membership carries unexpected siteIds ` +
        `${JSON.stringify(siteIds)}; aborting.`);
    }
    if (!matches) {
      changes.push({action: 'assignSiteToMembership', path: membershipPath,
        detail: {siteIds: expectedSiteIds, role: expected.role}});
    } else {
      changes.push({action: 'verifyMembershipSites', path: membershipPath,
        detail: 'siteIds already as expected; no write'});
    }
  }

  return {changes};
}

async function verifySeedState(deps, options) {
  const {db} = deps;
  const project = await getDoc(db,
    `organizations/${options.demoOrganizationId}/projects/${options.demoProjectId}`);
  if (!project || project.status !== 'active') {
    fail('Verification failed: Demo project missing or inactive.');
  }
  for (const expected of OPERATIONAL_ACCOUNTS) {
    const membership = await getDoc(db,
      `users/${expected.uid}/memberships/${options.demoOrganizationId}`);
    if (!membership) {
      fail(`Verification failed: Demo membership missing for ${expected.uid}.`);
    }
    if (SITE_SCOPED_ROLES.has(expected.role)) {
      const want = options.siteId ? [options.siteId] : [];
      const got = membership.siteIds ?? [];
      if (got.length !== want.length || got.some((s, i) => s !== want[i])) {
        fail(`Verification failed: siteIds drift for ${expected.uid}.`);
      }
    } else if ((membership.siteIds ?? []).length !== 0) {
      fail(`Verification failed: ${expected.role} membership for ` +
        `${expected.uid} carries siteIds.`);
    }
  }
}

/**
 * Orchestration. Dry-run (default) validates and reports the plan; no
 * writes. Execution requires matching confirmations and a backup
 * confirmation (membership writes are the only mutations besides the
 * additive project creation).
 */
export async function runSeed(deps, options) {
  if (!options.projectId) fail('--firebase-project is required.');
  if (!options.demoOrganizationId) fail('--demo-organization-id is required.');
  if (!options.demoProjectId) fail('--demo-project-id is required.');
  if (!options.approvedBy) fail('--approved-by is required.');
  if (deps.serviceProjectId &&
      deps.serviceProjectId !== options.projectId) {
    fail(`Credential project ${deps.serviceProjectId} != ` +
      `--firebase-project ${options.projectId}; refusing.`);
  }
  if (process.env.FIRESTORE_EMULATOR_HOST && !options.allowEmulator) {
    fail('FIRESTORE_EMULATOR_HOST is set; refusing non-emulator execution.');
  }

  const plan = await buildSeedPlan(deps, options);
  if (!options.execute) {
    return {mode: 'dry-run', changes: plan.changes};
  }
  if (options.projectId !== EXPECTED_PROJECT_ID ||
      options.confirmProjectId !== EXPECTED_PROJECT_ID) {
    fail('Execution is restricted to --firebase-project ' +
      `${EXPECTED_PROJECT_ID} with matching confirmation; refusing.`);
  }
  if (options.confirmDemoOrganizationId !== options.demoOrganizationId) {
    fail('Confirmation Demo organisation ID does not match; refusing.');
  }
  if (!options.backupConfirmed) {
    fail('Pass --backup to confirm a verified backup exists before ' +
      'membership writes.');
  }

  const {db} = deps;
  const ts = deps.timestamp();
  const performed = [];
  for (const change of plan.changes) {
    if (change.action === 'createDemoProject') {
      await db.doc(change.path).set({
        organizationId: options.demoOrganizationId,
        name: change.detail.name, code: change.detail.code,
        status: 'active', createdBy: options.approvedBy,
        updatedBy: options.approvedBy, createdAt: ts, updatedAt: ts,
      });
      performed.push(change);
    } else if (change.action === 'assignSiteToMembership') {
      await db.doc(change.path).update({
        siteIds: change.detail.siteIds, updatedAt: ts});
      performed.push(change);
    }
  }
  await verifySeedState(deps, options);
  return {mode: 'execute', changes: plan.changes, performed};
}

export function parseArgs(argv) {
  const out = {execute: false, backupConfirmed: false, allowEmulator: false};
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    const next = () => argv[(i += 1)];
    switch (arg) {
      case '--firebase-project': out.projectId = next(); break;
      case '--demo-organization-id': out.demoOrganizationId = next(); break;
      case '--demo-project-id': out.demoProjectId = next(); break;
      case '--project-name': out.projectName = next(); break;
      case '--project-code': out.projectCode = next(); break;
      case '--site-id': out.siteId = next(); break;
      case '--approved-by': out.approvedBy = next(); break;
      case '--confirm-firebase-project': out.confirmProjectId = next(); break;
      case '--confirm-demo-organization-id':
        out.confirmDemoOrganizationId = next(); break;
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
  node tool/demo-seeding/seed-demo-data.mjs \\
    --firebase-project jva-safety \\
    --demo-organization-id <DEMO_ORG_ID> \\
    --demo-project-id <PROJECT_ID> \\
    --approved-by <ADMIN_UID> [--site-id <EXISTING_SITE_ID>]

Execution (after the provisioning migration; project + optional site
assignment only):
  ...same flags... --execute --backup \\
    --confirm-firebase-project jva-safety \\
    --confirm-demo-organization-id <DEMO_ORG_ID>

This script never creates a site document: sites come from publishing
an approved Safety Plan in the app (SITES_FROM_SAFETY_PLAN). Pass
--site-id only for a site that already exists under the Demo project.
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
      !options.demoProjectId || !options.approvedBy) {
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
    serviceProjectId,
    timestamp: () => admin.firestore.FieldValue.serverTimestamp(),
  };
  process.stdout.write(
    `Target project=${options.projectId} ` +
    `demoOrganization=${options.demoOrganizationId} ` +
    `demoProject=${options.demoProjectId} site=${options.siteId ?? '(none)'} ` +
    `mode=${options.execute ? 'EXECUTE (--backup required)' : 'dry-run'}\n`);
  const result = await runSeed(deps, options);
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
