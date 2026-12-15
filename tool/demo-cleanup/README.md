# Demo-data cleanup script

Standalone cleanup for one explicitly allowlisted demo project/site set in
JVA Safety. **Dry-run is the default and deletes nothing.** Nothing in this
directory has been executed against any Firebase project.

## Safety model

- The Firebase project must be named explicitly (`--firebase-project`) and
  must match the credential project when one is detectable; a stray
  `FIRESTORE_EMULATOR_HOST` refuses execution unless `--allow-emulator`.
- Demo ownership is proven only from stored relationships: allowlisted
  project/site documents, descendants under proven roots (Safety Plans,
  schedules, videos), and flat records whose `siteId`/`projectId` fields
  match the allowlist. Mixed demo/real links and unlinked records are
  reported as **ambiguous** and never deleted.
- Never deleted, by construction: Auth accounts, `users/*` profiles and
  memberships, `audit_logs`, `notification_events`,
  `notification_deliveries`, `ai_extraction_usage`, `push_tokens`, and any
  path outside the named organization.
- Execution requires `--execute --backup` plus confirmation flags matching
  the Firebase project, organization and every site; a backup is taken and
  verified first, and any backup failure aborts before deletion.
- Execution is idempotent: missing records count as already deleted, and a
  rerun after a partial failure deletes only what remains.
- After deletion the script verifies every manifest document/object is gone
  and that the Auth uid set and every user profile document are byte-for-byte
  unchanged (expected account count defaults to 7, override with
  `--expected-auth-count`).

## Verified target (from repository configuration)

- Firebase project: `jva-safety` (`.firebaserc`, `lib/firebase_options.dart`).
- Archive bucket: `jva-safety-archive-585202248724`
  (`JVA_SAFETY_DEPLOYMENT_RECORD.md`). Backups go to
  `demo-cleanup/<timestamp>/` in that bucket and refuse to overwrite an
  existing prefix; the 2026-12-05 archive (`2026-12-05-pre-demo-reset/`) is
  never touched.

## Demo identifiers found in the repository

- Organization `WuRNtRXLWKSFrYVwLt4l` — the sole organization; demo data
  lives in a demo project/site inside it (prior resets, Dec 2026).
- 2026-12-05 demo project `MIYxN0Vqj7rc9RQs9dJV`, site
  `Yk7cYaOFg0W3e6fhFusB`, Safety Plan `80PtX7QxsPTmbbJEsFEz` — already
  deleted and verified on 2026-12-05 (`docs/demo-reset-2026-12-05-manifest.md`).
- 2026-12-06 Rev4 demo Safety Plan `4u7MvMGW3KEBA0Tn160w`
  (`tool/reset_rev4_demo_upload_2026-12-06.ps1`); its project/site IDs are
  fields on that plan document, not recorded in the repository.

**Ambiguity flagged:** the *current* demo project/site IDs for January
testing are not recorded in the repository and are not guessed here. Supply
them explicitly (read them from the demo Safety Plan document), review the
dry-run manifest, and only then execute.

## Discovery inventory (from `functions/src` and `FIREBASE_DATA_MODEL.md`)

Proven roots, walked recursively:

- `organizations/{org}/projects/{demoProject}` (+ descendants)
- `organizations/{org}/sites/{demoSite}` (+ descendants, e.g. `daily_briefings`, `gantt_import_runs`)
- `organizations/{org}/safety_plans/{plan}` linked by `projectId`/`siteId`
  (+ `versions`, `documents`, `ai_extraction_runs`, `ai_proposals`, `items`, Gantt runs)
- `organizations/{org}/learning_videos/{video}` linked by `siteId` (+ `video_versions`)
- `organizations/{org}/safety_plan_upload_sessions` linked by `planId`

Flat collections queried by `siteId`/`projectId` (see `FLAT_COLLECTIONS` in
the script): `work_schedules`, `briefing_requirements`, `safety_alerts`,
`stop_work_events`, `incidents`, `hazards`, `inspections`,
`corrective_actions`, `risk_assessments`, `safety_meetings`,
`daily_safety_meetings`, `safety_meeting_points`, `man_hours`,
`man_hours_reports`, `pre_start_checks`, `primary_crews`, `activities`,
`alternative_briefings`, `learning_acknowledgements`,
`learning_content_issues`, `induction_sessions`,
`induction_acknowledgements`.

Notifications: only inbox notices whose `relatedEntityId` or route segments
match a proven demo record id. `notification_events` and
`notification_deliveries` (delivery history) are excluded entirely.

Storage candidates: objects under
`organizations/{org}/safety_plans/{demoPlan}/`,
`organizations/{org}/learning_videos/{demoVideo}/`, and
`organizations/{org}/safety_plan_upload_staging/{demoSession}/`.
Every other object under the organization prefix is reported ambiguous.

Known limitation: memberships may still reference a deleted demo site in
`siteIds` (prior resets patched this separately). This script deliberately
never modifies memberships; review those references in the dry-run output
context and patch via the application/Admin workflow if needed.

## Usage

Prerequisites: Node 18+, `firebase-admin` (resolved from
`functions/node_modules` if not installed locally), Application Default
Credentials for the target project, and `gcloud` (used only for the managed
Firestore backup export during execution).

Dry-run (read-only discovery + report):

```sh
node tool/demo-cleanup/cleanup-demo-data.mjs \
  --firebase-project jva-safety \
  --organization-id WuRNtRXLWKSFrYVwLt4l \
  --project-id <DEMO_PROJECT_ID> \
  --site-id <DEMO_SITE_ID> \
  --manifest-out demo-cleanup-manifest.json
```

Execute (after reviewing the manifest):

```sh
node tool/demo-cleanup/cleanup-demo-data.mjs \
  --firebase-project jva-safety \
  --organization-id WuRNtRXLWKSFrYVwLt4l \
  --project-id <DEMO_PROJECT_ID> \
  --site-id <DEMO_SITE_ID> \
  --execute --backup \
  --confirm-firebase-project jva-safety \
  --confirm-organization-id WuRNtRXLWKSFrYVwLt4l \
  --confirm-site-id <DEMO_SITE_ID>
```

## Backup and recovery

Execution first writes, under
`gs://jva-safety-archive-585202248724/demo-cleanup/<timestamp>/`:

- `firestore/` — managed export (`gcloud firestore export`) of the affected
  top-level collections (whole-collection export; deliberately
  over-inclusive, deletion itself follows the exact manifest);
- `storage/organizations/{org}/…` — a copy of every Storage object proposed
  for deletion, size-verified against the source.

Recovery: import the export back with
`gcloud firestore import gs://…/demo-cleanup/<timestamp>/firestore --project=<id>`
(and re-copy the `storage/` prefix to the source bucket) — or restore only
the manifest paths from the exported data. The local manifest JSON lists
every deleted document/object for audit.

## Tests

```sh
node --test tool/demo-cleanup/cleanup-demo-data.test.mjs
```

Tests use in-memory fakes only: discovery/ambiguity, dry-run purity,
confirmation guards, backup-before-delete (including abort on backup
failure), exact-scope deletion with real-data preservation, account/profile
verification, and idempotent behaviour. They never touch a real project.
