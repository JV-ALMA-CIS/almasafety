#!/usr/bin/env node
/**
 * Delete the uploaded Safety Plan / AHA documents (and their AI
 * extraction results) from the allowlisted demo test plans, so
 * testing can start afresh. Dry-run by default; deletes nothing
 * without --execute --backup and matching confirmations.
 *
 * Scope per plan (full afresh):
 *  - documents and their revisions under the plan
 *  - Storage objects under the plan's documents prefix
 *  - ai_proposals and ai_extraction_runs under every version
 *  - versions' documentRevisionIds cleared to []
 *
 * Preserved by construction: plan and version documents themselves,
 * transcribed items and review issues (execution REFUSES while any
 * version holds items/issues > 0), audit_logs and all other data,
 * the organisation document, all Auth accounts and user profiles.
 *
 * Execution is pinned to project jva-safety, organisation demo, and
 * the allowlisted demo test plan IDs. A verified backup (Storage
 * copies plus the full deletion manifest, including document data)
 * is written to the archive bucket BEFORE anything is deleted; any
 * backup failure aborts. Deletion is manifest-exact, batched (<=400),
 * deepest paths first, and idempotent on rerun.
 */
import {readFileSync, writeFileSync} from 'node:fs';
import {dirname, join} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';

export const EXPECTED_PROJECT_ID = 'jva-safety';
export const EXPECTED_ORGANIZATION_ID = 'demo';
export const ALLOWED_PLAN_IDS = new Set([
  'BvTQeDp6mhp2LOk4V6H3',
  'Mv1y6Kx0TQOFYwOh2mMG',
  '0gsuHZPacI85SUd6BUAG',
  'kwv80w8ZX255bqWRVABG',
]);
export const DEFAULT_ARCHIVE_BUCKET = 'jva-safety-archive-585202248724';

const DELETE_COLLECTIONS = new Set(['ai_proposals', 'ai_extraction_runs']);
const COUNT_ONLY_COLLECTIONS = new Set(['items', 'issues']);

function fail(message) {
  throw new Error(message);
}

export async function discoverPlanData(deps, options) {
  const {db, storage} = deps;
  const {organizationId, planIds} = options;
  if (!Array.isArray(planIds) || planIds.length === 0) {
    fail('At least one --plan-id is required.');
  }
  const orgSnap = await db.doc(`organizations/${organizationId}`).get();
  if (!orgSnap.exists) fail(`Organization not found: ${organizationId}`);

  const documents = [];
  const storageDocs = [];
  const versionsToClear = [];
  const blockers = [];
  const plans = [];

  for (const planId of planIds) {
    const planPath = `organizations/${organizationId}/safety_plans/${planId}`;
    const planSnap = await db.doc(planPath).get();
    if (!planSnap.exists) fail(`Safety plan not found: ${planPath}`);
    const planInfo = {planId, documents: 0, revisions: 0, versions: []};

    const docsResult = await db.collection(`${planPath}/documents`).get();
    for (const docSnap of docsResult.docs) {
      const docPath = docSnap.ref.path;
      for (const coll of await docSnap.ref.listCollections()) {
        if (coll.id !== 'revisions') {
          fail(`Unknown subcollection ${coll.id} under ${docPath}; ` +
            `refusing to guess. Classify it before execution.`);
        }
      }
      documents.push({path: docPath, planId, reason: 'uploaded document',
        data: docSnap.data() ?? {}});
      planInfo.documents += 1;
      const revs = await db.collection(`${docPath}/revisions`).get();
      for (const revSnap of revs.docs) {
        documents.push({path: revSnap.ref.path, planId,
          reason: 'document revision', data: revSnap.data() ?? {}});
        planInfo.revisions += 1;
      }
    }

    const versionsResult = await db.collection(`${planPath}/versions`).get();
    for (const verSnap of versionsResult.docs) {
      const verPath = verSnap.ref.path;
      const verInfo = {versionId: verSnap.id, proposals: 0, runs: 0,
        items: 0, issues: 0};
      for (const coll of await verSnap.ref.listCollections()) {
        if (!DELETE_COLLECTIONS.has(coll.id) &&
            !COUNT_ONLY_COLLECTIONS.has(coll.id)) {
          fail(`Unknown subcollection ${coll.id} under ${verPath}; ` +
            `refusing to guess. Classify it before execution.`);
        }
      }
      for (const collId of DELETE_COLLECTIONS) {
        const result = await db.collection(`${verPath}/${collId}`).get();
        for (const itemSnap of result.docs) {
          documents.push({path: itemSnap.ref.path, planId,
            reason: collId === 'ai_proposals'
              ? 'AI extraction proposal' : 'AI extraction run',
            data: itemSnap.data() ?? {}});
        }
        if (collId === 'ai_proposals') verInfo.proposals = result.docs.length;
        if (collId === 'ai_extraction_runs') verInfo.runs = result.docs.length;
      }
      for (const collId of COUNT_ONLY_COLLECTIONS) {
        const result = await db.collection(`${verPath}/${collId}`).get();
        verInfo[collId] = result.docs.length;
      }
      if (verInfo.items > 0 || verInfo.issues > 0) {
        blockers.push({planId, versionId: verSnap.id,
          items: verInfo.items, issues: verInfo.issues});
      }
      const verData = verSnap.data() ?? {};
      if (Array.isArray(verData.documentRevisionIds) &&
          verData.documentRevisionIds.length > 0) {
        versionsToClear.push({path: verPath, planId});
      }
      planInfo.versions.push(verInfo);
    }
    plans.push(planInfo);

    const bucket = storage.bucket(options.storageBucket);
    const [files] = await bucket.getFiles({prefix: `${planPath}/documents/`});
    for (const file of files) {
      storageDocs.push({
        name: file.name,
        planId,
        sizeBytes: Number(file.metadata?.size ?? 0),
        md5Hash: file.metadata?.md5Hash ?? null,
        updated: file.metadata?.updated ?? null,
        reason: 'object under plan documents storage prefix',
      });
    }
  }

  documents.sort((a, b) => a.path.localeCompare(b.path));
  storageDocs.sort((a, b) => a.name.localeCompare(b.name));
  return {organizationId, plans, documents, storage: storageDocs,
    versionsToClear, blockers};
}

