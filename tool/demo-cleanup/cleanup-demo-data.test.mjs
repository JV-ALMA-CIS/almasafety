import assert from 'node:assert/strict';
import {test} from 'node:test';

import {
  discoverDemoData,
  parseArgs,
  runCleanup,
} from './cleanup-demo-data.mjs';

const ORG = 'org1';
const PROJ = 'proj-demo';
const SITE = 'site-demo';
const RPROJ = 'proj-real';
const RSITE = 'site-real';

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

  async delete() {
    this.db.store.delete(this.path);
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
    const docsOf = async () => {
      const docs = [];
      for (const [p, data] of db.store) {
        if (p.split('/').slice(0, -1).join('/') !== path) continue;
        const ref = db.doc(p);
        docs.push({id: ref.id, ref, data: () => structuredClone(data)});
      }
      return {docs};
    };
    return {
      where: (field, op, value) => ({
        get: async () => {
          const result = await docsOf();
          return {docs: result.docs.filter((d) => d.data()[field] === value)};
        },
      }),
      get: docsOf,
    };
  }

  batch() {
    const ops = [];
    return {
      delete: (ref) => ops.push(ref.path),
      commit: async () => {
        for (const p of ops) this.store.delete(p);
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
    return this.bucket.files.get(this.name)?.metadata ?? {size: 0};
  }

  async getMetadata() {
    return [this.metadata];
  }

  async exists() {
    return [this.bucket.files.has(this.name)];
  }

  async copy(dest) {
    if (this.bucket.failCopy) throw new Error('copy failed (fake)');
    const src = this.bucket.files.get(this.name);
    if (!src) throw new Error(`missing ${this.name}`);
    dest.bucket.files.set(dest.name, structuredClone(src));
    return [dest.metadata];
  }

  async delete() {
    this.bucket.deleted.push(this.name);
    this.bucket.files.delete(this.name);
  }
}

class FakeBucket {
  constructor(files = new Map()) {
    this.files = files;
    this.deleted = [];
    this.failCopy = false;
  }

  file(name) {
    return new FakeFile(this, name);
  }

  async getFiles({prefix} = {}) {
    const out = [];
    for (const name of this.files.keys()) {
      if (!prefix || name.startsWith(prefix)) out.push(this.file(name));
    }
    return [out];
  }
}

class FakeStorage {
  constructor(buckets) {
    this.buckets = buckets;
  }

  bucket(name) {
    if (!this.buckets.has(name)) this.buckets.set(name, new FakeBucket());
    return this.buckets.get(name);
  }
}

function seed() {
  const store = new Map([
    [`organizations/${ORG}`, {name: 'JV ALMA CIS'}],
    [`organizations/${ORG}/projects/${PROJ}`, {organizationId: ORG, name: 'Demo'}],
    [`organizations/${ORG}/projects/${RPROJ}`, {organizationId: ORG, name: 'Real'}],
    [`organizations/${ORG}/sites/${SITE}`, {projectId: PROJ, organizationId: ORG}],
    [`organizations/${ORG}/sites/${RSITE}`, {projectId: RPROJ, organizationId: ORG}],
    [`organizations/${ORG}/sites/${SITE}/daily_briefings/b1`, {status: 'published'}],
    [`organizations/${ORG}/safety_plans/plan1`, {projectId: PROJ, siteId: SITE}],
    [`organizations/${ORG}/safety_plans/plan1/versions/v1`, {status: 'published'}],
    [`organizations/${ORG}/safety_plans/plan1/versions/v1/items/i1`, {description: 'hazard'}],
    [`organizations/${ORG}/safety_plans/plan1/versions/v1/ai_proposals/p1`, {x: 1}],
    [`organizations/${ORG}/safety_plans/plan-real`, {projectId: RPROJ, siteId: RSITE}],
    [`organizations/${ORG}/work_schedules/w1`, {siteId: SITE}],
    [`organizations/${ORG}/work_schedules/w1/entries/e1`, {activityItemId: 'a1'}],
    [`organizations/${ORG}/work_schedules/w-real`, {siteId: RSITE}],
    [`organizations/${ORG}/briefing_requirements/r1`, {siteId: SITE}],
    [`organizations/${ORG}/safety_plan_upload_sessions/sess1`, {planId: 'plan1'}],
    [`organizations/${ORG}/safety_alerts/al1`, {siteId: SITE, projectId: PROJ}],
    [`organizations/${ORG}/safety_alerts/al-mixed`, {siteId: SITE, projectId: RPROJ}],
    [`organizations/${ORG}/induction_sessions/is1`, {projectId: PROJ}],
    [`organizations/${ORG}/notifications/n1`, {relatedEntityId: 'plan1', route: `/plans/plan1`}],
    [`organizations/${ORG}/notifications/n-real`, {relatedEntityId: 'plan-real'}],
    [`organizations/${ORG}/audit_logs/a1`, {siteId: SITE}],
    [`organizations/${ORG}/notification_deliveries/d1`, {siteId: SITE}],
    [`organizations/${ORG}/notification_events/ev1`, {siteId: SITE}],
    ['users/u1', {accountStatus: 'active', name: 'A'}],
    ['users/u2', {accountStatus: 'active', name: 'B'}],
  ]);
  const srcFiles = new Map([
    [`organizations/${ORG}/safety_plans/plan1/documents/doc1/1/file.pdf`,
      {metadata: {size: 100, updated: 't'}}],
    [`organizations/${ORG}/safety_plans/plan-real/documents/doc2/1/file.pdf`,
      {metadata: {size: 50, updated: 't'}}],
    [`organizations/${ORG}/safety_plan_upload_staging/sess1/0`,
      {metadata: {size: 10, updated: 't'}}],
    [`organizations/${ORG}/miscellaneous/orphan.pdf`,
      {metadata: {size: 5, updated: 't'}}],
  ]);
  const buckets = new Map([
    ['src-bucket', new FakeBucket(srcFiles)],
    ['archive-bucket', new FakeBucket()],
  ]);
  const commands = [];
  const deps = {
    db: new FakeDb(store),
    storage: new FakeStorage(buckets),
    storageBucketName: 'src-bucket',
    serviceProjectId: 'jva-safety',
    auth: {listUsers: async () => ({users: [{uid: 'u1'}, {uid: 'u2'}]})},
    runCommand: async (cmd, args) => {
      commands.push([cmd, ...args]);
      // Simulate the managed export landing its metadata object.
      buckets.get('archive-bucket').files.set(
        args.find((a) => a.includes('demo-cleanup/')).split('/').slice(1).join('/').replace(
          /^jva-safety-archive[^/]*\//, '') + '/firestore/firestore.overall_export_metadata',
        {metadata: {size: 1}});
      // The gs:// archive path in args contains the prefix; place metadata
      // under demo-cleanup/<ts>/firestore/... for the verifier to find.
      const joined = args.join(' ');
      const m = joined.match(/demo-cleanup\/([^/\s]+)/);
      if (m) {
        buckets.get('archive-bucket').files.set(
          `demo-cleanup/${m[1]}/firestore/firestore.overall_export_metadata`,
          {metadata: {size: 1}});
      }
      return {code: 0};
    },
  };
  return {store, buckets, commands, deps};
}

const baseOptions = {
  projectId: 'jva-safety',
  organizationId: ORG,
  projectIds: [PROJ],
  siteIds: [SITE],
  storageBucket: 'src-bucket',
  archiveBucket: 'archive-bucket',
  expectedAuthCount: 2,
};

test('discovery proposes only proven demo records and reports ambiguous ones', async () => {
  const {deps} = seed();
  const manifest = await discoverDemoData(deps, baseOptions);
  const paths = manifest.documents.map((d) => d.path);
  assert.ok(paths.includes(`organizations/${ORG}/projects/${PROJ}`));
  assert.ok(paths.includes(`organizations/${ORG}/sites/${SITE}`));
  assert.ok(paths.includes(`organizations/${ORG}/sites/${SITE}/daily_briefings/b1`));
  assert.ok(paths.includes(`organizations/${ORG}/safety_plans/plan1/versions/v1/items/i1`));
  assert.ok(paths.includes(`organizations/${ORG}/safety_plans/plan1/versions/v1/ai_proposals/p1`));
  assert.ok(paths.includes(`organizations/${ORG}/briefing_requirements/r1`));
  assert.ok(paths.includes(`organizations/${ORG}/induction_sessions/is1`));
  assert.ok(paths.includes(`organizations/${ORG}/notifications/n1`));
  // Real project/site data and excluded history are never proposed.
  assert.ok(!paths.some((p) => p.includes('plan-real') || p.includes(RSITE) || p.includes(RPROJ)));
  assert.ok(!paths.some((p) => p.includes('audit_logs') || p.includes('notification_deliveries') ||
    p.includes('notification_events') || p.includes('users/')));
  // Mixed-ownership alert is ambiguous, not proposed.
  assert.ok(manifest.ambiguous.some((a) => a.path.endsWith('al-mixed')));
  // Storage: owned plan + staging proposed; real plan and orphan ambiguous.
  assert.deepEqual(manifest.storage.map((s) => s.name).sort(), [
    `organizations/${ORG}/safety_plan_upload_staging/sess1/0`,
    `organizations/${ORG}/safety_plans/plan1/documents/doc1/1/file.pdf`,
  ]);
  assert.ok(manifest.ambiguous.some((a) => a.path.includes('orphan.pdf')));
  assert.ok(manifest.ambiguous.some((a) => a.path.includes('plan-real')));
  assert.ok(manifest.excluded.includes('audit_logs'));
});

test('dry-run deletes and backs up nothing', async () => {
  const {deps, store, buckets, commands} = seed();
  const result = await runCleanup(deps, {...baseOptions});
  assert.equal(result.mode, 'dry-run');
  assert.ok(result.summary.documents > 0);
  assert.equal(commands.length, 0);
  assert.ok(store.has(`organizations/${ORG}/safety_plans/plan1`));
  assert.equal(buckets.get('archive-bucket').files.size, 0);
});

test('execution guards refuse wrong confirmations before any mutation', async () => {
  const {deps, store} = seed();
  await assert.rejects(
    runCleanup(deps, {...baseOptions, execute: true, backupConfirmed: true,
      confirmProjectId: 'wrong', confirmOrganizationId: ORG,
      confirmSiteIds: [SITE]}),
    /Confirmation project\/organization/);
  await assert.rejects(
    runCleanup(deps, {...baseOptions, execute: true, backupConfirmed: false,
      confirmProjectId: 'jva-safety', confirmOrganizationId: ORG,
      confirmSiteIds: [SITE]}),
    /Backup is mandatory/);
  assert.ok(store.has(`organizations/${ORG}/safety_plans/plan1`));
});

test('a site outside the allowlisted projects is refused', async () => {
  const {deps} = seed();
  await assert.rejects(
    discoverDemoData(deps, {...baseOptions, siteIds: [RSITE]}),
    /does not belong to an allowlisted project/);
});

test('execution backs up first, deletes only the manifest, verifies, and is idempotent', async () => {
  const {deps, store, buckets} = seed();
  const opts = {...baseOptions, execute: true, backupConfirmed: true,
    confirmProjectId: 'jva-safety', confirmOrganizationId: ORG,
    confirmSiteIds: [SITE], timestamp: '2026-12-12-test'};
  const result = await runCleanup(deps, opts);
  assert.equal(result.mode, 'execute');
  assert.equal(result.failures.length, 0, JSON.stringify(result.failures));
  assert.match(result.backupUri, /demo-cleanup\/2026-12-12-test/);
  // Backup holds copied storage objects with the same sizes.
  assert.ok(buckets.get('archive-bucket').files.has(
    `demo-cleanup/2026-12-12-test/storage/organizations/${ORG}/safety_plans/plan1/documents/doc1/1/file.pdf`));
  // Demo records gone; real and excluded records intact.
  assert.ok(!store.has(`organizations/${ORG}/safety_plans/plan1`));
  assert.ok(!store.has(`organizations/${ORG}/sites/${SITE}`));
  assert.ok(store.has(`organizations/${ORG}/safety_plans/plan-real`));
  assert.ok(store.has(`organizations/${ORG}/audit_logs/a1`));
  assert.ok(store.has(`organizations/${ORG}/notification_deliveries/d1`));
  assert.ok(store.has('users/u1'));
  assert.ok(!buckets.get('src-bucket').files.has(
    `organizations/${ORG}/safety_plans/plan1/documents/doc1/1/file.pdf`));
  assert.ok(buckets.get('src-bucket').files.has(
    `organizations/${ORG}/safety_plans/plan-real/documents/doc2/1/file.pdf`));

  // Idempotent rerun: discovery now finds no demo project (it was deleted),
  // so a fresh run against the same allowlist reports the project missing
  // rather than deleting anything else.
  await assert.rejects(runCleanup(deps, {...opts, timestamp: '2026-12-12-test2'}),
    /Demo project not found/);
});

test('backup failure aborts before any deletion', async () => {
  const {deps, store} = seed();
  deps.storage.bucket('src-bucket').failCopy = true;
  await assert.rejects(
    runCleanup(deps, {...baseOptions, execute: true, backupConfirmed: true,
      confirmProjectId: 'jva-safety', confirmOrganizationId: ORG,
      confirmSiteIds: [SITE], timestamp: '2026-12-12-fail'}),
    /copy failed/);
  assert.ok(store.has(`organizations/${ORG}/safety_plans/plan1`));
});

test('parseArgs accumulates repeatable allowlist flags', () => {
  const opts = parseArgs(['--firebase-project', 'jva-safety', '--organization-id', ORG,
    '--project-id', PROJ, '--site-id', SITE, '--site-id', 'site2', '--execute']);
  assert.equal(opts.projectId, 'jva-safety');
  assert.deepEqual(opts.projectIds, [PROJ]);
  assert.deepEqual(opts.siteIds, [SITE, 'site2']);
  assert.equal(opts.execute, true);
});
