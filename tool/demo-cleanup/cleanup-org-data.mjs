#!/usr/bin/env node
/**
 * JVA Safety organisation-wide demo-data cleanup (standalone, dry-run
 * by default, NOT YET EXECUTED against any environment).
 *
 * Removes ALL demo operational data under one explicitly named,
 * non-demo organisation (JV ALMA CIS, prepared for the January 2027
 * rollout), while preserving by construction:
 *  - every Firebase Auth account and every `users/{uid}` profile
 *    (including memberships — handled only by the separate Demo
 *    provisioning migration),
 *  - the organisation document and its identity/configuration,
 *  - historical evidence: organisation `audit_logs`, top-level
 *    `audit_logs` (never enumerated here), `notification_events`,
 *    `notification_deliveries`, and `ai_extraction_usage`,
 *  - all existing archive backups and all Firebase configuration.
 *
 * This is a SEPARATE script from cleanup-demo-data.mjs (the
 * project/site-allowlist cleanup). Its scope is deliberately
 * organisation-wide, so its guards are correspondingly stricter:
 *  - The Firebase project is pinned to `jva-safety` for execution.
 *  - The target organisation must exist, must NOT be `isDemo: true`,
 *    and must carry the expected JV ALMA CIS identity.
 *  - Discovery enumerates EVERY subcollection under the organisation
 *    and walks every document recursively — no linkage fields are
 *    trusted, so unlinked Safety Plans, orphan upload sessions and
 *    unlinked notifications are all found. (Schema/classification
 *    inventory derived from functions/src collection paths.)
 *  - Each subcollection is classified as PRESERVED (evidence set
 *    above), OPERATIONAL (pinned known set from the codebase), or
 *    UNKNOWN. Unknown collections are reported in the manifest and
 *    FAIL EXECUTION CLOSED until a human classifies them; their
 *    documents are never deletion candidates.
 *  - Backup precedes deletion: a FULL Firestore export (whole
 *    database) plus verified copies of every candidate Storage
 *    object (size and MD5 compared). Any backup failure aborts.
 *    Export completion is verified by the presence of
 *    `firestore.overall_export_metadata` and export data files —
 *    a bare exit code is never trusted. (A trial restore import is
 *    intentionally not performed: it would create a new production
 *    resource. Restorability rests on the verified managed export,
 *    per the 2026-12-02 precedent.)
 *  - Deletion is manifest-exact, batched (<=400), deepest paths
 *    first, and idempotent: missing records count as already
 *    deleted, so a rerun after partial failure deletes only what
 *    remains. Post-delete verification re-checks every candidate,
 *    every preserved category count, the organisation document,
 *    and the full Auth/profile snapshot.
 *
 * Usage: see tool/demo-cleanup/README-ORG.md.
 */
import {execFile} from 'node:child_process';
import {readFileSync, writeFileSync} from 'node:fs';
import {dirname, join} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {promisify} from 'node:util';

const execFileAsync = promisify(execFile);

export const EXPECTED_PROJECT_ID = 'jva-safety';
export const EXPECTED_ORGANIZATION_ID = 'WuRNtRXLWKSFrYVwLt4l';
export const EXPECTED_ORGANIZATION_NAME = 'JV ALMA CIS';
export const EXPECTED_ORGANIZATION_CODE = 'JV-ALMA-CIS';
export const DEFAULT_ARCHIVE_BUCKET = 'jva-safety-archive-585202248724';
export const DEFAULT_AUTH_COUNT = 8;

/**
 * Organisation-level collections classified as historical evidence.
 * Never deletion candidates; counted before/after and asserted
 * unchanged by verification. (Top-level `audit_logs` and all
 * `users/*` paths are outside this script's org-scoped root.)
 */
export const PRESERVED_COLLECTIONS = new Set([
  'audit_logs',
  'notification_events',
  'notification_deliveries',
  'ai_extraction_usage',
]);