export function summarizeManifest(manifest) {
  const byReason = {};
  for (const doc of manifest.documents) {
    byReason[doc.reason] = (byReason[doc.reason] ?? 0) + 1;
  }
  return {
    plans: manifest.plans.map((p) => ({
      planId: p.planId,
      documents: p.documents,
      revisions: p.revisions,
      versions: p.versions,
    })),
    firestoreDocuments: manifest.documents.length,
    byReason,
    storageObjects: manifest.storage.length,
    storageBytes: manifest.storage.reduce((n, f) => n + (f.sizeBytes || 0), 0),
    versionsToClear: manifest.versionsToClear.length,
    blockers: manifest.blockers,
  };
}

export async function backupPlanData(deps, manifest, options) {
  const archiveBucket = deps.storage.bucket(options.archiveBucket);
  const prefix = `plan-docs-cleanup/${options.timestamp}`;
  const [existing] = await archiveBucket.getFiles({prefix: `${prefix}/`});
  if (existing.length > 0) {
    fail(`Backup prefix already exists, refusing to overwrite: ${prefix}`);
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
  const manifestJson = JSON.stringify({...manifest, storageBucketName: undefined}, null, 2);
  await archiveBucket.file(`${prefix}/manifest.json`).save(manifestJson);
  return `gs://${options.archiveBucket}/${prefix}`;
}

export async function deletePlanData(deps, manifest) {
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
  if (manifest.versionsToClear.length) {
    const batch = deps.db.batch();
    for (const ver of manifest.versionsToClear) {
      batch.update(deps.db.doc(ver.path), {documentRevisionIds: []});
    }
    try {
      await batch.commit();
    } catch (err) {
      failures.push({path: '(version clear batch)',
        error: String(err?.message ?? err)});
    }
  }
  const bucket = deps.storage.bucket(manifest.storageBucketName);
  for (const obj of manifest.storage) {
    try {
      await bucket.file(obj.name).delete();
    } catch (err) {
      const msg = String(err?.message ?? err);
      if (!/404|No such object|does not exist/i.test(msg)) {
        failures.push({path: obj.name, error: msg});
      }
    }
  }
  return failures;
}

async function verifyDeletion(deps, manifest, options) {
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
  for (const plan of manifest.plans) {
    const planPath = `organizations/${options.organizationId}` +
      `/safety_plans/${plan.planId}`;
    const planSnap = await deps.db.doc(planPath).get();
    if (!planSnap.exists) {
      failures.push({path: planPath, error: 'plan shell missing'});
    }
    for (const ver of plan.versions) {
      const verPath = `${planPath}/versions/${ver.versionId}`;
      const verSnap = await deps.db.doc(verPath).get();
      if (!verSnap.exists) {
        failures.push({path: verPath, error: 'version shell missing'});
        continue;
      }
      const ids = (verSnap.data() ?? {}).documentRevisionIds;
      if (Array.isArray(ids) && ids.length > 0) {
        failures.push({path: verPath,
          error: 'documentRevisionIds not cleared'});
      }
    }
  }
  return failures;
}

export async function runDeletePlanDocuments(deps, options) {
  if (!options.projectId) fail('--firebase-project is required.');
  if (!options.organizationId) fail('--organization-id is required.');
  if (!Array.isArray(options.planIds) || options.planIds.length === 0) {
    fail('At least one --plan-id is required.');
  }
  if (new Set(options.planIds).size !== options.planIds.length) {
    fail('Duplicate --plan-id values; refusing.');
  }
  for (const planId of options.planIds) {
    if (!ALLOWED_PLAN_IDS.has(planId)) {
      fail(`Plan ${planId} is not in the allowlist ` +
        `(${[...ALLOWED_PLAN_IDS].join(', ')}); refusing.`);
    }
  }
  if (deps.serviceProjectId &&
      deps.serviceProjectId !== options.projectId) {
    fail(`Credential project ${deps.serviceProjectId} != ` +
      `--firebase-project ${options.projectId}; refusing.`);
  }
  if (process.env.FIRESTORE_EMULATOR_HOST && !options.allowEmulator) {
    fail('FIRESTORE_EMULATOR_HOST is set; refusing non-emulator execution.');
  }

  const manifest = await discoverPlanData(deps, options);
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
  if (!options.backupConfirmed) {
    fail('Backup is mandatory: pass --backup to confirm backup-before-delete.');
  }
  if (manifest.blockers.length > 0) {
    fail(`Versions hold transcribed items/issues ` +
      `(${manifest.blockers.map((b) => `${b.planId}/${b.versionId}: ` +
      `items=${b.items} issues=${b.issues}`).join('; ')}); ` +
      `refusing to delete documents around adopted data.`);
  }

  const timestamp = options.timestamp ??
    new Date().toISOString().replace(/[:.]/g, '-');
  const backupUri = await backupPlanData(deps, manifest, {...options, timestamp});
  const failures = await deletePlanData(deps, manifest);
  const verifyFailures = await verifyDeletion(deps, manifest, options);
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
    planIds: [],
  };
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    const next = () => argv[(i += 1)];
    switch (arg) {
      case '--firebase-project': out.projectId = next(); break;
      case '--organization-id': out.organizationId = next(); break;
      case '--plan-id': out.planIds.push(next()); break;
      case '--confirm-firebase-project': out.confirmProjectId = next(); break;
      case '--confirm-organization-id': out.confirmOrganizationId = next(); break;
      case '--archive-bucket': out.archiveBucket = next(); break;
      case '--storage-bucket': out.storageBucket = next(); break;
      case '--manifest-out': out.manifestOut = next(); break;
      case '--timestamp': out.timestamp = next(); break;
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
  node tool/demo-cleanup/delete-plan-documents.mjs \\
    --firebase-project jva-safety \\
    --organization-id demo \\
    --plan-id BvTQeDp6mhp2LOk4V6H3 \\
    --plan-id Mv1y6Kx0TQOFYwOh2mMG \\
    --plan-id 0gsuHZPacI85SUd6BUAG \\
    --plan-id kwv80w8ZX255bqWRVABG \\
    [--manifest-out manifest.json]

Execution (only after reviewing a dry-run manifest):
  ...same flags... --execute --backup \\
    --confirm-firebase-project jva-safety \\
    --confirm-organization-id demo

Pinned to project ${EXPECTED_PROJECT_ID}, organisation
${EXPECTED_ORGANIZATION_ID}, and the allowlisted demo test plans
${[...ALLOWED_PLAN_IDS].join(' and ')}. Deletes each plan's uploaded
documents, revisions, Storage objects under its documents prefix,
AI extraction proposals/runs, and clears versions'
documentRevisionIds. Refuses while any version holds transcribed
items or review issues. Plan/version shells and audit logs remain.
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
  if (!options.projectId || !options.organizationId ||
      options.planIds.length === 0) {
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
    serviceProjectId,
  };
  options.storageBucket = options.storageBucket ??
    `${options.projectId}.firebasestorage.app`;

  process.stdout.write(
    `Target project=${options.projectId} organization=${options.organizationId} ` +
    `plans=${options.planIds.join(',')} ` +
    `mode=${options.execute ? 'EXECUTE (--backup required)' : 'dry-run'}\n`);
  const result = await runDeletePlanDocuments(deps, options);
  if (options.manifestOut) {
    writeFileSync(options.manifestOut,
      JSON.stringify(result.manifest, null, 2));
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
