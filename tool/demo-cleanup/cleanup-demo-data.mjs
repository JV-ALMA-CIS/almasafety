#!/usr/bin/env node
/**
 * JVA Safety demo-data cleanup (standalone, dry-run by default).
 *
 * Deletes ONLY records/files whose ownership by the explicitly allowlisted
 * demo project/site IDs is proven from stored relationships. It never
 * deletes Auth accounts, user profiles, memberships, audit logs, or
 * notification delivery history, and it refuses broad organisation-wide
 * deletion. Execution requires a verified backup first.
 *
 * Usage: see tool/demo-cleanup/README.md. This file exports its core
 * functions for tests; the CLI runs only when invoked directly.
 */
import {execFile} from 'node:child_process';
import {readFileSync, writeFileSync} from 'node:fs';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';

const execFileAsync = promisify(execFile);

export const DEFAULT_ARCHIVE_BUCKET = 'jva-safety-archive-585202248724';

/**
 * Path segments that must never appear in a deletion manifest.
 */
export const EXCLUDED_SEGMENTS = new Set([
  'users',
  'memberships',
  'audit_logs',
  'notification_events',
  'notification_deliveries',
  'ai_extraction_usage',
  'push_tokens',
]);

/**
 * Organisation-level flat collections linked by siteId/projectId fields,
 * each walked recursively once a proven root document is found. Collections
 * whose ids appear here were inventoried from functions/src and
 * FIREBASE_DATA_MODEL.md; add new collections here deliberately, never by
 * wildcard.
 */
export const FLAT_COLLECTIONS = [
  {name: 'work_schedules', fields: ['siteId']},
  {name: 'briefing_requirements', fields: ['siteId']},
  {name: 'safety_alerts', fields: ['siteId', 'projectId']},
  {name: 'stop_work_events', fields: ['siteId', 'projectId']},
  {name: 'incidents', fields: ['siteId', 'projectId']},
  {name: 'hazards', fields: ['siteId', 'projectId']},
  {name: 'inspections', fields: ['siteId', 'projectId']},
  {name: 'corrective_actions', fields: ['siteId', 'projectId']},
  {name: 'risk_assessments', fields: ['siteId', 'projectId']},
  {name: 'safety_meetings', fields: ['siteId', 'projectId']},
  {name: 'daily_safety_meetings', fields: ['siteId', 'projectId']},
  {name: 'safety_meeting_points', fields: ['siteId', 'projectId']},
  {name: 'man_hours', fields: ['siteId', 'projectId']},
  {name: 'man_hours_reports', fields: ['siteId', 'projectId']},
  {name: 'pre_start_checks', fields: ['siteId', 'projectId']},
  {name: 'primary_crews', fields: ['siteId', 'projectId']},
  {name: 'activities', fields: ['siteId', 'projectId']},
  {name: 'alternative_briefings', fields: ['siteId', 'projectId']},
  {name: 'learning_acknowledgements', fields: ['siteId', 'projectId']},
  {name: 'learning_content_issues', fields: ['siteId', 'projectId']},
  {name: 'induction_sessions', fields: ['projectId', 'siteId']},
  {name: 'induction_acknowledgements', fields: ['projectId', 'siteId']},
];

function assertSafePath(path, organizationId) {
  const segments = path.split('/');
  if (segments[0] !== 'organizations' || segments[1] !== organizationId) {
    throw new Error(`Refusing path outside demo organization: ${path}`);
  }
  for (const segment of segments) {
    if (EXCLUDED_SEGMENTS.has(segment)) {
      throw new Error(`Refusing excluded path segment "${segment}": ${path}`);
    }
  }
}

function collectionLabel(path) {
  const segments = path.split('/');
  if (segments[0] === 'organizations') return segments[2] ?? segments[0];
  return segments[0];
}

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

