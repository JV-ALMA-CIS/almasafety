# JVA Safety — D2 Storage Security Architecture Decision Record

**Revision:** 25 (supersedes Revision 24 as the current working record)
**Date:** 2026-11-25
**Status:** PROPOSED ARCHITECTURE — NOT APPROVED FOR IMPLEMENTATION BEYOND M1a (LOCAL ONLY)
**Supersedes:** `JVA_SAFETY_D2_STORAGE_SECURITY_DECISION_RECORD_REVISION_24.md` (Revision 24).
Revisions 24, 23, 22, 21, 20, 19, 18, 17, 16, 15, 14, 13, 12, 11, 10, 9, 8 and 7 and
`JVA_SAFETY_D2_STORAGE_SECURITY_DECISION_RECORD.md` (Revision 6) are preserved unchanged as
historical records.
**Scope:** Firebase Storage access, evidence upload/verification/viewing, IAM identities, legacy evidence migration
**Project:** `jva-safety` (Firebase / Google Cloud)

> **This document authorises nothing.** Revision 25 is a documentation-only update. It authorises no
> IAM or service-account change; no Firebase or Storage change; no bucket or project creation; no
> staging or production configuration; no application implementation (including M2); no Git
> staging, commit or push; no migration, token rotation or deletion; and no deployment. No proposed
> identity has been created. Every milestone, IAM grant and destructive operation requires its own
> explicit owner approval of the type defined in §14.1.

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
15. [Decision register (P1–P18, P2a)](#15-decision-register-p1p18-p2a)
16. [Unresolved technical questions (U1–U21)](#16-unresolved-technical-questions-u1u21)
17. [Implementation status and what is not authorised](#17-implementation-status-and-what-is-not-authorised)
18. [Release baseline and production security findings (Revision 20)](#18-release-baseline-and-production-security-findings-revision-20)

---

## 1. Revision history

| Label | Date | Form | Summary |
|---|---|---|---|
| Investigation report (pre-revision; not a numbered revision) | 2026-11-25 | Read-only investigation, delivered as a conversation reply only | Confirmed D2 exposure; vulnerability register S1–S8; Storage workflow inventory; first remediation options (custom claims, uploader-bound rules + server-generated URLs, fully server-mediated access, cross-service rules). |
| 1 — "blueprint" | 2026-11-25 | Conversation only | Corrected the claim that server-generated Firebase download URLs give revocable access; per-category access policy; signed URLs for private evidence; upload/claim protocol; first P1–P9 register; first M1–M7 plan. |
| 2 — "final revision" | 2026-11-25 | Conversation only | Introduced M0 (staging) and the M1a/M1b split; signer/runtime IAM split; separate evidence bucket (P11); SHA-256 retry integrity; Firestore-authoritative evidence claims; caching/revocation; retention classes A/B/C; P10–P12; staging-first release order. |
| 3 — reply titled "Revision 3" | 2026-11-25 | Conversation only | Corrected staging plan (production-compiled builds cannot be pointed at staging); full identity/permission matrix; P8 rollout split into Phases A/B/C; P13; evidence-access permission matrix; operational safeguards. |
| 4 — reply titled "Revision 4" | 2026-11-25 | Conversation only | New-evidence Storage rules specification; E1/E2 eligibility options and P14; legacy outbox recovery flow; IAM verification matrix; strengthened M7 checklist. |
| 5 — reply titled "Revision 5 clarifications" | 2026-11-25 | Conversation only | E2 generation precondition; server-side `already-exists` matching; uploader direct-read distinction; training-read change moved from M1a to M6. Accepted by the owner as the architecture baseline. |
| 6 | 2026-11-25 | Repository file `JVA_SAFETY_D2_STORAGE_SECURITY_DECISION_RECORD.md` (preserved unchanged) | First reconstructed repository decision record. Incorporated the U9 production IAM audit; added P15; qualified P11; updated P14; expanded P1 into Configurations A and B; corrected deployment-status wording; recorded M1a local implementation. |
| **7** | **2026-11-25** | **`…_REVISION_7.md` (preserved unchanged)** | **Corrections from the independent Revision 6 audit: revision numbering and dates (§1); legacy-evidence viewing between M4 and M5 (§8, §14); E2 upload-issuer identity and E2-only dependencies (§11, §14); definition of evidence isolation for Configuration B (§13.4); access-matrix qualifiers (§6.3); M1a effect on S6/S8 (§3); historical E1 403 traceability (§13.3, §17); Editor statement qualified (§12.3); P15/M2 gating recorded as owner decision P16. Documentation only; no status changed except where a correction required clarification.** |
| **8** | **2026-11-25** | **`…_REVISION_8.md` (preserved unchanged)** | **Targeted corrections: E2 signer named as `evidence-upload-signer` (§7, §11); approval types separated and M2 production-identity requirements mapped per E1/E2, with sweeper timing (§11.1, §14.1, §14 M2); strict legacy URL/path canonicalisation and its status as a critical, staging-verified boundary (§8); E2 signed-PUT acceptance tests (§13.6, U11, U14). Documentation only; no decision or verification item closed.** |
| **9** | **2026-11-25** | **`…_REVISION_9.md` (preserved unchanged)** | **Consistent rejection of all percent characters in canonical legacy object names, whether derived from `photoUrl` or stored `storagePath` (§8); explicit staging acceptance cases added (§13.6). Documentation only; no decision or verification item closed.** |
| **10** | **2026-11-25** | **`…_REVISION_10.md` (preserved unchanged)** | **Corrected the §13.6 URL-encoded literal-percent test example to encode the space as `%20`, making the example a valid encoded URL path and explicitly documenting its single-decoding result. Documentation only; no decision or verification item closed.** |
| **11** | **2026-11-25** | **`…_REVISION_11.md` (preserved unchanged)** | **Aligned §9 legacy outbox recovery case C with §8 strict URL parsing and canonical path validation, including explicit client-side validation versus Storage Rules authorisation distinction; corrected the Revision 9 historical filename label in the revision history. Documentation only; no decision or verification item closed.** |
| **12** | **2026-11-25** | **`…_REVISION_12.md` (preserved unchanged)** | **Two §9 case C wording fixes from review: requirement 7 no longer calls local context "trusted" — queued identifiers must match the signed-in user and are used only to build the expected path, never as authorisation; added that a successful validation is never cached as an access decision and every SDK read is evaluated by the current Storage Rules. Documentation only; no decision or verification item closed.** |
| **13** | **2026-11-25** | **`…_REVISION_13.md` (preserved unchanged)** | **Corrected the §9 case C security qualification so it no longer implies membership-aware revocation: access restrictions and revocations take effect only to the extent the current Storage Rules enforce them, and the M1a legacy `get` rules do not check membership or record access; clarified that matching the queued item's uid does not validate its organisation or record identifiers; added U18 (legacy-rule membership/revocation verification) to the staging requirements. Documentation only; no decision or verification item closed.** |
| **14** | **2026-11-25** | **`…_REVISION_14.md` (preserved unchanged)** | **Editorial: moved the §9 case C failure-handling sentence out of the "Limitation under the current rules" paragraph into its own "Failure handling" paragraph, so it reads as applying to case C generally. Wording unchanged. Documentation only; no decision or verification item closed.** |
| **15** | **2026-11-25** | **`…_REVISION_15.md` (preserved unchanged)** | **§9: separated human-assisted recovery responsibilities — `legacy-inventory` (read-only discovery) versus `legacy-migrator` (approved Firestore reconciliation and attachment), and made explicit that attaching a Firestore reference is distinct from any Storage upload/copy, which `legacy-migrator` cannot perform. §11: specified narrowly scoped operator impersonation (`getAccessToken` on the specific target identity only, no project-level grant, defined expiry/revocation, separate type 2 approval, staging verification, audit fields); §11.2 added for its staging/approval distinctions. Editorial line wrapping in §11. Documentation only; no decision or verification item closed.** |
| **16** | **2026-11-25** | **`…_REVISION_16.md` (preserved unchanged)** | **Clarified that `legacy-migrator`'s Firestore write permission is project-wide because IAM cannot restrict Firestore access to particular collections or fields, so "not a general-purpose record-editing identity" is a procedural control (approved script validation, per-run approval, audit), not an IAM-enforced boundary (§9, §11 table). Documentation only; no decision or verification item closed.** |
| **17** | **2026-11-25** | **`…_REVISION_17.md` (preserved unchanged)** | **Softened the unverified statement that IAM "cannot" restrict Firestore access to particular collections or fields: it is now stated as not known to be possible and to be confirmed in staging, with `legacy-migrator` treated as project-wide until then; added U19 for that check (§9, §11 table, §13.5, §16). Documentation only; no decision or verification item closed.** |
| **18** | **2026-11-25** | **`…_REVISION_18.md` (preserved unchanged)** | **Added a note under the §11 identity table that every Firestore grant in the table — not only `legacy-migrator`'s — is treated as project-wide until U19 is resolved, naming each affected identity. Documentation only; no decision or verification item closed.** |
| **19** | **2026-11-25** | **`…_REVISION_19.md` (preserved unchanged)** | **Three §13 gaps closed in the plan: operator-impersonation staging validation added to the trial list as new item U20 (also cross-referenced from §11.2); client-side §9 case C recovery acceptance tests added to §13.6; the M5 identities' place in the §13.4 Configuration B isolation test stated explicitly. Documentation only; no decision or verification item closed.** |
| **20** | **2026-11-25** | **`…_REVISION_20.md` (preserved unchanged)** | **Recorded the verified findings of the 2026-11-25 release-baseline, staging-readiness and M1a production-rules audit in new §18: local Git baseline; Android U8 still unknown; live web release identified (source commit not proven); backend last deployed 2026-11-16; production Storage and Firestore rules confirmed as the pre-M1a / pre-Safety-Officer versions at `feea4e9`; staging configuration gaps and a proposed M0 sequence; a staged M1a deployment gate. Updated the affected statements in §4, §12.4, §13.1, §14, §16 (U8, U18) and §17. Documentation only; no decision or verification item closed; nothing authorised.** |
| **21** | **2026-11-25** | **`…_REVISION_21.md` (preserved unchanged)** | **Corrected the stale §1 provenance statement that Revision 7 is the current working record. Recorded the identity boundary of the five mixed-purpose claiming callables: a deployed function runs under one runtime identity, so their non-evidence work would run with `evidence-claim-runtime`'s evidence access (§11, §11.1). Added open owner decision P17 (split the responsibilities, P17-A, or accept a clearly qualified, narrower isolation guarantee, P17-B) with its effect on the Configuration B isolation target (§13.4) and the P15 pass criterion; stated that P15 is not resolved by creating identities (§15); extended U17 to each callable's non-evidence runtime permissions (§13.5, §16); added P17 to the M2 dependencies and the P16 note (§14) and to §17. Documentation only; no decision or verification item closed; nothing authorised.** |
| **22** | **2026-11-25** | **`…_REVISION_22.md` (preserved unchanged)** | **Reordered the §17 owner decision sequence so that P17 is decided on U17 and Configuration B staging evidence before P15 is resolved, and P16 is decided only with the P17 outcome and P15 evidence available; U1 and P1 are listed as separate staging prerequisites; P14 and P11 keep their existing trial-evidence dependencies without a new dependency on P17; M2 remains subject to all its dependencies and separate approvals. Provenance updated (§1). Documentation only; no architecture, permission, test result or status changed; no decision or verification item closed; nothing authorised.** |
| **23** | **2026-11-25** | **`…_REVISION_23.md` (preserved unchanged)** | **P16/P17 consistency and identity wording: §14 states that P16-B cannot be meaningfully decided before the P17 outcome and the resulting P15 isolation evidence have been considered, names the P17-A and P17-B consequences, and separates deciding P17, demonstrating P15, deciding P16 and approving M2; §15 P16 row note aligned; §15 P15 resolution requirements made explicit (P17 decided, isolation target defined, Configuration B passed against the complete target, any P17-B narrowing recorded and accepted); §13.4 evidence-specific identities row made accurate under P17-A and P17-B; §11.1 timing-table row for `evidence-claim-runtime` marks the callables as mixed-purpose; §11 effectiveness caveat rewritten for both P17 alternatives; §17 step 6 aligned. Documentation only; both P16 alternatives and both P17 alternatives preserved; no decision or verification item closed; nothing authorised.** |
| **24** | **2026-11-25** | **`…_REVISION_24.md` (preserved unchanged)** | **§5 rewritten after re-checking every workflow row against local source: provenance stated as local source at `4fae10d` (not the deployed backend or released clients), with per-row file and line references; corrected or qualified four statements (hazard "name collisions", "all evidence is shown with `Image.network(downloadUrl)`", learning uploads "create-only", and the unqualified "CONFIRMED"); recorded that none of the five claiming callables performs a Storage operation today and what non-evidence work each does; compared every path with the §8 prefixes. Found one mismatch — hazards raised by `submitInspection` carry an inspection photo URL outside the hazard's prefix — recorded as new open question U21 with notes in §8, §10 and §13.6; §8's accepted paths not broadened. Documentation only; no decision or verification item closed; nothing authorised.** |
| **25** | **2026-11-25** | **`…_REVISION_25.md` (this file)** | **U21 investigated from local source. §3 S7 corrected (same-record overwrite versus cross-record collision; replaced or deleted references leave unreferenced objects). §5: full `submitInspection` inspection-to-hazard flow; Firestore triggers and other reference writers reviewed (no further cross-record evidence references found); meeting attachments and file-name handling reviewed. Recorded that the deployed and local Firestore rules let every active member read a hazard but restrict inspections, so an inspection photo copied to a hazard is visible more widely than the inspection; added owner decision P18 (who may view those photos). `submitInspection` placed in the §13.4 isolation target as a reference-only, non-evidence function, outside P17. M4 row: affected photos refused under §8, with release conditional on P18 or explicit acceptance of their unavailability; M5 row and §10: inventory rules for cross-record references; §13.6 tests added; U21 rewritten. §8's accepted paths not broadened. Documentation only; no decision or verification item closed; nothing authorised.** |

**Provenance.** The investigation report and Revisions 1–5 were produced as read-only architecture
reviews in prior AI-assisted conversation sessions (Claude Code, with external review relayed by the
owner) and were **never saved as repository files or committed to Git**. Their numbering and
descriptions here are **reconstructed from conversation records** *[requires confirmation against
any original external records that may exist]*. Revision 6 is the first repository copy and is
preserved byte-for-byte. Revision 7 superseded Revision 6, and each later revision superseded its
immediate predecessor in turn; every earlier revision file is preserved unchanged as a historical
record. Revision 24 was the current working record until this revision was created; Revision 25
(this file) supersedes it and is now the current working record.

Items marked *[requires confirmation]* in this record: the historical revision labels above, and
the externally sourced Cloud Storage behaviour cited for E2 in §7 and §13.6.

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
| P1–P18, P2a | Owner decisions |
| U1–U21 | Unresolved technical questions |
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
| S7 | Low | No server-side check that evidence files exist or match. Hazard and incident photo paths are `{recordId}/{fileName}` with no timestamp or UUID, so a second upload with the same file name to the **same** record replaces the earlier object — through an outbox retry, or deliberately by any signed-in user under the current rules (S1, S3). Different records do not collide by accident, because each record id is a fresh Firestore auto-id; but the server accepts any client-supplied id, so a client can target another record's folder (S1). Corrective-action and inspection paths add a millisecond timestamp. Failed submissions, resubmitted corrective actions (whose `evidencePhotos` list is replaced) and removed meeting evidence (metadata deleted, file kept) all leave unreferenced files (§5). |
| S8 | Low | The `storage.rules` header misstated the security model. |

Status after M1a (local only, not deployed): S1 and S2 **reduced** (no listing, no deletion); S3
**partially reduced** (deletion blocked, overwrite still possible); S6 **slightly reduced** (the
`safety_learning` folder can no longer be listed, but any signed-in user can still `get` a file and
token URLs are unaffected); S8 **slightly reduced** (one inaccurate header sentence corrected; the
full header rewrite remains for M7); S4, S5 and S7 **unchanged**. No finding is resolved, and none
of these reductions applies in production until M1a is separately approved and deployed.

---

## 4. M1a transitional containment (local only)

**CONFIRMED — implemented and emulator-tested locally on 2026-11-25; committed locally as
`597c1050f0b0fff7dd0d4929cb70a98c53b23abe` (not pushed). NOT DEPLOYED.** (Revision 20; §18.6.)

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

Production deployment of M1a is **NOT AUTHORISED**. The rules currently deployed in production are
now verified as the pre-M1a version (§18.5); the remaining gates are set out in §18.9 (Android
compatibility via U8, a reviewed deployment and rollback procedure, and explicit approval).

---

## 5. Existing evidence workflows

**Provenance — read before relying on this section.** The facts below are **CONFIRMED from local
repository source at commit `4fae10df1046c0fa30c7041b0720bcf802279a85`** (HEAD when Revision 24 was
written; `lib/`, `functions/src/` and `storage.rules` had no uncommitted changes). They are **not**
confirmed for the deployed production backend or for released clients:

- Production functions were last updated on 2026-11-16 and the deployed source tree is not proven;
  it is most likely `cd5d6d8` (§18.3–§18.4) **[inference]**.
- Of the source files cited below, only `functions/src/corrective_action_callable.ts` changed between
  `cd5d6d8` and `4fae10d` (in `2ce49dd`), and none of its evidence-handling lines changed
  **[git]**. A backend built from `cd5d6d8` would therefore handle evidence as described here, but
  that premise is unproven, so **production behaviour remains UNVERIFIED**.
- Storage rules differ: production runs the pre-M1a rules (§18.5); the local M1a rules are not
  deployed (§18.6).
- No Android release is identified (U8, §18.2); what a distributed APK actually does is unverified.

| Workflow | Object path written by the current client | Server handling in current source | Source (path:line) |
|---|---|---|---|
| Corrective-action evidence | `organizations/{org}/corrective_actions/{actionId}/{ms}_{fileName}` (`{ms}` = upload time in milliseconds) | `submitCorrectiveActionForReview` accepts a bounded list of `{storagePath, downloadUrl}` pairs. `storagePath` must start with the action's folder; the rest of the path and the object's existence are not checked. `downloadUrl` is accepted as any non-empty string. Both are stored on the action | Client `lib/features/corrective_actions/data/corrective_action_service.dart:144` (path 151). Server `functions/src/corrective_action_callable.ts:1119` (folder check 1175–1190, write 1209) |
| Hazard photos | `organizations/{org}/hazards/{hazardId}/{fileName}`; `hazardId` is a new Firestore auto-id allocated by the client | `createHazard` stores `photoUrl` as supplied (trimmed only): no format, host, bucket, path or length check. No `storagePath` field | Client `lib/features/hazards/data/hazard_service.dart:81` (direct upload) and `:136` (outbox). Server `functions/src/hazard_callable.ts:325` (`photoUrl` 333, write 354) |
| Incident photos | `organizations/{org}/incidents/{incidentId}/{fileName}` (outbox only; no direct-upload method) | `createIncident` handles `photoUrl` exactly as `createHazard` does. No `storagePath` field | Client `lib/features/incidents/data/incident_service.dart:79`. Server `functions/src/incident_callable.ts:230` (`photoUrl` 240, write 261) |
| Inspection photos | `organizations/{org}/inspections/{inspectionId}/{ms}_{fileName}`; the item id is **not** in the path | Uploaded directly (bytes are not queued). `recordInspectionItem` stores `photoUrl` on the item, trimmed and cut to 2,000 characters, with no other check. `submitInspection` copies an item's `photoUrl` into each hazard it raises for a "Not OK" item | Client `lib/features/inspections/data/inspection_service.dart:170` (path 180; item call 117). Server `functions/src/inspection_callable.ts:532` (`photoUrl` 547, write 564); `submitInspection` 576 (copy 626) |
| Meeting evidence | `organizations/{org}/daily_safety_meetings/{meetingId}/{evidenceId}/{fileName}` | `addMeetingEvidence` requires `storagePath` to start with the meeting's folder; the `{evidenceId}` segment and the rest of the path are not checked. `downloadUrl` is any non-empty string; `fileType` is free text | Client `lib/features/daily_safety_meetings/data/daily_safety_meeting_service.dart:305` (path 315) and `:329`. Server `functions/src/daily_safety_meeting_callable.ts:2089` (prefix 2111, write 2126) |
| Training library | `organizations/{org}/safety_learning/{uploadId}/{fileName}` — written only by the server | `publishLearningUpload` copies the staged file, sets a fresh download token and returns a server-built token URL. The client opens the stored URL. No client Storage SDK read of this folder exists in current source: the only SDK calls in `lib/` are uploads and `getDownloadURL` after an upload | Server `functions/src/learning_upload_callable.ts:72` (token 139, URL 170). Client URL classifier `lib/features/safety_learning/domain/video_source.dart:245` |
| Learning uploads | `learning_uploads/{uid}/{uploadId}/{fileName}` | Rules: the uploader alone may `read` and `delete`; `create` only when no object exists (no overwrite), under the size limit and for allowed content types. `publishLearningUpload` re-checks size and type, copies the file into the library and deletes the staged copy | `storage.rules:147`; client `lib/features/safety_learning/presentation/safety_learning_library_screen.dart:744`; server `functions/src/learning_upload_callable.ts:72` |

**Corrections to the Revision 23 wording.**
- Hazard (and incident) file names carry no timestamp or UUID, so a second upload with the same file
  name to the **same** record replaces the first object. Different records cannot collide, because
  each record id is a fresh Firestore auto-id. The earlier "name collisions possible" is narrowed
  accordingly.
- Image evidence is displayed by loading the stored URL with `Image.network`: `photoUrl` for
  hazards, incidents and inspection items, `downloadUrl` for corrective-action and meeting evidence.
  This replaces "all evidence is shown with `Image.network(downloadUrl)`". Meeting attachments are
  covered below.
- "Create-only" for learning uploads means no overwrite. The uploader can also read and delete
  their own staged file.

**Offline outbox.** Only hazard and incident reports queue photo bytes: `OutboxPhoto` is used only
in `hazard_service.dart` and `incident_service.dart`. The outbox uploads to the queued `storagePath`,
writes the download URL into `photoUrl`, and treats an `already-exists` answer as sent
(`lib/core/offline/outbox.dart:315–334`, uploader `:512`). A GET/HEAD CORS policy for the default
bucket is documented in `storage.cors.json` (commit `4ee2b97`).

**Relationship to the five claiming callables (P17).** Each of the five evidence workflows is handled
by one callable: corrective action → `submitCorrectiveActionForReview`; hazard → `createHazard`;
incident → `createIncident`; inspection → `recordInspectionItem`; meeting → `addMeetingEvidence`.
In current source **none of the five performs any Storage operation**: each only records a
client-supplied URL or path in Firestore. Their main work is not evidence processing:

- `submitCorrectiveActionForReview` checks the caller is the assignee and still an eligible one
  (active account and membership, allowlisted role), checks status and required evidence, and moves
  the action to `submittedForReview` with the completion note.
- `createHazard` and `createIncident` check the reporter is at the site, look up the site's project,
  refuse a duplicate id, and create the hazard or incident record, most of whose fields are not
  evidence.
- `recordInspectionItem` checks the inspector and the inspection's status, and updates one item's
  answer and note in a transaction; the photo is optional.
- `addMeetingEvidence` checks meeting ownership and creates the evidence metadata record. It is the
  most evidence-specific of the five.

So the mapping does **not** mean these callables perform only evidence operations. The Storage reads
and metadata updates that would run as `evidence-claim-runtime` arrive only with M2 (§11.1). The
non-evidence work above is what P17 and U17 concern. `submitInspection` is described separately
below.

**Inspection-to-hazard flow (`submitInspection`, U21).** Established from local source (Revision 25):

- `startInspection` creates every item with `photoUrl: null` (`functions/src/inspection_callable.ts:493`);
  `recordInspectionItem` later sets an item's `photoUrl` (§5 table).
- `submitInspection` (`inspection_callable.ts:576`) checks the caller is the inspector, that the
  inspection is in progress, and that every item is answered with a note on each "Not OK" item. In
  one Firestore batch (`:611–654`) it creates a hazard for each "Not OK" item and marks the
  inspection submitted. Each new hazard receives the item's `photoUrl` **as a URL string**
  (`:626`) — no object path, no `storagePath` — together with `inspectionId`, `inspectionItemId`
  and `inspectionName` (`:633–635`). The inspection keeps its own copy: each item keeps its
  `photoUrl` and gains the new `hazardId` (`:641`, `:645`).
- It performs no upload, no Storage call and no evidence check; it copies an existing reference.
  This copy and the `inspectionId`/`inspectionItemId` fields were introduced together in `9dee3ff`
  (2026-10-13) and are present in every committed version since **[git]**. `createHazard` never
  sets `inspectionId` (`hazard_callable.ts:354`), so in data written by this source an
  inspection-originated hazard is identifiable by that field. Whether production data matches is
  unverified.
- **No fallback to the inspection.** The hazard screens load `hazard.photoUrl` directly with
  `Image.network` (`lib/features/hazards/presentation/hazards_management_screen.dart:722`,
  `my_hazards_screen.dart:338`); `inspectionName` is shown only as text ("Found in: …", `:614`).
- **Wider visibility than the inspection.** Firestore rules let any active organisation member read
  a hazard but restrict inspections to Admins, organisation-wide Safety Officers and members with
  role `admin`, `siteManager` or `foreman` (`firestore.rules:767`, `:804–808`). The deployed rules
  (`feea4e9`, §18.7) have the same split without the Safety Officer clause (`feea4e9:firestore.rules`
  lines 725 and 758–761) **[git]**, **[rules-api]**. So a Worker who cannot read an inspection can
  read the hazard it raised, including the inspection photo's token URL. This follows from the rules
  and the source; whether such hazards exist in production is unknown.
- No other workflow creates a cross-record evidence reference (next paragraph).

**Triggers and other evidence-reference writers.** `onHazardReported`, `onIncidentReported` and
`onInspectionUpdated` (`functions/src/notification_triggers.ts:565`, `:573`, `:581`) send
notifications; `hazardReported` (`:295`) uses `inspectionId` only to choose the title.
`notification_triggers.ts` contains no `photoUrl`, `downloadUrl`, `storagePath` or `evidencePhotos`
reference. The corrective-action creation paths start every action with `evidencePhotos: []` and do
not copy a hazard's or incident's photo (`corrective_action_callable.ts:613`, `:751`, `:921`). The
only server writers of evidence references are the five callables, `submitInspection` and
`publishLearningUpload` (training). Two workflows drop references without touching Storage: a
resubmission replaces an action's `evidencePhotos` list (`:1212`), and `removeMeetingEvidence`
deletes only the metadata row (`daily_safety_meeting_callable.ts`, after `:2143`).

**Meeting attachments.** The only client call to `uploadMeetingEvidence` is the camera capture in
`lib/features/daily_safety_meetings/presentation/daily_safety_meeting_screen.dart:1697–1712`, which
sends `fileType` as the photo's MIME type or `image/jpeg`. The current client therefore attaches
images only. The server accepts any `fileType` text, and the legacy Storage rules impose no content
type, so non-image meeting evidence can exist only from an older client or a direct call. Both
meeting screens show a non-image item as an icon with **no** open or download action
(`daily_safety_meeting_screen.dart:3254–3266`; `admin_daily_safety_meetings_screen.dart:1127`,
`:1143`); `isImage` means `fileType` starts with `image/`
(`lib/features/daily_safety_meetings/domain/meeting_evidence.dart:57`). The M4 signed-GET flow (§8)
covers any object type, but the app has no way to open a non-image file today.

**File names.** Every evidence upload uses `XFile.name` from the camera or image picker without any
sanitisation (`lib/core/widgets/photo_capture.dart:20`; call sites in the hazard, incident,
inspection, meeting and corrective-action screens). Corrective actions also allow a gallery pick
(`submit_corrective_action_screen.dart:84`, `:265`), and the web build's fallback uses the browser
picker, so a user-chosen file name can reach the object path. The stored path uses that name
unchanged. The download URL carries the object name percent-encoded by the Storage SDK, and §8
decodes it once **[inference]**: a name containing `%` is then refused (step 5); characters such as
`#`, `?` and non-ASCII letters survive encoding and decoding unchanged and are not refused. A `/` is
not expected in a picker file name but is not excluded by the code. A valid existing object can
therefore be refused by §8 if its name contains `%`. Whether any such object exists is unknown until
the M5 inventory; the SDK's exact encoding is to be confirmed with the §13.6 tests.

**Comparison with the §8 legacy prefixes.**
- **Corrective action, incident and meeting:** the current client paths fit §8 exactly — the prefix
  plus one file-name segment, and for meetings `{meetingId}/{evidenceId}/` plus one segment. The
  server checks only the folder prefix of corrective-action and meeting `storagePath` values, so a
  stored value with extra segments or a different evidence id would be refused by §8 (fail closed).
  The current client does not produce such values.
- **Hazards:** records created by `createHazard` fit `organizations/{org}/hazards/{hazardId}/`.
  **Mismatch:** hazards raised by `submitInspection` carry the inspection item's `photoUrl`, whose
  path is under `organizations/{org}/inspections/{inspectionId}/`. Under §8 as written, the callable
  would refuse to sign it for the hazard. §8 is **not** broadened; how these photos are treated is
  OPEN (U21).
- **Inspections:** paths fit `organizations/{org}/inspections/{inspectionId}/` plus one segment. The
  path does not identify the item, so §8 can tie a photo to the inspection but not to the item.
- **File names:** a file name containing `%`, or a `/` creating extra segments, would be refused by
  §8 (step 5); see "File names" above.
- **Object paths and URLs:** the table lists object paths. Hazards, incidents and inspection items
  store only a download URL (`photoUrl`), from which §8 parses the path; corrective-action and
  meeting evidence store both a `storagePath` and a `downloadUrl`.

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
| Incident | Active Admin; Safety Officer qualifying under `isOrgWideSafetyReader` (active account, active `safetyOfficer` membership, `siteIds` empty or missing); active member (`belongsToOrganization`) with membership role `admin`, `siteManager` or `foreman`; the reporter | Reporter only while still an active member and `reportedByUid == uid` |
| Inspection | Active Admin; Safety Officer qualifying under `isOrgWideSafetyReader` (`siteIds` empty or missing); active member (`belongsToOrganization`) with membership role `admin`, `siteManager` or `foreman` | None (Foremen organisation-wide, preserved — see D3) |
| Meeting evidence | Active Admin; Safety Officer qualifying under `isOrgWideSafetyReader` (`siteIds` empty or missing); active Site Manager (`belongsToOrganization`); the meeting's Foreman | `meeting.foremanId == uid` for Foremen |
| Corrective-action evidence | Active Admin; any member satisfying `belongsToOrganization` — active account and active membership, **excluding** a Safety Officer whose membership has site ids | None today — **P2a OPEN** |
| Hazard evidence | Active Admin; any member satisfying `belongsToOrganization` — active account and active membership, **excluding** a Safety Officer whose membership has site ids | None today — **P2a OPEN** |
| Published training | Separate mechanism (P7) | — |

Sources: `firestore.rules` `belongsToOrganization` (lines 188–194) and `isOrgWideSafetyReader`
(lines 209–215), and the incident, inspection and meeting-evidence read rules. Active membership
alone is never sufficient. A single shared role-matrix test fixture must run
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
  403 recorded in the `storage.rules` header (rules removed in commit `939dd56`, §13.3), lookup
  limits, latency and cost.

### E2 — Server-issued signed V4 PUT URLs

- A callable checks eligibility and returns a signed PUT URL for one exact new UUID path; clients
  have no Storage `create` permission at all.
- Required signed headers: `x-goog-if-generation-match: 0` (create-only), `content-type`,
  `x-goog-content-length-range`, `x-goog-meta-uploadedby`, `x-goog-meta-sha256`, optionally
  `content-md5`. URL lifetime ≤ 15 minutes.
- The signing identity is **`evidence-upload-signer`** (§11). It holds only `storage.objects.create`
  on the evidence prefix — no `get`, `list`, `update` or `delete`, no Firestore and no IAM
  permissions. Without `delete`, it cannot replace an existing object even if the generation
  precondition were omitted (*[requires confirmation]*, U14).
- Requires the E2 signing identities (`evidence-upload-issuer` and `evidence-upload-signer`, §11),
  web CORS for PUT, an HTTP client dependency (P10), and changes to the SDK-based upload/outbox
  handling; URLs must be obtained when online.
- **E2-only dependencies** (not E1 requirements): P1 staging-only IAM trial; U4 signBlob
  impersonation; U11 signed PUT size/checksum enforcement; U14 create-only generation precondition.
  M2 must not be represented as E2-ready until all four are verified.
- Documented Cloud Storage behaviour relied on (from external review of Google Cloud documentation;
  **not verified locally or in a JVA environment** *[requires confirmation]*):
  `x-goog-if-generation-match: 0` is a valid XML API
  precondition and an existing object should yield HTTP 412; overwriting an object requires both
  `storage.objects.create` and `storage.objects.delete`; `x-goog-content-length-range` is a valid PUT
  header with an inclusive range. Listing a header in documentation does not prove enforcement:
  **STAGING-VERIFY: U11, U14**, with the acceptance tests in §13.6. E2 remains **proposed and
  unverified**.

E3 (rules check sign-in only; server refuses to claim) is **not acceptable on its own**.

---

## 8. Signed evidence viewing

**PROPOSED.** A callable `getEvidenceAccessUrls({organizationId, recordType, recordId})`:

1. Re-reads the caller's account status and membership on **every** request (no server cache).
2. Loads the record and applies the §6.3 check for that category.
3. Takes object locations from the stored record only (never from the client). **New evidence**
   (M2 onward) must sit under the record's own `evidence/` prefix **and** have a Firestore claim
   document; this remains the only path that carries the §6.1 integrity guarantees.
4. Issues V4 signed GET URLs with a **10-minute** lifetime (P3) and returns `expiresAt`.
5. Fails closed — never falls back to a token URL and never signs a location taken from the client.

**Historical (pre-M5) evidence.** Historical evidence has no claim documents until M5. Between M4
and M5 the callable may serve it **only** as follows:

- The object path is **derived by the server from the stored record**: the stored `storagePath`
  (corrective-action and meeting evidence), or a path parsed from the stored `photoUrl` (hazards,
  incidents, inspection items). The client never supplies, and cannot substitute, a path.
- **Strict URL parsing** (for stored `photoUrl` values) — refuse to sign unless **all** hold:
  1. The value parses as an absolute URL with scheme exactly `https`, host exactly
     `firebasestorage.googleapis.com`, no user-info, no explicit port and no fragment. (Emulator
     builds may accept only the configured emulator host; production never does.)
  2. The URL path has exactly the form `/v0/b/{bucket}/o/{encodedObjectName}` — exactly these
     segments, nothing before or after.
  3. `{bucket}` equals the project's default bucket exactly (`jva-safety.firebasestorage.app`).
  4. `{encodedObjectName}` is extracted from the **raw** (undecoded) path and decoded with **one**
     strict percent-decoding pass; any malformed escape (a `%` not followed by two hex digits) is
     refused.
  5. The decoded name is refused if it contains **any `%` character**, a backslash, a control
     character, an empty segment (`//`), a `.` or `..` segment, or a leading or trailing `/`. This
     deliberately rejects literal percent characters as well as residual or double-encoded percent
     sequences. The same restriction applies to stored `storagePath` values under the following
     rule.
  6. Query parameters are ignored for authority. In particular the `token` parameter is **never**
     used, stored as authority or forwarded; `alt=media` is not required. Unexpected structure
     elsewhere in the URL is refused.
- **Strict `storagePath` validation:** apply the same path-character and segment restrictions as
  step 5 to the stored string as-is, without decoding. Any `%` is refused.
- **Exact record-specific prefix match** on the canonical object name: it must equal the record's
  legacy prefix followed by **exactly one** further non-empty segment (the file name):
  `organizations/{org}/corrective_actions/{actionId}/`, `organizations/{org}/hazards/{hazardId}/`,
  `organizations/{org}/incidents/{incidentId}/`, `organizations/{org}/inspections/{inspectionId}/`,
  or `organizations/{org}/daily_safety_meetings/{meetingId}/{evidenceId}/`, where `{org}` and the
  record ids come from the request and the loaded record, never from the URL. Anything else
  (external URL, other bucket, other record or organisation, extra segments, any ambiguity) is
  refused and reported as unverified — **the callable refuses to sign whenever parsing or prefix
  verification is ambiguous**.
- **Known mismatch (§5, U21, P18):** hazards raised from inspection items by `submitInspection`
  store the inspection photo's URL, whose path is under
  `organizations/{org}/inspections/{inspectionId}/`, not the hazard's prefix. Under the rule above
  they are refused when requested as hazard evidence. This record does not broaden the rule. Who may
  view these photos, and through which record, is owner decision P18; any exception to the rule
  above would have to be specified and approved there.
- These checks establish only that the **path** belongs to the record. They are separate from, and
  do not prove: the caller's authorisation to view the record (next item); the object's
  **existence** (the callable holds no Storage permission; a signed URL for a missing object simply
  fails to load and is shown as missing — existence is established by the M5 inventory); and the
  object's **integrity, content or original uploader** (legacy integrity classification, below).
- **Critical security boundary:** because `legacy-evidence-signer` may hold bucket-wide
  `storage.objects.get` on the default bucket (§11, U3), this callable's path derivation and prefix
  validation are the control that stops it signing other objects (other organisations' evidence,
  training files, `learning_uploads`). This is a **design assumption to be verified in staging**
  (adversarial path tests in §13.6 and the shared role matrix), **not a proven production control**.
- The caller's current access to that record is checked with the §6.3 policy for its category, on
  every request, exactly as for new evidence.
- The response labels the item **legacy — unverified** (or its M5 integrity class once known). The
  app shows that label. Legacy evidence does **not** have the integrity guarantees of claimed
  evidence: it may have been overwritten at its path (S3; overwrite remains possible until M1b),
  and its original upload was never server-verified (S4, S7). Legacy objects also lack the
  `Cache-Control: private, no-store` metadata set on new evidence unless M5 adds it.
- Signing legacy objects uses a separate signer (`legacy-evidence-signer`, §11) so the new-evidence
  signer never gains access to the default bucket.
- New evidence stays claim-based; the legacy path is never used for `evidence/` objects.
- M5 remains responsible for inventory, classification, migration and token remediation.

**M4 rollback.** A client feature flag may temporarily revert evidence viewing to the stored URLs.
This is a **rollback mechanism only, not the secure access model**: those are Firebase token URLs,
usable by anyone holding them until their tokens are rotated or otherwise invalidated (S5).

Client behaviour: refresh 60 s before expiry only while the screen is visible; one retry on a load
error; URL and image caches in memory only, cleared on sign-out or organisation switch; new evidence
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
**C** bytes discarded, old URL present → validate the URL with the case C rules below (the same
strict parsing and canonicalisation as §8) and, only if every check passes, read the object **by
its canonical path through the SDK** (never fetch the URL);
**D** object unreadable → "needs help", keep item; **E** URL invalid/external → never fetched, "needs
help", keep item. D/E use human-assisted recovery with an audit entry (responsibilities below).
Old-folder `get` must remain until recovery completes (an M7 precondition). U13 and U15 remain open.

**Human-assisted recovery (cases D and E) — division of responsibility (PROPOSED).** Recovery stays
human-assisted and every step is recorded in the audit trail.

- **`legacy-inventory`** (read-only): discovers and inventories candidate legacy objects, reads their
  metadata, identifies candidate paths, and records its findings to support human reconciliation.
  It does **not** write Firestore records or attach evidence references.
- **`legacy-migrator`** (Firestore write, separately approved): performs the approved Firestore-side
  reconciliation — attaching a **verified** legacy object reference to the correct record and writing
  the required additive migration fields and audit metadata. Before writing, it must validate the
  target organisation, record identity, record category and the evidence relationship. It is **not**
  a general-purpose record-editing identity — but that is a **procedural control, not an IAM
  boundary**: its Firestore write permission is treated as **project-wide**. IAM is not known to be
  able to restrict Firestore access to particular collections or fields; this is to be confirmed in
  staging (U19). Until then, `legacy-migrator` must be assumed able to write any Firestore document,
  and the restriction rests on the approved script's own validation, per-run approval (type 2 for
  the grant, plus approval of each run) and the audit trail.
- **Attachment is not a Storage operation.** `legacy-migrator` has **no Storage write permission**
  (§11) and cannot upload, copy, move, overwrite or delete Storage objects. If recovery requires
  copying bytes into a new evidence path, that is a **separate operation** requiring an explicitly
  approved upload/claim protocol or another separately authorised mechanism; this record does not
  define or provision one.

**Case C validation (client side; same rules as §8 strict URL parsing).** Before any SDK read, the
client must establish **all** of the following; otherwise the item is treated as case E:

1. The stored URL is absolute HTTPS with host exactly `firebasestorage.googleapis.com`, no
   user-info, no explicit port and no fragment. Emulator builds may accept only the configured
   emulator host; production builds never accept an emulator host.
2. The URL path has exactly the form `/v0/b/{bucket}/o/{encodedObjectName}`, with no other segments
   or surrounding structure.
3. `{bucket}` equals `jva-safety.firebasestorage.app` exactly.
4. `{encodedObjectName}` is taken from the **raw** URL path and decoded with exactly **one** strict
   percent-decoding pass; any malformed escape is refused.
5. The decoded name is refused if it contains any `%` character, a backslash, a control character,
   an empty segment, a `.` or `..` segment, or a leading or trailing `/` (§8 step 5).
6. Query parameters carry no authority. The download `token` is never used, stored as authority,
   forwarded or used to fetch anything; `alt=media` is not required.
7. The expected organisation, category (`hazards` or `incidents`) and record id come from the queued
   item, are checked against the signed-in user (the item's `uid` must equal the current user) and
   are used only to build the expected path — never from the URL, and never as authorisation.
   Locally stored identifiers are not trusted merely because they are stored on the device.
   Matching the `uid` does **not** validate the organisation or record identifiers: an altered local
   queue could pair the current user's `uid` with other identifiers, and requirement 8 would then
   match a path built from them. That case must be stopped by Storage Rules authorisation, not by
   this client-side check.
8. The canonical decoded name must equal exactly the queued item's expected legacy path,
   `organizations/{org}/{hazards|incidents}/{recordId}/{file}`, with exactly one non-empty file-name
   segment after the record id.
9. External URLs, other buckets, other organisations, other records, extra segments, ambiguous
   paths and malformed input are refused **without** any fetch, SDK read or fallback read.
10. Only after every check passes does the client read the object by that canonical path through
    the configured Firebase Storage SDK. The original URL is never fetched.

**Security qualification.** This client-side validation is a **defensive input-validation measure,
not an authorisation mechanism**. Firebase Storage security rules must independently authorise the
SDK read; a canonical path does not establish that the caller may access the object. A successful
validation is **never cached or reused as an access decision**. Every SDK read is evaluated by the
current Firebase Storage Rules. Access restrictions and revocations take effect on subsequent reads
**only to the extent that the current rules independently enforce those restrictions**. Client-side
validation, the queued item's `uid` and its locally stored identifiers do not establish organisation
membership or evidence access.

**Limitation under the current rules.** The locally implemented M1a rules allow `get` on the five
legacy folders to **any signed-in user**, with no organisation-membership or record-level check
(`storage.rules`, legacy folder blocks). Under those rules a user whose membership is revoked, but
who remains signed in, could still read legacy evidence at an exact path, and an altered queue item
(requirement 7) would not be stopped by the rules. Because this recovery path depends on old-folder
`get` remaining available until recovery completes, it must not be relied on for membership-aware
protection until U18 is resolved.

**Failure handling.** Failures follow the cases above: invalid or ambiguous URL → case E (never
fetched or read; item kept; human-assisted recovery); valid URL but object unreadable → case D
("needs help"; item kept). No staging test of this behaviour has been performed.

---

## 10. Legacy migration, retention and training compatibility

**PROPOSED (M5/M6/M7).**

- Read-only legacy inventory (staging dry run first); URL-to-path matching; organisation and record
  association checks; integrity classes `VERIFIED`, `PATH_MISMATCH`, `EXTERNAL`, `MISSING`,
  `TOKEN_MISMATCH`; additive `storagePath` and `integrity` fields only (P9). Hazards raised from
  inspection items reference a photo under the inspection's folder (§5). The inventory must count
  references from **every** record, identify these hazards by `inspectionId` and
  `inspectionItemId`, and record the object as referenced by the originating inspection item (class
  C) and additionally by the hazard — never as an unreferenced object (class B) or as tampering
  merely because the path differs from the hazard's prefix. Legacy objects under `inspections/` are
  never class A, so they are not eligible for quarantine or deletion. A hazard with `inspectionId`
  whose URL does not match the originating item's `photoUrl` is reported for human review, not
  repaired automatically. Final classification is OPEN (U21).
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
| `evidence-access-runtime` | Runs the access callable (viewing) | Firestore read (project); custom role with only `iam.serviceAccounts.signBlob` **on `evidence-signer` and `legacy-evidence-signer` only** | Any Storage permission; Firestore write; signBlob on `evidence-upload-signer` |
| `evidence-signer` | Identity of signed GET URLs for new evidence; runs no code | `storage.objects.get` on evidence objects | create, list, update, delete; Firestore; IAM |
| `legacy-evidence-signer` | Identity of signed GET URLs for historical evidence (M4–M5); runs no code | `storage.objects.get` on the default bucket (prefix-limited to the five legacy folders only if U3 shows conditions work; otherwise bucket-wide, a known limitation) | create, list, update, delete; Firestore; IAM |
| `evidence-upload-issuer` | **E2 only.** Runs the upload-URL callable | Firestore read needed to validate upload requests (project); custom role with only `iam.serviceAccounts.signBlob` **on `evidence-upload-signer` only** | Any Storage permission; Firestore write; signBlob on any other signer |
| `evidence-upload-signer` | **E2 only.** Identity of signed PUT URLs; runs no code | `storage.objects.create` on the evidence prefix — nothing else | get, list, update, delete; any Firestore permission; any IAM permission |
| `evidence-claim-runtime` | The five claiming callables (mixed-purpose — see the identity boundary in §11.1 and P17) | Firestore read/write; `storage.objects.get`, `update` on evidence. The callables' **non-evidence** runtime permissions are not included here and are OPEN (U17, P17) | create, delete, list; signBlob |
| `evidence-sweeper` | Claim-marker repair | Firestore read; `list`, `get`, `update` on evidence | create, delete |
| `evidence-quarantine` | Move unclaimed class-A uploads | `list`, `get`; `create` in `quarantine/`; `delete` in evidence prefix after verified copy | delete in `quarantine/` |
| `evidence-retention-deleter` | Delete aged quarantine objects (off by default) | `list`, `get`, `delete` in `quarantine/` only | anything else |
| `evidence-restore` | Restore from quarantine | `get` on `quarantine/`; `create`, `update` on evidence | delete |
| `legacy-inventory` | Read-only inventory | Firestore read; default bucket `get`, `list` | any write |
| `legacy-migrator` | Additive Firestore fields; assisted recovery | Firestore read/write — treated as **project-wide** (IAM is not known to limit it to particular collections or fields — to be confirmed, U19; its narrow scope is procedural, §9) | any Storage write |
| `legacy-token-rotator` | Per-category token rotation | default bucket `get`, `update` | create, delete |

**Firestore grants in this table.** Every Firestore permission above is treated as **project-wide**
until U19 is resolved, not only `legacy-migrator`'s: Firestore read/write for
`evidence-claim-runtime` and `legacy-migrator`, and Firestore read for `evidence-access-runtime`,
`evidence-upload-issuer`, `evidence-sweeper` and `legacy-inventory`. IAM is not known to be able to
limit any of them to particular collections or fields; any narrower scope stated or implied for an
identity is procedural (enforced by its code, approvals and audit), not an IAM boundary.

**E2 identity choice (Option A — separate identity).** The upload-URL callable runs as its own
`evidence-upload-issuer` and signs through its own `evidence-upload-signer`, rather than reusing
`evidence-access-runtime` (Option B). Reason: a runtime holding `signBlob` on a signer can sign
**any** request that signer is permitted to make, so sharing one signer or one runtime would let the
viewing path mint upload URLs and the upload path mint read URLs. Separate issuer/signer pairs keep
read-signing, upload-signing and claiming (`evidence-claim-runtime`, which never holds `signBlob`)
apart. The cost is two more proposed identities. Under E1 neither E2 identity is needed.

Identity timing is set out in §11.1; quarantine, retention, restore and the legacy migration
identities are M5. Folder-scoped IAM Conditions (U3), signBlob-only impersonation (U4) and
new-bucket linking (U12) are STAGING-VERIFY. Cloud Storage `list` is evaluated against the bucket, so
prefix conditions are not expected to constrain what a listing reveals (U3).

**Operator impersonation (PROPOSED control model).** Operators run approved scripts by impersonating
**only** the identity that operation needs:

1. An operator receives `iam.serviceAccounts.getAccessToken` **only on the specific target service
   account** required for an approved operation — never on every identity in this section by
   default.
2. Prefer a narrowly scoped custom role containing only that permission, where compatible with the
   intended workflow. Do not casually substitute the broader `roles/iam.serviceAccountTokenCreator`,
   which includes additional permissions.
3. No impersonation grant at project level.
4. Each operator grant has a **defined expiry or revocation mechanism**. A short-lived access token
   alone does not make the underlying IAM grant temporary.
5. Each production grant requires its own explicit **type 2** production IAM approval (§14.1).
6. Staging must verify that the operator can perform the intended approved script operation and
   **cannot** impersonate unrelated identities (§11.2).
7. The audit trail records the operator, target service account, purpose, approval reference, grant
   start and expiry, and the operation executed.

None of these grants exists, and none has been tested.

**Effectiveness caveat (from U9, §12).** None of the identities in this section exists, and least
privilege has **not** been achieved. Today every deployed function — evidence-related or not —
shares the default Compute identity, which holds project-wide `roles/editor` (§12). Moving functions
to the proposed identities would narrow the permissions of those functions only; while other
functions keep project-wide Editor, evidence is **not** isolated from the rest of the backend, and no
isolation is claimed until the relevant runtime identity boundary has been demonstrated by
Configuration B (§13.4, P15). The proposed identities are also not all evidence-only: under P17-A,
`evidence-claim-runtime` would carry only the evidence-claim work; under P17-B, it would also carry
the non-evidence work of the five mixed-purpose claiming callables and the U17 permissions that work
needs, so it would give least privilege only for that combined, documented scope (§11.1). See P15
and P17.

### 11.1 When each identity is first required

All entries are **PROPOSED**. "Production provisioning approval" is approval type 2 in §14.1; P1
(type 1) validates identities in staging only and **never** authorises creating them in production.

| Identity | First required | Operation at that milestone | E1 | E2 | Approval before production provisioning |
|---|---|---|---|---|---|
| `evidence-claim-runtime` | **M2** | Runs the five claiming callables, which are **mixed-purpose** (identity boundary and P17, below). Evidence operations: reads new evidence objects and their metadata, recomputes SHA-256, sets the secondary `claimedBy` / `Cache-Control` metadata, writes the claim transaction. Whether the callables' non-evidence operations also run under this identity depends on P17 (they would under P17-B); their runtime permissions are **OPEN (U17)** | Required | Required | Type 2, for M2 |
| `evidence-upload-issuer` | **M2** (server callable; first used by M3 clients) | Validates upload requests and signs PUT URLs via `evidence-upload-signer` | Not used | Required | Type 2, for M2 (E2 only) |
| `evidence-upload-signer` | **M2** (with the issuer) | Identity carried by signed PUT URLs (`create` only) | Not used | Required | Type 2, for M2 (E2 only) |
| `evidence-sweeper` | **M5 at the latest** — not required for M2 (below) | Repairs missing `claimedBy` markers | Same | Same | Type 2, for the milestone that adopts it |
| `evidence-access-runtime` | **M4** | Runs the viewing callable; signs GET URLs | Same | Same | Type 2, for M4 |
| `evidence-signer` | **M4** | Identity of signed GET URLs for new evidence | Same | Same | Type 2, for M4 |
| `legacy-evidence-signer` | **M4** | Identity of signed GET URLs for historical evidence (§8) | Same | Same | Type 2, for M4 |
| `evidence-quarantine`, `evidence-restore`, `evidence-retention-deleter`, `legacy-inventory`, `legacy-migrator`, `legacy-token-rotator` | **M5** | Inventory, migration, quarantine, restore, retention, token rotation | Same | Same | Type 2, for M5, plus per-run approval for destructive operations |

Under **E1**, M2 also relies on the Firebase Storage service agent's existing
`roles/firebaserules.firestoreServiceAgent` grant (confirmed by U9; no new grant), and on a Storage
rules deployment (type 4).

**Assigning an identity to existing functions:** `evidence-claim-runtime` would run the five existing
claiming callables (`submitCorrectiveActionForReview`, `createHazard`, `createIncident`,
`recordInspectionItem`, `addMeetingEvidence`), which also perform non-evidence work today under the
default Compute identity. The permissions that work needs are **OPEN (U17)** and must be established
in staging before the identity is provisioned.

**Identity boundary for the mixed-purpose claiming callables (OPEN — owner decision P17).** A
deployed function runs under exactly one runtime identity, and every operation it performs —
evidence and non-evidence alike — executes with that identity's full set of permissions. Assigning
one of the five callables to `evidence-claim-runtime` therefore does **not** give its evidence and
non-evidence operations separate IAM permissions. If the callables were assigned unchanged:

- `evidence-claim-runtime` would have to hold its evidence permissions (§11 table) **plus** whatever
  runtime permissions the callables' non-evidence work requires (U17). Those permissions are not
  yet known and are not part of its proposed §11 grant. If U17 finds that the non-evidence work needs
  a permission listed under "Must not have", that conflict is reported to the owner; it is not
  resolved by widening the grant.
- The non-evidence code in those five callables would run with `storage.objects.get` and `update`
  on evidence objects.

This conflicts with the intent of the Configuration B isolation target (§13.4), under which runtime
identities used for non-evidence work must have no evidence-object access. Until P17 is decided, this
record does **not** claim that the isolation guarantee extends to the non-evidence logic of these
five callables.

**Required evidence (U17).** Staging verification must identify, for **each** of the five callables,
the non-evidence runtime permissions it requires, separately from its evidence permissions. These are
runtime permissions only; deployment/build permissions are a separate part of U17 and are not
assumed to belong on any runtime identity.

**Owner decision P17 — two alternatives, neither chosen:**

- **P17-A — split.** Separate the evidence-claim responsibility from the callables' non-evidence
  responsibilities so that they run under different runtime identities, with only the evidence-claim
  part running as `evidence-claim-runtime`. The mechanism is not chosen, and its effect on existing
  clients that call these five callables by name, on atomicity between the claim and the record
  write, and on M2 scope has **not** been assessed. Effect: the identities that run the split-out
  non-evidence work join the §13.4 isolation target; `evidence-claim-runtime` holds only its
  evidence and claim permissions; the P15 pass criterion is unchanged.
- **P17-B — qualified, narrower guarantee.** Keep each callable whole under
  `evidence-claim-runtime`. Effect: `evidence-claim-runtime` holds its evidence permissions plus the
  U17 non-evidence permissions, and its §13.4 "exactly its §11 permissions" check is made against
  that combined, documented set; the five callables are recorded as an explicit exception to the
  isolation target. The guarantee becomes: runtime identities of non-evidence functions **other than
  the five claiming callables** have no evidence-object access, while the non-evidence logic of the
  five callables runs with evidence `get` and `update`. P15 could then be resolved only against this
  narrower, explicitly stated guarantee, with the residual risk written into the P15 resolution and
  explicitly accepted by the owner.

Under either alternative, creating or validating `evidence-claim-runtime` or any other
evidence-specific identity does **not** by itself resolve P15 (§15). Deciding P17 is not an approval
of any type in §14.1: local implementation (type 3), identity provisioning (type 2) and deployment
(type 4) each remain separately required and are **NOT AUTHORISED**.

**Sweeper timing.** Under this architecture the Firestore claim document is authoritative and the
Storage `claimedBy` marker is secondary (§6.1); class A in §10 means "never claimed" in Firestore,
and the M7 checklist requires that a claimed object without a Storage marker is never quarantined or
deleted — so quarantine must consult Firestore claims, never the marker alone. Therefore:

- M2 can operate safely without the sweeper: a missing marker does not change any access or claim
  decision.
- If the claim transaction does not commit, nothing is claimed and the object remains an unclaimed
  class-A upload (§10); the caller's retry succeeds idempotently.
- If the transaction commits but the marker update fails, the record and claim are correct and only
  the diagnostic marker is missing until a sweep runs.
- The sweeper becomes **mandatory before** any process uses the marker as a signal, and in any case
  **no later than M5** (before quarantine runs), so the marker and the authoritative claims are
  reconciled before destructive operations.
- **OPEN:** whether the owner wants the sweeper earlier (e.g. with M2 or M4) as an operational
  safeguard, and the sweep frequency.

### 11.2 Operator impersonation: staging and approval

Operator grants are **not** service identities and are not listed in the §11.1 table; they follow
the identities they target (for example, a `legacy-migrator` run in M5). For each operator grant,
three things are distinct and none implies another:

| Step | What it means | Status |
|---|---|---|
| Staging validation (approval type 1, P1) | In the staging project only: the operator can run the approved script through the target identity, cannot impersonate any unrelated identity, and the grant expires or is revoked as designed | Not performed |
| Production IAM approval (approval type 2) | Explicit owner approval of one grant: operator, target service account, purpose, expiry | Not given |
| Production provisioning | Actually creating the grant in `jva-safety` | Not authorised |

P1 staging approval is **not** production IAM approval. **OPEN (U20):** the exact staging test, the
production approval process and the grant expiry/revocation mechanism (for example an IAM condition
on `request.time` or a scheduled revocation) remain undecided until verified in staging and
explicitly approved.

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
2. Project-level Editor gives broad Storage (all buckets in the project) and Firestore capabilities
   — based on the predefined `roles/editor` role definition, not on per-object testing (§12.2 #5).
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
- **Update (Revision 20, §18.4):** all 109 deployed functions were last updated on 2026-11-16
  between 12:30:30 and 12:31:40 UTC (Cloud Functions listing). Commits made after `cd5d6d8` —
  including the Safety Officer backend (`e5a6c68`), the corrective-action hardening and D1
  (`2ce49dd`) — are therefore not represented in that deployment. The exact source tree deployed
  on 2026-11-16 is not proven (see §18.3–§18.4).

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
The 2026-11-25 audit identified the specific production-bound configuration that needs staging
equivalents, the Android package-id collision risk and a proposed M0 sequence (§18.8).

### 13.2 Trial boundary (unchanged)

Staging project only. No production IAM changes; no production keys or credentials created or
modified; no time-unlimited human access; no production bucket or rules modifications. The trial
ends with a written findings report; production IAM requires separate approval.

### 13.3 Configuration A — production-equivalent baseline

- Staging default Compute service account with project-level `roles/editor`.
- Staging Firebase Storage service agent with `roles/firebaserules.firestoreServiceAgent`.
- Equivalent Storage-to-Firestore membership lookup design.
- Reproduce the historical E1 403 scenario. The historical rules are recoverable from Git: commit
  `939dd56` (2026-09-09, "Fix Storage uploads 403ing in production despite valid membership")
  removed the `firestore.get` / `firestore.exists` membership checks from `storage.rules`. The
  precise cause of that 403 is **not established** by the available evidence. Purpose: establish
  whether E1 works under the same relevant grants as production (U10).

### 13.4 Configuration B — least-privilege experiment and evidence isolation

**What Configuration B is intended to prove:** whether **non-evidence application function
identities** can be prevented from accessing evidence objects, while evidence-specific identities
hold only their documented permissions. Removing Editor only from a dedicated test runtime identity is
**insufficient**: while other functions run as the default Compute service account with project-level
`roles/editor`, they retain evidence access. The test is meaningful only if the identity used by the
non-evidence functions under test also lacks Editor (in staging).

| Group | Members | Requirement |
|---|---|---|
| **Isolation target** (must NOT have evidence access) | Every runtime identity used by non-evidence functions in the staging deployment — including the staging default Compute service account if any function still runs as it | No `storage.objects.get`, `list`, `create`, `update` or `delete` on evidence objects, by any route (project role, bucket binding, legacy convenience binding, impersonation) |
| **Evidence-specific identities** (scoped access only) | `evidence-access-runtime`, `evidence-signer`, `legacy-evidence-signer`, `evidence-claim-runtime` (scope depends on P17), and under E2 `evidence-upload-issuer` and `evidence-upload-signer` (§11) | Exactly their §11 permissions; nothing broader. For `evidence-claim-runtime`, P17 is undecided: under **P17-A** it runs only the evidence-claim work, and the split-out non-evidence work runs under separate identities that belong to the isolation target; under **P17-B** it runs the five whole mixed-purpose callables and holds its evidence permissions plus the documented U17 non-evidence permissions, and those five callables are an explicit exception to the otherwise applicable non-evidence isolation guarantee (below; §11.1) |
| **Outside the guarantee — privileged project principals** | Human users and administrative (non-function) principals holding project Owner or Editor (including via `legacyBucketOwner` on `projectEditor`/`projectOwner`) | Retain access; **no isolation from them is claimed**. A function runtime identity is never in this group: if any function identity holds Editor, it belongs to the isolation target and the test **fails** |
| **Outside the guarantee — platform principal** | Firebase Storage service agent | Documented separately; its effective evidence permissions are **not** claimed absent without verification |

**M5 identities.** `evidence-sweeper`, `evidence-quarantine`, `evidence-restore`,
`evidence-retention-deleter`, `legacy-inventory`, `legacy-migrator` and `legacy-token-rotator` are not
required for Configuration B and need not be provisioned for it. If any of them exists in the staging
project while the test runs, it is treated as an **evidence-specific identity**: it must hold exactly
its §11 permissions and nothing broader, and any broader access is a **fail**. It is never placed in
the "outside the guarantee" groups. Their own operational tests belong to M5 staging.

**Mixed-purpose claiming callables (P17).** `evidence-claim-runtime` is listed above as an
evidence-specific identity, but the five callables it would run also perform non-evidence work
(§11.1). Until P17 is decided, Configuration B results for those callables are recorded separately
and are **not** counted as demonstrating isolation of their non-evidence logic. Under P17-A, the
identities that run the split-out non-evidence work belong to the isolation target and the pass
criterion below applies unchanged. Under P17-B, the five callables are an explicit, documented
exception; `evidence-claim-runtime` is checked against its §11 permissions plus the U17 non-evidence
permissions; and a pass establishes only the narrower guarantee stated in §11.1.

**`submitInspection` (U21).** It is not one of the five claiming callables and is not added to P17.
In current source it performs no Storage operation and no claim; it copies an existing URL reference
in a Firestore batch (§5). It therefore needs no evidence-object permission and belongs to the
**isolation target** as a non-evidence function. If the eventual U21 design gives it any evidence
operation, that is a new identity question for the owner, not an implied extension of
`evidence-claim-runtime`.

Method (staging only): run evidence-related functions under the evidence-specific identities; move or
redeploy the non-evidence functions under test to identities without Editor after identifying and
granting the permissions they need; test non-evidence functions separately to establish their
requirements and migration implications (do not assume all 109 functions can be migrated in one
step); separate runtime permissions from deployment/build permissions (U17); test rollback.

**Pass:** for each identity in the isolation target, attempts to read, list, create, update and
delete evidence objects are all refused; each evidence-specific identity succeeds at its required
operations and is refused for every other operation; all non-evidence functions under test still pass
their own functional checks. **Fail:** any isolation-target identity succeeds at any evidence
operation, or isolation can only be achieved by breaking non-evidence functions or deployments.

**If separation cannot be achieved without affecting other functions:** record the blocking
functions and permissions; P15 stays OPEN with the residual risk stated; the owner decides between
further migration work, an IAM deny-policy feasibility assessment (P15 option 3) or explicit
risk acceptance. No production change follows from the trial without separate approval.

The **P15 pass criterion** is this boundary: P15 can be resolved only when Configuration B passes
for the defined isolation target, as defined after the P17 decision. P15 cannot be resolved while
P17 is undecided, and is never resolved merely because evidence-specific identities have been
created. Configuration B has **not** been run and least privilege has **not** been achieved.

### 13.5 Items the trial must cover

U3 (IAM Conditions, list scope, default-bucket uniform access status), U4 (signBlob-only
impersonation), U5 (Cache-Control, CORS), U10 (E1 lookups), U11 and U14 (signed PUT size/checksum and
generation precondition, if E2 is trialled), U12 (separate bucket linking and service agent), U15
(duplicate-submission matching), U16 (released-build training reads), U17 (least-privilege runtime
and deployment/build requirements, including the non-evidence runtime permissions of each of the
five claiming callables, §11.1), U18 (legacy-rule membership/revocation behaviour for §9
recovery), U19 (whether Firestore access can be narrowed below project level), U20 (operator
impersonation workflow, scope and grant expiry/revocation, §11.2), and the §8 adversarial path and
§9 client-side recovery tests below.

### 13.6 E2 signed-PUT and legacy-path acceptance tests (staging)

**E2 signed PUT (U11, U14)** — only if E2 is trialled. With an upload range of 1 byte to just under
25 MB (exact bounds to be fixed in the implementation):

| Test | Expected result |
|---|---|
| Payload below the minimum (0 bytes) | Refused |
| Payload exactly at the minimum | Accepted |
| Payload exactly at the maximum | Accepted |
| Payload one byte above the maximum | Refused |
| Incorrect `content-type` | Refused (signature mismatch) |
| Missing or altered signed metadata (`x-goog-meta-uploadedby`, `x-goog-meta-sha256`) | Refused |
| `x-goog-if-generation-match: 0` missing or altered | Refused (signature mismatch) |
| PUT to an object path that already exists | Refused (expected HTTP 412) |
| Second PUT with the same URL after a successful upload | Refused, **and the first object's contents and metadata are unchanged** (verified by re-reading and comparing SHA-256) |
| Attempted overwrite by any other route using the upload signer | Refused |
| Attempted delete by `evidence-upload-signer` | Refused |
| Use of an expired signed URL | Refused |

A create-only result is accepted only when the "second PUT" row passes with the first object's
contents demonstrably unchanged. The size constraint is **not** considered proven because
`x-goog-content-length-range` appears in Google Cloud documentation; it is proven only by these tests.
U11 and U14 remain **STAGING-VERIFY** until then.

**Legacy path derivation (§8)** — for the viewing callable, adversarial stored values must all be
refused without signing: another bucket; another host; another organisation; another record; extra
path segments; `..` and `.` segments; empty segments; malformed percent-encoding; double-encoded
separators (`%252F`, `%2F` after decoding); backslashes; control characters; a user-info, port or
fragment in the URL; and a `storagePath` containing `%`. Explicitly, both of the following must be
refused:

- a URL whose encoded file name is `50%25%20off.jpg` (which decodes once to `50% off.jpg` and must
  be refused because the decoded name contains `%`);
- the equivalent raw `storagePath` file name, `50% off.jpg`.

A hazard raised from an inspection item, whose stored `photoUrl` points under
`organizations/{org}/inspections/{inspectionId}/`, must be refused for that hazard unless P18 is
decided otherwise. Further cases for U21 and the file-name findings (§5):

- the M5 inventory dry run classifies an inspection photo referenced by both the inspection item and
  a hazard as referenced, never as unreferenced, and never selects it for quarantine;
- a hazard whose `inspectionId` names an inspection in another organisation, or whose URL differs
  from the originating item's `photoUrl`, is refused and reported;
- objects uploaded through the current SDK with file names containing `%`, `#`, `?`, spaces and
  non-ASCII letters, to confirm how each is encoded in the download URL and which §8 accepts.

Valid values for each of the five legacy categories (without `%`) must be accepted. These are staging
acceptance tests; none has been performed or passed.

**Client-side case C recovery (§9)** — for the app's outbox recovery, using synthetic queued items:

| Test | Expected result |
|---|---|
| Each §9 requirement 1–6 violated in turn (wrong scheme or host, user-info, port, fragment, extra path segments, wrong bucket, malformed escape, any `%` after decoding, backslash, control character, empty, `.` or `..` segment, leading or trailing `/`) | Refused; treated as case E; **no** fetch, SDK read or fallback read is attempted; item kept |
| URL carrying a `token` query parameter | The token is never used or sent; validation depends only on the path |
| Queued item whose `uid` differs from the signed-in user | Refused before any read; item kept |
| URL whose decoded path names a different organisation, category or record from the queued item | Refused (requirement 8); item kept |
| Altered queue: current user's `uid` paired with another organisation's or record's identifiers and a matching URL | Client checks pass, so the outcome depends **only** on Storage Rules; recorded as evidence for U18 |
| Valid URL; object readable | One SDK read by the canonical path; the original URL is never fetched |
| Valid URL; object missing or read refused | Case D ("needs help"); item kept |
| Membership revoked after an earlier successful validation, then retried | The read is evaluated afresh by the current rules (no cached decision); outcome recorded for U18 |
| Production build given an emulator-host URL | Refused |

None of these tests has been performed or passed.

---

## 14. Rollout phases and milestones (M0–M7)

**Protocol phases (P8):** **Phase A** observation — server accepts both protocols and counts legacy
requests (presence of `photoUrl`/`downloadUrl`, an old-style path, or `protocol ≠ 2`; missing
`clientVersion` = "unversioned"; users counted via daily-rotated HMAC'd uids; no paths, URLs, tokens
or device ids); **Phase B** readiness — M3 live on web and Android, `protocol: 2` adopted, legacy
recovery queue drained, owner threshold met, owner approval; **Phase C** enforcement — server refuses
the legacy protocol with `failed-precondition` and an update message. Server protocol cutoff (P8) and
Storage-rule removal (M1b, M7) are separate controls.

### 14.1 Approval types

Four distinct approvals apply; none implies another:

1. **Staging-only IAM validation (P1).** Identities and grants in the staging project only. Never
   authorises production identity creation or IAM changes.
2. **Production IAM approval and identity provisioning.** Creating a proposed identity or granting
   any role in `jva-safety`, per milestone (§11.1).
3. **Local implementation approval.** Writing and testing code or rules locally for a milestone.
4. **Production deployment approval.** Deploying rules, functions or client builds.

**P15/M2 gating (owner decision P16 — OPEN — OWNER DECISION REQUIRED).** Two alternatives are
recorded; neither is chosen:

- **P16-A:** M2 waits until P15 is resolved and the identity isolation defined in §13.4 has been
  demonstrated.
- **P16-B:** M2 may proceed once P15 is included in the staging-trial plan, with the residual risk
  (evidence is not isolated from other functions while they keep project-wide Editor)
  explicitly accepted by the owner, and evidence-isolation work remaining a **release blocker** for
  M4 and M7.

**P16 timing and its relation to P17 and P15.** Deciding P17, demonstrating the P15 isolation
criterion, deciding P16 and approving M2 are four separate steps; none implies another (order in
§17). Neither P16 alternative is prohibited, and both keep the meanings above. However, P16-B cannot
be meaningfully decided before the owner has considered the P17 outcome and the resulting P15
isolation evidence, because the residual risk that P16-B accepts depends on them:

- **Under P17-B**, the residual risk explicitly includes that the non-evidence logic inside the five
  mixed-purpose claiming callables executes with the evidence permissions held by
  `evidence-claim-runtime` (`storage.objects.get` and `update` on evidence objects), in addition to
  the project-wide Editor risk stated in P16-B.
- **Under P17-A**, the isolation boundary is different — the split-out non-evidence work runs under
  identities in the isolation target — and the split may have implementation, client-compatibility
  and claim/record atomicity implications that have not been assessed (§11.1).

P15 is assessed against the isolation boundary resulting from the selected P17 alternative (§13.4,
§15). Under P16-A, M2 waits until P15 is resolved against that boundary. P16-B remains meaningful
once that evidence exists — it lets M2 proceed without P15 being resolved — but it is an **explicit
owner risk-acceptance decision**: it does not follow automatically from a staging test passing, and a
passing Configuration B result does not select it. Neither P16 alternative is an M2 approval; M2
still requires all its dependencies below and approvals of types 3, 2 and 4 (§14.1).

| Milestone | Scope | Depends on | Status |
|---|---|---|---|
| M0 | Staging project, staging build of the released commit, synthetic data | U1, U8 | OPEN — not started |
| M1a | Explicit legacy folder rules, no list/delete; `safety_learning` get-only | — | **Implemented, emulator-tested and committed locally (`597c105`, not pushed); not deployed.** Production baseline verified (pre-M1a, §18.5). Production deploy NOT AUTHORISED — see the staged gate in §18.9 |
| M1b | Deny `update` on legacy folders | Phase B evidence, P12 | NOT AUTHORISED |
| M2 | Shared server evidence validation; new evidence rules block; claim transaction; Phase A metrics; atomic hazard/incident creation; server-side `already-exists` matching | **Decisions:** P14, P11, P10, P13; P17 (what runs as `evidence-claim-runtime`, §11.1); P15 per owner decision P16 (OPEN). **Verification:** U17 (claim-runtime permissions, including each claiming callable's non-evidence permissions); if E1, U10; if E2, P1 staging validation of U4, U11, U14. **Prior milestone:** M1a deployed. **Production identities (§11.1):** `evidence-claim-runtime` (E1 and E2); if E2, also `evidence-upload-issuer` and `evidence-upload-signer`; sweeper not required. **Approvals (§14.1):** type 3 to implement; type 2 for the identities above; type 4 to deploy | NOT AUTHORISED — **not ready merely because U9 is resolved**; not E2-ready until the E2 dependencies are verified |
| M3 | Client upload protocol and outbox v2 with legacy recovery | M2 | NOT AUTHORISED |
| M4 | Controlled evidence access (signed GET URLs) for new evidence, and for historical evidence via the verified legacy-prefix path (§8) | M2, M3; P1 staging validation (U4, U5, §13.6 legacy-path tests); U3 (legacy signer scope); **U21/P18:** inspection-origin hazard photos are refused under §8, so release requires P18 to be decided or the owner's explicit acceptance that those photos become unavailable through the hazard (they are not a security blocker); **production identities (§11.1):** `evidence-access-runtime`, `evidence-signer`, `legacy-evidence-signer` — approval type 2; type 3 to implement; type 4 to deploy | NOT AUTHORISED; does not revoke legacy token URLs; rollback flag reverts to stored URLs (rollback only, §8) |
| Phase C | Server refusal of legacy protocol | Phase B, P8 | NOT AUTHORISED |
| M5 | Legacy inventory, classification, additive migration, quarantine, per-category token rotation | M4 (legacy viewing via the verified legacy-prefix path must be live before tokens are rotated), P5, P9; U21 inventory rules for cross-record references (§10); **`evidence-sweeper` before any quarantine run**; **production identities (§11.1):** quarantine, restore, retention-deleter and legacy identities — approval type 2; per-run approval for destructive operations | NOT AUTHORISED; rotation and deletion irreversible, approved per run |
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

## 15. Decision register (P1–P18, P2a)

All items are **PROPOSED or OPEN**. None has been formally approved by the product owner.

| ID | Decision | Proposed default / note | Status |
|---|---|---|---|
| P1 | Staging-only IAM trial | Configurations A and B (§13), including the §13.6 tests; **staging only — never authorises production identity creation or IAM changes** (approval type 2, §14.1, is separate) | OPEN |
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
| P14 | Upload eligibility mechanism | E1 or E2 (§7). U9 confirms the E1 service-agent role is granted; E1 remains unproven; the historical 403 is unexplained; limits/latency/cost unknown. E2 additionally depends on P1, U4, U11, U14 and the E2 identities (§11). Uploader direct-read fallback recorded here. | OPEN |
| **P15** | **Default Compute service account: project-wide Editor role and least-privilege remediation** | See below; pass criterion defined in §13.4 | **OPEN — HIGH PRIORITY** |
| **P16** | **Whether M2 waits for P15 resolution (P16-A) or proceeds after P15 trial planning with accepted residual risk (P16-B)** | Both alternatives in §14; neither chosen. Decided only after the P17 outcome and the resulting P15 isolation evidence have been considered (§14, §17). P16-B is an explicit owner risk acceptance, not a consequence of a test passing; under P17-B its residual risk includes the five mixed-purpose callables' non-evidence logic running with `evidence-claim-runtime`'s evidence permissions. Neither alternative is an M2 approval | **OPEN — OWNER DECISION REQUIRED** |
| **P17** | **Mixed-purpose claiming callables: split their evidence-claim and non-evidence responsibilities onto separate runtime identities (P17-A), or keep each callable whole under `evidence-claim-runtime` with a clearly qualified, narrower isolation guarantee (P17-B)** | Both alternatives and their effect on the §13.4 isolation target and the P15 pass criterion in §11.1; neither chosen; informed by U17 | **OPEN — OWNER DECISION REQUIRED** |
| **P18** | **Who may view an inspection photo that `submitInspection` copied onto a hazard (U21): P18-A — only those who may view the originating inspection, served through the inspection record and its own prefix (Workers lose the access the hazard gives them today); P18-B — anyone who may view the hazard, which needs an explicit, separately specified exception to §8 tied to the server-written `inspectionId` and `inspectionItemId`, and keeps inspection photos visible beyond the inspection read rule; P18-C — not available through the hazard (viewable only through the inspection, where policy allows)** | No default proposed; neither chosen. Today the hazard record already exposes the photo's token URL to every active member (§5). Decide before M4 release, or accept that the photos become unavailable through the hazard (§14) | **OPEN — OWNER DECISION REQUIRED** |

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

Resolution requires **all** of the following: P17 has been decided; the isolation target resulting
from the selected P17 alternative has been defined (§13.4); Configuration B has passed against that
complete target; and, under P17-B, the narrower guarantee and its residual risk have been expressly
recorded in the resolution and accepted by the owner. It also requires staging evidence
(Configuration B, U17) on: the permissions existing functions actually need; whether deployment/build relies on the Editor grant; which identities the evidence
functions should use; how other functions migrate away from broad privilege; whether the result gives
genuine evidence isolation; and how rollback works if a function or deployment fails.

**P15 is not resolved by creating identities.** Creating, or validating in staging,
`evidence-claim-runtime` or any other evidence-specific identity does not resolve P15. Nor does a
successful test against an incomplete isolation target — for example one that omits the identities
running split-out non-evidence work under P17-A, or that does not record the P17-B exception. P15 also
cannot be resolved while P17 is undecided: under P17-A the isolation target includes the identities
that run the split-out non-evidence work; under P17-B, P15 can be resolved only against the narrower,
qualified guarantee in §11.1, with its residual risk stated in the resolution and explicitly accepted
by the owner.
**No production identity or IAM change is authorised.**

---

## 16. Unresolved technical questions (U1–U21)

| ID | Question | Status |
|---|---|---|
| U1 | Staging Firebase project does not exist (owner action) | OPEN |
| U2 | No inventory of deployed app versions; needs `clientVersion` reporting (M3) | OPEN |
| U3 | IAM Condition syntax/prefix behaviour; `list` not prefix-constrainable; uniform bucket-level access requirement; **default bucket's current uniform-access status**; whether `legacy-evidence-signer` can be limited to the five legacy folders (if not, the §8 callable validation is the only boundary) | OPEN — STAGING-VERIFY |
| U4 | signBlob-only signing through impersonated credentials, or `getAccessToken` also needed (signed GET for M4; also signed PUT under E2) | OPEN — STAGING-VERIFY |
| U5 | `Cache-Control` on signed-URL responses; bucket CORS for web (GET; PUT under E2) | OPEN — STAGING-VERIFY |
| U6 | D5 append-only evidence history (needed by P6) | OPEN |
| U7 | P7 risk acceptance signature | OPEN |
| U8 | Release baseline. **Android: UNKNOWN** — no distributed APK/AAB was available; no local APK/AAB, release metadata, keystore, CI release configuration or distribution record found; `1.0.0+1`; package `com.example.jva_safety`; release build configured with the debug signing config (§18.2). **Web: PARTIALLY CONFIRMED** — live Hosting version `8010b707a34bf6bb` (released 2026-11-16 12:31:54 UTC) matches the local `build/web` artefact file-for-file; source commit most likely `cd5d6d8` but not proven (§18.3). | OPEN (Android UNKNOWN; web PARTIALLY CONFIRMED) |
| U9 | Default Compute service account roles and deployed function identities | **RESOLVED 2026-11-25** — see §12: all 109 deployed functions run as `585202248724-compute@developer.gserviceaccount.com` with project-level `roles/editor` (plus `eventarc.eventReceiver`, `run.invoker`); Storage service agent holds `firebaserules.firestoreServiceAgent` and `firebasestorage.serviceAgent`. Role grants confirmed; E1 behaviour untested. |
| U10 | Whether E1 cross-service lookups work (cause of historical 403, limits, latency, cost) | OPEN — STAGING-VERIFY |
| U11 | Whether signed PUT URLs enforce the size range, content type, signed metadata and checksum (E2); acceptance tests in §13.6 (below-minimum, exact minimum, exact maximum, above-maximum, wrong content type, missing/altered metadata, expired URL) | OPEN — STAGING-VERIFY |
| U12 | Linking a new bucket to Firebase and granting its service agent access | OPEN — STAGING-VERIFY |
| U13 | Product wording and support process for "needs help" recovery items | OPEN |
| U14 | Signed PUT create-only behaviour (E2): missing/altered `x-goog-if-generation-match: 0`, PUT to an existing path, second PUT leaving the first object unchanged, overwrite and delete attempts by `evidence-upload-signer` (§13.6) | OPEN — STAGING-VERIFY |
| U15 | Duplicate-submission matching (`matched`/`mismatch`/`unverifiable`) incl. old-APK replay and concurrent creates | OPEN — emulator + STAGING-VERIFY |
| U16 | Released builds read training files only via token URLs (no SDK `get`/`list` on `safety_learning`) | OPEN — needs U8 |
| **U17** | **Least-privilege runtime permissions of the existing functions — including the non-evidence work of the five claiming callables that would run as `evidence-claim-runtime` — and whether deployment/build depends on the default Compute Editor grant (supports P15). For each of the five claiming callables, the non-evidence runtime permissions it requires, identified separately from its evidence permissions and from deployment/build permissions (input to P17, §11.1)** | **OPEN — STAGING-VERIFY** |
| **U18** | **Legacy-folder read rules and §9 recovery: whether the legacy `get` rules need organisation- and record-level restrictions before the §9 case C recovery path is relied on, and a test that a membership revocation actually prevents the next SDK read. The locally implemented M1a rules allow `get` to any signed-in user. **Revision 20:** the rules deployed in production are now known (§18.5) — the pre-M1a wildcard, which allows any signed-in user to read, list, write and delete in every organisation folder, so production currently provides no membership-aware protection for legacy reads either. This establishes the baseline only; the membership/revocation behaviour of any proposed restriction still needs staging verification.** | **OPEN — STAGING-VERIFY** |
| **U19** | **Whether Firestore access for a service identity (in particular `legacy-migrator`, and the Firestore read held by other identities) can be narrowed below project level — for example to particular collections or fields, by a custom role or an IAM Condition. Not known to be possible; until confirmed, all Firestore grants in §11 are treated as project-wide and any narrower scope as procedural.** | **OPEN — STAGING-VERIFY** |
| **U20** | **Operator impersonation (§11, §11.2): that an operator granted `iam.serviceAccounts.getAccessToken` on one target identity can run the approved script through it and cannot impersonate any other identity; that a custom role containing only that permission works for the workflow; and that the chosen grant expiry or revocation mechanism actually removes access. No such grant exists; none has been tested.** | **OPEN — STAGING-VERIFY** |
| **U21** | **Cross-record evidence references from `submitInspection` (§5): each hazard raised for a "Not OK" item stores the item's `photoUrl` (a URL under `organizations/{org}/inspections/{inspectionId}/`) plus `inspectionId` and `inspectionItemId`; the inspection keeps its own reference. §8 refuses the URL as hazard evidence. Established from source: the copy is reference-only (no Storage operation, no claim); no other workflow creates such references; triggers do not use evidence URLs. Still open: (1) the viewing policy — owner decision P18; (2) how a deficiency hazard references inspection evidence once M2 claims tie each object to one record (§6.1 refuses a claim for a different record), so `submitInspection` must not claim it — design not yet made; (3) final M5 classification (§10); (4) how many such hazards exist, unknown until the M5 inventory; (5) whether production behaves as the source does. `submitInspection` stays outside P17 and in the §13.4 isolation target (§13.4).** | **OPEN** |

---

## 17. Implementation status and what is not authorised

**CONFIRMED status at Revision 25:**

- M1a: implemented, emulator-tested and committed locally (`597c105`, not pushed); **not
  deployed**. Production runs the pre-M1a Storage rules (§18.5).
- M1b: not approved. M2–M7: **not approved; not started**.
- P1 not approved; U1 staging project not created; no staging IAM trial has occurred.
- No production IAM change has occurred; no evidence bucket and no evidence identities exist.
- E1: the cross-service Firestore-lookup mechanism failed in production historically (403;
  removed in commit `939dd56`) and the proposed E1 mechanism has **not been successfully validated
  since that failure**. E2 has not been tested.
- U9 is the only resolved item in this register. P1, P11, P14, P15, P16, P17 and P18 are OPEN; U1 and U8 are
  OPEN; M2–M7 are not authorised.
- The corrective-action hardening and D1 (`2ce49dd`) and the Safety Officer backend and app
  (`e5a6c68`, `c4a67c0`) are **not deployed**: functions were last deployed on 2026-11-16 and the
  live web build predates those commits (§18.3–§18.4). Production Firestore rules are the
  pre-Safety-Officer version (§18.7).
- Three local commits (`2ce49dd`, `597c105`, `4fae10d`) are ahead of `origin/master` and have not
  been pushed (§18.1).

**NOT AUTHORISED by this document:** any milestone beyond local M1a; deployment of M1a; staging
project creation or staging IAM changes; any production IAM, bucket, rules, CORS or configuration
change; any identity provisioning; evidence migration, token rotation, quarantine or deletion;
changes to the default Compute service account; Git staging, commit or push. Each of the four
approval types in §14.1 is required separately.

**Next decisions for the owner (in order).** This orders decision points only. Recording it
authorises no step, makes no decision on the owner's behalf, and replaces none of the separate
approvals in §14.1.

1. **Framing.** Identify P15's intended isolation objective (the §13.4 isolation target) and the
   P17 architectural question (§11.1), so that both are included in staging planning. Neither is
   decided at this step.
2. **Staging prerequisites — separate owner actions.** U1 (whether to create the staging project)
   and P1 (whether to approve the staging-only trial with Configurations A and B). Neither implies
   the other, and neither has been given.
3. **Staging evidence.** Only if U1 and P1 are approved: the staging trial establishes U17 —
   including each claiming callable's non-evidence runtime permissions — and produces the
   Configuration A and Configuration B evidence. P14 (E1 or E2) and P11 (separate evidence bucket)
   are decided from trial evidence on their own existing dependencies (§15); they do not depend on
   P17.
4. **P17.** The owner decides P17-A or P17-B using the U17 and Configuration B evidence.
5. **P15.** P15 can be resolved only after the isolation target is defined under the selected P17
   outcome and Configuration B has passed against that target (§13.4) — under P17-B, against the
   narrower, qualified guarantee with its residual risk explicitly accepted (§11.1, §15).
6. **P16.** The owner decides P16-A or P16-B with the P17 outcome and the resulting P15 isolation
   evidence available (§14). P16-B is an explicit risk acceptance, not a consequence of a test
   passing.
7. **M2.** Remains subject to all its §14 dependencies and to separate explicit approvals (type 3
   to implement, type 2 for its identities, type 4 to deploy).
8. **Before M4.** P18 (viewing policy for inspection photos copied onto hazards, U21), or the
   owner's explicit acceptance that those photos become unavailable through the hazard. This is
   independent of steps 4–6.

---

## 18. Release baseline and production security findings (Revision 20)

**Source:** the read-only Release Baseline, Staging Readiness and M1a Production Rules Audit of
2026-11-25. Nothing in this section is an owner approval. Provenance tags: **[repo]** repository
inspection; **[git]** Git commit or file hash; **[rules-api]** Firebase Rules API (read-only GET);
**[hosting-api]** Firebase Hosting API (read-only GET); **[functions-list]** read-only Cloud
Functions listing; **[test-history]** previously recorded emulator result; **[inference]** a
conclusion drawn from the evidence, not directly observed. Statuses: CONFIRMED, PARTIALLY CONFIRMED,
UNKNOWN, OPEN, NOT AUTHORISED.

### 18.1 Git baseline at the time of the audit

- Branch `master`, HEAD `4fae10df1046c0fa30c7041b0720bcf802279a85`, three local commits ahead of
  `origin/master`, working tree clean, no push. **[git]**
- The three local commits:
  1. `2ce49dd590e81365d6a3cf92e76aac5689cbd1ac` — corrective-action hardening and D1;
  2. `597c1050f0b0fff7dd0d4929cb70a98c53b23abe` — M1a Storage rules containment;
  3. `4fae10df1046c0fa30c7041b0720bcf802279a85` — this decision record, Revisions 6–19.
- These commits are local only and establish nothing about production deployment.

### 18.2 Android release baseline (U8) — UNKNOWN

- No distributed APK or AAB was available for inspection.
- In the inspected repository and environment: no APK/AAB, `output-metadata.json`, keystore, CI
  release configuration, Git tags, release notes or distribution record. **[repo]**
- `pubspec.yaml` reports `version: 1.0.0+1`; the package id is `com.example.jva_safety`; the
  release build type is configured with the **debug** signing config. **[repo]**
- These are findings about the repository only. They do **not** establish how, from which commit or
  with which signing certificate any APK distributed outside this environment was built.
- **No source commit is asserted for the Android release.** U8 stays OPEN until the actually
  distributed APK, or equally reliable release provenance, is supplied and inspected.

### 18.3 Web release baseline (U8) — PARTIALLY CONFIRMED

- Live Hosting version `8010b707a34bf6bb`, released 2026-11-16 12:31:54 UTC; no later live
  release. **[hosting-api]**
- The 42 files recorded in this machine's Firebase CLI deploy cache have hashes identical to the live
  version's files; the two additional live files (`__/firebase/init.js`, `__/firebase/init.json`)
  are Firebase-managed. **[hosting-api]**, **[repo]**
- That local `build/web` artefact was built on 2026-11-16 at about 15:27 EAT. **[repo]**
- Source commit: **most likely `cd5d6d8`** (built after it was committed and before the next commit;
  its bundle contains text added in `cd5d6d8` and none from later commits). **[inference]** Exact
  provenance is **not proven**: uncommitted working-copy changes at build time cannot be excluded.
- The live web release therefore predates `e5a6c68` (Safety Officer backend), `c4a67c0` (Safety
  Officer app) and the three local commits in §18.1.

### 18.4 Backend deployment baseline — CONFIRMED (timing)

- All 109 deployed functions were last updated on 2026-11-16 between 12:30:30 and 12:31:40 UTC.
  **[functions-list]**
- Commits after `cd5d6d8` — the Safety Officer backend, the corrective-action hardening and D1 — are
  not represented in that deployment. **[inference]** from the timing and commit dates. The exact
  source tree deployed is not proven; local function source must not be assumed deployed.

### 18.5 Production Storage rules — CONFIRMED (pre-M1a)

- Firebase project `jva-safety`; Storage bucket `jva-safety.firebasestorage.app`. **[rules-api]**
- Active release `firebase.storage/jva-safety.firebasestorage.app`, ruleset
  `787f3d27-f3e0-47a9-aaa5-769a78b21a5a`, created 2026-10-26 07:58 UTC, released 2026-10-29
  14:04 UTC. **[rules-api]**
- The deployed ruleset is **byte-identical to `storage.rules` at `feea4e9`** — the pre-M1a version
  (unchanged in `c4a67c0`). **[rules-api]**, **[git]**
- Production implications:
  - the broad `organizations/{organizationId}/{folder}/{rest=**}` wildcard is deployed;
  - any signed-in user may read (including list) and write (including delete) under it;
  - `safety_learning` is `read`, including list;
  - **none of the eight M1a containment properties is deployed.** Production is **not** protected
    by M1a; S1–S3 remain at their pre-M1a extent in production.

### 18.6 Local M1a status

- Committed locally at `597c1050f0b0fff7dd0d4929cb70a98c53b23abe`. **[git]**
- Contents: the five explicit legacy folder blocks; legacy access limited to signed-in `get`,
  `create` and `update` under the size limit; client `list` and `delete` denied; `safety_learning`
  get-only; the broad wildcard removed; the catch-all deny retained. **[git]**
- Emulator result previously recorded: 48/48. **[test-history]**
- No rules deployment has occurred.
- Local test success is **not** proof of production deployment, nor of runtime compatibility with
  every distributed client.

### 18.7 Production Firestore rules — CONFIRMED (pre-Safety-Officer)

- Active ruleset `2d728933-f7c3-432e-a29e-18f201db651d`, released 2026-10-29 14:04 UTC.
  **[rules-api]**
- Byte-identical to `firestore.rules` at `feea4e9`; the Safety Officer Firestore rules changes in
  `e5a6c68` are **not deployed**. **[rules-api]**, **[git]**
- A future Safety Officer release needs its own separately reviewed plan covering backend, Firestore
  rules and client together. Firestore rules are **not** part of the M1a Storage-only deployment.

### 18.8 Staging readiness (M0/U1) — OPEN

No staging Firebase project exists. Production-bound configuration needing staging equivalents
**[repo]**: FlutterFire options (`lib/firebase_options.dart`); Android `google-services.json`;
Firebase app ids in `firebase.json`; `.firebaserc` project and storage target; the hard-coded
Firebase configuration in `web/firebase-messaging-sw.js` (not changeable by build-time settings);
the production fallback in `functions/src/push_callable.ts`; Storage CORS origins
(`storage.cors.json`); and the shared offline service-worker cache name (`web/offline_sw.js`).

**Package-id collision risk:** a staging Android build with the same package id
(`com.example.jva_safety`) could replace the production installation; a distinct staging
application id is needed.

**Proposed M0 sequence (a proposal only — no step is authorised or executed by recording it):**

1. Create a separate staging Firebase project.
2. Register staging apps and configure staging Firebase resources.
3. Implement a staging build target, a distinct Android package id, a visible STAGING banner,
   start-up project/bucket assertions and a staging service-worker configuration.
4. Configure staging CORS and deploy to staging only.
5. Seed synthetic data and test accounts, with staging-scoped cleanup.
6. Seek separate P1 approval before any staging IAM trial.

### 18.9 M1a production deployment gate

These are separate states; none implies the next.

| # | State | Current status |
|---|---|---|
| 1 | Local implementation complete | **Complete** (`597c105`) |
| 2 | Local emulator tests passed | **Passed** — historical 48/48 **[test-history]** |
| 3 | Production baseline verified | **Verified** — pre-M1a ruleset `787f3d27…` (§18.5); also the rollback target |
| 4 | Compatibility with actually released clients | **Android: unverified** (U8). **Web: assessed against the identified live build only**, not all clients |
| 5 | Deployment and rollback procedure reviewed | **Not yet documented or reviewed** (would deploy Storage rules only; Firestore unchanged) |
| 6 | Explicit owner approval | **Absent** |
| 7 | Production deployment executed and independently verified | **Not performed** |

M1a production deployment is **NOT AUTHORISED**. Technical readiness for a deployment review is not
permission to deploy.

### 18.10 Effect on open items

- **U8:** narrowed, still **OPEN** — Android UNKNOWN; web PARTIALLY CONFIRMED.
- **U18:** still **OPEN**. The production baseline is now known (§18.5) and is broader than M1a;
  membership/revocation behaviour of any restriction still needs staging verification.
- **U1, P1, P7, P11, P14, P15, P16, U3, U4, U10–U20:** unchanged and **OPEN**. E1/E2 not chosen;
  P16-A/P16-B not chosen.
- **M1a production deployment, M1b and M2–M7:** **NOT AUTHORISED**.
