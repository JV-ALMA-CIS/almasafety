# Demo organisation provisioning script

Standalone Admin SDK script that prepares the dedicated Demo
organisation for January 2027 testing and migrates the five operational
demo accounts into it. **Dry-run is the default and writes nothing.**
Nothing in this directory has been executed against any Firebase
project. This script performs no deletion of JV ALMA CIS operational
data — that remains the separate job of `tool/demo-cleanup/`.

## What execution would do (in order)

1. **Preflight (reads only, fail closed).** Validates, against the
   pinned 2026-12-12 live inventory:
   - JV ALMA CIS (`WuRNtRXLWKSFrYVwLt4l`) exists, is not marked demo,
     and still carries its expected name/code.
   - The Demo organisation ID is unused, or already exists in the exact
     expected state (`isDemo: true`, expected name/code, `active`,
     created by a known Admin, no subcollection documents). Anything
     else aborts with no writes.
   - `--approved-by` is one of the two known platform Admin UIDs.
   - Both Admin accounts are `active` platform admins with no
     memberships; the synthetic Gemini test Admin
     (`DkqMWiYyRVQQArB83rolDU1LIik1`) is `suspended`, disabled in Auth,
     and membership-free. These three are snapshot-compared at the end
     and never written.
   - Each of the five operational accounts is `active`, has no
     `platformRole`, matches its inventoried email, holds a JV
     membership with exactly its inventoried role/workerType (trade and
     supervisorUid null), holds no membership in any third organisation,
     and — if a Demo membership already exists (idempotent rerun) —
     that membership matches expectations exactly (`siteIds: []` included).
   - Auth cross-check (when available): uid set matches the inventory;
     the five operational accounts and both Admins are enabled; the
     synthetic test Admin is disabled.
2. **Create the Demo organisation** (only if absent) at the explicit
   `--demo-organization-id`: `name: "Demo"`, `code: "DEMO"`,
   `status: "active"`, `isDemo: true`, `managedBy: []`, created/updated
   by the approved-by Admin. This mirrors `createOrganization`'s
   document shape; `isDemo` is the one field no callable can set, which
   is why provisioning is an Admin SDK operation (same trust level as
   the cleanup tool and the `approve_account` operator script). No
   Firestore/Storage rules, callable, or configuration changes.
3. **Mark each operational account** `demoAccount: true` on its profile
   (the marker `demo_isolation.ts` requires). `updatedAt` is refreshed;
   nothing else on the profile changes.
4. **Create each Demo membership** at
   `users/{uid}/memberships/{demoOrgId}` mirroring `addMembership`'s
   shape: the account's existing role and workerType, `trade` /
   `supervisorUid` copied from the verified JV membership (null in the
   inventory), **`siteIds: []`** — no sites or assignments are invented;
   Demo project/site creation and assignment are later, separate steps.
5. **Verify** all five Demo memberships and `demoAccount` flags by
   re-reading them. Any failure aborts before step 6.
6. **Delete the five JV memberships** (`users/{uid}/memberships/
   WuRNtRXLWKSFrYVwLt4l`). This is required by the symmetric demo
   boundary (a demo account may belong only to demo organisations) and
   also clears the stale JV site references in the Foreman/Worker
   memberships. Deletion happens only after step 5 succeeds.
7. **Final verification:** Demo memberships correct; JV memberships
   gone; operational profiles changed only in `demoAccount`/`updatedAt`;
   JV organisation document byte-identical; both Admins and the
   synthetic test Admin byte-identical with no memberships; Auth uid
   set unchanged.

Rerunning after a partial failure resumes safely: already-correct
state is verified and skipped, never overwritten. Rerunning after
Demo use has begun (e.g. memberships gained site assignments, or the
Demo org gained projects) aborts fail-closed instead of disturbing it —
that is intentional.

## Prerequisites before any execution

- A **verified backup** of the database (the script requires
  `--backup` confirmation; it does not take the backup itself).
- Application Default Credentials for `jva-safety` (Admin SDK). Note:
  as of 2026-12-12 the local ADC refresh token is revoked
  (`invalid_grant`); run `gcloud auth application-default login`
  before execution. Dry-run against production likewise needs working
  credentials — local tests need none.
- Node 18+ and `firebase-admin` (resolved from `functions/node_modules`
  if not installed locally).

## Usage

Dry-run (read-only validation + exact change plan):

```sh
node tool/demo-provisioning/provision-demo-org.mjs \
  --firebase-project jva-safety \
  --demo-organization-id <DEMO_ORG_ID> \
  --approved-by <ADMIN_UID>
```

Execute (only with backup taken and plan reviewed):

```sh
node tool/demo-provisioning/provision-demo-org.mjs \
  --firebase-project jva-safety \
  --demo-organization-id <DEMO_ORG_ID> \
  --approved-by <ADMIN_UID> \
  --execute --backup \
  --confirm-firebase-project jva-safety \
  --confirm-demo-organization-id <DEMO_ORG_ID> \
  --confirm-jv-organization-id WuRNtRXLWKSFrYVwLt4l
```

Execution is restricted to project `jva-safety`; any other
`--firebase-project` is refused even with confirmations.

## Tests

```sh
node --test tool/demo-provisioning/provision-demo-org.test.mjs
```

In-memory fakes only, seeded to the 2026-12-12 inventory: dry-run
purity and exact plan shape, happy-path migration with
untouchable-account snapshots, idempotent rerun, resume from partial
state, and fail-closed aborts (unexpected Demo org state, role drift,
third-organisation membership, synthetic-admin state drift, missing
confirmations/backup, non-Admin approver). No test touches Firebase.

## Isolation notes

- The Admin approver (`--approved-by`) is boundary-exempt by design
  (`platformRole: admin` in `demo_isolation.ts`) and holds no Demo
  membership — consistent with existing architecture.
- Setting `demoAccount: true` suppresses JV notifications to the five
  accounts from that moment (notification pipeline boundary check), so
  execution should be done in a planned window; JV membership deletion
  moments later makes the state consistent.
- `addMembership` via callable would additionally write induction-break
  records; in a fresh Demo organisation with no induction data the
  direct write is equivalent, and mirrors the `actions` taken by the
  existing operator scripts.