async function walkDoc(db, docPath, out, depth = 0) {
  if (depth > 10) throw new Error(`Refusing deep recursive walk at ${docPath}`);
  const ref = db.doc(docPath);
  const snap = await ref.get();
  if (!snap.exists) return;
  out.set(docPath, {path: docPath, data: snap.data() ?? {}});
  const collections = await ref.listCollections();
  for (const coll of collections) {
    if (EXCLUDED_SEGMENTS.has(coll.id)) continue;
    const result = await coll.get();
    for (const child of result.docs) {
      await walkDoc(db, child.ref.path, out, depth + 1);
    }
  }
}

async function queryField(db, collectionPath, field, value) {
  const result = await db.collection(collectionPath)
    .where(field, '==', value).get();
  return result.docs;
}

/**
 * Discover every record/file proven to belong to the allowlisted demo
 * project(s)/site(s). Returns {documents, storage, ambiguous, excluded}
 * where documents/storage are deletion candidates with reasons, ambiguous
 * records are reported but never proposed, and excluded names the
 * collections deliberately never touched.
 */
export async function discoverDemoData(deps, options) {
  const {db, storage} = deps;
  const {organizationId, projectIds, siteIds} = options;
  const orgPath = `organizations/${organizationId}`;

  const orgSnap = await db.doc(orgPath).get();
  if (!orgSnap.exists) {
    throw new Error(`Organization not found: ${organizationId}`);
  }

  const documents = new Map();
  const ambiguous = [];
  const add = (path, reason, data) => {
    assertSafePath(path, organizationId);
    if (!documents.has(path)) {
      documents.set(path, {
        path,
        collection: collectionLabel(path),
        reason,
        data: data ?? {},
      });
    }
  };
  const noteAmbiguous = (path, reason) => {
    ambiguous.push({path, reason});
  };

  // Projects: explicit allowlist only; each must belong to this org.
  for (const projectId of projectIds) {
    const path = `${orgPath}/projects/${projectId}`;
    const snap = await db.doc(path).get();
    if (!snap.exists) throw new Error(`Demo project not found: ${path}`);
    const data = snap.data() ?? {};
    if (data.organizationId && data.organizationId !== organizationId) {
      throw new Error(`Demo project belongs to another organization: ${path}`);
    }
    add(path, 'allowlisted demo project', data);
    const descendants = new Map();
    await walkDoc(db, path, descendants);
    for (const [p, entry] of descendants) {
      add(p, 'descendant of allowlisted demo project', entry.data);
    }
  }

  // Sites: explicit allowlist only; each must belong to an allowlisted project.
  for (const siteId of siteIds) {
    const path = `${orgPath}/sites/${siteId}`;
    const snap = await db.doc(path).get();
    if (!snap.exists) throw new Error(`Demo site not found: ${path}`);
    const data = snap.data() ?? {};
    if (!projectIds.includes(data.projectId)) {
      throw new Error(
        `Demo site ${siteId} does not belong to an allowlisted project ` +
        `(projectId=${data.projectId ?? 'absent'}); refusing.`);
    }
    const descendants = new Map();
    await walkDoc(db, path, descendants);
    for (const [p, entry] of descendants) {
      add(p, 'allowlisted demo site or its descendant', entry.data);
    }
  }

  const ownedIds = new Set([...projectIds, ...siteIds]);

  // Safety Plans linked by projectId/siteId, walked recursively (versions,
  // documents, extraction runs/proposals, items, Gantt runs, findings).
  const planIds = new Set();
  for (const link of [
    ...projectIds.map((v) => ['projectId', v]),
    ...siteIds.map((v) => ['siteId', v]),
  ]) {
    const docs = await queryField(db, `${orgPath}/safety_plans`, link[0], link[1]);
    for (const snap of docs) {
      const data = snap.data() ?? {};
      const mixed =
        (data.projectId && !projectIds.includes(data.projectId)) ||
        (data.siteId && !siteIds.includes(data.siteId));
      if (mixed) {
        noteAmbiguous(snap.ref.path, 'plan linked to mixed demo/real project or site');
        continue;
      }
      planIds.add(snap.id);
      ownedIds.add(snap.id);
      const descendants = new Map();
      await walkDoc(db, snap.ref.path, descendants);
      for (const [p, entry] of descendants) {
        add(p, 'demo safety plan or its descendant', entry.data);
        ownedIds.add(p.split('/').pop());
      }
    }
  }

  // Learning videos linked by site, walked recursively (versions).
  const videoIds = new Set();
  for (const siteId of siteIds) {
    const docs = await queryField(db, `${orgPath}/learning_videos`, 'siteId', siteId);
    for (const snap of docs) {
      videoIds.add(snap.id);
      ownedIds.add(snap.id);
      const descendants = new Map();
      await walkDoc(db, snap.ref.path, descendants);
      for (const [p, entry] of descendants) {
        add(p, 'demo learning video or its descendant', entry.data);
        ownedIds.add(p.split('/').pop());
      }
    }
  }

  // Upload sessions linked to an owned plan (staging objects follow below).
  const sessionIds = new Set();
  for (const planId of planIds) {
    const docs = await queryField(
      db, `${orgPath}/safety_plan_upload_sessions`, 'planId', planId);
    for (const snap of docs) {
      sessionIds.add(snap.id);
      add(snap.ref.path, 'upload session of a demo safety plan', snap.data() ?? {});
    }
  }

  // Flat organisation collections linked by siteId/projectId fields.
  for (const spec of FLAT_COLLECTIONS) {
    if (EXCLUDED_SEGMENTS.has(spec.name)) continue;
    const seen = new Set();
    for (const field of spec.fields) {
      const values = field === 'siteId' ? siteIds : projectIds;
      for (const value of values) {
        const docs = await queryField(db, `${orgPath}/${spec.name}`, field, value);
        for (const snap of docs) {
          if (seen.has(snap.ref.path)) continue;
          seen.add(snap.ref.path);
          const data = snap.data() ?? {};
          const mixed =
            (data.projectId && !projectIds.includes(data.projectId)) ||
            (data.siteId && !siteIds.includes(data.siteId));
          if (mixed) {
            noteAmbiguous(
              snap.ref.path,
              `${spec.name} record linked to mixed demo/real project or site`);
            continue;
          }
          ownedIds.add(snap.id);
          const descendants = new Map();
          await walkDoc(db, snap.ref.path, descendants);
          for (const [p, entry] of descendants) {
            add(p, `${spec.name} record proven demo-linked by ${field}`, entry.data);
          }
        }
      }
    }
  }

  // Inbox notifications proven linked to an owned entity. Delivery/event
  // history collections are excluded by policy and never scanned for deletion.
  const notices = await db.collection(`${orgPath}/notifications`).get();
  for (const snap of notices.docs) {
    const data = snap.data() ?? {};
    const related = typeof data.relatedEntityId === 'string'
      ? data.relatedEntityId : '';
    const route = typeof data.route === 'string' ? data.route : '';
    const routeSegments = route.split('/').filter(Boolean);
    const linked =
      ownedIds.has(related) || routeSegments.some((s) => ownedIds.has(s));
    if (linked) {
      add(snap.ref.path, 'notification proven linked to a demo record', data);
    }
  }

  // Storage: objects under proven-owned prefixes are candidates; every
  // other object under the organisation prefix is reported ambiguous.
  const ownedPrefixes = [
    ...[...planIds].map((id) => `${orgPath}/safety_plans/${id}/`),
    ...[...videoIds].map((id) => `${orgPath}/learning_videos/${id}/`),
    ...[...sessionIds].map((id) => `${orgPath}/safety_plan_upload_staging/${id}/`),
  ];
  const storageDocs = [];
  const bucket = storage.bucket(options.storageBucket);
  const [allFiles] = await bucket.getFiles({prefix: `${orgPath}/`});
  for (const file of allFiles) {
    const owned = ownedPrefixes.some((p) => file.name.startsWith(p));
    const entry = {
      name: file.name,
      sizeBytes: Number(file.metadata?.size ?? 0),
      updated: file.metadata?.updated ?? null,
      reason: owned ? 'object under a proven demo prefix' : null,
    };
    if (owned) {
      storageDocs.push(entry);
    } else {
      noteAmbiguous(file.name, 'storage object not under a proven demo prefix');
    }
  }

  const docList = [...documents.values()].map((d) => ({
    path: d.path,
    collection: d.collection,
    reason: d.reason,
    approxDataBytes: stableStringify(d.data).length,
  })).sort((a, b) => a.path.localeCompare(b.path));

  return {
    organizationId,
    projectIds,
    siteIds,
    documents: docList,
    storage: storageDocs.sort((a, b) => a.name.localeCompare(b.name)),
    ambiguous: ambiguous.sort((a, b) => a.path.localeCompare(b.path)),
    excluded: [...EXCLUDED_SEGMENTS].sort(),
  };
}

