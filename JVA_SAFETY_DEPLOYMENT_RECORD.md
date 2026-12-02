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

Each release is recorded here with its commit, contents, verification and
rollback.

### 2026-12-02 — demonstration release (PARTIAL: stopped at the P15 gate)

Source: commit `511bdc2` (briefing and meeting notifications) on top of
`da143a4`, branch `r4-p5-completion-legacy-retirement` (not pushed).
Verified before deploy: callables 970/970 (33 suites), Firestore rules
295/295, Storage rules 56/56 (configured jest suites, emulators); Flutter
1148/1148; eslint and `flutter analyze` clean. Web build from the clean
tree at `511bdc2`, targeting `jva-safety`.

| Item | Result |
|---|---|
| Firestore indexes | DEPLOYED 12:13Z — 4 additive (`briefing_requirements`, `entries` group, `memberships` group, `work_schedules`); the 8 existing unchanged; none deleted |
| Cloud Functions | NOT DEPLOYED — blocked (below) |
| Firestore rules | NOT DEPLOYED — held with the functions (live ruleset `2d728933-f7c3-432e-a29e-18f201db651d`, 2026-10-29) |
| Hosting | NOT DEPLOYED — the new app needs the new functions (live version `8010b707a34bf6bb`, 2026-11-16) |
| Storage rules | NOT DEPLOYED — needs the separate D2 approval |

**Blocker (P15 fail-safe):** `runSafetyPlanAiExtraction` declares the
deploy parameters `AI_EXTRACTION_SERVICE_ACCOUNT` and
`AI_EXTRACTION_FUNCTION_REGION` with no default. The Firebase CLI resolves
every parameter of the codebase before applying `--only`, so ANY functions
deploy stops (`--only functions:createVideo --dry-run --non-interactive`:
"In non-interactive mode but have no value for the following environment
variables"). Supplying values needs the dedicated service account (A7/IAM,
not granted). Changing the fail-safe needs owner approval.

Rollback points: Firestore ruleset `2d728933-…` (copy kept outside the
repo); Hosting version `8010b707a34bf6bb`. The new indexes are additive
and need no rollback.

**Resolution (owner-approved 2026-12-02):** a deploy switch
(`AI_EXTRACTION_DEPLOY=enabled`, exact value) now decides whether the
extraction callable and its two parameters exist in the deployed code at
all. Production is deployed with it OFF: Gemini absent, safeguards
unchanged, no account created, no IAM change, G6/G7 untouched. A
non-interactive dry run (`--only functions:createVideo`) then completed.

**Obsolete functions (authorised for removal after the replacement deploy
succeeds; exact-name inventory, 29):** addKnowledgeCheckQuestion,
assignWorkerToActivity, completeLearning, createActivity,
createDailySafetyMeeting, createSafetyLearning, createSafetyRequirement,
deleteSafetyLearning, finishPendingLearningDeletions,
getCrewLearningRecords, getKnowledgeCheckQuestions,
getMeetingAttendeeLearningStatus, getMeetingPointSuggestions,
getMyMeetingLearningGate, getMyRequiredLearning, getMyTodaysSafetyReadiness,
getSiteActivities, getSiteCrewReadiness, getVideoQuizSummary,
listKnowledgeCheckQuestions, practiceKnowledgeCheck, publishLearningUpload,
removeKnowledgeCheckQuestion, removeWorkerFromActivity, startLearning,
updateActivity, updateKnowledgeCheckQuestion, updateSafetyLearning,
updateSafetyRequirement. Dependency check: no call from the app
(`httpsCallable`), the server, the service worker or any test; remaining
mentions are doc comments. None is a Firestore trigger.
`finishPendingLearningDeletions` is scheduled (every 6 hours) and found
0 production items with `deletion.pending == true`.

Function rollback: the previous production functions match no commit
(Reconciliation baseline). The retired ones are recoverable only by
redeploying their source from `4fae10d`.

### 2026-12-02 — demonstration release (COMPLETED, commit `386bb3d`)

Source: `386bb3d` (deploy switch) on `511bdc2` on `da143a4`; clean tree;
not pushed. Deploy switch OFF (no `functions/.env*`). Verified before
deploy: callables 973/973, Firestore rules 295/295, Storage rules 56/56;
Flutter 1148/1148; eslint and analyze clean.

| Step (UTC) | Result (verified) |
|---|---|
| 12:45–12:54 Functions | 171 deployed by explicit name (80 updated, 91 created), all ACTIVE, us-central1, default runtime identity (unchanged). Quota 429s retried by the CLI (failed creates cleaned up and re-created). `runSafetyPlanAiExtraction` NOT deployed |
| Health | Callables respond; invoker policy read for all 191 HTTP services before removal: every callable public (auth in code); the 3 scheduled functions private. Scheduler: `sendDailyReminders` 06:00 Africa/Nairobi, `retryNotificationPushes` every 5 min, ENABLED |
| 13:04:52–13:05:18 Removal | The 29 inventoried obsolete functions deleted (29/29); their scheduler job (`finishPendingLearningDeletions`) removed with it. Live inventory = exactly the 171 |
| 13:05:56–13:06:14 Firestore rules | Ruleset `2d0fb1fa-dc5d-4e98-ae8b-dd8431193c54`, byte-identical to the committed `firestore.rules`. No new client write path versus the previous ruleset |
| 13:06:35–13:06:57 Hosting | Version `655ab6fcf418ecf3`, released 13:06:55Z, https://jva-safety.web.app. Live `main.dart.js` and `firebase-messaging-sw.js` byte-identical to the build from `386bb3d` |
| Storage rules | NOT deployed (D2). Live ruleset still `787f3d27-…` (2026-10-29) |
| Unauthenticated probes | Callables refuse (some validate input before auth); Firestore REST 403; Storage list 403 |

Rollback: Hosting → version `8010b707a34bf6bb`; Firestore rules →
ruleset `2d728933-…`; functions → redeploy a previous commit (the 29
retired ones from `4fae10d`). Indexes are additive.

Not yet verified in production: the role workflows (no signed-in role
sessions were available to the deploying agent) and push delivery to a
worker device. Production has no Safety Plan, schedule, video, briefing
requirement or Safety Officer membership yet.
