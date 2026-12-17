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

## 2026-12-02 — production defect investigation (after release 386bb3d)

**Reported:** Admin Safety Plans "In progress" → "Something went wrong";
"All plans" and the Safety Video Library loading forever.

**Cause (from production request logs):** the only browser requests of
the day came from `http://localhost:53006` and `http://localhost:52965`
(a local `flutter run` against the production backend) at 12:23–12:35Z —
BEFORE the new functions (12:45–12:54Z), Firestore rules (13:06Z) and
Hosting (13:06:55Z) were live. At that time `getSafetyPlanReviewQueue`
and the video callables did not exist in production (→ the error), and
the 2026-10-29 rules had no `safety_plans` / `learning_videos` access (→
denied streams). No request from https://jva-safety.web.app has reached
the new backend since the release. Storage rules are not involved: plan
documents and videos are uploaded and read through callables
(`uploadSafetyPlanDocumentChunk`, `uploadVideoChunk`, `readVideoChunk`).

**Code defect confirmed and fixed:** 19 screens showed a loading bar
forever when a stream or request failed (they never checked for an
error). All now show the reason (`AsyncErrorView`), with Retry on the
Safety Plans, Video Library and Notifications screens.

**Production data found deleted (manual console deletion, not by any
deploy):** every subcollection of `organizations/WuRNtRXLWKSFrYVwLt4l` —
projects, sites, incidents (including the INJURY incident under
investigation `OahMCF3uGE9aNja0UexK`), corrective actions, notifications,
hazards, inspections, inspection templates, risk assessments, meeting
points, archived YouTube learning references, daily safety meetings.
Remaining: the organization document, 5 users, 3 memberships, 27 push
tokens, 5 audit-log entries. Storage objects (8) are intact. All deleted
documents are in the verified export
`gs://jva-safety-archive-585202248724/2026-12-02-pre-cleanup/firestore`
(10:44Z, 250 documents). Not restored — needs the owner's decision.
Orphaned references: the Foreman and Worker memberships still list the
deleted site `Bsoyefbl9hWgBZD5iGdq`.

### 2026-12-02 — defect-fix release (commit `768442c`)

| Step (UTC) | Result (verified) |
|---|---|
| 16:00–16:08 Functions | 172 by explicit name (171 + new `startPlanInspection`), Gemini still excluded. 171 succeeded; `sendDailyReminders` failed on its Scheduler update ("URL cannot be empty") |
| 16:09–16:12 Functions | `sendDailyReminders` redeployed alone: succeeded; job ENABLED, 06:00 Africa/Nairobi, target set |
| Inventory | 172 live = the deploy list, all ACTIVE; `startPlanInspection` public invoker (auth in code; refuses unauthenticated) |
| 16:12:25–16:12:48 Hosting | Version `ffa9d828f77a0796`, released 16:12:46Z; live `main.dart.js` and service worker byte-identical to the build from `768442c` |
| Firestore / Storage rules | Unchanged (Firestore `2d0fb1fa-…`; Storage not deployed, D2) |

Rollback: Hosting → `655ab6fcf418ecf3` (386bb3d) or `8010b707a34bf6bb`;
functions → redeploy `386bb3d` (the only server addition is
`startPlanInspection`).

## 2026-12-02 — Admin document management investigation

**Owner report:** Safety Plan revision upload and Admin AHA management
"removed or lost". **Finding:** no document-management code was removed.
The whole R2 Safety Plan module (plan versions, chunked document upload
with roles including `aha` and `approvalEvidence`, new revisions of an
existing document with retained history, approval evidence, transcription
with page citations) first entered the repository in `da143a4`, and its
history contains only additions. The production Hosting app before
2026-12-02 (2026-11-16) had no Safety Plan module at all. What made it
unusable: (1) with no project, "New Safety Plan" showed an empty project
list and a disabled Create, with no explanation (sites are created only
by publishing a plan — R2); (2) uploads and revisions were reachable only
inside a draft version's workspace (a published plan needs "Start an
amendment"); (3) there was no visible AHA or document-history section —
the AHA was only a "document role" in the upload dialog; (4) the old
Admin/Site Manager AHA path (manual risk assessments) was retired in
`768442c` at the owner's direction.