export function summarizeManifest(manifest) {
  const byCollection = {};
  for (const doc of manifest.documents) {
    byCollection[doc.collection] = (byCollection[doc.collection] ?? 0) + 1;
  }
  return {
    documents: manifest.documents.length,
    byCollection,
    storageObjects: manifest.storage.length,
    storageBytes: manifest.storage.reduce((n, f) => n + (f.sizeBytes || 0), 0),
    ambiguous: manifest.ambiguous.length,
  };
}

async function defaultRunCommand(cmd, args) {
  const {stdout, stderr} = await execFileAsync(cmd, args, {maxBuffer: 10 * 1024 * 1024});
  return {code: 0, stdout, stderr};
}

/**
 * Back up exactly the manifest scope before any deletion: a managed
 * Firestore export of the affected top-level collections plus a verified
 * bucket-to-bucket copy of every Storage object. Aborts (throws) on any
 * failure so callers delete nothing.
 */
export async function backupDemoData(deps, manifest, options) {
  const runCommand = deps.runCommand ?? defaultRunCommand;
  const archiveBucket = deps.storage.bucket(options.archiveBucket);
  const prefix = `demo-cleanup/${options.timestamp}`;
  const [existing] = await archiveBucket.getFiles({prefix: `${prefix}/`});
  if (existing.length > 0) {
    throw new Error(`Backup prefix already exists, refusing to overwrite: ${prefix}`);
  }
  const collectionIds = [...new Set(manifest.documents.map((d) => d.collection))]
    .filter((c) => !EXCLUDED_SEGMENTS.has(c)).sort();
  if (collectionIds.length) {
    await runCommand('gcloud', [
      'firestore', 'export', `gs://${options.archiveBucket}/${prefix}/firestore`,
      `--project=${options.projectId}`,
      `--collection-ids=${collectionIds.join(',')}`,
    ]);
    const [metadata] = await archiveBucket.getFiles({
      prefix: `${prefix}/firestore/firestore.overall_export_metadata`,
    });
    if (!metadata.length) {
      throw new Error('Firestore backup export metadata not found; aborting.');
    }
  }
  const sourceBucket = deps.storage.bucket(options.storageBucket);
  for (const obj of manifest.storage) {
    const src = sourceBucket.file(obj.name);
    const dest = archiveBucket.file(`${prefix}/storage/${obj.name}`);
    await src.copy(dest);
    const [meta] = await dest.getMetadata();
    if (Number(meta.size) !== Number(obj.sizeBytes)) {
      throw new Error(`Storage backup size mismatch for ${obj.name}; aborting.`);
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

/**
 * Delete manifest documents (deepest paths first, in batches) then Storage
 * objects. Failures are collected, not hidden; missing records are success
 * (idempotent reruns).
 */
export async function deleteDemoData(deps, manifest) {
  const failures = [];
  const sorted = [...manifest.documents].sort((a, b) =>
    b.path.split('/').length - a.path.split('/').length ||
    b.path.localeCompare(a.path));
  for (let i = 0; i < sorted.length; i += 400) {
    const batch = deps.db.batch();
    for (const doc of sorted.slice(i, i + 400)) batch.delete(deps.db.doc(doc.path));
    try {
      await batch.commit();
    } catch (err) {
      failures.push({path: `(batch at ${i})`, error: String(err?.message ?? err)});
    }
  }
  if (manifest.storage.length) {
    const bucket = deps.storage.bucket(manifest.storageBucketName ?? deps.storageBucketName);
    for (const obj of manifest.storage) {
      try {
        await bucket.file(obj.name).delete();
      } catch (err) {
        failures.push({path: obj.name, error: String(err?.message ?? err)});
      }
    }
  }
  return failures;
}

async function verifyCleanup(deps, manifest, before, options) {
  const failures = [];
  for (const doc of manifest.documents) {
    const snap = await deps.db.doc(doc.path).get();
    if (snap.exists) failures.push({path: doc.path, error: 'still exists'});
  }
  const bucket = deps.storage.bucket(options.storageBucket);
  for (const obj of manifest.storage) {
    const [exists] = await bucket.file(obj.name).exists();
    if (exists) failures.push({path: obj.name, error: 'storage object still exists'});
  }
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
        failures.push({path: `users/${uid}`, error: 'Profile document changed'});
      }
    }
  }
  return failures;
}