/**
 * Organisation-level OPERATIONAL collections pinned from the
 * codebase (functions/src collection paths, incl. untracked
 * induction/crew modules). Every one is demo operational data under
 * the confirmed-live JV ALMA CIS organisation and is enumerated
 * wholesale (recursive walk), regardless of project/site linkage.
 */
export const OPERATIONAL_COLLECTIONS = new Set([
  'projects',
  'sites',
  'safety_plans',
  'safety_plan_upload_sessions',
  'safety_plan_upload_staging',
  'learning_videos',
  'learning_video_upload_staging',
  'video_upload_sessions',
  'video_playback',
  'work_schedules',
  'briefing_requirements',
  'activities',
  'alternative_briefings',
  'learning_acknowledgements',
  'learning_concerns',
  'learning_content_issues',
  'daily_safety_meetings',
  'safety_meetings',
  'safety_meeting_points',
  'hazards',
  'corrective_actions',
  'incidents',
  'inspections',
  'inspection_templates',
  'risk_assessments',
  'safety_alerts',
  'stop_work_events',
  'alert_groups',
  'alert_history',
  'man_hours',
  'man_hours_reports',
  'pre_start_checks',
  'primary_crews',
  'notifications',
  'induction_sessions',
  'induction_acknowledgements',
]);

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

function assertSafePath(path, organizationId) {
  const segments = path.split('/');
  if (segments[0] !== 'organizations' || segments[1] !== organizationId ||
      segments.length < 3) {
    fail(`Refusing path outside organisation operational data: ${path}`);
  }
  if (PRESERVED_COLLECTIONS.has(segments[2])) {
    fail(`Refusing preserved collection path: ${path}`);
  }
}

async function walkDoc(db, docPath, out, depth = 0) {
  if (depth > 10) fail(`Refusing deep recursive walk at ${docPath}`);
  const ref = db.doc(docPath);
  const snap = await ref.get();
  if (!snap.exists) return;
  out.set(docPath, {path: docPath, data: snap.data() ?? {}});
  const collections = await ref.listCollections();
  for (const coll of collections) {
    if (PRESERVED_COLLECTIONS.has(coll.id)) continue;
    const result = await coll.get();
    for (const child of result.docs) {
      await walkDoc(db, child.ref.path, out, depth + 1);
    }
  }
}

/**
 * Discovers every record under the organisation: deletion candidates
 * (operational collections, recursive), preserved categories (counts
 * only), and unknown collections (counted for classification review,
 * NEVER candidates). Also enumerates Storage objects under the
 * organisation prefix. Read-only.
 */
