import assert from 'node:assert/strict';
import {test} from 'node:test';

import {
  ADMIN_UIDS,
  DEMO_ORGANIZATION_CODE,
  DEMO_ORGANIZATION_NAME,
  JV_ORGANIZATION_ID,
  OPERATIONAL_ACCOUNTS,
  SYNTHETIC_TEST_ADMIN_UID,
  parseArgs,
  runProvision,
} from './provision-demo-org.mjs';

const DEMO_ORG = 'demo-org-test';
const TS = '2026-12-12T00:00:00.000Z';
const APPROVER = ADMIN_UIDS[1];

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

  async set(data) {
    this.db.store.set(this.path, structuredClone(data));
  }

  async update(fields) {
    const current = this.db.store.get(this.path);
    if (current === undefined) throw new Error(`update missing ${this.path}`);
    this.db.store.set(this.path, {...current, ...structuredClone(fields)});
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
}

class FakeAuth {
  constructor(users) {
    this.users = users;
  }

  async listUsers() {
    return {users: structuredClone(this.users)};
  }
}

/** Seeds the exact 2026-12-12 live-inventory state (subset relevant here). */
function seedStore() {
  const store = new Map();
  store.set(`organizations/${JV_ORGANIZATION_ID}`, {
    name: 'JV ALMA CIS', code: 'JV-ALMA-CIS', status: 'active',
    managedBy: [], createdBy: ADMIN_UIDS[1],
    createdAt: TS, updatedAt: TS,
  });
  for (const acct of OPERATIONAL_ACCOUNTS) {
    store.set(`users/${acct.uid}`, {
      name: 'Fixture', email: acct.email, phone: '0',
      accountStatus: 'active', approvedBy: APPROVER,
      createdAt: TS, updatedAt: TS,
    });
    store.set(`users/${acct.uid}/memberships/${JV_ORGANIZATION_ID}`, {
      organizationId: JV_ORGANIZATION_ID, role: acct.role,
      workerType: acct.workerType, trade: null,
      siteIds: acct.role === 'foreman' || acct.role === 'worker'
        ? ['stale-site-id'] : [],
      supervisorUid: null, status: 'active',
      approvedAt: TS, approvedBy: APPROVER, createdAt: TS, updatedAt: TS,
    });
  }
  for (const uid of ADMIN_UIDS) {
    store.set(`users/${uid}`, {
      name: 'Admin', email: `${uid}@example.invalid`,
      accountStatus: 'active', platformRole: 'admin',
      approvedBy: 'operator:service-account', createdAt: TS, updatedAt: TS,
    });
  }
  store.set(`users/${SYNTHETIC_TEST_ADMIN_UID}`, {
    name: 'SYNTHETIC Gemini Test Admin',
    email: 'synthetic.gemini.test@example.com',
    accountStatus: 'suspended', platformRole: 'admin',
    approvedBy: 'owner-approved-synthetic-test-2026-12-02',
    createdAt: TS, updatedAt: TS,
  });
  return store;
}

function seedAuth() {
  return new FakeAuth([
    ...OPERATIONAL_ACCOUNTS.map((a) => ({uid: a.uid, email: a.email, disabled: false})),
    ...ADMIN_UIDS.map((uid) => ({uid, email: `${uid}@example.invalid`, disabled: false})),
    {uid: SYNTHETIC_TEST_ADMIN_UID, email: 'synthetic.gemini.test@example.com', disabled: true},
  ]);
}

function baseOptions(overrides = {}) {
  return {
    projectId: 'jva-safety',
    demoOrganizationId: DEMO_ORG,
    approvedBy: APPROVER,
    ...overrides,
  };
}

function executeOptions(overrides = {}) {
  return baseOptions({
    execute: true,
    backupConfirmed: true,
    confirmProjectId: 'jva-safety',
    confirmDemoOrganizationId: DEMO_ORG,
    confirmJvOrganizationId: JV_ORGANIZATION_ID,
    ...overrides,
  });
}

function depsFor(store) {
  return {db: new FakeDb(store), auth: seedAuth(), timestamp: () => TS};
}

function storeSnapshot(store) {
  return JSON.stringify([...store.entries()].sort());
}