/**
 * Orchestration. Dry-run (default) discovers and reports only — no backup,
 * no deletion, no writes of any kind. Execution re-checks every guard,
 * backs up, deletes exactly the manifest scope, then verifies.
 */
export async function runCleanup(deps, options) {
  if (!options.projectId) throw new Error('--project-id is required.');
  if (!options.organizationId) throw new Error('--organization-id is required.');
  if (!options.projectIds?.length) throw new Error('At least one --project-id is required.');
  if (!options.siteIds?.length) throw new Error('At least one --site-id is required.');
  if (deps.serviceProjectId && deps.serviceProjectId !== options.projectId) {
    throw new Error(
      `Credential project ${deps.serviceProjectId} != --project-id ${options.projectId}; refusing.`);
  }
  if (process.env.FIRESTORE_EMULATOR_HOST && !options.allowEmulator) {
    throw new Error('FIRESTORE_EMULATOR_HOST is set; refusing non-emulator execution.');
  }

  const manifest = await discoverDemoData(deps, options);
  const summary = summarizeManifest(manifest);
  if (!options.execute) {
    return {mode: 'dry-run', manifest, summary};
  }

  if (options.confirmProjectId !== options.projectId ||
      options.confirmOrganizationId !== options.organizationId) {
    throw new Error('Confirmation project/organization IDs do not match; refusing.');
  }
  const confirmSites = new Set(options.confirmSiteIds ?? []);
  for (const siteId of options.siteIds) {
    if (!confirmSites.has(siteId)) {
      throw new Error(`Confirmation missing for demo site ${siteId}; refusing.`);
    }
  }
  if (!options.backupConfirmed) {
    throw new Error('Backup is mandatory: pass --backup to confirm backup-before-delete.');
  }

  const before = await snapshotAccounts(deps);
  if (options.expectedAuthCount != null &&
      before.authUids.length !== options.expectedAuthCount) {
    throw new Error(
      `Expected ${options.expectedAuthCount} Auth accounts, found ${before.authUids.length}; aborting.`);
  }
  const timestamp = options.timestamp ??
    new Date().toISOString().replace(/[:.]/g, '-');
  const backupUri = await backupDemoData(deps, manifest, {...options, timestamp});
  const failures = await deleteDemoData(deps, manifest);
  const verifyFailures = await verifyCleanup(deps, manifest, before, options);
  return {
    mode: 'execute',
    manifest,
    summary,
    backupUri,
    failures: [...failures, ...verifyFailures],
  };
}

