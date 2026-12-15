import assert from 'node:assert/strict';
import {test} from 'node:test';

import {
  EXPECTED_ORGANIZATION_ID,
  EXPECTED_PROJECT_ID,
  runDeletePlanDocuments,
} from './delete-plan-documents.mjs';

const ORG = EXPECTED_ORGANIZATION_ID;
const PLAN = 'BvTQeDp6mhp2LOk4V6H3';
const PLAN_PATH = `organizations/${ORG}/safety_plans/${PLAN}`;
const VER_PATH = `${PLAN_PATH}/versions/ver1`;
const SRC = 'src-bucket';
const ARCHIVE = 'archive-bucket';

class FakeRef {
  constructor(db, path) {
    this.db = db;
    this.path = path;
    this.id = path.split('/').pop();
  }

  async get() {
    const data = this.db.store.get(this.path);
    return {
      exists: data !== undefined,
      id: this.id,
      ref: this,
      data: () => (data === undefined ? undefined : structuredClone(data)),
    };
  }

  collection(name) {
    return this.db.collection(`${this.path}/${name}`);
  }

  async listCollections() {
    const names = new Set();
    const prefix = `${this.path}/`;
    for (const path of this.db.store.keys()) {
      if (!path.startsWith(prefix)) continue;
      const rest = path.slice(prefix.length).split('/');
      if (rest.length >= 2) names.add(rest[0]);
    }
    return [...names].map((name) => ({
      id: name,
      get: async () => this.db.collection(`${this.path}/${name}`).get(),
    }));
  }
}

class FakeDb {
  constructor(store) {
    this.store = store;
  }

  doc(path) {
    return new FakeRef(this, path);
  }

  collection(path) {
    const db = this;
    return {
      get: async () => {
        const docs = [];
        for (const [p, data] of db.store) {
          if (p.split('/').slice(0, -1).join('/') !== path) continue;
          const ref = db.doc(p);
          docs.push({id: ref.id, ref, data: () => structuredClone(data)});
        }
        return {docs};
      },
    };
  }

  batch() {
    const deletes = [];
    const updates = [];
    const db = this;
    return {
      delete: (ref) => deletes.push(ref.path),
      update: (ref, data) => updates.push([ref.path, data]),
      commit: async () => {
        for (const p of deletes) db.store.delete(p);
        for (const [p, data] of updates) {
          db.store.set(p, {...db.store.get(p), ...data});
        }
      },
    };
  }
}

class FakeFile {
  constructor(bucket, name) {
    this.bucket = bucket;
    this.name = name;
  }

  get metadata() {
    return this.bucket.files.get(this.name)?.metadata ??
      {size: 0, md5Hash: null, updated: null};
  }

  async getMetadata() {
    return [this.metadata];
  }

  async exists() {
    return [this.bucket.files.has(this.name)];
  }

  async copy(dest) {
    const src = this.bucket.files.get(this.name);
    if (!src) throw new Error(`missing ${this.name}`);
    dest.bucket.files.set(dest.name, structuredClone(src));
  }

  async delete() {
    this.bucket.files.delete(this.name);
  }

  async save(content) {
    this.bucket.files.set(this.name, {
      metadata: {
        size: Buffer.byteLength(String(content)),
        md5Hash: null,
        updated: null,
      },
      content: String(content),
    });
  }
}

class FakeBucket {
  constructor(name, files = new Map()) {
    this.name = name;
    this.files = files;
  }

  file(name) {
    return new FakeFile(this, name);
  }

  async getFiles({prefix}) {
    const out = [];
    for (const [name, entry] of this.files) {
      if (name.startsWith(prefix)) {
        out.push({name, metadata: entry.metadata});
      }
    }
    return [out];
  }
}

class FakeStorage {
  constructor(buckets) {
    this.buckets = buckets;
  }

  bucket(name) {
    if (!this.buckets.has(name)) this.buckets.set(name, new FakeBucket(name));
    return this.buckets.get(name);
  }
}

function seedStore() {
  const s = new Map();
  s.set(`organizations/${ORG}`, {name: 'Demo', isDemo: true});
  s.set(PLAN_PATH, {title: 'SYNTHETIC plan'});
  s.set(`${PLAN_PATH}/documents/docA`, {title: 'SYNTHETIC Safety Plan',
    role: 'safetyPlan', latestRevisionId: 'revA'});
  s.set(`${PLAN_PATH}/documents/docA/revisions/revA`,
    {storagePath: `${PLAN_PATH}/documents/docA/revA/revA.pdf`});
  s.set(`${PLAN_PATH}/documents/docB`, {title: 'SYNTHETIC AHA',
    role: 'aha', latestRevisionId: 'revB'});
  s.set(`${PLAN_PATH}/documents/docB/revisions/revB`,
    {storagePath: `${PLAN_PATH}/documents/docB/revB/revB.pdf`});
  s.set(VER_PATH, {status: 'draft', documentRevisionIds: ['revA', 'revB']});
  s.set(`${VER_PATH}/ai_proposals/p1`, {kind: 'item', type: 'site'});
  s.set(`${VER_PATH}/ai_proposals/p2`, {kind: 'finding'});
  s.set(`${VER_PATH}/ai_extraction_runs/r1`, {status: 'completed'});
  return s;
}

