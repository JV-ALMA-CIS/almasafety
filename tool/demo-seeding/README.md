# Demo seeding script (post-migration)

Standalone Admin SDK script that prepares the Demo organisation for
use **after** `tool/demo-provisioning/provision-demo-org.mjs` has run:
it creates (or verifies) the Demo project and, when a site already
exists under it, assigns that site to the Foreman and Worker Demo
memberships. **Dry-run is the default and writes nothing.** Nothing in
this directory has been executed against any Firebase project.

## Why this script never creates a site

In this codebase a new site originates only from publishing an
approved Safety Plan (`SITES_FROM_SAFETY_PLAN` in
`functions/src/organization_callable.ts`, R2) — not even an Admin
creates an empty operational site by hand, and site identity is
derived from the published plan baseline. The Demo site must therefore
be produced by the real flow: upload a demo Safety Plan in the app
(Demo organisation), send it through Safety Officer review, publish
it as Site Manager, and the site appears under the Demo project. Only
then is this script rerun with `--site-id`. Seeding a site document
directly from an operator script would make Demo testing diverge from
production behaviour and bypass that governance.

## What execution does (fail-closed preflight first)

1. Validates: Demo organisation exists with `isDemo: true` and
   `status: active`; JV ALMA CIS identity intact (read-only check);
   `--approved-by` is one of the two pinned Admin UIDs; each of the
   five operational accounts is active, `demoAccount: true`, without
   `platformRole`, holding an active Demo membership with its pinned
   role/workerType and **no** remaining JV membership (otherwise the
   provisioning migration is incomplete — abort).
2. Creates the Demo project at the explicit `--demo-project-id`
   (`name`/`code` default to `Demo Project` / `DEMO-PROJECT`, flags
   `--project-name`/`--project-code` override), mirroring
   `createProject`'s document shape — or verifies an existing project
   matches exactly (any drift aborts without writes).
3. If `--site-id` is given: verifies the site exists under the Demo
   organisation, belongs to this project, and is `active`; then sets
   `siteIds: [siteId]` on the Foreman and Worker Demo memberships.
   Safety Officer and Site Manager memberships are never given site
   ids (Safety Officer scope is the whole organisation —
   `requireSafetyOfficerSiteIds`); a pre-existing non-empty `siteIds`
   on any membership aborts fail-closed.
4. Verifies final state (project active; site assignments per role).

Idempotent: correct existing state is verified and skipped.

## Ordering relative to the other scripts

1. `tool/demo-provisioning/provision-demo-org.mjs` — create Demo org,
   migrate the five accounts, remove JV memberships.
2. This script — Demo project (and, later, site assignment).
3. In-app: upload demo Safety Plan → review → publish (creates site).
4. This script again with `--site-id` — assign site to Foreman/Worker.
5. `tool/demo-cleanup/cleanup-org-data.mjs` — wipe JV operational
   demo data (independent of Demo seeding; never touches Demo org).

## Prerequisites

Verified backup (`--backup` confirmation required to execute), ADC
for `jva-safety` available to the Admin SDK (local ADC refresh token
was revoked on 2026-12-12 — run
`gcloud auth application-default login` before any real run), Node
18+, `firebase-admin` (resolved from `functions/node_modules` if not
installed locally).

## Usage

Dry-run:

```sh
node tool/demo-seeding/seed-demo-data.mjs \
  --firebase-project jva-safety \
  --demo-organization-id <DEMO_ORG_ID> \
  --demo-project-id <PROJECT_ID> \
  --approved-by <ADMIN_UID> [--site-id <EXISTING_SITE_ID>]
```

Execute:

```sh
node tool/demo-seeding/seed-demo-data.mjs \
  --firebase-project jva-safety \
  --demo-organization-id <DEMO_ORG_ID> \
  --demo-project-id <PROJECT_ID> \
  --approved-by <ADMIN_UID> [--site-id <EXISTING_SITE_ID>] \
  --execute --backup \
  --confirm-firebase-project jva-safety \
  --confirm-demo-organization-id <DEMO_ORG_ID>
```

## Tests

```sh
node --test tool/demo-seeding/seed-demo-data.test.mjs
```

In-memory fakes seeded to the exact post-migration state: dry-run
purity and plan shape, project creation + Foreman/Worker-only site
assignment, project-only seeding, idempotent rerun, and fail-closed
aborts (JV membership remaining, Demo org missing/not-demo, missing
site — never created — wrong-project site, Safety Officer siteIds,
project drift, missing confirmations/backup). No test touches Firebase.
