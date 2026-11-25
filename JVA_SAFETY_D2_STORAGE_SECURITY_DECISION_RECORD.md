# JVA Safety — D2 Storage Security Architecture Decision Record

**Revision:** 6 (first consolidated repository copy)
**Date:** 2026-11-25
**Status:** PROPOSED ARCHITECTURE — NOT APPROVED FOR IMPLEMENTATION BEYOND M1a (LOCAL ONLY)
**Scope:** Firebase Storage access, evidence upload/verification/viewing, IAM identities, legacy evidence migration
**Project:** `jva-safety` (Firebase / Google Cloud)

> **This document authorises nothing.** Creating or revising it does not approve any implementation,
> IAM change, infrastructure change, staging resource, migration, token rotation, deletion or
> deployment. Every milestone, IAM grant and destructive operation requires its own explicit
> owner approval.

---

## Contents

1. [Revision history](#1-revision-history)
2. [How to read this record](#2-how-to-read-this-record)
3. [Current-state Storage findings (S1–S8)](#3-current-state-storage-findings-s1s8)
4. [M1a transitional containment (local only)](#4-m1a-transitional-containment-local-only)
5. [Existing evidence workflows](#5-existing-evidence-workflows)
6. [Proposed evidence architecture](#6-proposed-evidence-architecture)
7. [Upload eligibility options: E1 and E2](#7-upload-eligibility-options-e1-and-e2)
8. [Signed evidence viewing](#8-signed-evidence-viewing)
9. [Offline outbox compatibility and legacy recovery](#9-offline-outbox-compatibility-and-legacy-recovery)
10. [Legacy migration, retention and training compatibility](#10-legacy-migration-retention-and-training-compatibility)
11. [IAM identity architecture](#11-iam-identity-architecture)
12. [U9 production IAM findings (Revision 6)](#12-u9-production-iam-findings-revision-6)
13. [Staging prerequisites and the P1 staging-only IAM trial](#13-staging-prerequisites-and-the-p1-staging-only-iam-trial)
14. [Rollout phases and milestones (M0–M7)](#14-rollout-phases-and-milestones-m0m7)
15. [Decision register (P1–P15, P2a)](#15-decision-register-p1p15-p2a)
16. [Unresolved technical questions (U1–U17)](#16-unresolved-technical-questions-u1u17)
17. [Implementation status and what is not authorised](#17-implementation-status-and-what-is-not-authorised)

---

## 1. Revision history

| Rev | Date | Form | Summary |
|---|---|---|---|
| 1 | 2026-11-24/25 | Read-only investigation, delivered as a conversation reply only | Confirmed D2 exposure; vulnerability register S1–S8; Storage workflow inventory; first remediation options (custom claims, uploader-bound rules + server-generated URLs, fully server-mediated access, cross-service rules). |
| 2 | 2026-11-25 | Conversation only | Corrected the claim that server-generated Firebase download URLs give revocable access; per-category access policy; signed URLs for private evidence; upload/claim protocol; first P1–P9 register; first M0/M1–M7 plan. |
| 3 | 2026-11-25 | Conversation only | Transitional-security honesty for M1 (M1a/M1b split); signer/runtime IAM split; SHA-256 retry integrity; Firestore-authoritative evidence claims; caching/revocation; retention classes A/B/C; P10–P12 added; staging-first release order. |
| 4 | 2026-11-25 | Conversation only | Corrected staging plan (production-compiled builds cannot be pointed at staging); full identity/permission matrix; P8 rollout split into Phases A/B/C; P13 added; evidence-access permission matrix; operational safeguards. |
| 5 | 2026-11-25 | Conversation only | New-evidence Storage rules specification; E1/E2 eligibility options and P14; legacy outbox recovery flow; IAM verification matrix; strengthened M7 checklist; then clarifications: E2 generation precondition, server-side `already-exists` matching, uploader direct-read distinction, training-read change moved from M1a to M6. Accepted by the owner as the architecture baseline. |
| **6** | **2026-11-25** | **This file** | **First consolidated repository copy. Incorporates the completed U9 production IAM audit; adds P15 (default Compute Editor, OPEN — HIGH PRIORITY); qualifies the P11 security rationale; updates P14 with the confirmed service-agent role; expands P1 into two staging configurations; corrects deployment-status wording; records M1a local implementation. No implementation, IAM, infrastructure, staging or deployment change.** |

**Provenance of Revisions 1–5.** Revisions 1–5 were produced as read-only architecture reviews in
prior AI-assisted conversation sessions (Claude Code, with external review relayed by the owner) and
were **never saved as repository files or committed to Git**. Revision 6 reconstructs their
substantive decisions from those conversation records. Exact earlier wording and intra-day
chronology are **reconstructed, not verbatim**; where a detail could not be reconstructed with
confidence it is marked *[requires confirmation]*.

---

## 2. How to read this record

Status labels used throughout:

| Label | Meaning |
|---|---|
| **CONFIRMED** | Established from repository source, local test runs or the U9 read-only production audit. |
| **PROPOSED** | Architecture recommendation; not implemented; not approved. |
| **OPEN** | Owner decision not yet made. |
| **STAGING-VERIFY** | Technical question that can only be settled in a staging project. |
| **NOT AUTHORISED** | Work that must not start without a separate explicit approval. |

Identifier families:

| Prefix | Meaning |
|---|---|
| S1–S8 | Current-state Storage vulnerabilities |
| P1–P15, P2a | Owner decisions |
| U1–U17 | Unresolved technical questions |
| M0–M7 (with M1a/M1b) | Milestones |
| E1, E2 | Upload-eligibility options (see §7) |

**Name collision:** "D2" is the name of this Storage security workstream. Separately, a
corrective-action close-out audit used findings **D1–D9** (D1 = reviewer-set `submittedForReview`
bypass, D2 = this Storage issue, D3 = Foreman organisation-wide reviewer scope, D4 = no reassignment
callable, D5 = append-only evidence history, D6 = hazard assignee site check, D7 = session-refresh UI
limitations, D8 = `managedBy` fallback, D9 = Site Manager suspension hierarchy). Those are referenced
here only where relevant (notably D5 for P6). No other D-numbered items exist.

---

## 3. Current-state Storage findings (S1–S8)

**CONFIRMED** at investigation time against `storage.rules` at HEAD `c4a67c0` (before M1a).

| ID | Severity | Finding |
|---|---|---|
| S1 | High | Cross-organisation access: any Firebase-authenticated account — including pending, rejected and suspended accounts and removed members — could read, **list**, create, overwrite and **delete** files under any `organizations/{orgId}/…` path. Only `request.auth != null` was checked. |
| S2 | High | Firestore privacy boundaries did not apply to files: Workers could list and read incident, inspection and meeting evidence that Firestore rules hide from them. |
| S3 | High | Evidence could be overwritten or deleted after approval (asserted by the pre-M1a rules tests). |
| S4 | Medium | Client-supplied `downloadUrl` / `photoUrl` values are not validated by backend callables (any non-empty string accepted; hazard/incident/inspection accept no `storagePath` at all). |
| S5 | Medium | Firebase download-token URLs are bearer links: served without sign-in and without rules, and usable after membership revocation until the token is rotated. |
| S6 | Low | Training-library files readable by any signed-in user of any organisation; final policy is a product/security decision (P7). |
| S7 | Low | No server-side check that evidence files exist or match; hazard photo paths can collide; failed submissions leave orphan files. |
| S8 | Low | The `storage.rules` header misstated the security model. |

Status after M1a (local only): S1 and S2 **reduced** (no listing, no deletion); S3 **partially
reduced** (deletion blocked, overwrite still possible); S4–S8 **unchanged**. No finding is fully
resolved in production.

---

## 4. M1a transitional containment (local only)

**CONFIRMED — implemented and emulator-tested locally on 2026-11-25. NOT DEPLOYED. NOT COMMITTED.**

Changes (in `storage.rules` and `functions/test/storage.rules.test.js` only):

- Removed the broad `organizations/{organizationId}/{folder}/{rest=**}` wildcard rule entirely.
- Added explicit blocks for the five legacy folders: `hazards`, `incidents`, `inspections`,
  `corrective_actions`, `daily_safety_meetings`. Per folder, signed-in users: `get` allowed;
  `create` and `update` allowed under the existing 25 MB limit; `list` and `delete` denied.
  No content-type or metadata requirements (released clients send none).
- `safety_learning`: client access changed from `read` to `get` (no list); still no client writes.
- `learning_uploads` and the catch-all deny unchanged.
- `organizations/{org}/evidence/**` and unknown organisation folders fall through to deny.

Verification: Storage emulator suite **48/48 passed**; with the pre-M1a rules temporarily
substituted, **16 tests failed** (exactly the new delete/list/unknown-folder/`evidence/`
restrictions), establishing test sensitivity. An independent read-only review found no blocking
defects; non-blocking observations: metadata-only `update` still permitted (closed by M1b);
`{rest=**}` matches zero segments (harmless); exact 25 MB boundary untested for legacy folders.

Limits of M1a: signed-in users (including ineligible accounts) can still `get`, `create` and
overwrite files at **exact** legacy paths in **any** organisation — an acknowledged transitional
condition. Token URLs (S5) unaffected. M1b and later milestones are **NOT AUTHORISED**.

Production deployment of M1a is **NOT AUTHORISED** and is blocked on U8, verification of the rules
currently deployed in production, released-build compatibility evidence, and a separate deploy
approval.

---

## 5. Existing evidence workflows

**CONFIRMED** from repository source.

| Workflow | Existing path | Concern |
|---|---|---|
| Corrective-action evidence | `organizations/{org}/corrective_actions/{actionId}/{ts}_{name}` | `storagePath` prefix checked; `downloadUrl` accepted as any non-empty string. |
| Hazard photos | `organizations/{org}/hazards/{hazardId}/{name}` | `photoUrl` unvalidated; no `storagePath`; name collisions possible. |
| Incident photos | `organizations/{org}/incidents/{incidentId}/{name}` | `photoUrl` unvalidated; no `storagePath`. |
| Inspection photos | `organizations/{org}/inspections/{id}/{ts}_{name}` | `photoUrl` unvalidated (length limit only). |
| Meeting evidence | `organizations/{org}/daily_safety_meetings/{mid}/{eid}/{name}` | `storagePath` prefix checked; `downloadUrl` unvalidated. |
| Training library | `organizations/{org}/safety_learning/{id}/{name}` | Published server-side with a server-built token URL; opened via the stored URL (no client SDK reads in current source). |
| Learning uploads | `learning_uploads/{uid}/{id}/{file}` | Owner-only staging, create-only, type/size checked, then published server-side. |

Display: all evidence is shown with `Image.network(downloadUrl)`. Only hazard and incident reports
are queued with photos in the offline outbox. A GET/HEAD CORS policy for the default bucket is
documented in `storage.cors.json` (commit `4ee2b97`).

---

## 6. Proposed evidence architecture

**PROPOSED — not implemented, not approved.**

### 6.1 Immutable evidence objects

```
organizations/{orgId}/evidence/{kind}/{recordId}/{uploaderUid}/{objectId}
kind ∈ {correctiveActions, hazards, incidents, inspections, meetings}
objectId = {clientUuid}.{ext}   (meetings: {evidenceId}_{clientUuid}.{ext})
```

Principles:

- Unique UUID object ids; create-only; never overwritten, updated or deleted by clients.
- Uploader-bound: path `{uploaderUid}` and `customMetadata.uploadedBy` equal the caller.
- Client supplies `customMetadata.sha256` (64 lowercase hex) computed over the exact bytes.
- The claiming callable accepts **`storagePath` only, never a URL**, and verifies: caller identity;
  active account and membership (existing per-callable eligibility checks); expected organisation,
  kind and record path; object existence; `uploadedBy`; content type; size; and SHA-256 recomputed
  server-side from the downloaded bytes (matching both metadata and the callable argument).
- **Firestore is authoritative:** `organizations/{org}/evidence_claims/{sha256(storagePath)}` is
  written in the **same Firestore transaction** as the evidence-record update. A Storage `claimedBy`
  metadata marker is secondary and repaired by a sweep. Storage metadata and Firestore are **not**
  one atomic transaction and the design does not depend on them being so.
- Same caller + record + uploader + hash retry → idempotent success. Claim for a different record,
  uploader or organisation → refused with an identical opaque message.
- No client-supplied download URL is ever trusted as proof of an evidence object.

### 6.2 Evidence categories

Five private operational categories: incidents, inspections, daily safety meeting evidence,
corrective actions, hazards. Training content is a separate category governed by P7.

### 6.3 Proposed access matrix (mirrors current Firestore read rules)

| Category | Who may view | Record-level condition |
|---|---|---|
| Incident | Active Admin; Safety Officer (`siteIds` empty or missing); active member with membership role `admin`, `siteManager` or `foreman`; the reporter | Reporter only while still an active member and `reportedByUid == uid` |
| Inspection | Active Admin; Safety Officer; active member with role `admin`, `siteManager` or `foreman` | None (Foremen organisation-wide, preserved — see D3) |
| Meeting evidence | Active Admin; Safety Officer; active Site Manager; the meeting's Foreman | `meeting.foremanId == uid` for Foremen |
| Corrective-action evidence | Active Admin; any active organisation member | None today — **P2a OPEN** |
| Hazard evidence | Active Admin; any active organisation member | None today — **P2a OPEN** |
| Published training | Separate mechanism (P7) | — |

Active membership alone is never sufficient. A single shared role-matrix test fixture must run
against both the Firestore rules emulator and the access callable. Known parity cases requiring
tests: Safety Officer with `siteIds: null` vs missing vs non-empty; membership role `admin` vs
platform Admin; suspended reporter; meeting Foreman vs another Foreman.

### 6.4 Proposed Storage rules for new evidence

| Operation | Proposed rule |
|---|---|
| `get` | Denied to every client, uploader included (engineering recommendation). Fallback if the owner keeps it (recorded against P14): uploader-only `get` on their own uid path. |
| `list` | Denied. |
| `create` | Only when signed in, path uid == `request.auth.uid`, `resource == null`, `uploadedBy` == uid, `sha256` matches `^[0-9a-f]{64}$`, allowed content type (images; PDF only for `meetings`), `0 < size < 25 MB`, kind in the five values, **and** the eligibility condition of E1 — or no client create at all under E2. |
| `update`, `delete` | Denied (server writes metadata with the Admin SDK). |
| Everything else | Catch-all deny. |

A deny never overrides a matching allow in Firebase Storage rules; safety depends on no broader
block matching the evidence path (the reason M1a removed the wildcard). If P11 is rejected, the
evidence block lives in `storage.rules` alongside the explicit legacy blocks; if accepted, it lives
in a separate rules file for the evidence bucket.

---

## 7. Upload eligibility options: E1 and E2

Storage rules cannot establish account or membership eligibility from `request.auth` alone. **P14
is OPEN; neither option is selected.**

### E1 — Firestore lookups in Storage Security Rules

- Rules use `firestore.get()` on the caller's profile and membership (and, where the record exists,
  the corrective action's `assignedTo`, meeting `foremanId`, inspection `inspectorUid`). Hazards and
  incidents have no record at upload time; only active membership can be checked; the site check
  stays at claim time.
- Firebase SDK uploads and the existing outbox retry behaviour are preserved.
- Requires the Firebase Storage service agent's Firestore rules role — **CONFIRMED granted in
  production by U9** (§12).
- **STAGING-VERIFY (U10):** whether lookups actually work, the cause of the historical production
  403 recorded in the `storage.rules` header, lookup limits, latency and cost.

### E2 — Server-issued signed V4 PUT URLs

- A callable checks eligibility and returns a signed PUT URL for one exact new UUID path; clients
  have no Storage `create` permission at all.
- Required signed headers: `x-goog-if-generation-match: 0` (create-only), `content-type`,
  `x-goog-content-length-range`, `x-goog-meta-uploadedby`, `x-goog-meta-sha256`, optionally
  `content-md5`. URL lifetime ≤ 15 minutes.
- Signer holds `storage.objects.create` but not `storage.objects.delete`.
- Requires the P1 signing identities, web CORS for PUT, an HTTP client dependency (P10), and
  changes to the SDK-based upload/outbox handling; URLs must be obtained when online.
- Documented Cloud Storage behaviour relied on (from external review of Google Cloud documentation;
  **not verified in a JVA environment**): `x-goog-if-generation-match: 0` is a valid XML API
  precondition and an existing object should yield HTTP 412; overwriting an object requires both
  `storage.objects.create` and `storage.objects.delete`; `x-goog-content-length-range` is a valid PUT
  header with an inclusive range. **STAGING-VERIFY: U11, U14.**

E3 (rules check sign-in only; server refuses to claim) is **not acceptable on its own**.

---

## 8. Signed evidence viewing

**PROPOSED.** A callable `getEvidenceAccessUrls({organizationId, recordType, recordId})`:

1. Re-reads the caller's account status and membership on **every** request (no server cache).
2. Loads the record and applies the §6.3 check for that category.
3. Takes `storagePath`s from the stored record only (never from the client), checks each sits under
   the record's own prefix and is claimed.
4. Issues V4 signed GET URLs with a **10-minute** lifetime (P3) and returns `expiresAt`.
5. Fails closed — never falls back to a token URL.

Client behaviour: refresh 60 s before expiry only while the screen is visible; one retry on a load
error; URL and image caches in memory only, cleared on sign-out or organisation switch; evidence
objects carry `Cache-Control: private, no-store, max-age=0`; signed URLs redacted from all logs,
telemetry and outbox error strings. Revocation stops **future** URLs immediately; already-issued
URLs remain valid until expiry; images already on screen stay until the screen closes. Viewing is
online-only (P4). A Firebase download-token URL is **never** treated as revocable access control.

This mechanism does **not** exist in production or in local application code.

---

## 9. Offline outbox compatibility and legacy recovery

**CONFIRMED current behaviour:** the outbox stores the Storage path at enqueue time; after a
successful upload it discards the photo bytes and keeps the URL; it **drops** an item when the
server answers `already-exists`; it keeps items with an error for other refusals; users can remove
an item after a confirmation.

**PROPOSED (M3), with server-side requirements recorded for M2:**

- Never discard a queued item until the new-protocol submission has succeeded.
- New items carry a client-generated UUID `clientSubmissionId`; legacy v1 items use their entry id
  combined with the uid.
- **M2 requirement:** the server — not the client — decides `matched` / `mismatch` /
  `unverifiable` when a record with the pre-allocated id already exists, comparing organisation,
  document id, `reportedByUid`, and `clientSubmissionId` (or, for records created by old clients,
  `siteId`, `kind`/`category` or `type`/`occurredAt`, and exact `description`). Record existence alone
  never proves delivery. Mismatch or unverifiable → keep the item in "Needs reconciliation" with a
  reference code for human-assisted recovery.
- **M2 requirement:** make `createHazard` / `createIncident` creation atomic (`.create()` or a
  transaction); they currently check-then-set.
- Phase C refusals must use `failed-precondition`, never `already-exists` (old outboxes drop items
  on `already-exists`).

Legacy item recovery cases: **A/B** photo bytes present → hash and upload to a new UUID path;
**C** bytes discarded, old URL present → validate the URL (https, `firebasestorage.googleapis.com`,
configured bucket, decoded path exactly `organizations/{org}/{hazards|incidents}/{recordId}/{file}`
matching the queued item) and read the object **by path through the SDK** (never fetch the URL);
**D** object unreadable → "needs help", keep item; **E** URL invalid/external → never fetched, "needs
help", keep item. D/E use human-assisted recovery via `legacy-inventory` with an audit entry.
Old-folder `get` must remain until recovery completes (an M7 precondition). U13 and U15 remain open.

---

## 10. Legacy migration, retention and training compatibility

**PROPOSED (M5/M6/M7).**

- Read-only legacy inventory (staging dry run first); URL-to-path matching; organisation and record
  association checks; integrity classes `VERIFIED`, `PATH_MISMATCH`, `EXTERNAL`, `MISSING`,
  `TOKEN_MISMATCH`; additive `storagePath` and `integrity` fields only (P9).
- Retention classes: **A** new-style uploads never claimed → quarantine with manifest and SHA-256
  check, possible deletion after the P5 safeguards; **B** legacy files with no known reference →
  kept in place, never moved or deleted automatically; **C** referenced historical evidence → kept
  in place, never moved, overwritten or deleted.
- Token rotation for private historical evidence only by approved category, after signed-URL
  delivery is live; **irreversible** for links; each run separately approved.
- Training: published training keeps organisation-specific token URLs under a signed risk
  acceptance (P7); closing client `get` on `safety_learning` moved to M6, after U16.
- **No** migration date, retention period or minimum app version has been decided. No
  minimum-app-version gate exists or has been approved. P8 cutoff, P12 timing and U16 remain open.

---

## 11. IAM identity architecture

**PROPOSED. None of these identities exists.**

| Identity | Purpose | Proposed permissions (scope) | Must not have |
|---|---|---|---|
| `evidence-access-runtime` | Runs the access callable | Firestore read (project); custom role with only `iam.serviceAccounts.signBlob` **on the signer only** | Any Storage permission; Firestore write |
| `evidence-signer` | Identity of signed URLs; runs no code | `storage.objects.get` (+ `create` under E2) on evidence objects | list, update, delete; Firestore; IAM |
| `evidence-claim-runtime` | The five claiming callables | Firestore read/write; `storage.objects.get`, `update` on evidence | create, delete, list; signBlob |
| `evidence-sweeper` | Claim-marker repair | Firestore read; `list`, `get`, `update` on evidence | create, delete |
| `evidence-quarantine` | Move unclaimed class-A uploads | `list`, `get`; `create` in `quarantine/`; `delete` in evidence prefix after verified copy | delete in `quarantine/` |
| `evidence-retention-deleter` | Delete aged quarantine objects (off by default) | `list`, `get`, `delete` in `quarantine/` only | anything else |
| `evidence-restore` | Restore from quarantine | `get` on `quarantine/`; `create`, `update` on evidence | delete |
| `legacy-inventory` | Read-only inventory | Firestore read; default bucket `get`, `list` | any write |
| `legacy-migrator` | Additive Firestore fields; assisted recovery | Firestore read/write | any Storage write |
| `legacy-token-rotator` | Per-category token rotation | default bucket `get`, `update` | create, delete |

Sweeper, quarantine, retention, restore and legacy identities are deferred to their milestones
(M2/M5). Operators run scripts by time-limited impersonation with audit entries. Folder-scoped IAM
Conditions (U3), signBlob-only impersonation (U4) and new-bucket linking (U12) are STAGING-VERIFY.
Cloud Storage `list` is evaluated against the bucket, so prefix conditions are not expected to
constrain what a listing reveals (U3).

**Effectiveness caveat (from U9, §12):** while the existing functions run as an identity holding
project-wide `roles/editor`, these dedicated identities give least privilege **for the evidence
functions only**; they do **not** isolate evidence from the rest of the backend. See P15.

---

## 12. U9 production IAM findings (Revision 6)

**Audit:** read-only, 2026-11-25. Active account `infojvalmacis@gmail.com`; active project
`jva-safety`. Four approved checks (A–D) all succeeded (exit 0). No IAM or resource changes; no
application data accessed.

### 12.1 Evidence (CONFIRMED)

**A — default Compute service account** (project number `585202248724`):
`585202248724-compute@developer.gserviceaccount.com` holds project-level `roles/editor`,
`roles/eventarc.eventReceiver`, `roles/run.invoker`. It holds **Editor, not Owner**.

**B — deployed functions:** 109 listed; **all 109** run as the default Compute service account; no
function uses a separate runtime identity. Local source exports 110; `changeMembershipRole` is the
only local export absent from the deployed inventory. `functions/src/index.ts` sets no
`serviceAccount` override. Evidence-related deployed functions include `createHazard`,
`createIncident`, `recordInspectionItem`, `addMeetingEvidence`, `submitCorrectiveActionForReview`,
`publishLearningUpload`, `deleteSafetyLearning`, `finishPendingLearningDeletions`.

**C — `gs://jva-safety.firebasestorage.app` IAM policy:**
`roles/storage.legacyBucketOwner` → `projectEditor:jva-safety`, `projectOwner:jva-safety`;
`roles/storage.legacyBucketReader` → `projectViewer:jva-safety`. No `allUsers` or
`allAuthenticatedUsers` binding. These are legacy convenience bindings, not service-account-specific
bindings; the default Compute account's Storage reach comes from its project-level Editor role.

**D — Firebase Storage service agent:**
`service-585202248724@gcp-sa-firebasestorage.iam.gserviceaccount.com` holds
`roles/firebaserules.firestoreServiceAgent` and `roles/firebasestorage.serviceAgent`. The Firestore
rules role required for E1 **is granted**. This does **not** prove E1 lookups work.

### 12.2 Audit limitations (not established by U9)

1. When the Firestore rules service-agent role was granted (so the historical 403 is unexplained).
2. Whether the default bucket has uniform bucket-level access enabled (tracked under U3).
3. Whether removing Editor from the default Compute account would break function runtime or
   deployment/build processes (U17).
4. The complete set of human and service-account principals on the project.
5. The exact effective permission of every principal on every object.

### 12.3 Architectural conclusions

1. All deployed functions share one identity, and it holds project-wide Editor.
2. Project-level Editor gives broad Storage (all buckets in the project) and Firestore capabilities.
3. Dedicated evidence identities alone cannot isolate evidence from other functions that keep the
   default Compute Editor identity.
4. A separate evidence bucket alone cannot provide that isolation while project-wide Editor remains.
5. Identity separation remains valuable for least privilege, but must not be represented as a
   complete current security boundary.
6. The service-agent grant makes E1 worth testing; the historical production 403 remains unexplained.

### 12.4 Deployment-status wording (corrected)

An earlier conversation report overstated that "the production backend predates the 2026-11-24
commits". The accurate position:

- `changeMembershipRole` was absent from the deployed function inventory at the time of U9.
- The source revision running behind the other 109 deployed function names is **not established**;
  functions can be redeployed without changing their names.
- Local implementation of the corrective-action hardening and D1 does not establish whether either
  is deployed; production status must be verified independently.
- **U8 (release baseline) remains OPEN.**

---

## 13. Staging prerequisites and the P1 staging-only IAM trial

**P1 is OPEN. No staging IAM change may occur without explicit owner approval.**

### 13.1 Staging prerequisites (M0)

Every current build is compiled against production (`lib/firebase_options.dart`,
`android/app/google-services.json`); a Firebase CLI alias cannot redirect a released build.
Required: a separate staging Firebase project (U1, owner action); staging Android/web app
registrations and configuration; a staging build of the **verified released commit** (U8) that
changes only the Firebase target; synthetic users, organisations and evidence only — no production
data ever copied; a visible STAGING banner and start-up assertions on project id and bucket; staging
deploy scripts that require the staging project explicitly; cleanup limited to the staging project.

### 13.2 Trial boundary (unchanged)

Staging project only. No production IAM changes; no production keys or credentials created or
modified; no time-unlimited human access; no production bucket or rules modifications. The trial
ends with a written findings report; production IAM requires separate approval.

### 13.3 Configuration A — production-equivalent baseline

- Staging default Compute service account with project-level `roles/editor`.
- Staging Firebase Storage service agent with `roles/firebaserules.firestoreServiceAgent`.
- Equivalent Storage-to-Firestore membership lookup design.
- Reproduce the historical E1 403 scenario. Purpose: establish whether E1 works under the same
  relevant grants as production (U10).

### 13.4 Configuration B — least-privilege experiment

- Run evidence-related functions under dedicated runtime identities (§11).
- Identify the permissions those functions actually need; remove broad Editor from the **test**
  runtime identity only after granting them.
- Test non-evidence functions separately to establish their requirements and migration implications;
  do not assume all 109 functions can be migrated in one step.
- Separate runtime permissions from deployment/build permissions.
- Verify whether identity separation gives genuine evidence isolation.
- Test rollback.

### 13.5 Items the trial must cover

U3 (IAM Conditions, list scope, default-bucket uniform access status), U4 (signBlob-only
impersonation), U5 (Cache-Control, CORS), U10 (E1 lookups), U11 and U14 (signed PUT size/checksum and
generation precondition, if E2 is trialled), U12 (separate bucket linking and service agent), U15
(duplicate-submission matching), U16 (released-build training reads), U17 (least-privilege runtime
and deployment/build requirements).

---

## 14. Rollout phases and milestones (M0–M7)

**Protocol phases (P8):** **Phase A** observation — server accepts both protocols and counts legacy
requests (presence of `photoUrl`/`downloadUrl`, an old-style path, or `protocol ≠ 2`; missing
`clientVersion` = "unversioned"; users counted via daily-rotated HMAC'd uids; no paths, URLs, tokens
or device ids); **Phase B** readiness — M3 live on web and Android, `protocol: 2` adopted, legacy
recovery queue drained, owner threshold met, owner approval; **Phase C** enforcement — server refuses
the legacy protocol with `failed-precondition` and an update message. Server protocol cutoff (P8) and
Storage-rule removal (M1b, M7) are separate controls.

| Milestone | Scope | Depends on | Status |
|---|---|---|---|
| M0 | Staging project, staging build of the released commit, synthetic data | U1, U8 | OPEN — not started |
| M1a | Explicit legacy folder rules, no list/delete; `safety_learning` get-only | — | **Implemented and tested locally; not deployed; not committed.** Production deploy NOT AUTHORISED (U8, live-rules check, compatibility evidence, separate approval) |
| M1b | Deny `update` on legacy folders | Phase B evidence, P12 | NOT AUTHORISED |
| M2 | Shared server evidence validation; new evidence rules block; claim transaction; Phase A metrics; atomic hazard/incident creation; server-side `already-exists` matching | M1a, P14, P11, P10, P13, **P15**, U17 | NOT AUTHORISED — **not ready merely because U9 is resolved** |
| M3 | Client upload protocol and outbox v2 with legacy recovery | M2 | NOT AUTHORISED |
| M4 | Controlled evidence access (signed GET URLs) | M2, M3, P1 (staging then separate production IAM) | NOT AUTHORISED; does not revoke legacy token URLs |
| Phase C | Server refusal of legacy protocol | Phase B, P8 | NOT AUTHORISED |
| M5 | Legacy inventory, additive migration, quarantine, per-category token rotation | M4, P5, P9 | NOT AUTHORISED; rotation and deletion irreversible, approved per run |
| M6 | Training policy; close `safety_learning` client `get` | P7, U16 | NOT AUTHORISED |
| M7 | Remove remaining legacy client access; full security verification | Phase C, recovery complete, M5 rotation, M7 checklist | NOT AUTHORISED |

**M7 completion requires all of the following to be verified** (D2 is not resolved while any remains
unverified): eligible uploads succeed and ineligible ones are refused; clients cannot overwrite,
update, delete, list or read others' new evidence; foreign uid/organisation paths refused; hash
mismatch blocks claims; claimed objects cannot be re-claimed elsewhere; only the access callable
issues private evidence URLs and no new evidence carries download tokens; cross-organisation and
ineligible users receive no URLs; the shared role matrix passes for rules and callable; URLs expire
within the approved lifetime; caches clear on sign-out/organisation switch; no signed URL or token in
logs or telemetry; legacy client access removed; legacy protocol refused; private historical token
URLs rotated per approved category; outbox recovery reconciled; no referenced historical evidence
moved or deleted without approval; quarantine restore verified; a claimed object without a Storage
marker is never quarantined or deleted. Training links remain bearer URLs under the signed P7 risk
acceptance and are not protected by the signed-URL mechanism.

---

## 15. Decision register (P1–P15, P2a)

All items are **PROPOSED or OPEN**. None has been formally approved by the product owner.

| ID | Decision | Proposed default / note | Status |
|---|---|---|---|
| P1 | Staging-only IAM trial | Configurations A and B (§13); production IAM requires separate approval | OPEN |
| P2 | Delivery of hazard and corrective-action evidence | Signed URLs | PROPOSED |
| P2a | Further restrict viewing of hazard and corrective-action evidence | No change from current Firestore policy | OPEN |
| P3 | Signed-URL lifetime | 10 minutes | PROPOSED |
| P4 | Offline evidence viewing | Online only; offline capture/reporting kept | PROPOSED |
| P5 | Retention | A: quarantine, possible deletion after 30 days with safeguards; B and C kept | PROPOSED |
| P6 | Evidence reuse | Same action only, append-only history; **depends on D5** | PROPOSED (blocked on D5) |
| P7 | Training links | Keep organisation-specific token URLs; no shared library; **signed risk acceptance required** | OPEN (signature required) |
| P8 | Legacy protocol cutoff | Phases A–C; threshold, date and unversioned handling undecided | OPEN |
| P9 | Record fields | Additive `storagePath` and `integrity`, plus review-screen warning | PROPOSED |
| P10 | Direct dependencies | `crypto` (Flutter), `google-auth-library` (Functions), HTTP client under E2 | PROPOSED |
| P11 | Separate evidence bucket | Recommended for evidence-specific IAM scope, list scope, independent CORS/retention/lifecycle, cleaner inventory and migration. **Qualified by U9:** project-level Editor reaches all buckets, so a separate bucket alone does not isolate evidence from the default Compute identity. Location not chosen; data residency, latency, cost and supported regions must be verified. | OPEN |
| P12 | M1b timing | After legacy-protocol uploads fall below an owner threshold | OPEN |
| P13 | Protocol telemetry | 90 days, Admin ops only, minimal fields, recovery counts | PROPOSED |
| P14 | Upload eligibility mechanism | E1 or E2 (§7). U9 confirms the E1 service-agent role is granted; E1 remains unproven; the historical 403 is unexplained; limits/latency/cost unknown. Uploader direct-read fallback recorded here. | OPEN |
| **P15** | **Default Compute service account: project-wide Editor role and least-privilege remediation** | See below | **OPEN — HIGH PRIORITY** |

### P15 — detail

- All 109 deployed functions share `585202248724-compute@developer.gserviceaccount.com`, which holds
  project-level `roles/editor`.
- Separate evidence runtime identities do not provide meaningful isolation from other functions while
  those functions keep project-wide Editor; a separate evidence bucket does not either.
- Identity separation still has value for per-function least privilege and future architecture, but
  must not be presented as a complete security boundary under the current grant.

Options to evaluate (**none approved**):

1. Move functions to appropriately scoped runtime identities.
2. Remove project-wide Editor from the default Compute account after establishing and granting the
   required least-privilege permissions.
3. IAM deny policies — only after a separate feasibility and impact assessment; not recommended
   without it.

Resolution requires staging evidence (Configuration B, U17) on: the permissions existing functions
actually need; whether deployment/build relies on the Editor grant; which identities the evidence
functions should use; how other functions migrate away from broad privilege; whether the result gives
genuine evidence isolation; and how rollback works if a function or deployment fails.
**No production identity or IAM change is authorised.**

---

## 16. Unresolved technical questions (U1–U17)

| ID | Question | Status |
|---|---|---|
| U1 | Staging Firebase project does not exist (owner action) | OPEN |
| U2 | No inventory of deployed app versions; needs `clientVersion` reporting (M3) | OPEN |
| U3 | IAM Condition syntax/prefix behaviour; `list` not prefix-constrainable; uniform bucket-level access requirement; **default bucket's current uniform-access status** | OPEN — STAGING-VERIFY |
| U4 | signBlob-only signing through impersonated credentials, or `getAccessToken` also needed | OPEN — STAGING-VERIFY |
| U5 | `Cache-Control` on signed-URL responses; bucket CORS for web (GET; PUT under E2) | OPEN — STAGING-VERIFY |
| U6 | D5 append-only evidence history (needed by P6) | OPEN |
| U7 | P7 risk acceptance signature | OPEN |
| U8 | Release baseline. Web: last deploy from the development machine (2026-11-16 ~15:29 +0300) used local build files consistent with commit `cd5d6d8` — medium confidence for that deploy, unverified for what is live. Android: source commit unknown; no APK artefact in the repository; every build reports `1.0.0+1`. | OPEN |
| U9 | Default Compute service account roles and deployed function identities | **RESOLVED 2026-11-25** — see §12: all 109 deployed functions run as `585202248724-compute@developer.gserviceaccount.com` with project-level `roles/editor` (plus `eventarc.eventReceiver`, `run.invoker`); Storage service agent holds `firebaserules.firestoreServiceAgent` and `firebasestorage.serviceAgent`. Role grants confirmed; E1 behaviour untested. |
| U10 | Whether E1 cross-service lookups work (cause of historical 403, limits, latency, cost) | OPEN — STAGING-VERIFY |
| U11 | Whether signed PUT URLs enforce size range and checksum (E2) | OPEN — STAGING-VERIFY |
| U12 | Linking a new bucket to Firebase and granting its service agent access | OPEN — STAGING-VERIFY |
| U13 | Product wording and support process for "needs help" recovery items | OPEN |
| U14 | Signed PUT `x-goog-if-generation-match: 0` create-only behaviour (E2) | OPEN — STAGING-VERIFY |
| U15 | Duplicate-submission matching (`matched`/`mismatch`/`unverifiable`) incl. old-APK replay and concurrent creates | OPEN — emulator + STAGING-VERIFY |
| U16 | Released builds read training files only via token URLs (no SDK `get`/`list` on `safety_learning`) | OPEN — needs U8 |
| **U17** | **Least-privilege runtime permissions of the existing functions, and whether deployment/build depends on the default Compute Editor grant (supports P15)** | **OPEN — STAGING-VERIFY** |

---

## 17. Implementation status and what is not authorised

**CONFIRMED status at Revision 6:**

- M1a: implemented and emulator-tested locally only; **not deployed; not committed**.
- M1b: not approved. M2–M7: **not approved; not started**.
- P1 not approved; U1 staging project not created; no staging IAM trial has occurred.
- No production IAM change has occurred; no evidence bucket and no evidence identities exist.
- E1 has not been tested; E2 has not been tested.
- Production deployment status of the local corrective-action hardening and D1 work is unverified.

**NOT AUTHORISED by this document:** any milestone beyond local M1a; deployment of M1a; staging
project creation or staging IAM changes; any production IAM, bucket, rules, CORS or configuration
change; evidence migration, token rotation, quarantine or deletion; changes to the default Compute
service account.

**Next decisions for the owner (in order):** P15 framing and inclusion in staging planning; U1
(create staging project); P1 (approve the staging-only trial with Configurations A and B); then,
from trial evidence, P14 and P11; only then any M2 approval.