test('dry-run plans the exact migration and writes nothing', async () => {
  const store = seedStore();
  const before = storeSnapshot(store);
  const result = await runProvision(depsFor(store), baseOptions());
  assert.equal(result.mode, 'dry-run');
  assert.equal(storeSnapshot(store), before);

  const actions = result.changes.map((c) => c.action);
  assert.equal(actions.filter((a) => a === 'createDemoOrganization').length, 1);
  assert.equal(actions.filter((a) => a === 'markDemoAccount').length, 5);
  assert.equal(actions.filter((a) => a === 'createDemoMembership').length, 5);
  assert.equal(actions.filter((a) => a === 'deleteJvMembership').length, 0);
  const orgChange = result.changes.find((c) => c.action === 'createDemoOrganization');
  assert.equal(orgChange.path, `organizations/${DEMO_ORG}`);
  assert.equal(orgChange.detail.isDemo, true);
});

test('execute creates Demo org, migrates accounts, then removes JV memberships', async () => {
  const store = seedStore();
  const jvOrgBefore = structuredClone(store.get(`organizations/${JV_ORGANIZATION_ID}`));
  const untouchableBefore = new Map(
    [...ADMIN_UIDS, SYNTHETIC_TEST_ADMIN_UID].map(
      (uid) => [uid, structuredClone(store.get(`users/${uid}`))]));

  const result = await runProvision(depsFor(store), executeOptions());
  assert.equal(result.mode, 'execute');
  assert.equal(result.performed.filter((c) => c.action === 'deleteJvMembership').length, 5);

  const demoOrg = store.get(`organizations/${DEMO_ORG}`);
  assert.equal(demoOrg.name, DEMO_ORGANIZATION_NAME);
  assert.equal(demoOrg.code, DEMO_ORGANIZATION_CODE);
  assert.equal(demoOrg.isDemo, true);
  assert.equal(demoOrg.status, 'active');
  assert.deepEqual(demoOrg.managedBy, []);
  assert.equal(demoOrg.createdBy, APPROVER);

  for (const acct of OPERATIONAL_ACCOUNTS) {
    const profile = store.get(`users/${acct.uid}`);
    assert.equal(profile.demoAccount, true, `${acct.uid} demoAccount`);
    assert.equal(profile.platformRole, undefined);
    assert.equal(profile.accountStatus, 'active');
    assert.equal(profile.email, acct.email);

    const demo = store.get(`users/${acct.uid}/memberships/${DEMO_ORG}`);
    assert.ok(demo, `${acct.uid} demo membership exists`);
    assert.equal(demo.organizationId, DEMO_ORG);
    assert.equal(demo.role, acct.role);
    assert.equal(demo.workerType, acct.workerType);
    assert.equal(demo.trade, null);
    assert.deepEqual(demo.siteIds, []);
    assert.equal(demo.supervisorUid, null);
    assert.equal(demo.status, 'active');
    assert.equal(demo.approvedBy, APPROVER);

    assert.equal(
      store.has(`users/${acct.uid}/memberships/${JV_ORGANIZATION_ID}`), false,
      `${acct.uid} JV membership removed`);
  }

  assert.deepEqual(store.get(`organizations/${JV_ORGANIZATION_ID}`), jvOrgBefore);
  for (const [uid, before] of untouchableBefore) {
    assert.deepEqual(store.get(`users/${uid}`), before, `${uid} untouched`);
  }
});

test('execute is idempotent: a rerun performs no writes', async () => {
  const store = seedStore();
  await runProvision(depsFor(store), executeOptions());
  const afterFirst = storeSnapshot(store);
  const second = await runProvision(depsFor(store), executeOptions());
  assert.equal(second.performed.length, 0);
  assert.equal(storeSnapshot(store), afterFirst);
  assert.ok(second.changes.every((c) => c.action.startsWith('verify')));
});

test('execute resumes from a partially provisioned state', async () => {
  const store = seedStore();
  store.set(`organizations/${DEMO_ORG}`, {
    name: DEMO_ORGANIZATION_NAME, code: DEMO_ORGANIZATION_CODE,
    status: 'active', isDemo: true, managedBy: [],
    createdBy: APPROVER, updatedBy: APPROVER, createdAt: TS, updatedAt: TS,
  });
  for (const acct of OPERATIONAL_ACCOUNTS.slice(0, 2)) {
    const profile = store.get(`users/${acct.uid}`);
    store.set(`users/${acct.uid}`, {...profile, demoAccount: true});
    store.set(`users/${acct.uid}/memberships/${DEMO_ORG}`, {
      organizationId: DEMO_ORG, role: acct.role, workerType: acct.workerType,
      trade: null, siteIds: [], supervisorUid: null, status: 'active',
      approvedAt: TS, approvedBy: APPROVER, createdAt: TS, updatedAt: TS,
    });
  }
  const result = await runProvision(depsFor(store), executeOptions());
  assert.equal(result.performed.filter((c) => c.action === 'createDemoMembership').length, 3);
  assert.equal(result.performed.filter((c) => c.action === 'deleteJvMembership').length, 5);
  for (const acct of OPERATIONAL_ACCOUNTS) {
    assert.ok(store.has(`users/${acct.uid}/memberships/${DEMO_ORG}`));
    assert.equal(store.has(`users/${acct.uid}/memberships/${JV_ORGANIZATION_ID}`), false);
  }
});