export async function discoverOrgData(deps, options) {
  const {db, storage} = deps;
  const {organizationId} = options;
  const orgPath = `organizations/${organizationId}`;

  const orgSnap = await db.doc(orgPath).get();
  if (!orgSnap.exists) fail(`Organization not found: ${organizationId}`);
  const orgData = orgSnap.data() ?? {};
  if (orgData.isDemo === true) {
    fail(`Refusing to wipe organisation ${organizationId}: it is marked ` +
      `isDemo:true (a Demo organisation). This script targets only the ` +
      `non-demo production organisation.`);
  }
  if (orgData.name !== EXPECTED_ORGANIZATION_NAME ||
      orgData.code !== EXPECTED_ORGANIZATION_CODE) {
    fail(`Organisation identity drift (name="${orgData.name}", ` +
      `code="${orgData.code}"); expected ${EXPECTED_ORGANIZATION_NAME}/` +
      `${EXPECTED_ORGANIZATION_CODE}; refusing.`);
  }

  const documents = new Map();
  const preserved = [];
  const unknown = [];
  const add = (path, reason, collection) => {
    assertSafePath(path, organizationId);
    if (!documents.has(path)) {
      documents.set(path, {path, collection, reason});
    }
  };

  const orgRef = db.doc(orgPath);
  const subcollections = await orgRef.listCollections();
  const seenCollections = new Set();
  for (const coll of subcollections) {
    if (seenCollections.has(coll.id)) continue;
    seenCollections.add(coll.id);
    const result = await coll.get();
    if (PRESERVED_COLLECTIONS.has(coll.id)) {
      preserved.push({collection: coll.id, count: result.docs.length});
      continue;
    }
    if (!OPERATIONAL_COLLECTIONS.has(coll.id)) {
      // Count recursively (read-only) to aid human classification,
      // but never propose these documents for deletion.
      const counted = new Map();
      for (const doc of result.docs) {
        await walkDoc(db, doc.ref.path, counted);
      }
      unknown.push({collection: coll.id, count: counted.size,
        reason: 'collection not in preserved or pinned operational sets'});
      continue;
    }
    for (const doc of result.docs) {
      const descendants = new Map();
      await walkDoc(db, doc.ref.path, descendants);
      for (const [p, entry] of descendants) {
        add(p, `${coll.id} document or descendant (organisation-wide ` +
          `operational enumeration)`, coll.id);
        void entry;
      }
    }
  }

  // Storage: every object under the organisation prefix is a
  // candidate (backup-verified copy first). Objects elsewhere are
  // never enumerated.
  const bucket = storage.bucket(options.storageBucket);
  const [allFiles] = await bucket.getFiles({prefix: `${orgPath}/`});
  const storageDocs = allFiles.map((file) => ({
    name: file.name,
    sizeBytes: Number(file.metadata?.size ?? 0),
    md5Hash: file.metadata?.md5Hash ?? null,
    updated: file.metadata?.updated ?? null,
    reason: 'object under organisation storage prefix',
  })).sort((a, b) => a.name.localeCompare(b.name));

  const docList = [...documents.values()].sort((a, b) =>
    a.path.localeCompare(b.path));
  return {
    organizationId,
    organizationSnapshot: stableStringify(orgData),
    documents: docList,
    storage: storageDocs,
    preserved: preserved.sort((a, b) => a.collection.localeCompare(b.collection)),
    unknown: unknown.sort((a, b) => a.collection.localeCompare(b.collection)),
  };
}

function collectionLabel(path) {
  const segments = path.split('/');
  return segments[2] ?? segments[0];
}

export function summarizeManifest(manifest) {
  const byCollection = {};
  for (const doc of manifest.documents) {
    const label = doc.collection ?? collectionLabel(doc.path);
    byCollection[label] = (byCollection[label] ?? 0) + 1;
  }
  return {
    documents: manifest.documents.length,
    byCollection,
    storageObjects: manifest.storage.length,
    storageBytes: manifest.storage.reduce((n, f) => n + (f.sizeBytes || 0), 0),
    preserved: manifest.preserved,
    unknown: manifest.unknown,
  };
}

async function defaultRunCommand(cmd, args) {
  // Windows: gcloud resolves only to gcloud.cmd/.ps1 shims, which
  // Node >=20 refuses to spawn directly (ENOENT); route via cmd.exe.
  const argv = process.platform === 'win32'
    ? ['/c', cmd, ...args]
    : args;
  const file = process.platform === 'win32' ? 'cmd.exe' : cmd;
  const {stdout, stderr} = await execFileAsync(file, argv,
    {maxBuffer: 10 * 1024 * 1024});
  return {code: 0, stdout, stderr};
}

/**
 * Backup BEFORE deletion: (1) full managed Firestore export of the
 * whole database (no collection filter — the organisation's data
 * spans subcollections a collection-ids export would still cover,
 * but whole-database is the 2026-12-02 precedent and removes any
 * doubt), verified by export metadata + data files; (2) a copy of
 * every candidate Storage object, size- and MD5-verified. Refuses to
 * overwrite an existing backup prefix. Any failure throws and the
 * caller deletes nothing.
 */