function seedStorage() {
  const file = (size, md5Hash) =>
    ({metadata: {size, md5Hash, updated: '2026-12-14T00:00:00Z'}});
  return new Map([
    [`${PLAN_PATH}/documents/docA/revA/revA.pdf`, file(100, 'md5-a')],
    [`${PLAN_PATH}/documents/docB/revB/revB.pdf`, file(200, 'md5-b')],
    [`organizations/${ORG}/safety_plans/OTHER/documents/keep.pdf`,
      file(50, 'md5-k')],
  ]);
}

function makeDeps(store = seedStore(), files = seedStorage()) {
  return {
    db: new FakeDb(store),
    storage: new FakeStorage(new Map([
      [SRC, new FakeBucket(SRC, files)],
      [ARCHIVE, new FakeBucket(ARCHIVE)],
    ])),
    store,
    files,
  };
}

function baseOptions(overrides = {}) {
  return {
    projectId: EXPECTED_PROJECT_ID,
    organizationId: ORG,
    planIds: [PLAN],
    storageBucket: SRC,
    archiveBucket: ARCHIVE,
    execute: false,
    backupConfirmed: false,
    timestamp: 'test-ts',
    ...overrides,
  };
}

test('dry-run discovers documents, revisions, extraction data and storage; deletes nothing', async () => {
  const deps = makeDeps();
  const result = await runDeletePlanDocuments(deps, baseOptions());
  assert.equal(result.mode, 'dry-run');
  assert.deepEqual(result.summary.plans, [{
    planId: PLAN,
    documents: 2,
    revisions: 2,
    versions: [{versionId: 'ver1', proposals: 2, runs: 1, items: 0, issues: 0}],
  }]);
  assert.equal(result.summary.firestoreDocuments, 7);
  assert.equal(result.summary.storageObjects, 2);
  assert.equal(result.summary.storageBytes, 300);
  assert.equal(result.summary.versionsToClear, 1);
  assert.deepEqual(result.summary.blockers, []);
  assert.ok(deps.store.has(`${PLAN_PATH}/documents/docA`));
  assert.ok(deps.files.has(`${PLAN_PATH}/documents/docA/revA/revA.pdf`));
});

test('execution guards: backup mandatory, plan allowlisted', async () => {
  const deps = makeDeps();
  await assert.rejects(
    runDeletePlanDocuments(deps, baseOptions({
      execute: true,
      confirmProjectId: EXPECTED_PROJECT_ID,
      confirmOrganizationId: ORG,
    })),
    /--backup/);
  await assert.rejects(
    runDeletePlanDocuments(deps, baseOptions({planIds: ['not-allowed']})),
    /allowlist/);
  assert.ok(deps.store.has(`${PLAN_PATH}/documents/docA`));
});

test('execution refuses while a version holds transcribed items', async () => {
  const deps = makeDeps();
  deps.store.set(`${VER_PATH}/items/i1`, {type: 'site', status: 'active'});
  await assert.rejects(
    runDeletePlanDocuments(deps, baseOptions({
      execute: true,
      backupConfirmed: true,
      confirmProjectId: EXPECTED_PROJECT_ID,
      confirmOrganizationId: ORG,
    })),
    /transcribed items\/issues/);
  assert.ok(deps.store.has(`${PLAN_PATH}/documents/docA`));
});

test('execution backs up then deletes exactly the manifest scope', async () => {
  const deps = makeDeps();
  const result = await runDeletePlanDocuments(deps, baseOptions({
    execute: true,
    backupConfirmed: true,
    confirmProjectId: EXPECTED_PROJECT_ID,
    confirmOrganizationId: ORG,
  }));
  assert.equal(result.mode, 'execute');
  assert.deepEqual(result.failures, []);
  assert.equal(result.backupUri, `gs://${ARCHIVE}/plan-docs-cleanup/test-ts`);

  // Backup holds both storage copies and the manifest with doc data.
  const archive = deps.storage.bucket(ARCHIVE);
  assert.ok(archive.files.has(
    `plan-docs-cleanup/test-ts/storage/${PLAN_PATH}/documents/docA/revA/revA.pdf`));
  assert.ok(archive.files.has(
    `plan-docs-cleanup/test-ts/storage/${PLAN_PATH}/documents/docB/revB/revB.pdf`));
  const manifestSaved = JSON.parse(
    archive.files.get('plan-docs-cleanup/test-ts/manifest.json').content);
  assert.equal(manifestSaved.documents.length, 7);

  // Deleted: documents, revisions, proposals, runs, storage objects.
  for (const path of [
    `${PLAN_PATH}/documents/docA`,
    `${PLAN_PATH}/documents/docA/revisions/revA`,
    `${PLAN_PATH}/documents/docB`,
    `${PLAN_PATH}/documents/docB/revisions/revB`,
    `${VER_PATH}/ai_proposals/p1`,
    `${VER_PATH}/ai_proposals/p2`,
    `${VER_PATH}/ai_extraction_runs/r1`,
  ]) {
    assert.equal(deps.store.has(path), false, path);
  }
  assert.equal(deps.files.has(`${PLAN_PATH}/documents/docA/revA/revA.pdf`), false);
  assert.equal(deps.files.has(`${PLAN_PATH}/documents/docB/revB/revB.pdf`), false);

  // Preserved: plan/version shells, unrelated storage, org document.
  assert.ok(deps.store.has(PLAN_PATH));
  assert.ok(deps.store.has(VER_PATH));
  assert.deepEqual(deps.store.get(VER_PATH).documentRevisionIds, []);
  assert.ok(deps.files.has(
    `organizations/${ORG}/safety_plans/OTHER/documents/keep.pdf`));
  assert.ok(deps.store.has(`organizations/${ORG}`));
});
