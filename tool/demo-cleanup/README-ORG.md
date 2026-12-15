# Organisation-wide demo-data cleanup

Standalone Admin SDK script that removes **all** demo operational data
under JV ALMA CIS (`WuRNtRXLWKSFrYVwLt4l`) in `jva-safety`, prepared
for the January 2027 rollout. **Dry-run is the default and deletes
nothing.** Nothing in this script has been executed against any
environment.

This is separate from `cleanup-demo-data.mjs` (the project/site
allowlist cleanup), which is unchanged. Use this script only for the
confirmed state: all existing JV operational platform data is
demo/testing data approved for removal, while accounts and historical
evidence are preserved.

## Classification (pinned in the script, derived from `functions/src`)

Every subcollection under `organizations/WuRNtRXLWKSFrYVwLt4l` is
enumerated at runtime and classified:

| Class | Collections | Treatment |
|---|---|---|
| **Preserved evidence** | `audit_logs`, `notification_events`, `notification_deliveries`, `ai_extraction_usage` | Counted before/after; asserted unchanged; never candidates |
| **Operational (delete)** | `projects`, `sites`, `safety_plans`, `safety_plan_upload_sessions`, `safety_plan_upload_staging`, `learning_videos`, `learning_video_upload_staging`, `video_upload_sessions`, `video_playback`, `work_schedules`, `briefing_requirements`, `activities`, `alternative_briefings`, `learning_acknowledgements`, `learning_concerns`, `learning_content_issues`, `daily_safety_meetings`, `safety_meetings`, `safety_meeting_points`, `hazards`, `corrective_actions`, `incidents`, `inspections`, `inspection_templates`, `risk_assessments`, `safety_alerts`, `stop_work_events`, `alert_groups`, `alert_history`, `man_hours`, `man_hours_reports`, `pre_start_checks`, `primary_crews`, `notifications`, `induction_sessions`, `induction_acknowledgements` | Every document enumerated and walked recursively (versions, documents, items, AHAs, Gantt records, entries/history, evidence, acknowledgements, …), regardless of project/site linkage — unlinked Safety Plans included |
| **Unknown** | anything else found live | Reported in the manifest with recursive counts; **execution fails closed** until classified by a human |

Outside the wipe root by construction (never enumerated, never
written): the organisation document itself, all of `users/*`
(profiles, memberships, push tokens), top-level `audit_logs`, all
Auth accounts, and every existing archive backup.

Storage: every object under `organizations/WuRNtRXLWKSFrYVwLt4l/` is a
candidate (confirmed 23 objects at inventory time, including
`corrective_actions/`, `daily_safety_meetings/`, `safety_learning/`
folders the allowlist script could only flag ambiguous). Objects
outside the prefix are never listed.

## Safety model

- **Dry-run default.** Discovery is read-only; the manifest is the
  exact deletion scope. Review it (`--manifest-out`) before executing.
- **Pinned target.** Execution requires `--firebase-project jva-safety`
  and `--organization-id WuRNtRXLWKSFrYVwLt4l` with matching
  confirmation flags. The organisation document must exist, must NOT
  be `isDemo: true`, and must still carry the JV ALMA CIS name/code —
  otherwise the run refuses.
- **Fail closed on the unknown.** Any unclassified collection aborts
  execution (dry-run still reports it). Preserved-count drift between
  discovery and execution also aborts.
- **Backup before deletion, verified.** (1) Full managed Firestore
  export (whole database, no collection filter) to
  `gs://jva-safety-archive-585202248724/org-cleanup/<timestamp>/firestore` —
  verified by presence of `firestore.overall_export_metadata` plus at
  least one export data file; a bare exit code is never trusted.
  (2) Copies of every candidate Storage object under
  `org-cleanup/<timestamp>/storage/…`, size- and MD5-verified against
  the source. Existing backup prefixes are never overwritten; any
  backup failure aborts before deletion. Note: restorability is
  established by the verified managed export (2026-12-02 precedent);
  no trial-restore import is performed because it would create a new
  production resource. Restore, if ever needed:
  `gcloud firestore import gs://…/org-cleanup/<timestamp>/firestore --project=jva-safety`
  and re-copy the `storage/` prefix.
- **Exact, batched, idempotent deletion.** Manifest documents are
  deleted deepest-first in batches of ≤400, then Storage objects.
  Missing records count as already deleted — rerunning after a
  partial failure (new timestamp, fresh backup of the remainder)
  deletes only what remains.
- **Post-delete verification.** Every manifest document/object
  re-read as absent; organisation document byte-identical; preserved
  collection counts unchanged; Auth uid set and every user profile
  document unchanged (execution asserts the expected Auth count,
  default 8, before backup).

Ordering note: run the Demo provisioning migration
(`tool/demo-provisioning/`) **before** this cleanup if the five
operational accounts' JV memberships are to be removed by that
migration; this script never touches memberships either way.

## Usage

Dry-run (read-only discovery + manifest):

```sh
node tool/demo-cleanup/cleanup-org-data.mjs \
  --firebase-project jva-safety \
  --organization-id WuRNtRXLWKSFrYVwLt4l \
  --manifest-out org-cleanup-manifest.json
```

Execute (after manifest review; backup is taken and verified first):

```sh
node tool/demo-cleanup/cleanup-org-data.mjs \
  --firebase-project jva-safety \
  --organization-id WuRNtRXLWKSFrYVwLt4l \
  --execute --backup \
  --confirm-firebase-project jva-safety \
  --confirm-organization-id WuRNtRXLWKSFrYVwLt4l \
  --expected-auth-count 8
```

Prerequisites: Node 18+, `firebase-admin` (resolved from
`functions/node_modules` if not installed locally), Application
Default Credentials for `jva-safety` (Admin SDK + `gcloud` for the
export), and the archive bucket
`jva-safety-archive-585202248724`. As of 2026-12-12 the local ADC
refresh token is revoked (`invalid_grant`); renew with
`gcloud auth application-default login` before any real run.

## Tests

```sh
node --test tool/demo-cleanup/cleanup-org-data.test.mjs
```

In-memory fakes only: complete discovery incl. unlinked plans and
recursive descendants, storage enumeration scoped to the org prefix,
preserved-evidence exclusion and post-execution integrity, unknown
collection fail-closed, Demo-org and identity-drift refusal,
backup-failure aborts (export error and missing metadata), dry-run
immutability, partial-failure resume, confirmation requirements, and
Auth-count drift. No test touches Firebase.