export async function backupOrgData(deps, manifest, options) {
  const runCommand = deps.runCommand ?? defaultRunCommand;
  const archiveBucket = deps.storage.bucket(options.archiveBucket);
  const prefix = `org-cleanup/${options.timestamp}`;
  const [existing] = await archiveBucket.getFiles({prefix: `${prefix}/`});
  if (existing.length > 0) {
    fail(`Backup prefix already exists, refusing to overwrite: ${prefix}`);
  }

  await runCommand('gcloud', [
    'firestore', 'export', `gs://${options.archiveBucket}/${prefix}/firestore`,
    `--project=${options.projectId}`,
  ]);
  const [metadata] = await archiveBucket.getFiles({
    prefix: `${prefix}/firestore/firestore.overall_export_metadata`,
  });
  if (!metadata.length) {
    fail('Firestore backup export metadata not found; aborting.');
  }
  const [exportFiles] = await archiveBucket.getFiles({
    prefix: `${prefix}/firestore/`,
  });
  const dataFiles = exportFiles.filter(
    (f) => !f.name.endsWith('overall_export_metadata'));
  if (!dataFiles.length) {
    fail('Firestore backup export contains no data files; aborting.');
  }

  const sourceBucket = deps.storage.bucket(options.storageBucket);
  for (const obj of manifest.storage) {
    const src = sourceBucket.file(obj.name);
    const dest = archiveBucket.file(`${prefix}/storage/${obj.name}`);
    await src.copy(dest);
    const [meta] = await dest.getMetadata();
    if (Number(meta.size) !== Number(obj.sizeBytes)) {
      fail(`Storage backup size mismatch for ${obj.name}; aborting.`);
    }
    if (obj.md5Hash && meta.md5Hash && meta.md5Hash !== obj.md5Hash) {
      fail(`Storage backup MD5 mismatch for ${obj.name}; aborting.`);
    }
  }
  return `gs://${options.archiveBucket}/${prefix}`;
}

async function snapshotAccounts(deps) {
  const {auth, db} = deps;
  const listed = await auth.listUsers();
  const authUids = listed.users.map((u) => u.uid).sort();
  const profiles = {};
  const result = await db.collection('users').get();
  for (const snap of result.docs) {
    profiles[snap.id] = stableStringify(snap.data() ?? {});
  }
  return {authUids, profiles};
}

async function countPreserved(db, organizationId) {
  const orgRef = db.doc(`organizations/${organizationId}`);
  const out = {};
  for (const coll of await orgRef.listCollections()) {
    if (!PRESERVED_COLLECTIONS.has(coll.id)) continue;
    const result = await coll.get();
    out[coll.id] = result.docs.length;
  }
  return out;
}

/**
 * Deletes manifest documents (deepest first, batches of 400) then
 * Storage objects. Missing records are success (idempotent reruns);
 * other failures are collected and reported, never hidden.
 */
export async function deleteOrgData(deps, manifest) {
  const failures = [];
  const sorted = [...manifest.documents].sort((a, b) =>
    b.path.split('/').length - a.path.split('/').length ||
    b.path.localeCompare(a.path));
  for (let i = 0; i < sorted.length; i += 400) {
    const batch = deps.db.batch();
    for (const doc of sorted.slice(i, i + 400)) {
      batch.delete(deps.db.doc(doc.path));
    }
    try {
      await batch.commit();
    } catch (err) {
      failures.push({path: `(batch at ${i})`,
        error: String(err?.message ?? err)});
    }
  }
  if (manifest.storage.length) {
    const bucket = deps.storage.bucket(manifest.storageBucketName);
    for (const obj of manifest.storage) {
      try {
        await bucket.file(obj.name).delete();
      } catch (err) {
        failures.push({path: obj.name,
          error: String(err?.message ?? err)});
    }
    }
  }
  return failures;
}