export function parseArgs(argv) {
  const list = (value) => (value ? value.split(',').map((s) => s.trim()).filter(Boolean) : []);
  const out = {
    projectIds: [],
    siteIds: [],
    confirmSiteIds: [],
    execute: false,
    backupConfirmed: false,
    allowEmulator: false,
    archiveBucket: DEFAULT_ARCHIVE_BUCKET,
    expectedAuthCount: 7,
  };
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    const next = () => argv[(i += 1)];
    switch (arg) {
      case '--firebase-project': out.projectId = next(); break;
      case '--project-id': out.projectIds.push(next()); break;
      case '--organization-id': out.organizationId = next(); break;
      case '--site-id': out.siteIds.push(...list(next())); break;
      case '--confirm-firebase-project': out.confirmProjectId = next(); break;
      case '--confirm-organization-id': out.confirmOrganizationId = next(); break;
      case '--confirm-site-id': out.confirmSiteIds.push(...list(next())); break;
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
  node tool/demo-cleanup/cleanup-demo-data.mjs \\
    --firebase-project <firebase-project> --organization-id <org> \\
    --project-id <demo-project> [--project-id <more>] \\
    --site-id <demo-site> [--site-id <more>]

Execution (only after reviewing a dry-run manifest):
  ...same allowlist... --execute --backup \\
    --confirm-firebase-project <firebase-project> \\
    --confirm-organization-id <org> --confirm-site-id <demo-site> \\
    [--manifest-out manifest.json] [--expected-auth-count 7]

Options:
  --archive-bucket <bucket>   Backup bucket (default ${DEFAULT_ARCHIVE_BUCKET})
  --storage-bucket <bucket>   Source Storage bucket (default: project default)
  --manifest-out <path>       Write the deletion manifest JSON to a file
  --allow-emulator            Allow emulator env (for local tests only)
`;

async function loadAdmin() {
  try {
    return await import('firebase-admin');
  } catch {
    const here = dirname(fileURLToPath(import.meta.url));
    const fallback = join(here, '..', '..', 'functions', 'node_modules', 'firebase-admin', 'lib', 'index.js');
    return import(fallback);
  }
}

async function main(argv) {
  const options = parseArgs(argv);
  if (options.help) {
    process.stdout.write(HELP);
    return 0;
  }
  if (!options.projectId || !options.organizationId ||
      !options.projectIds.length || !options.siteIds.length) {
    process.stderr.write(`Missing required allowlist/project flags.\n${HELP}`);
    return 2;
  }
  const admin = (await loadAdmin()).default;
  let serviceProjectId = process.env.GOOGLE_CLOUD_PROJECT ?? null;
  const credsPath = process.env.GOOGLE_APPLICATION_CREDENTIALS;
  if (credsPath) {
    try {
      serviceProjectId = JSON.parse(readFileSync(credsPath, 'utf8')).project_id ?? serviceProjectId;
    } catch {
      // ADC may be user credentials; the explicit --project-id still applies.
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
  deps.storageBucketName = options.storageBucket;

  process.stdout.write(
    `Target project=${options.projectId} organization=${options.organizationId} ` +
    `projects=${options.projectIds.join(',')} sites=${options.siteIds.join(',')} ` +
    `mode=${options.execute ? 'EXECUTE (--backup required)' : 'dry-run'}\n`);
  const result = await runCleanup(deps, options);
  if (options.manifestOut) {
    writeFileSync(options.manifestOut, JSON.stringify(result.manifest, null, 2));
  }
  process.stdout.write(`${JSON.stringify(
    result.mode === 'dry-run'
      ? {mode: result.mode, summary: result.summary,
        ambiguous: result.manifest.ambiguous, excluded: result.manifest.excluded}
      : {mode: result.mode, summary: result.summary, backupUri: result.backupUri,
        failures: result.failures},
    null, 2)}\n`);
  if (result.failures?.length) {
    process.stderr.write(`FAILURES: ${result.failures.length} (see output; rerun is idempotent)\n`);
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
