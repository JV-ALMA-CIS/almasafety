import assert from 'node:assert/strict';
import {test} from 'node:test';

import {
  ADMIN_UIDS,
  JV_ORGANIZATION_CODE,
  JV_ORGANIZATION_ID,
  JV_ORGANIZATION_NAME,
  OPERATIONAL_ACCOUNTS,
} from '../demo-provisioning/provision-demo-org.mjs';
import {parseArgs, runSeed} from './seed-demo-data.mjs';

const DEMO_ORG = 'demo-org-test';
const DEMO_PROJECT = 'demo-project-1';
const DEMO_SITE = 'demo-site-1';
const TS = '2026-12-12T00:00:00.000Z';
const APPROVER = ADMIN_UIDS[0];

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

/** Seeds the exact post-provisioning-migration state. */
function seedStore({withSite = false} = {}) {
  const s = new Map();
  s.set(`organizations/${JV_ORGANIZATION_ID}`, {
    name: JV_ORGANIZATION_NAME, code: JV_ORGANIZATION_CODE,
    status: 'active', managedBy: [],
  });
  s.set(`organizations/${DEMO_ORG}`, {
    name: 'Demo', code: 'DEMO', status: 'active', isDemo: true,
    managedBy: [], createdBy: APPROVER, createdAt: TS, updatedAt: TS,
  });
  for (const acct of OPERATIONAL_ACCOUNTS) {
    s.set(`users/${acct.uid}`, {
      email: acct.email, accountStatus: 'active', demoAccount: true,
      createdAt: TS, updatedAt: TS,
    });
    s.set(`users/${acct.uid}/memberships/${DEMO_ORG}`, {
      organizationId: DEMO_ORG, role: acct.role,
      workerType: acct.workerType, trade: null, siteIds: [],
      supervisorUid: null, status: 'active',
      approvedAt: TS, approvedBy: APPROVER, createdAt: TS, updatedAt: TS,
    });
  }
  if (withSite) {
    s.set(`organizations/${DEMO_ORG}/sites/${DEMO_SITE}`, {
      organizationId: DEMO_ORG, projectId: DEMO_PROJECT,
      name: 'Demo Site', code: 'DEMO-SITE-1', status: 'active',
      createdBy: APPROVER, updatedBy: APPROVER, createdAt: TS, updatedAt: TS,
    });
  }
  return s;
}

function depsFor(store) {
  return {db: new FakeDb(store), timestamp: () => TS};
}

function baseOptions(overrides = {}) {
  return {
    projectId: 'jva-safety',
    demoOrganizationId: DEMO_ORG,
    demoProjectId: DEMO_PROJECT,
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
    ...overrides,
  });
}

function storeSnapshot(store) {
  return JSON.stringify([...store.entries()].sort());
}

test('dry-run plans project creation and site assignment, writes nothing', async () => {
  const store = seedStore({withSite: true});
  const before = storeSnapshot(store);
  const result = await runSeed(depsFor(store),
    baseOptions({siteId: DEMO_SITE}));
  assert.equal(result.mode, 'dry-run');
  assert.equal(storeSnapshot(store), before);
  const actions = result.changes.map((c) => c.action);
  assert.equal(actions.filter((a) => a === 'createDemoProject').length, 1);
  assert.equal(actions.filter((a) => a === 'assignSiteToMembership').length, 2);
  assert.equal(actions.filter((a) => a === 'verifySite').length, 1);
});

test('execute creates the project and assigns the site to Foreman/Worker only', async () => {
  const store = seedStore({withSite: true});
  const result = await runSeed(depsFor(store),
    executeOptions({siteId: DEMO_SITE}));
  assert.equal(result.mode, 'execute');
  assert.equal(result.performed.length, 3);

  const project = store.get(`organizations/${DEMO_ORG}/projects/${DEMO_PROJECT}`);
  assert.equal(project.organizationId, DEMO_ORG);
  assert.equal(project.name, 'Demo Project');
  assert.equal(project.code, 'DEMO-PROJECT');
  assert.equal(project.status, 'active');
  assert.equal(project.createdBy, APPROVER);

  for (const acct of OPERATIONAL_ACCOUNTS) {
    const m = store.get(`users/${acct.uid}/memberships/${DEMO_ORG}`);
    if (acct.role === 'foreman' || acct.role === 'worker') {
      assert.deepEqual(m.siteIds, [DEMO_SITE], acct.role);
    } else {
      assert.deepEqual(m.siteIds, [], `${acct.role} stays org-wide`);
    }
  }
});

test('execute without --site-id creates only the project', async () => {
  const store = seedStore();
  const result = await runSeed(depsFor(store), executeOptions());
  assert.equal(result.performed.length, 1);
  assert.equal(result.performed[0].action, 'createDemoProject');
});

