import assert from 'node:assert/strict';
import {test} from 'node:test';

import {
  EXPECTED_ORGANIZATION_CODE,
  EXPECTED_ORGANIZATION_ID,
  EXPECTED_ORGANIZATION_NAME,
  discoverOrgData,
  parseArgs,
  runOrgCleanup,
} from './cleanup-org-data.mjs';

const ORG = EXPECTED_ORGANIZATION_ID;
const ORG_PATH = `organizations/${ORG}`;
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
    this.failBatch = false;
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
    const ops = [];
    const db = this;
    return {
      delete: (ref) => ops.push(ref.path),
      commit: async () => {
        if (db.failBatch) throw new Error('simulated batch failure');
        for (const p of ops) db.store.delete(p);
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
  const set = (path, data) => s.set(path, data);
  set(ORG_PATH, {name: EXPECTED_ORGANIZATION_NAME,
    code: EXPECTED_ORGANIZATION_CODE, status: 'active', managedBy: []});
  // Users + memberships (must be preserved untouched).
  set('users/user-1', {name: 'Fixture One', accountStatus: 'active'});
  set('users/user-1/memberships/' + ORG,
    {organizationId: ORG, role: 'foreman', status: 'active', siteIds: []});
  set('users/user-2', {name: 'Fixture Two', accountStatus: 'active',
    platformRole: 'admin'});
  // Operational tree.
  set(`${ORG_PATH}/projects/p1`, {name: 'Demo Project', organizationId: ORG});
  set(`${ORG_PATH}/sites/s1`, {name: 'Demo Site', projectId: 'p1'});
  set(`${ORG_PATH}/sites/s1/daily_briefings/db1`, {title: 'Briefing'});
  set(`${ORG_PATH}/safety_plans/plan-linked`,
    {projectId: 'p1', siteId: 's1'});
  set(`${ORG_PATH}/safety_plans/plan-unlinked`, {projectId: null, siteId: null});
  set(`${ORG_PATH}/safety_plans/plan-unlinked/versions/v1`, {status: 'draft'});
  set(`${ORG_PATH}/safety_plans/plan-unlinked/versions/v1/documents/d1`,
    {fileName: 'plan.pdf'});
  set(`${ORG_PATH}/safety_plans/plan-unlinked/versions/v1/items/i1`,
    {type: 'hazard', description: 'fall'});
  set(`${ORG_PATH}/safety_plans/plan-unlinked/versions/v1/ai_extraction_runs/r1`, {});
  set(`${ORG_PATH}/safety_plan_upload_sessions/sess1`, {planId: 'plan-unlinked'});
  set(`${ORG_PATH}/video_upload_sessions/vsess1`, {videoId: 'vid1'});
  set(`${ORG_PATH}/learning_videos/vid1`, {siteId: 's1', title: 'Clip'});
  set(`${ORG_PATH}/learning_videos/vid1/video_versions/vv1`, {status: 'published'});
  set(`${ORG_PATH}/work_schedules/ws1`, {siteId: 's1'});
  set(`${ORG_PATH}/work_schedules/ws1/entries/e1`, {});
  set(`${ORG_PATH}/work_schedules/ws1/history/h1`, {});
  set(`${ORG_PATH}/briefing_requirements/br1`, {siteId: 's1'});
  set(`${ORG_PATH}/hazards/hz1`, {siteId: 's1', projectId: 'p1'});
  set(`${ORG_PATH}/incidents/inc1`, {siteId: 's1', projectId: 'p1'});
  set(`${ORG_PATH}/daily_safety_meetings/meet1`, {siteId: 's1'});
  set(`${ORG_PATH}/daily_safety_meetings/meet1/evidence/ev1`, {});
  set(`${ORG_PATH}/notifications/n1`, {route: '/nowhere', title: 'Unlinked'});
  // Preserved evidence.
  set(`${ORG_PATH}/audit_logs/a1`, {action: 'x'});
  set(`${ORG_PATH}/audit_logs/a2`, {action: 'y'});
  set(`${ORG_PATH}/notification_events/e1`, {});
  set(`${ORG_PATH}/notification_deliveries/d1`, {});
  set(`${ORG_PATH}/ai_extraction_usage/u1`, {day: '2026-12-12', count: 3});
  return s;
}

function seedBuckets() {
  const file = (size) => ({metadata: {size, md5Hash: `md5-${size}`, updated: '2026-12-01T00:00:00Z'}});
  const src = new FakeBucket(SRC, new Map([
    [`${ORG_PATH}/safety_plans/plan-unlinked/documents/x/plan.pdf`, file(100)],
    [`${ORG_PATH}/corrective_actions/ca1/img.png`, file(200)],
    [`${ORG_PATH}/daily_safety_meetings/meet1/photo.jpg`, file(300)],
    [`${ORG_PATH}/safety_learning/123/course.pdf`, file(400)],
    [`${ORG_PATH}/learning_videos/vid1/vv1/en/a.mp4`, file(500)],
    [`organizations/other-org/keep.txt`, file(600)],
  ]));
  const archive = new FakeBucket(ARCHIVE);
  const buckets = new Map([[SRC, src], [ARCHIVE, archive]]);
  return {storage: new FakeStorage(buckets), src, archive};
}

/** Fake gcloud: an export writes metadata + a data file to the archive bucket. */
function fakeRunCommand(archive, {failExport = false, skipMetadata = false} = {}) {
  return async (cmd, args) => {
    assert.equal(cmd, 'gcloud');
    assert.equal(args[0], 'firestore');
    assert.equal(args[1], 'export');
    if (failExport) throw new Error('simulated export failure');
    const uri = args[2].replace('gs://', '');
    const slash = uri.indexOf('/');
    const bucketName = uri.slice(0, slash);
    const prefix = uri.slice(slash + 1);
    assert.equal(bucketName, ARCHIVE);
    if (!skipMetadata) {
      archive.files.set(`${prefix}/firestore.overall_export_metadata`,
        {metadata: {size: 10, md5Hash: 'm', updated: null}});
    }
    archive.files.set(`${prefix}/output-0`,
      {metadata: {size: 20, md5Hash: 'd', updated: null}});
    return {code: 0, stdout: '', stderr: ''};
  };
}

function depsFor(store, buckets, extra = {}) {
  const auth = {
    listUsers: async () => ({users: [{uid: 'user-1'}, {uid: 'user-2'}]}),
  };
  return {
    db: new FakeDb(store),
    storage: buckets.storage,
    auth,
    runCommand: fakeRunCommand(buckets.archive),
    ...extra,
  };
}

function baseOptions(overrides = {}) {
  return {
    projectId: 'jva-safety',
    organizationId: ORG,
    storageBucket: SRC,
    archiveBucket: ARCHIVE,
    expectedAuthCount: 2,
    ...overrides,
  };
}

function executeOptions(overrides = {}) {
  return baseOptions({
    execute: true,
    backupConfirmed: true,
    confirmProjectId: 'jva-safety',
    confirmOrganizationId: ORG,
    timestamp: 'ts-1',
    ...overrides,
  });
}

function storeSnapshot(store) {
  return JSON.stringify([...store.entries()].sort());
}

test('discovery enumerates all operational data incl. unlinked plans and descendants', async () => {
  const store = seedStore();
  const buckets = seedBuckets();
  const manifest = await discoverOrgData(depsFor(store, buckets), baseOptions());
  const paths = new Set(manifest.documents.map((d) => d.path));

  for (const p of [
    `${ORG_PATH}/projects/p1`,
    `${ORG_PATH}/sites/s1`,
    `${ORG_PATH}/sites/s1/daily_briefings/db1`,
    `${ORG_PATH}/safety_plans/plan-unlinked`,
    `${ORG_PATH}/safety_plans/plan-unlinked/versions/v1`,
    `${ORG_PATH}/safety_plans/plan-unlinked/versions/v1/documents/d1`,
    `${ORG_PATH}/safety_plans/plan-unlinked/versions/v1/items/i1`,
    `${ORG_PATH}/safety_plans/plan-unlinked/versions/v1/ai_extraction_runs/r1`,
    `${ORG_PATH}/safety_plans/plan-linked`,
    `${ORG_PATH}/safety_plan_upload_sessions/sess1`,
    `${ORG_PATH}/video_upload_sessions/vsess1`,
    `${ORG_PATH}/learning_videos/vid1/video_versions/vv1`,
    `${ORG_PATH}/work_schedules/ws1/entries/e1`,
    `${ORG_PATH}/work_schedules/ws1/history/h1`,
    `${ORG_PATH}/briefing_requirements/br1`,
    `${ORG_PATH}/hazards/hz1`,
    `${ORG_PATH}/incidents/inc1`,
    `${ORG_PATH}/daily_safety_meetings/meet1/evidence/ev1`,
    `${ORG_PATH}/notifications/n1`,
  ]) {
    assert.ok(paths.has(p), `candidate discovered: ${p}`);
  }
  // Preserved/org/users/memberships never candidates.
  for (const p of paths) {
    assert.ok(!p.includes('/audit_logs/'), p);
    assert.ok(!p.includes('/notification_events/'), p);
    assert.ok(!p.includes('/notification_deliveries/'), p);
    assert.ok(!p.includes('/ai_extraction_usage/'), p);
    assert.ok(!p.startsWith('users/'), p);
    assert.notEqual(p, ORG_PATH);
  }
  assert.deepEqual(manifest.preserved, [
    {collection: 'ai_extraction_usage', count: 1},
    {collection: 'audit_logs', count: 2},
    {collection: 'notification_deliveries', count: 1},
    {collection: 'notification_events', count: 1},
  ]);
  assert.deepEqual(manifest.unknown, []);
});

test('storage enumeration covers every object under the organisation prefix only', async () => {
  const store = seedStore();
  const buckets = seedBuckets();
  const manifest = await discoverOrgData(depsFor(store, buckets), baseOptions());
  const names = manifest.storage.map((o) => o.name);
  assert.equal(names.length, 5);
  assert.ok(names.some((n) => n.includes('/corrective_actions/')));
  assert.ok(names.some((n) => n.includes('/daily_safety_meetings/')));
  assert.ok(names.some((n) => n.includes('/safety_learning/')));
  assert.ok(!names.some((n) => n.includes('other-org')));
});

test('dry-run writes nothing to Firestore or Storage', async () => {
  const store = seedStore();
  const buckets = seedBuckets();
  const before = storeSnapshot(store);
  const srcBefore = JSON.stringify([...buckets.src.files.keys()].sort());
  const result = await runOrgCleanup(depsFor(store, buckets), baseOptions());
  assert.equal(result.mode, 'dry-run');
  assert.equal(storeSnapshot(store), before);
  assert.equal(JSON.stringify([...buckets.src.files.keys()].sort()), srcBefore);
  assert.equal(buckets.archive.files.size, 0);
});

test('unknown collections fail execution closed and are never candidates', async () => {
  const store = seedStore();
  store.set(`${ORG_PATH}/mystery_collection/m1`, {data: 1});
  store.set(`${ORG_PATH}/mystery_collection/m1/child/c1`, {data: 2});
  const buckets = seedBuckets();
  const deps = depsFor(store, buckets);

  const dry = await runOrgCleanup(deps, baseOptions());
  assert.deepEqual(dry.summary.unknown.map((u) => u.collection), ['mystery_collection']);
  assert.ok(dry.summary.unknown[0].count >= 2);
  assert.ok(!dry.manifest.documents.some((d) => d.path.includes('mystery')));

  const before = storeSnapshot(store);
  await assert.rejects(
    runOrgCleanup(deps, executeOptions()), /Unknown\/unclassified/);
  assert.equal(storeSnapshot(store), before);
});

test('refuses a Demo (isDemo:true) organisation and identity drift', async () => {
  const store = seedStore();
  store.set(ORG_PATH, {...store.get(ORG_PATH), isDemo: true});
  const buckets = seedBuckets();
  await assert.rejects(
    discoverOrgData(depsFor(store, buckets), baseOptions()), /isDemo:true/);

  const store2 = seedStore();
  store2.set(ORG_PATH, {...store2.get(ORG_PATH), name: 'Something Else'});
  await assert.rejects(
    discoverOrgData(depsFor(store2, buckets), baseOptions()), /identity drift/);
});

test('execute backs up (export verified + storage copies) then deletes exactly the manifest', async () => {
  const store = seedStore();
  const buckets = seedBuckets();
  const orgBefore = structuredClone(store.get(ORG_PATH));
  const usersBefore = new Map(
    [...store.entries()].filter(([p]) => p.startsWith('users/')));

  const result = await runOrgCleanup(depsFor(store, buckets), executeOptions());
  assert.equal(result.mode, 'execute');
  assert.equal(result.backupUri, `gs://${ARCHIVE}/org-cleanup/ts-1`);
  assert.deepEqual(result.failures, []);

  // Backup contents: export metadata + data file + storage copies.
  const archived = [...buckets.archive.files.keys()];
  assert.ok(archived.some((n) => n.endsWith('firestore.overall_export_metadata')));
  assert.ok(archived.some((n) => n.includes('/storage/') && n.endsWith('plan.pdf')));
  assert.equal(archived.filter((n) => n.includes('/storage/')).length, 5);

  // Operational docs and storage gone.
  for (const p of store.keys()) {
    assert.ok(!p.startsWith(`${ORG_PATH}/projects/`), p);
    assert.ok(!p.startsWith(`${ORG_PATH}/safety_plans/`), p);
    assert.ok(!p.startsWith(`${ORG_PATH}/notifications/`), p);
  }
  assert.equal(buckets.src.files.size, 1); // only other-org/keep.txt remains
  assert.ok(buckets.src.files.has('organizations/other-org/keep.txt'));

  // Preserved: org doc, evidence collections, users + memberships.
  assert.deepEqual(store.get(ORG_PATH), orgBefore);
  assert.equal(store.get(`${ORG_PATH}/audit_logs/a1`)?.action, 'x');
  assert.ok(store.has(`${ORG_PATH}/notification_events/e1`));
  assert.ok(store.has(`${ORG_PATH}/notification_deliveries/d1`));
  assert.ok(store.has(`${ORG_PATH}/ai_extraction_usage/u1`));
  for (const [p, data] of usersBefore) assert.deepEqual(store.get(p), data);
});

test('backup failure (export throws, or metadata missing) aborts before any deletion', async () => {
  for (const fakeOpts of [{failExport: true}, {skipMetadata: true}]) {
    const store = seedStore();
    const buckets = seedBuckets();
    const deps = depsFor(store, buckets,
      {runCommand: fakeRunCommand(buckets.archive, fakeOpts)});
    const before = storeSnapshot(store);
    await assert.rejects(runOrgCleanup(deps, executeOptions()), /aborting|failure/);
    assert.equal(storeSnapshot(store), before);
    assert.equal(buckets.src.files.size, 6);
  }
});

test('partial batch failure is reported and a rerun resumes idempotently', async () => {
  const store = seedStore();
  const buckets = seedBuckets();
  const deps = depsFor(store, buckets);
  deps.db.failBatch = true;

  const first = await runOrgCleanup(deps, executeOptions({timestamp: 'ts-1'}));
  assert.ok(first.failures.length > 0);
  assert.ok(store.has(`${ORG_PATH}/projects/p1`)); // nothing deleted in failed batch

  deps.db.failBatch = false;
  const second = await runOrgCleanup(deps, executeOptions({timestamp: 'ts-2'}));
  assert.deepEqual(second.failures, []);
  assert.ok(!store.has(`${ORG_PATH}/projects/p1`));
  assert.ok(store.has(`${ORG_PATH}/audit_logs/a1`));
});

test('execute requires pinned project/org confirmations and backup flag', async () => {
  const store = seedStore();
  const buckets = seedBuckets();
  const deps = depsFor(store, buckets);
  const before = storeSnapshot(store);

  await assert.rejects(
    runOrgCleanup(deps, baseOptions({execute: true})),
    /restricted to --firebase-project/);
  await assert.rejects(
    runOrgCleanup(deps, executeOptions({backupConfirmed: false})),
    /Backup is mandatory/);
  await assert.rejects(
    runOrgCleanup(deps, executeOptions({confirmOrganizationId: 'other'})),
    /restricted to organisation/);
  await assert.rejects(
    runOrgCleanup(deps, executeOptions({projectId: 'other-project',
      confirmProjectId: 'other-project'})),
    /restricted to --firebase-project/);
  assert.equal(storeSnapshot(store), before);
});

test('execute refuses when the Auth account count drifts', async () => {
  const store = seedStore();
  const buckets = seedBuckets();
  const deps = depsFor(store, buckets);
  deps.auth = {listUsers: async () => ({users: [{uid: 'user-1'}]})};
  const before = storeSnapshot(store);
  await assert.rejects(
    runOrgCleanup(deps, executeOptions()), /Expected 2 Auth accounts, found 1/);
  assert.equal(storeSnapshot(store), before);
});

test('parseArgs maps all flags', () => {
  const opts = parseArgs([
    '--firebase-project', 'jva-safety',
    '--organization-id', ORG,
    '--execute', '--backup',
    '--confirm-firebase-project', 'jva-safety',
    '--confirm-organization-id', ORG,
    '--manifest-out', 'm.json',
    '--expected-auth-count', '8',
  ]);
  assert.equal(opts.projectId, 'jva-safety');
  assert.equal(opts.organizationId, ORG);
  assert.equal(opts.execute, true);
  assert.equal(opts.backupConfirmed, true);
  assert.equal(opts.manifestOut, 'm.json');
  assert.equal(opts.expectedAuthCount, 8);
});