**Fix (commit below):** a Documents panel on each plan (Safety Plan, AHA,
approval evidence, appendices, drawings) listing every revision with date,
uploader and status derived from its version (uploaded/being transcribed,
under Safety Officer review, reviewed, adopted in a published baseline,
replaced, superseded) — never "approved" merely because uploaded — with
download of every revision and the route to upload; the version workspace
groups documents by role; the uploader's name is stored with each new
revision; the empty-project state explains what to do and links to
Projects. Production data: no Firestore or Storage change; projects and
sites are NOT restored (owner's decision).

### 2026-12-02 — document and video release (commit `ae0d401`)

| Step (UTC) | Result (verified) |
|---|---|
| 17:02–17:09 Functions | 173 by explicit name (adds `attachVideoLink`), all succeeded, all ACTIVE; Gemini excluded; live inventory = deploy list |
| Checks | `attachVideoLink` public invoker, refuses unauthenticated (PERMISSION_DENIED); both Scheduler jobs ENABLED with targets |
| 17:10:35–17:11:01 Hosting | Version `d2cb36583fb86c52`, released 17:10:58Z; live `main.dart.js` byte-identical to the build from `ae0d401` |
| Rules | Unchanged (Firestore `2d0fb1fa-…`; Storage not deployed, D2) |
| Data | No Firestore or Storage change; projects/sites not restored |

Rollback: Hosting → `ffa9d828f77a0796` (768442c); functions → redeploy
`768442c` (the server additions are `attachVideoLink` and the uploader
name on new revisions).

## 2026-12-02 — intake and document-derived structure (commit `70c16aa`)

**Live investigation (before this release):** the only browser calls
after the 17:11Z release came from `http://localhost:56083` (a local run
against production): `createProject` 17:15:34Z and `createSafetyPlan`
17:16:12Z succeeded; no version was started and no upload was attempted
(the plan's `openVersionId` stayed null — a plan only accepts documents
inside a started version). The `getMyPreStartCheck` 400 from a second
local session is the expected "no scheduled work today" refusal.

| Step (UTC) | Result (verified) |
|---|---|
| 17:54–18:03 Functions | 174 by explicit name (adds `getPlanProjectIdentity`), all succeeded, all ACTIVE; Gemini excluded; inventory = deploy list; Scheduler jobs ENABLED with targets |
| 18:04:58–18:05:25 Hosting | Version `f70696aa40d47d3d`, released 18:05:23Z; live `main.dart.js` byte-identical to the build from `70c16aa` |
| Rules / data | Unchanged; no Firestore or Storage change |

Gemini: still not deployed. Production: Vertex AI API DISABLED, no
dedicated service account — see `JVA_SAFETY_GEMINI_ENABLEMENT_DECISIONS.md`.

Rollback: Hosting → `d2cb36583fb86c52` (ae0d401); functions → redeploy
`ae0d401`.

## 2026-12-02 — Gemini extraction enabled (commits `a04116d`, `14d8a99`)

Owner-approved. Full record: `JVA_SAFETY_GEMINI_ENABLEMENT_DECISIONS.md`
sections 5 and 6. Summary: Vertex AI API enabled; dedicated account
`ai-extraction-runtime` with three custom least-privilege roles and
`logging.logWriter`; model `gemini-3.8-flash` on the US data-residency
endpoint; Firestore rules (server-only usage counter) 19:24:40Z; all 175
functions 19:26–19:34Z with `functions/.env.jva-safety`; the extraction
functions again 19:42–19:44Z; Vertex Data Access audit logs on; USD 20 per
month Vertex budget alert; four log-based metrics; daily cap of 25 runs
per organization. Synthetic production test PASSED (identity proven in the
Vertex audit log). Deny policy NOT applied (needs Deny Admin). Hosting
unchanged (`f70696aa40d47d3d`). No Storage rules change, data deletion or
GitHub push.

## 2026-12-02 — extraction in parts and library videos (commit `4094fab`) — PARTIAL

| Step (UTC) | Result |
|---|---|
| 21:07–21:14 Functions | 178 by explicit name; **172 succeeded** (including `runSafetyPlanAiExtraction` with extraction in parts, and the new `createLibraryVideo`, `getVideoLibrary`, `linkVideoToActivities`). **6 failed** after quota retries while the deploying credentials expired: `closeSafetyFinding`, `completeVideoUpload`, `createScheduleWeek`, `getPlanProjectIdentity`, `raiseSafetyFinding`, `recordSafetyMeeting` — they keep their previous (compatible) code |
| 21:15 Hosting | **NOT deployed** — the Firebase CLI and gcloud credentials had expired ("missing authentication"); the live app is still `f70696aa40d47d3d` |

To finish (after `firebase login --reauth` and `gcloud auth login`):
redeploy those 6 functions by name, then Hosting from the build of
`4094fab`, then verify the inventory and the live bundle.

## 2026-12-03 — Safety Officer verification and full video library (commit `8e278ee`)

| Step | Result |
|---|---|
| Functions | All 181 exports by explicit name with `.env.jva-safety`; **all succeeded** (some after Cloud Run read-quota 429 retries). New: `adoptAllSafetyPlanAiProposals`, `verifyAllSafetyPlanItems`, `getPublishedVideos`, `startSafetyPlanReview`. The 6 functions that failed on 2026-12-02 are now current |
| Hosting | Clean `flutter build web --release`; live `main.dart.js` byte-identical to the build (sha256 prefix `6ee4abd5c6a2fe8f`) |
| Not changed | Storage rules, Firestore rules, IAM, production data |

What changed for users: the Safety Officer can start verifying a draft
(same checks as the Admin's submit), then Verify all from the Transcribed
items section; the video library lists every uploaded video and picks the
sole organization automatically. Inventory checked with
`firebase functions:list` (gcloud credentials expired).

## 2026-12-03 — Safety Plan scroll fix and project/site video folders

Source: working tree based on `e7ddf56` (`r4-p5-completion-legacy-retirement`).
The deployed worktree included the pending Safety Plan, hazard, schedule,
video, and notification changes; it was not a clean-commit deployment.

| Step | Result |
|---|---|
| Verification | Flutter: **1184 tests passed**; `flutter build web --release` succeeded; Functions lint/build succeeded (one lint warning, no errors) |
| Functions | `firebase deploy --only functions,hosting` completed; `firebase functions:list` reports 184 deployed functions, including the schedule and hazard endpoints |
| Hosting | Live release at 19:31:25 EAT on `https://jva-safety.web.app`; HTTP 200; live `main.dart.js` SHA-256 matches the local release bundle: `908044e54ca1275300f48524071988e50bb99d3696dd150dd8a390ea4981487f` |
| Scope exclusions | Firestore rules, Storage rules and production data were not deployed or changed. Firebase CLI ensured required APIs and service identities during Functions deployment; no manual IAM policy edits were made. |

What changed for users: each AI proposal group's expansion state is isolated
from the Safety Plan page's saved scroll offset; Safety Video site workspaces
are nested under their project folder. Hosting-only UI and the matching
Functions were deployed together.

## 2026-12-16 — Scheduling, Stop Work, picture briefings, plan review guide, real weather (commit `42519a4`)

| Step | Result |
|---|---|
| Verification | Flutter: 1,775 tests passed. Server: 1,201 of 1,202 passed on the full run; the one failure was a test expecting old wording, corrected, and its suite then passed 22/22. Firestore rules: 372/372 |
| Functions | All 236 serve the new version. Google quota limits made the first full run fail for 40 functions, and 18 still served the old version after the first retries although Google listed them as active. These were redeployed in groups of three; the last 6 from a clean copy of the commit. Checked in Cloud Run: latest ready revision equals latest created revision for 236 of 236 |
| Hosting | https://jva-safety.web.app; live `main.dart.js` identical to the local build (sha256 prefix `ff64ee8d`). It went live before the last 18 functions were current |
| Google Cloud | The Google Maps Platform Weather API (`weather.googleapis.com`) was enabled on the project |
| Not changed | Firestore rules, Firestore indexes, Storage rules, production data |

## 2026-12-16 — Meeting recorders and 07:00/19:00 reminders (commit `0f7c457`)

| Step | Result |
|---|---|
| Verification | Flutter: 1,775 tests passed. Server: 1,203 passed |
| Functions | The three that use the changed code: `startScheduledMeeting`, `getMyFieldDay`, `sendDailyActivityReminders`, from a clean copy of the commit. Checked: latest ready revision equals latest created; the reminder job runs at `0 7,19 * * *` |
| Hosting | https://jva-safety.web.app; live `main.dart.js` identical to the build (sha256 prefix `4f6e25909edf9d49`) |
| Not changed | Firestore rules and indexes, Storage rules, production data |

## 2026-12-17 — Emergency button, storm watch, editing a sent meeting summary (commit `f62a2ba`)

| Step | Result |
|---|---|
| Verification | Flutter: 1,783 tests passed. Server: 1,210 passed. Storage rules: 56 passed |
| Functions | `recordStopWork`, `authorizeStopWorkResumption`, `getMeetingOversight` and the new `watchForStorms` (runs at `0 6-17 * * *`), from a clean copy of the commit. Latest ready revision equals latest created |
| Hosting | https://jva-safety.web.app; live `main.dart.js` identical to the build (sha256 prefix `af05446ff35a2b57`) |
| Storage rules | Nothing deployed. Checked: the live rules are identical to `storage.rules` and were published on 2026-12-15, so the D2 M1a rules are already live. Earlier notes in this repository that say otherwise are out of date |
| Not changed | Firestore rules and indexes, production data |

## 2026-12-17 — Advisory notes decided first, meeting recording, PIN sign-in, officer titles (commit `351c8ee`)

| Step | Result |
|---|---|
| Verification | Flutter: 1,815 tests passed. Server: 1,251 passed |
| New functions | `setLoginPin`, `trustPinDevice`, `signInWithPin` (runs as the existing Firebase Admin SDK account; no IAM change), `setOfficerTitle`, `decideSafetyPlanAdvisoryNote` |
| Updated functions | `approvePendingAccount`, `listOrganizationUsers`, `changeMembershipRole`, `startScheduledMeeting`, `addMeetingEvidence`, `completeDailySafetyMeeting`, `getSafetyPlanAiExtraction`, `adoptAllSafetyPlanAiProposals`, `resolveSafetyPlanIssue`, `verifyAllSafetyPlanItems`, `completeSafetyPlanReview`, `getSafetyPlanVersionSummary`, `getSafetyPlanReviewQueue`, `getSafetyPlanPublicationQueue`, `onSafetyPlanVersionTransition` |
| Checked | Latest ready revision equals latest created for every us-central1 service; the new functions answer and refuse callers without a sign-in or PIN |
| Deploy note | The clean copy also needs `functions/.env.jva-safety` (not in git), or the AI extraction settings are lost |
| Hosting | https://jva-safety.web.app; live `main.dart.js` identical to the build (sha256 prefix `3ef4b50a86580fa8`) |
| Not changed | Firestore rules and indexes, Storage rules, IAM, production data |

## 2026-12-17 — Workers' PIN on the Foreman's device, incident handover (commit `cd2b69f`)

| Step | Result |
|---|---|
| Verification | Flutter: 1,830 tests passed. Server: 1,265 passed |
| New functions | `getCrewToday`, `startCrewSession`, `endCrewSession`, `setOwnSafetyOfficerName`, `recordIncidentActionsTaken`, `saveIncidentReview`, `addIncidentAttachment`, `removeIncidentAttachment` |
| Updated functions | `getDailyBriefings`, `acknowledgeDailyBriefing`, `getMyPreStartCheck`, `submitPreStartCheck`, `createHazard`, `createIncident`, `setLoginPin`, `completeDailySafetyMeeting`, `publishDailySafetyMeeting` |
| Checked | Latest ready revision equals latest created for these 17 services; each answers and refuses a call without a sign-in |
| Hosting | https://jva-safety.web.app, released 10:32 UTC; live `main.dart.js` identical to the build (sha256 prefix `dc7e60a5d21f37e2`) |
| Not changed | Firestore rules and indexes, Storage rules, IAM, production data |

## 2026-12-17 — Induction confirmed with the worker's own PIN (commit `9c5c007`)

| Step | Result |
|---|---|
| Verification | Flutter: 1,832 tests passed. Server: 1,268 passed |
| Updated functions | `recordAssistedInductionAcknowledgement`, `recordAssistedLearning`, `recordAssistedBriefingAcknowledgement`, `startCrewSession` |
| Checked | Latest ready revision equals latest created for these 4 services; each answers and refuses a call without a sign-in |
| Hosting | https://jva-safety.web.app, released 11:10 UTC; live `main.dart.js` identical to the build (sha256 prefix `617f9eec1ef5829c`) |
| Not changed | Firestore rules and indexes, Storage rules, IAM, production data |

## 2026-12-17 — Pop-up repair, readable reminders, grouped notifications (commit `c31f4fb`)

| Step | Result |
|---|---|
| Verification | Server: 1,272 tests passed. Flutter: full run 1,837 passed and 2 new tests failed on faults in the tests; corrected, then the notifications and core tests passed (195). The full run was not repeated |
| Updated functions | 185, every function whose code reaches the changed notification, reminder, briefing or schedule code. No new or removed functions |
| Checked | Latest ready revision equals latest created for all 250 us-central1 services; a sample of five refuses calls without a sign-in |
| Hosting | https://jva-safety.web.app, released 12:37 UTC; live `main.dart.js` identical to the build (sha256 prefix `868ac6a41ee0e968`) |
| Production data | Owner-approved: two unread test reminders of 2026-12-15 deleted from `organizations/demo/notifications` (one worker, one Foreman). Their event, delivery and history records remain |
| Not changed | Firestore rules and indexes, Storage rules, IAM |
| Not tested | A pop-up on a real phone |