async function verifyOrgCleanup(deps, manifest, before, options) {
  const failures = [];
  for (const doc of manifest.documents) {
    const snap = await deps.db.doc(doc.path).get();
    if (snap.exists) failures.push({path: doc.path, error: 'still exists'});
  }
  const bucket = deps.storage.bucket(options.storageBucket);
  for (const obj of manifest.storage) {
    const [exists] = await bucket.file(obj.name).exists();
    if (exists) {
      failures.push({path: obj.name, error: 'storage object still exists'});
    }
  }
  // Organisation document byte-identical.
  const orgSnap = await deps.db.doc(`organizations/${options.organizationId}`).get();
  if (!orgSnap.exists ||
      stableStringify(orgSnap.data() ?? {}) !== manifest.organizationSnapshot) {
    failures.push({path: `organizations/${options.organizationId}`,
      error: 'organisation document changed or missing'});
  }
  // Preserved evidence counts unchanged.
  const preservedAfter = await countPreserved(deps.db, options.organizationId);
  for (const entry of manifest.preserved) {
    if ((preservedAfter[entry.collection] ?? 0) !== entry.count) {
      failures.push({path: `preserved/${entry.collection}`,
        error: `count changed ${entry.count} -> ` +
          `${preservedAfter[entry.collection] ?? 0}`});
    }
  }
  // Auth + profiles unchanged.
  const after = await snapshotAccounts(deps);
  if (stableStringify(after.authUids) !== stableStringify(before.authUids)) {
    failures.push({path: 'auth accounts', error: 'Auth uid set changed'});
  }
  if (stableStringify(Object.keys(after.profiles).sort()) !==
      stableStringify(Object.keys(before.profiles).sort())) {
    failures.push({path: 'users', error: 'Profile uid set changed'});
  } else {
    for (const uid of Object.keys(before.profiles)) {
      if (after.profiles[uid] !== before.profiles[uid]) {
        failures.push({path: `users/${uid}`,
          error: 'Profile document changed'});
      }
    }
  }
  return failures;
}

/**
 * Orchestration. Dry-run (default) discovers and reports only — no
 * backup, no deletion, no writes of any kind. Execution re-checks
 * every guard (project pinned, org identity verified non-demo, no
 * unknown collections, backup confirmed + verified, confirmations
 * matching), backs up, deletes exactly the manifest scope, verifies.
 */
export async function runOrgCleanup(deps, options) {
  if (!options.projectId) fail('--firebase-project is required.');
  if (!options.organizationId) fail('--organization-id is required.');
  if (deps.serviceProjectId &&
      deps.serviceProjectId !== options.projectId) {
    fail(`Credential project ${deps.serviceProjectId} != ` +
      `--firebase-project ${options.projectId}; refusing.`);
  }
  if (process.env.FIRESTORE_EMULATOR_HOST && !options.allowEmulator) {
    fail('FIRESTORE_EMULATOR_HOST is set; refusing non-emulator execution.');
  }

  const manifest = await discoverOrgData(deps, options);
  manifest.storageBucketName = options.storageBucket;
  const summary = summarizeManifest(manifest);
  if (!options.execute) {
    return {mode: 'dry-run', manifest, summary};
  }

  if (options.projectId !== EXPECTED_PROJECT_ID ||
      options.confirmProjectId !== EXPECTED_PROJECT_ID) {
    fail('Execution is restricted to --firebase-project ' +
      `${EXPECTED_PROJECT_ID} with matching confirmation; refusing.`);
  }
  if (options.organizationId !== EXPECTED_ORGANIZATION_ID ||
      options.confirmOrganizationId !== EXPECTED_ORGANIZATION_ID) {
    fail(`Execution is restricted to organisation ` +
      `${EXPECTED_ORGANIZATION_ID} with matching confirmation; refusing.`);
  }
  if (manifest.unknown.length > 0) {
    fail(`Unknown/unclassified collections present ` +
      `(${manifest.unknown.map((u) => u.collection).join(', ')}); ` +
      `classify them explicitly before execution. Refusing.`);
  }
  if (!options.backupConfirmed) {
    fail('Backup is mandatory: pass --backup to confirm ' +
      'backup-before-delete.');
  }

  const before = await snapshotAccounts(deps);
  if (options.expectedAuthCount != null &&
      before.authUids.length !== options.expectedAuthCount) {
    fail(`Expected ${options.expectedAuthCount} Auth accounts, found ` +
      `${before.authUids.length}; aborting.`);
  }
  const preservedBefore = await countPreserved(deps.db, options.organizationId);
  for (const entry of manifest.preserved) {
    if ((preservedBefore[entry.collection] ?? 0) !== entry.count) {
      fail(`Preserved collection ${entry.collection} count drifted ` +
        `between discovery and execution; aborting.`);
    }
  }

  const timestamp = options.timestamp ??
    new Date().toISOString().replace(/[:.]/g, '-');
  const backupUri = await backupOrgData(deps, manifest, {...options, timestamp});
  const failures = await deleteOrgData(deps, manifest);
  const verifyFailures = await verifyOrgCleanup(deps, manifest, before, options);
  return {
    mode: 'execute',
    manifest,
    summary,
    backupUri,
    failures: [...failures, ...verifyFailures],
  };
}