test('execute is idempotent on rerun', async () => {
  const store = seedStore({withSite: true});
  await runSeed(depsFor(store), executeOptions({siteId: DEMO_SITE}));
  const afterFirst = storeSnapshot(store);
  const second = await runSeed(depsFor(store),
    executeOptions({siteId: DEMO_SITE}));
  assert.equal(second.performed.length, 0);
  assert.equal(storeSnapshot(store), afterFirst);
});

test('aborts while JV memberships remain (migration incomplete)', async () => {
  const store = seedStore();
  const acct = OPERATIONAL_ACCOUNTS[0];
  store.set(`users/${acct.uid}/memberships/${JV_ORGANIZATION_ID}`, {
    organizationId: JV_ORGANIZATION_ID, role: acct.role,
    workerType: acct.workerType, trade: null, siteIds: [],
    supervisorUid: null, status: 'active',
  });
  const before = storeSnapshot(store);
  await assert.rejects(runSeed(depsFor(store), executeOptions()),
    /still holds a JV membership/);
  assert.equal(storeSnapshot(store), before);
});

test('aborts when the Demo organisation is missing or not a demo org', async () => {
  const store = seedStore();
  store.delete(`organizations/${DEMO_ORG}`);
  await assert.rejects(runSeed(depsFor(store), baseOptions()),
    /not found; run the provisioning migration/);

  const store2 = seedStore();
  store2.set(`organizations/${DEMO_ORG}`,
    {...store2.get(`organizations/${DEMO_ORG}`), isDemo: false});
  await assert.rejects(runSeed(depsFor(store2), baseOptions()),
    /not marked isDemo:true/);
});

test('never creates a site: --site-id for a missing site aborts', async () => {
  const store = seedStore();
  const before = storeSnapshot(store);
  await assert.rejects(
    runSeed(depsFor(store), baseOptions({siteId: 'ghost-site'})),
    /never creates site documents/);
  assert.equal(storeSnapshot(store), before);
});

test('aborts when the site belongs to another project', async () => {
  const store = seedStore({withSite: true});
  const path = `organizations/${DEMO_ORG}/sites/${DEMO_SITE}`;
  store.set(path, {...store.get(path), projectId: 'other-project'});
  await assert.rejects(
    runSeed(depsFor(store), baseOptions({siteId: DEMO_SITE})),
    /not an active site of project/);
});

test('aborts on pre-existing Safety Officer siteIds and on project drift', async () => {
  const store = seedStore();
  const officer = OPERATIONAL_ACCOUNTS.find((a) => a.role === 'safetyOfficer');
  const mPath = `users/${officer.uid}/memberships/${DEMO_ORG}`;
  store.set(mPath, {...store.get(mPath), siteIds: ['some-site']});
  await assert.rejects(runSeed(depsFor(store), baseOptions()),
    /unexpectedly carries siteIds/);

  const store2 = seedStore();
  store2.set(`organizations/${DEMO_ORG}/projects/${DEMO_PROJECT}`, {
    organizationId: DEMO_ORG, name: 'Renamed', code: 'DEMO-PROJECT',
    status: 'active', createdBy: APPROVER,
  });
  const before = store2.get(`organizations/${DEMO_ORG}/projects/${DEMO_PROJECT}`);
  await assert.rejects(runSeed(depsFor(store2), executeOptions()),
    /unexpected state/);
  assert.deepEqual(
    store2.get(`organizations/${DEMO_ORG}/projects/${DEMO_PROJECT}`), before);
});

test('execute requires confirmations and backup flag', async () => {
  const store = seedStore();
  const before = storeSnapshot(store);
  await assert.rejects(runSeed(depsFor(store), baseOptions({execute: true})),
    /restricted to --firebase-project/);
  await assert.rejects(
    runSeed(depsFor(store), executeOptions({backupConfirmed: false})),
    /--backup/);
  await assert.rejects(
    runSeed(depsFor(store), executeOptions({confirmDemoOrganizationId: 'no'})),
    /Confirmation Demo organisation/);
  assert.equal(storeSnapshot(store), before);
});

test('parseArgs maps all flags', () => {
  const opts = parseArgs([
    '--firebase-project', 'jva-safety',
    '--demo-organization-id', DEMO_ORG,
    '--demo-project-id', DEMO_PROJECT,
    '--site-id', DEMO_SITE,
    '--approved-by', APPROVER,
    '--execute', '--backup',
    '--confirm-firebase-project', 'jva-safety',
    '--confirm-demo-organization-id', DEMO_ORG,
  ]);
  assert.equal(opts.demoOrganizationId, DEMO_ORG);
  assert.equal(opts.demoProjectId, DEMO_PROJECT);
  assert.equal(opts.siteId, DEMO_SITE);
  assert.equal(opts.execute, true);
  assert.equal(opts.backupConfirmed, true);
});