test('aborts when the Demo org ID already exists in an unexpected state', async () => {
  const store = seedStore();
  store.set(`organizations/${DEMO_ORG}`, {
    name: 'Demo', code: 'DEMO', status: 'active', isDemo: false,
    managedBy: [], createdBy: APPROVER, createdAt: TS, updatedAt: TS,
  });
  const before = storeSnapshot(store);
  await assert.rejects(
    runProvision(depsFor(store), executeOptions()),
    /unexpected state/);
  assert.equal(storeSnapshot(store), before);
});

test('aborts on role drift without writing', async () => {
  const store = seedStore();
  const worker = OPERATIONAL_ACCOUNTS.find((a) => a.role === 'worker');
  const path = `users/${worker.uid}/memberships/${JV_ORGANIZATION_ID}`;
  store.set(path, {...store.get(path), role: 'foreman'});
  const before = storeSnapshot(store);
  await assert.rejects(
    runProvision(depsFor(store), executeOptions()), /JV role is/);
  assert.equal(storeSnapshot(store), before);
});

test('aborts on an unexpected third-organisation membership', async () => {
  const store = seedStore();
  const acct = OPERATIONAL_ACCOUNTS[0];
  store.set(`users/${acct.uid}/memberships/some-other-org`, {
    organizationId: 'some-other-org', role: 'worker', status: 'active',
    siteIds: [], workerType: null, trade: null, supervisorUid: null,
  });
  const before = storeSnapshot(store);
  await assert.rejects(
    runProvision(depsFor(store), executeOptions()), /unexpected membership/);
  assert.equal(storeSnapshot(store), before);
});

test('aborts if the synthetic test Admin is not in its suspended state', async () => {
  const store = seedStore();
  const path = `users/${SYNTHETIC_TEST_ADMIN_UID}`;
  store.set(path, {...store.get(path), accountStatus: 'active'});
  const before = storeSnapshot(store);
  await assert.rejects(
    runProvision(depsFor(store), executeOptions()), /state drift/);
  assert.equal(storeSnapshot(store), before);
});

test('execute refuses without explicit confirmations and backup', async () => {
  const store = seedStore();
  const before = storeSnapshot(store);
  await assert.rejects(
    runProvision(depsFor(store), baseOptions({execute: true})),
    /restricted to --firebase-project/);
  await assert.rejects(
    runProvision(depsFor(store), executeOptions({backupConfirmed: false})),
    /Backup is mandatory/);
  await assert.rejects(
    runProvision(depsFor(store), executeOptions({confirmDemoOrganizationId: 'nope'})),
    /Confirmation Demo organisation/);
  assert.equal(storeSnapshot(store), before);
});

test('aborts when --approved-by is not a known Admin', async () => {
  const store = seedStore();
  await assert.rejects(
    runProvision(depsFor(store), baseOptions({approvedBy: OPERATIONAL_ACCOUNTS[0].uid})),
    /not one of the two known platform Admin/);
});

test('dry-run detects an account with neither JV nor Demo membership', async () => {
  const store = seedStore();
  const acct = OPERATIONAL_ACCOUNTS[0];
  store.delete(`users/${acct.uid}/memberships/${JV_ORGANIZATION_ID}`);
  await assert.rejects(
    runProvision(depsFor(store), baseOptions()), /neither a JV nor a Demo/);
});

test('parseArgs maps all flags', () => {
  const opts = parseArgs([
    '--firebase-project', 'jva-safety',
    '--demo-organization-id', DEMO_ORG,
    '--approved-by', APPROVER,
    '--execute', '--backup',
    '--confirm-firebase-project', 'jva-safety',
    '--confirm-demo-organization-id', DEMO_ORG,
    '--confirm-jv-organization-id', JV_ORGANIZATION_ID,
  ]);
  assert.equal(opts.projectId, 'jva-safety');
  assert.equal(opts.demoOrganizationId, DEMO_ORG);
  assert.equal(opts.approvedBy, APPROVER);
  assert.equal(opts.execute, true);
  assert.equal(opts.backupConfirmed, true);
  assert.equal(opts.confirmJvOrganizationId, JV_ORGANIZATION_ID);
});
