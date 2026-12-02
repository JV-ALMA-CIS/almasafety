# JVA Safety — Production deployment record (`jva-safety`)

Single Google Cloud / Firebase project: **`jva-safety`** (585202248724),
billing account `01928C-3DFBE9-B4DE83`. No staging project is used
(owner decision, 2026-12-02); development and testing use the Firebase
emulators and synthetic data.

## 2026-12-02 — billing incident

| Time (UTC) | Event | Actor |
|---|---|---|
| 07:17:02 | `DisableResourceBilling` on `jva-safety` | second project Owner (`lu…@gmail.com`) |
| 07:37:38, 07:38:20 | `AssignResourceToBillingAccount` → `01928C-3DFBE9-B4DE83` | `in…@gmail.com` |

Outage ≈ 21 minutes. After relinking (verified 07:47–07:50): 109/109
functions ACTIVE (the 7 Firestore-trigger functions that showed UNKNOWN
recovered), 109/109 Cloud Run services Ready, 7/7 Eventarc triggers with
no problem conditions, both Cloud Scheduler jobs ENABLED, no ERROR log
entries since 07:00, no requests during the outage. Still to observe:
the next scheduler runs (finishPendingLearningDeletions 13:38 UTC,
sendDailyReminders 03:00 UTC daily).

Open risk: the cause of the unlink is unexplained; billing control on the
project should be agreed between the two Owners.

## 2026-12-02 — production hardening (Firestore `(default)`)

| Setting | Before | After (verified) |
|---|---|---|
| Delete protection | disabled | **enabled** |
| Point-in-time recovery | disabled | **enabled**, 7-day retention |
| Scheduled backups | none | **daily**, 7-day retention (schedule `70ee18f1-…`) |

Reversible configuration only; no code, rules, data or access changed.

## Reconciliation baseline (2026-12-02)

- **Functions:** 109 deployed (2nd gen, all running as the default
  Compute identity, which holds `roles/editor`). About 100 exports of the
  current local code are NOT deployed (Safety Plans, scheduling, R4
  learning, P1 review, P2a notifications, P5 field operations, P6 AI
  extraction, R4/P5 completion).
- **Firestore rules:** deployed 2026-10-29; match NO commit (deployed from
  an uncommitted tree). Local rules differ by ~380 lines.
- **Storage rules:** deployed 2026-10-29; match commit `feea4e9`.
  Local rules differ (D2 M1a) — deployment needs the separate D2 approval.
- **Indexes:** 8 deployed; local file adds 4 (entries/organizationId+kind,
  memberships/organizationId+siteIds CONTAINS, briefing_requirements
  baseline+activity+status, work_schedules siteId+weekStart). Additive.
- **Hosting (web app):** last release 2026-11-16.
- **Users:** 5 Authentication accounts.

Rollback copies of the deployed rules and indexes, and a verified backup of
all uncommitted local work (tracked-change patch + untracked archive,
SHA-256 recorded), are stored outside the repository at
`jva_safety_backups/20261202T075725Z/`.

## 2026-12-02 — pre-cleanup export (non-destructive)

| Item | Result (verified) |
|---|---|
| Archive bucket | `jva-safety-archive-585202248724` created: us-central1, uniform access, public access prevention enforced (the Firebase bucket's us-east1 location cannot receive a `nam5` export) |
| Firestore managed export | `.../2026-12-02-pre-cleanup/firestore` — SUCCESSFUL, 250 documents, 10:44:02Z |
| Storage copy | `.../2026-12-02-pre-cleanup/storage/` — 8/8 objects, MD5 identical |

No production document or file was changed or deleted. The proposed
cleanup is listed in `JVA_SAFETY_LEGACY_CLEANUP_MANIFEST.md` (147 documents
to delete, 103 retained — all 250 accounted for).

## Releases

None yet from the current local code. Each release will be recorded here
with its commit, contents, verification and rollback.