export function parseArgs(argv) {
  const out = {
    execute: false,
    backupConfirmed: false,
    allowEmulator: false,
    archiveBucket: DEFAULT_ARCHIVE_BUCKET,
    expectedAuthCount: DEFAULT_AUTH_COUNT,
  };
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    const next = () => argv[(i += 1)];
    switch (arg) {
      case '--firebase-project': out.projectId = next(); break;
      case '--organization-id': out.organizationId = next(); break;
      case '--confirm-firebase-project': out.confirmProjectId = next(); break;
      case '--confirm-organization-id': out.confirmOrganizationId = next(); break;
      case '--archive-bucket': out.archiveBucket = next(); break;
      case '--storage-bucket': out.storageBucket = next(); break;
      case '--manifest-out': out.manifestOut = next(); break;
      case '--expected-auth-count': out.expectedAuthCount = Number(next()); break;
      case '--execute': out.execute = true; break;
      case '--backup': out.backupConfirmed = true; break;
      case '--allow-emulator': out.allowEmulator = true; break;
      case '--help': case '-h': out.help = true; break;
      default: throw new Error(`Unknown argument: ${arg}`);
    }
  }
  return out;
}

const HELP = `Usage (dry-run is the default and deletes nothing):
  node tool/demo-cleanup/cleanup-org-data.mjs \\
    --firebase-project jva-safety \\
    --organization-id ${EXPECTED_ORGANIZATION_ID} \\
    [--manifest-out manifest.json]

Execution (only after reviewing a dry-run manifest and confirming a
backup will be taken and verified first):
  ...same flags... --execute --backup \\
    --confirm-firebase-project jva-safety \\
    --confirm-organization-id ${EXPECTED_ORGANIZATION_ID} \\
    [--expected-auth-count 8]

Execution is pinned to project ${EXPECTED_PROJECT_ID} and organisation
${EXPECTED_ORGANIZATION_ID} (${EXPECTED_ORGANIZATION_NAME}). The script
refuses Demo (isDemo:true) organisations, preserves audit_logs /
notification_events / notification_deliveries / ai_extraction_usage,
all user profiles and memberships, and the organisation document, and
fails closed if any collection under the organisation is not in its
pinned preserved/operational classification sets.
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
  if (!options.projectId || !options.organizationId) {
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
    storage: admin.storage(),
    auth: admin.auth(),
    serviceProjectId,
  };
  options.storageBucket = options.storageBucket ??
    `${options.projectId}.firebasestorage.app`;

  process.stdout.write(
    `Target project=${options.projectId} organization=${options.organizationId} ` +
    `mode=${options.execute ? 'EXECUTE (--backup required)' : 'dry-run'}\n`);
  const result = await runOrgCleanup(deps, options);
  if (options.manifestOut) {
    writeFileSync(options.manifestOut, JSON.stringify(result.manifest, null, 2));
  }
  process.stdout.write(`${JSON.stringify(
    result.mode === 'dry-run'
      ? {mode: result.mode, summary: result.summary}
      : {mode: result.mode, summary: result.summary,
         backupUri: result.backupUri, failures: result.failures},
    null, 2)}\n`);
  if (result.failures?.length) {
    process.stderr.write(
      `FAILURES: ${result.failures.length} (rerun is idempotent)\n`);
    return 1;
  }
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
