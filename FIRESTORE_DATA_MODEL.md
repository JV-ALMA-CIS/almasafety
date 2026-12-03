# JVA Safety — Firestore Data Model

**Status:** Reflects the implemented data model as of the 4-role platform redesign (see PROJECT_CONTEXT.md §12–19) and the subsequent multi-organization membership migration, which moved `organizationId`/role/`workerType`/`trade`/`siteIds`/`supervisorUid` off `users/{uid}` onto a `users/{uid}/memberships/{organizationId}` subcollection so a Site Manager or Foreman can belong to more than one organization at once. Where this document describes fields not yet implemented in code, that is called out explicitly.

Collections are nested under `organizations/{organizationId}/...` so organization isolation is enforced by path structure, matching `firestore.rules`. Document IDs are Firestore auto-IDs; entities reference each other via explicit ID fields.

---

## 1. Conventions

Every document in an operational collection carries:

```
organizationId: string   // redundant with path, kept for defense-in-depth and collectionGroup queries
projectId: string?       // where applicable
siteId: string?          // where applicable
createdAt: Timestamp
createdBy: string        // uid
updatedAt: Timestamp
updatedBy: string        // uid
```

Documents that represent **auditable safety records** (see §9) additionally never allow client-side field mutation after a `status`/`completedAt` transition marks them closed — enforced in security rules, not just convention.

**Platform roles.** JVA Safety uses exactly four platform authorization
roles: `admin`, `siteManager`, `foreman`, `worker` (PROJECT_CONTEXT.md §12).
`admin` is platform-level and stored as `platformRole` on `users/{uid}` — an
Admin belongs to no organization and holds no membership document. Every
other role (`siteManager`, `foreman`, `worker`) is **per-organization**,
stored as `role` on a `users/{uid}/memberships/{organizationId}` document —
see §2 below — because a Site Manager or Foreman may operate across more
than one organization at once, each with its own role, worker type, site
assignment and status. `role` (per membership) is distinct from `workerType`
(`jvaEmployee` | `contractor` | `subcontractor` | `other` — employment
relationship) and from `trade` (e.g. Electrician, Mason, Plumber — job
discipline, worker-only), both also per-membership. None of these fields may
be written by the client at registration or assignment time — only through
the authorized approval/assignment Cloud Functions.

### 1A. R1 role model, system-only Admin and Stop Work

The restructure's R1 foundation (`functions/src/permissions.ts`) fixes the
roles as **Worker, Foreman, Site Manager, Safety Officer** plus a
**restricted, system-only Admin**:

- **Site Manager** — cross-project OPERATIONAL scope (every project and
  site) through an active `siteManager` membership (decision D-1). The
  legacy `organizations/{orgId}.managedBy` fallback still works, but every
  grant through it is logged (`LEGACY_MANAGED_BY_FALLBACK`); it is removed
  only after `scripts/check_managed_by_readiness.ts` proves every Site
  Manager holds a membership.
- **Safety Officer** — cross-project INDEPENDENT OVERSIGHT (empty
  `siteIds`): site-safety verification and sole Stop Work resumption
  authority. No operational scope.
- **Admin** — SYSTEM ADMINISTRATION plus CONTENT GOVERNANCE. System
  administration: accounts, approvals and roles, memberships,
  organization/project/site structure, and assigning people to sites.
  Admin performs **no operational safety action** and reads **no
  operational safety record**: no activity, activity assignment, meeting,
  hazard, incident, inspection, corrective action, alert, Stop Work,
  pre-start, man-hours, emergency information, learning record, learning
  item, requirement, meeting point or risk assessment. Every operational
  callable refuses it (`permission-denied`, proven for each one by
  `functions/test/admin_operational_denial_callable.test.js`);
  `firestore.rules` grants it reads only on users, memberships,
  organizations, projects, sites and its own notifications; it receives no
  operational notification; and the app gives it a system-administration
  menu, route allowlist (`systemAdministratorRoutes`) and dashboard only.
  Shared helpers (`requireOrganizationScopedManager`,
  `requireOrganizationScopedManagerOrForeman`) refuse Admin unless the
  caller opts in with `{allowSystemAdmin: true}` — only the
  organization/project/site and site-assignment callables do. Historical
  records are untouched.
- **Exactly five roles** — Admin, Site Manager, Safety Officer, Foreman,
  Worker. There is no other role, membership type, organization-only
  category, approval role or approval-permission system. (The earlier
  `contentPermissions`, per-capacity video approvals and two-Admin backup
  route were withdrawn; any such stored field is ignored.)
- **Content governance is the Admin role's own duty** — held by EVERY
  active Admin through the role, with no extra grant and no narrower
  video-only variant (`isContentGovernanceAdmin`). Anyone else who must
  approve videos is given the existing Admin role.
- **Safety Plan upload (Admin).** The CEO/Project Manager and the Quality
  Analyst jointly approve each site's Safety Plan OUTSIDE the platform; an
  Admin then uploads it and RECORDS that external joint approval
  (`validateExternalApprovalEvidence`): `kind` (`original` |
  `substantiveAmendment` — identical rules), exactly two approvers, one
  `ceoOrProjectManager` and one `qualityAnalyst`, different people, each
  with a name and a `yyyy-MM-dd` approval date not in the future; a
  `reference` to the signed approval; optional `note`. No platform user
  approves a plan. (Stored on the plan version — see §1B.)
- **Amendment governance.**
  - *Materiality — Safety Officer.* A Safety Officer independently
    determines whether an amendment MATERIALLY affects safety requirements,
    activities, hazards, controls or required learning
    (`safetyPlan.determineAmendmentImpact`,
    `requireAmendmentImpactDeterminer`, `amendmentImpactStatus`). AI may
    only provide ADVISORY flags (`aiFlaggedAreas`); the amendment stays
    undetermined until the Safety Officer records a determination, and that
    determination alone is the result — it may differ from the AI flags.
  - *Activation* (`amendmentActivation`). An undetermined amendment cannot
    be activated. One the Safety Officer finds material is SUBSTANTIVE and
    needs recorded external joint CEO/Project Manager AND Quality Analyst
    approval evidence of kind `substantiveAmendment` BEFORE activation
    (evidence for the original plan does not count). One found not material
    needs no external approval evidence.
- **Video approval and publication (Admin only).** Each AI-generated video
  version is reviewed IN PERSON by EITHER the CEO/Project Manager OR the
  Quality Analyst — mandatory for every decision. An active Admin then
  records the formal decision (`validateVideoApprovalDecision`) — including
  an Admin who initiated the video's generation or uploaded the underlying
  Safety Plan, since the independent check is the in-person review. For
  BOTH `approved` and `rejected` the record holds the EXACT version
  (`videoId`, `versionId`, `versionNumber`) and the `inPersonReview`
  (reviewer name, capacity, `reviewedAt` — an ISO-8601 date-time with
  timezone, not in the future); a rejection also requires its
  `rejectionReason` (an approval takes none). The ACTUAL Admin
  (`decidedBy`, `decidedByName`) and the decision time (`decidedAt`) are
  added by the server only — any such request field is ignored. Approval
  publishes that version. Only an Admin can approve or publish. (The video
  record storing this is built in R4.)
- **Conflict of interest**: nobody verifies their own corrective work.

#### `organizations/{orgId}/stop_work_events/{eventId}` *(R1, callable-only)*

```
organizationId, projectId, siteId, siteName
activityId: string?, location: string?
description: string
severity: "low" | "medium" | "high" | "critical"   // reporting only
status: "stopped" | "resumed"                       // resumed is terminal
recordedBy, recordedByName, recordedByRole, recordedAt   // who RECORDED it
reportedBy: {                      // optional: who ORIGINALLY called it
  name: string,
  relationship: "worker" | "foreman" | "siteManager" | "safetyOfficer"
              | "subcontractor" | "visitor" | "client" | "other",
  uid: string?,                    // only for an active member; never
                                   // for a visitor or client
  organizationName: string?        // e.g. the client's company
}?
clientSubmissionId: string?        // offline idempotency; id = {uid}_{it}
blockingCorrectiveActionIds: string[]
resumedBy, resumedByName, resumedAt, resumptionNote
createdAt, updatedAt
```

On site anyone may call a stop; on the platform it is RECORDED
(`recordStopWork`) by a Foreman at their own assigned sites and/or a Safety
Officer at any site. Workers, Site Managers and the Admin do not record
stops; visitors and clients have no platform reporting workflow and no
account. The optional `reportedBy` names whoever originally called the
stop — e.g. a worker, a visitor or the client — separately from
`recordedBy`. No contact details are stored, and the audit entry records
only the reporter's relationship, not their name.

Only a Safety Officer may authorise resumption
(`authorizeStopWorkResumption`), at every severity, once every blocking
corrective action is `completed` by someone other than whoever did the
work. If no Safety Officer is available, work REMAINS STOPPED — there is no
timeout, fallback or automatic resumption. A Site Manager may coordinate
the corrective work and its independent verification but cannot authorise
resumption.

Blocking corrective actions are linked by a Foreman (assigned sites), a
Site Manager (operational scope) or a Safety Officer (all sites), and
unlinked ONLY by a Safety Officer, with a mandatory reason recorded in the
audit entry. Every transition writes an `audit_logs` entry in the same
transaction; urgent notifications go to the active Safety Officers, Site
Managers and the site's Foremen (active accounts only).
Reads: Safety Officers and Site Managers (all sites), Foremen and Workers
(their own sites). No client writes, no delete.


### 1B. R2 Safety Plan lifecycle *(callable-only)*

`safety_plan_callable.ts`, `safety_plan_document_callable.ts`,
`safety_plan_model.ts`. Fixtures in the tests are synthetic: no Rosslyn
source document exists in the repository, and none is invented.

```
organizations/{orgId}/safety_plans/{planId}
  organizationId, projectId?, siteId?     // confirmed at first publication;
                                           // intake without identity is pending
  title, currentVersionId?, currentVersionNumber?, openVersionId?
  versionCount, createdBy, createdAt, updatedAt

  versions/{versionId}
    versionNumber, kind: "original" | "amendment", previousVersionId?
    status: "draft" | "inReview" | "reviewed" | "published" | "superseded"
          | "withdrawn"
    submittedForReviewBy?, submittedForReviewAt?
    returnedReason?, returnedBy?, returnedAt?   // Safety Officer → Admin
    documentRevisionIds: string[]          // the source files of THIS version
    review?: {by, byName, at, note}        // Safety Officer sign-off
    impact?: {aiFlaggedAreas[], determination?: {materiallyAffectsSafety,
              affectedAreas[], note, by, at}}           // amendments only
    approvalEvidence?: {kind, approvers[2], reference, note,
              evidenceDocumentRevisionId?, recordedBy, recordedAt}
    outstandingGaps: [{issueId, description, itemIds}]  // at publication
    blockedActivityItemIds: string[]       // activities those gaps block
    previousSiteEmergency?                 // the site's details before the
                                           //   derived ones replaced them
    siteId?, publishedBy?, publishedAt?, supersededAt?,
    supersededByVersionId?, withdrawnBy?, withdrawnAt?, withdrawalReason?

    items/{itemId}                         // a TRANSCRIPTION of the source
      type: site | emergencyInfo | workPackage | activity | aha | hazard
            | control
      parentItemId?                        // site → workPackage → activity
                                           //   → aha → hazard → control;
                                           //   emergencyInfo → site (≤ 1)
      fields: {...}                        // per-type allow-list
        workPackage: trade?, workTypes?
        activity: workTypes?
                                             // open-vocabulary classifications;
                                             // activity labels override package labels
      sourceText                           // VERBATIM; never changes
      citations: [{documentRevisionId, page, section?}]   // 1–10
      citedRevisionIds[], citationOutdated
      status: active | withdrawn, withdrawalReason?
      verificationStatus: unverified | verified | disputed
      verifiedBy?, verifiedAt?, disputeNote?
      reverificationReason?: corrected | sourceReplaced |
        dependsOnChangedItem
      correctionCount, lastCorrectedBy?, carriedFromVersionId?
      corrections/{id}: {before, after, reason, by, at}

    issues/{issueId}
      type: gap | ambiguity | conflict, description, itemIds[], citations[]
      origin: manual | ai, raisedBy? (null for AI)
      status: open | resolved, resolution?: correctedFromSource |
        clarifiedFromSource | deferredToAmendment | notApplicable,
      resolutionNote?, resolutionCitations[], resolvedBy?, resolvedAt?

  documents/{documentId}: {title, role, latestRevisionId, revisionCount}
    revisions/{revisionId}: {revisionNumber, storagePath, sha256, sizeBytes,
      contentType, fileName, planVersionId, replacesRevisionId?,
      uploadedBy, uploadedAt}

organizations/{orgId}/safety_plan_upload_sessions/{sessionId}  // server-only
organizations/{orgId}/sites/{siteId}.activeBaseline
  {planId, versionId, versionNumber, outstandingGapCount,
   blockedActivityItemIds[], publishedAt}
organizations/{orgId}/sites/{siteId}.emergency   // DERIVED at publication
  {clinicName, clinicAddress, clinicPhones[], ambulancePhone,
   otherNumbers[{label, number}], assemblyPoint, firstAidKitLocation,
   firstAiders[], notes, derivedFrom: {planId, versionId, itemId}}
```

**Who does what.** Admin: creates the plan record (one per site; may link
an existing site), starts versions, uploads documents, transcribes and
corrects items, withdraws items or versions (with reasons), records the
external approval evidence, publishes, reopens a reviewed version. Safety
Officer: verifies or disputes each item (never one they transcribed or
corrected), raises and resolves issues, completes the independent review,
and alone determines amendment materiality. AI: only raises CITED issues
and flags potential amendment impacts, through a server-internal function
(`recordAiSafetyPlanFindings`, not a callable); it never creates items,
resolves issues or decides anything. No AI provider is connected yet.
Site Managers read published/superseded baselines only; Foremen and
Workers have no access.

**Review workflow.** The Admin changes content only in `draft`, then
SUBMITS the version (`submitSafetyPlanForReview`; needs documents and
items) — it becomes `inReview`, appears in the Safety Officer's REVIEW
QUEUE (`getSafetyPlanReviewQueue`) and is locked for the Admin. The Safety
Officer verifies or disputes items, raises and resolves issues, determines
an amendment's impact, then COMPLETES the review (`reviewed`) or RETURNS it
to the Admin with a reason (`returnSafetyPlanToAdmin`, back to `draft`).
`getSafetyPlanVersionSummary` gives the app the server-computed counts and
blockers. No notification is sent yet (R7).

**Re-verification.** Correcting an item, or replacing the document it
cites, sends it AND every item beneath it back to `unverified`
(`reverificationReason`). An amendment carries forward the verification of
every item nothing changed.

**Outstanding gaps.** A gap may stay open into a baseline only when the
Safety Officer resolves it `deferredToAmendment` AND it names the items it
affects. At publication the activities in that scope (a site or work
package: every activity beneath; an AHA, hazard or control: its activity;
the emergency information: the whole site) are recorded as
`blockedActivityItemIds` on the version and the site's `activeBaseline`.
`isBaselineActivitySchedulable` (`safety_plan_model.ts`) is the check R3
scheduling and execution use; the gap re-opens in the next amendment.

**Emergency contacts.** Transcribed from the plan as one `emergencyInfo`
item under the site (multi-value fields one per line; other numbers as
"Label: number") and DERIVED into `sites/{siteId}.emergency` at
publication. `updateSiteEmergencyInfo` refuses everyone; the previous
details are kept on the version as `previousSiteEmergency`.

**Rules.** Content changes only in `draft`. Every item cites its source and
keeps its verbatim text; a correction records before/after and a reason
and sends the item back to `unverified`. A new revision of a document
replaces the old one in the version and marks citing items
`citationOutdated` until corrected. Issue resolutions never add content:
source-based resolutions need citations; only a gap may be
`deferredToAmendment`, and it then stays OUTSTANDING in the baseline and
re-opens in the next amendment. The review completes only with every
active item verified, exactly one site, an intact hierarchy and no open
issue. Publication: an original needs `original` external joint
CEO/Project Manager + Quality Analyst evidence; an amendment needs a Safety
Officer determination and, if material, `substantiveAmendment` evidence; a
non-material amendment needs none. Publishing supersedes the previous
baseline and derives the site in one transaction (creating it on the first
baseline; otherwise updating its name/code/location/description from the
transcribed site and setting `activeBaseline`). Nothing is deleted. Every
write has an `audit_logs` entry in the same transaction.

**Sites and activities.** A NEW site originates only from publishing an
approved Safety Plan: `createSite` refuses everyone, Admin included. An
Admin may LINK an existing site (`createSafetyPlan` with `siteId`), but a
site's IDENTITY — name, code, location, description — is derived only from
its published plan: `updateSite` refuses those fields for everyone and lets
the Admin change only the active/inactive `status` (structure). A Site
Manager does neither.
NOBODY creates or edits activities by hand (`createActivity`/
`updateActivity` refuse everyone); existing activities remain as
historical records.

**App workflow** (`lib/features/safety_plans/`, routes `/safety-plans`,
`/safety-plans/plan`, `/safety-plans/version`). Admin: create plan records
(linking an existing site optionally), start versions, upload documents
(chunked, SHA-256 declared), transcribe/correct/withdraw items (each with
one to ten source citations — document revision, page, optional section —
the server's limit), raise
issues, submit for review, record external approval evidence, publish,
reopen, withdraw. Safety Officer: the review queue, then verify/dispute,
raise/resolve issues, determine impact, complete or return. Site Manager:
published and superseded baselines only (the version query is filtered to
those statuses, as the rules require), read-only, with outstanding gaps
shown. Foremen and Workers are routed away. The app holds no rule of its
own: it calls the callables and shows their refusals and the server
summary. Activities, AHAs,
hazards and controls are the published baseline's verified items.

**Security review of the new surface (D2 Revision 5 baseline).**

| Surface | Decision |
|---|---|
| `safety_plans/**` (Firestore) | Callable-only writes. Reads: Admin and Safety Officers everything; Site Managers the plan, published/superseded versions and their items, and document metadata — never drafts, corrections or issues; Foremen, Workers and other organizations nothing. Excluded from the operational catch-all, which would otherwise expose it to every member. |
| `safety_plan_upload_sessions` | No client read or write. |
| Storage `organizations/{org}/safety_plans/**` and `safety_plan_upload_staging/**` | No client permission of any kind (catch-all deny). Every byte moves through callables, so P14 (E1 vs E2) and the P1 signing identities are not needed and stay open. Objects are create-only (`ifGenerationMatch: 0`), server-pathed, `Cache-Control: private, no-store, max-age=0`, SHA-256 verified server-side against the declared hash, size- and content-type-checked; Firestore is authoritative; no download URL or token is ever issued. |
| Upload callables | Admin only; to a draft only; chunks ≤ 2 MB, files ≤ 50 MB, in order, uploader-bound sessions expiring after 2 hours; temporary chunks removed after completion or rejection. |
| `readSafetyPlanDocumentChunk` | Re-checks account, role and version status on every call; returns bytes, never a URL. |
| Other callables | Role checked per call from stored profile/membership; Admin gains no operational access; Safety Officer powers via `verification.siteSafety` / `safetyPlan.determineAmendmentImpact`. |


### 1B-INTAKE. Plans from documents (2026-12-02)

- `createSafetyPlan` no longer needs a `projectId`. The Admin's intake is
  one step: choose the Safety Plan PDF and its AHA PDF; the plan, its
  original draft version and both documents (roles `safetyPlan`, `aha`)
  are created and stored. No project or site is created by hand.
- The site item may carry the documents' project identity:
  `projectName`, `projectCode`, `client`, `scopeOfWork`; activities may
  carry `sequence`, `dependencies`, `equipment` (only as stated).
- `getPlanProjectIdentity` (Admin, read-only) returns that identity and
  existing projects with the same name (case-insensitive) or code. On the
  FIRST publication of a plan without a project,
  `publishSafetyPlanVersion` requires `projectDecision`: `{kind: create}`
  (refused when a same-name/code project exists) or `{kind: link,
  projectId}`; the project is created in the publication transaction
  with `derivedFrom {planId, versionId, siteItemId}` and audited
  (`safetyPlan.projectEstablished` / `safetyPlan.projectLinked`). The site
  is created from the site item as before.
- Extraction now also proposes the `site` (with the project identity) and
  `emergencyInfo`; work packages and emergency arrangements attach to the
  adopted site; a second site proposal cannot be adopted. Runs record
  `warnings` (`noAhaDocument`, `noSafetyPlanDocument`). Prompt version
  `jva-plan-extract-2026-12-02`. Gemini itself remains gated — see
  `JVA_SAFETY_GEMINI_ENABLEMENT_DECISIONS.md`.

### 1B-AI. P6 Gemini extraction into proposals *(server-only; LIVE in production since 2026-12-02 — owner-approved, G6/G7 closed; gemini-3.8-flash on the Vertex AI `us` residency endpoint; see `JVA_SAFETY_GEMINI_ENABLEMENT_DECISIONS.md`)*

`ai_extraction_callable.ts`, `ai_extraction_model.ts`,
`ai_extraction_provider.ts`. Admin only, on a DRAFT plan version — the same
authority that transcribes items by hand. Proposals never reach the Safety
Officer; only adopted ITEMS do, unverified.

**Provider.** Google Gemini through **Vertex AI** (`generateContent`), called
with the Cloud Functions service identity (Application Default
Credentials — no API key). Model and region are configuration
(`GEMINI_MODEL`, `GEMINI_LOCATION`). Granting the service identity the
Vertex AI role is an IAM change (G6/P15) and has not been made.

**Transmission gate.** Nothing is sent unless `AI_EXTRACTION_ENABLED` is
exactly `"true"`, `GEMINI_MODEL` is set, `GEMINI_LOCATION` is an ELIGIBLE
regional Vertex AI location (exact match against
`ELIGIBLE_VERTEX_REGIONS`: us-central1, europe-west1, europe-west4 —
`global`, empty, mis-cased, padded and unlisted values fail closed),
`GEMINI_REGION_APPROVAL_REF` names the formal approval of that region
(eligible is not approved), and the code is not in the Functions emulator
or a `demo-` project. The adapter re-checks the region before any token
or network use and builds regional endpoints only. Adding an eligible
region is a reviewed code change after confirming model availability
there (africa-south1 is not listed). No region is approved yet. Until G6 (security) and G7
(data protection) are cleared it stays off; the run callable refuses before
reading any document, and the Admin sees why. Tests inject a local mock.

**Runtime identity and region (P15).** Only `runSafetyPlanAiExtraction`
runs as a DEDICATED service account in a PINNED Cloud Functions region, both
set through Firebase deploy parameters (`ai_runtime_config.ts`;
firebase-functions 7.3.2 supports parameter expressions for a callable's
`serviceAccount` and `region`):

| Parameter | Value | Validation |
|---|---|---|
| `AI_EXTRACTION_SERVICE_ACCOUNT` | the dedicated account, e.g. `ai-extraction-runtime@<project>.iam.gserviceaccount.com` | user-managed `…@<project>.iam.gserviceaccount.com` only; refuses `default` (the SDK maps it to the default account), the default Compute / App Engine accounts, `firebase-adminsdk-*`, placeholders |
| `AI_EXTRACTION_FUNCTION_REGION` | `us-central1`, `europe-west1` or `europe-west4` — the approved Gemini region | exact match; `global` and anything else refused |

- **No defaults.** A deploy without values prompts (interactive; the
  prompt validates) or stops (non-interactive) — it never falls back to
  the default account or `us-central1`. Values in `.env.<project>` bypass
  the prompt, so the callable re-validates both at runtime and refuses
  before reading anything; the gate reports `runtimeNotConfigured`.
- **Scope.** `getSafetyPlanAiExtraction`, `adoptSafetyPlanAiProposal`,
  `rejectSafetyPlanAiProposal` and every other function keep their
  existing identity (the SDK's reset-to-default marker) and region
  (manifest-tested). These are the codebase's only parameters.
- **Deploy switch (owner-approved 2026-12-02).** The callable and both
  parameters exist in the deployed code ONLY when the deploy environment
  sets `AI_EXTRACTION_DEPLOY=enabled` (exact value; e.g. in
  `functions/.env.<project>`). Otherwise the callable is not exported and
  the parameters are never declared, so a deploy neither prompts for them
  nor creates the function: Gemini is ABSENT. Enabling it keeps every
  safeguard above (no defaults, prompt validation, runtime re-validation,
  G6/G7, the transmission gate). Production is deployed with it OFF.
- **App.** The app calls `runSafetyPlanAiExtraction` in the region the
  server reports (`getSafetyPlanAiExtraction.runRegion`, null unless
  valid) and calls nothing without it; all other callables are unchanged.

*Deployment prerequisites (none done; each needs approval):*
1. Staging (G1) authorised; the dedicated account created with no keys.
2. Its least-privilege bindings (P15 design): Vertex predict only; Storage
   read limited to the plan-document prefix (needs uniform bucket-level
   access); Firestore get/list/create/update (no delete); log writer.
3. `roles/iam.serviceAccountUser` on THAT account for the deploy identity
   only; no Token Creator for anyone.
4. Vertex AI API enabled (staging first); audit logs and an alert on other
   callers.
5. `functions/.env.<project>` (staging, production) with both parameters,
   plus `GEMINI_MODEL`, `GEMINI_LOCATION` (same region),
   `GEMINI_REGION_APPROVAL_REF`; `AI_EXTRACTION_ENABLED` left unset until
   G6/G7.
6. Deploy to staging, confirm with `gcloud run services describe` that only
   this service runs as the dedicated account, then the P15 negative tests.

*Local emulators.* The Functions emulator also needs values for the two
parameters (e.g. in an uncommitted `functions/.env.local`:
`AI_EXTRACTION_SERVICE_ACCOUNT=ai-extraction-runtime@demo-jva-safety.iam.gserviceaccount.com`,
`AI_EXTRACTION_FUNCTION_REGION=us-central1`). Extraction still never runs
there (the gate refuses local environments).

**Document scope.** Only documents whose role is `safetyPlan`, `aha` or
`appendix` (`AI_PERMITTED_DOCUMENT_ROLES`) may be sent. `approvalEvidence`,
`drawing`, `other`, a missing role and any unrecognised role are excluded
by the run BEFORE the file is read from Storage (recorded as
`roleNotPermitted`), and `assertTransmittable` refuses them again
immediately before transmission — in the run and inside the adapter,
before any credential or network use. Excluded documents never reach the
prompt, so a proposal can never cite one (citations resolve only to sent
documents).

**`…/versions/{versionId}/ai_extraction_runs/{runId}`** — one per request;
`runId = sha256(org|plan|version|requestId)[0..40]` (a repeated request
returns the same run). `status: running | completed | failed`, `requestedBy`,
`provider: "gemini"`, `model` (as answered), `promptVersion`,
`region` and `regionApprovalRef` (as configured; null with the local test
provider),
`documents[]` (index, documentId, documentRevisionId, title, role,
contentType, sha256 — what was sent), `skippedDocuments[]` (reason
`roleNotPermitted` for excluded roles, `unsupportedType` for DOCX, `tooLarge` beyond the 15 MB inline budget,
`integrityCheckFailed` when the stored bytes do not match their SHA-256),
`counts {items, findings, dropped, flagged}`, `dropped[]` (index, kind,
reason — at most 50 kept), `truncated`, `errorCode`, `errorMessage`,
`responseSha256`, `usage`, timestamps. The raw response and the document
bytes are NOT stored. One run at a time per version (a run still `running`
after 15 minutes is marked `failed/abandoned`).

**`…/versions/{versionId}/ai_proposals/{proposalId}`** — `kind: item |
finding`, `runId`, `order`, `status: proposed | adopted | rejected`,
`model`, `promptVersion`, `citation {documentRevisionId, documentId,
documentTitle, page, section}`, `flags[] {type, note, origin: model |
validator}`, `decidedBy`, `decidedAt`. Item: `type` (workPackage, activity,
aha, hazard, control), `fields` (validated exactly like a transcribed item;
`riskRating` only when quoted; PPE = `controlType: ppe`), `sourceText` (the
model's quote), `ref`, `parentProposalId`, `adoptedItemId`,
`editedBeforeAdoption`. Finding: `issueType` (gap, ambiguity, conflict),
`description`, `relatedProposalIds`, `adoptedIssueId`. `rejectReason`.
Only proposals of COMPLETED runs are shown or adoptable.

**Validation (nothing invented, nothing silently fixed).** Invalid entries
(unknown type, missing required field, no source text, a document that was
not sent, no page) are DROPPED and reported on the run. Kept but FLAGGED:
`notVerbatim` (a value is not word-for-word in the quoted source — compared
ignoring case, spacing and typographic quotes), `aiClassification` (a
control type is the model's classification), `parentUnresolved` (no valid
parent proposal), plus the model's own `ambiguity` / `missing` / `conflict`
flags. At most 400 item and 100 finding proposals per run (`truncated`).
Text inside the documents is treated as content, never instructions.

**Adoption** (`adoptSafetyPlanAiProposal`, Admin, draft): an item proposal
is created through the SINGLE item-creation path (`addPlanItemInTx`, shared
with `addSafetyPlanItem`): same field, citation and parent rules,
`verificationStatus: "unverified"`, `createdBy` = the Admin, and provenance
`origin {kind: "aiProposal", provider, runId, proposalId, model,
promptVersion, editedBeforeAdoption}`. The Admin may correct fields,
citations and source text first, and must choose a parent when the parent
proposal is not adopted (a work package goes under the version's one active
site item). A finding proposal raises an ordinary open issue (`origin:
"ai"`, `raisedBy` = the Admin, linked to adopted related items).
**Rejection** (`rejectSafetyPlanAiProposal`) keeps an optional reason. Each
proposal is decided once; decisions are draft-only and audited
(`safetyPlan.aiExtractionStarted/Completed`, `aiProposalAdopted/Rejected`).
**`submitSafetyPlanForReview` refuses while any proposal is undecided.**

**AI never** verifies, approves, publishes, resolves an issue, fills a gap
or decides materiality: the Safety Officer verifies adopted items exactly
as hand-transcribed ones (`assertIndependentVerifier` unchanged).

**Rules.** No client rule exists for either collection; the plan subtree
admits only its listed children, so both are denied to every client
(rules-tested; `firestore.rules` unchanged).

**Limits.** Gemini reads the PDFs itself; this server has no PDF text
layer, so a quote cannot be machine-checked against the page — the Admin
checks each proposal against the cited page. DOCX is not read. Real-model
accuracy is untested (no transmission yet).

**Extraction in parts (2026-12-02, after the first real run).** The first
real Safety Plan (sent alone) ran 225 s and failed `truncated`: one answer
for a whole document hit the output limit, and Gemini 3's thinking shared
that budget. Now (`ai_extraction_parts.ts`, prompt version
`jva-plan-extract-2026-12-02d`):

- one Gemini call PER DOCUMENT, concurrently — a Safety Plan alone, an AHA
  alone or both are each fully extracted; documents longer than 4 pages
  are split into concurrent calls of 3 pages each (at most 10 per
  document; each call sees the whole PDF, so page citations stay exact,
  and restates the parent of a hazard that continues from an earlier
  page); with two or more documents a small cross-check call reports only
  the conflicts and gaps BETWEEN them;
- a document sent alone is "document 1" in its call; citations are mapped
  back to the real document;
- thinking LOW for Gemini 3 and later, `maxOutputTokens` 65536, and the
  quoted source passage is the shortest one (about 40 words at most);
- each part is validated on its own, then merged: a site, work package or
  activity repeated by a later part (same name, or one name containing the
  other, at least 12 characters) and an AHA repeated by a later page range
  (same title under the same activity) are merged into the first; their
  children are re-attached there;
- a failed part does not lose the others (run warning
  `partFailed:<part>:<code>`; each part's outcome is stored as `parts`);
  only when every part fails does the run fail; `responseSha256` hashes
  every part's answer;
- the app starts extraction by itself after documents are uploaded (the
  intake, or an upload in the version workspace) and refreshes every 5 s
  while a run is going.

Measured on Vertex AI (gemini-3.8-flash, `us`, SYNTHETIC documents): a
2-page Safety Plan + 2-page AHA 13–15 s (was 196 s); an 8-page plan +
14-page AHA (42 activities, 84 hazards, 126 controls) 66 s, complete, none
dropped (one call: 172 s, and the real plan truncated).

**Library videos (2026-12-02).** `createLibraryVideo` (Admin; title only)
adds a video before any Safety Plan is published: `siteId: null`,
`activityItemIds: []`, `library: true`; its draft version (`brief: null`)
takes an uploaded file or a YouTube link like any other. `getVideoLibrary`
(Admin, Safety Officer) lists the unlinked ones. `linkVideoToActivities`
(Admin; unlinked, draft) links it to adopted activities of a site's
published baseline with the same checks as `createVideo` (verified, not
gap-blocked, AHA hazards, no other video) and builds the brief.
`submitVideoForReview` refuses an unlinked version, so a library video
reaches no worker until linked, reviewed, approved and published.

### 1C. R3 weekly scheduling *(callable-only)*

`schedule_callable.ts`, `schedule_model.ts`. Fixtures in the tests are
synthetic.

```
organizations/{orgId}/work_schedules/{siteId}_{weekStart}   // weekStart: Monday
  organizationId, siteId, weekStart
  status: "draft" | "issued"
  baselinePlanId, baselineVersionId, baselineVersionNumber   // pinned
  entryCount, createdBy, createdAt, issuedBy?, issuedAt?, rebasedAt?

  entries/{entryId}                      // one scheduled baseline activity
    activityItemId, activityName         // a published-baseline item only
    kind: "normal" | "urgentMakeSafe", authorizesNormalWork, makeSafeReason?
    days: ["yyyy-MM-dd"], sequence
    foremanUid, crewUids[], trade         // trade = the work package's
    requirements: {workPackageItemId, workPackageName, trade,
      ahas[{id, title}], hazards[{id, ahaId, description, riskRating}],
      controls[{id, hazardId, description, controlType}], ppe[]}
    baselineVersionId, originalBaselineVersionId, rebasedFromVersionIds[]
    status: "scheduled" | "cancelled" | "needsReplanning"
    cancellationReason?, createdBy, createdAt, updatedAt

  history/{id}: {kind, entryId?, actorUid? (null: system), reason?,
                 before, after, at}
    kind: weekCreated | weekIssued | entryScheduled | makeSafeRecorded |
          entryChanged | entryCancelled | resequenced | baselineRebased |
          needsReplanning

organizations/{orgId}/briefing_requirements/{versionId}_{activityId}_{uid}
  siteId, planId, baselineVersionId, activityItemId, workerUid
  workTypeKeys[]                           // normalized activity/package classification
  reason: "initial" | "changedActivity" | "carriedForward"
  status: "required"                     // R4/R5 will satisfy these
  entryIds[], createdAt, updatedAt
```

**Who.** Only an active Site Manager schedules (cross-project operational
scope, D-1): opens a week, schedules, changes, cancels, resequences,
issues. Safety Officers and the site's Foremen and Workers read; the
system-only Admin neither schedules nor reads.

**Baseline only.** An entry names an active, VERIFIED `activity` item of
the site's active published baseline — never a manual or legacy activity
(manual activity creation stays retired). The Foreman must be a Foreman
assigned to the site; the crew Workers assigned to the site; the trade is
the work package's. The entry snapshots the AHAs, hazards, controls and
PPE (`ppe`-type controls) that apply.

**Blocks** (`scheduleBlocks`). An activity cannot be NORMALLY scheduled,
issued or executed while: the site has no baseline; it is not in the
baseline or not verified; an outstanding gap blocks it (R2
`blockedActivityItemIds`); or a Stop Work is active for it. A Stop Work
naming a baseline activity (`stop_work_events.baselineActivityItemId`)
blocks that activity; one naming none — or only a legacy activity that
cannot be mapped — blocks the WHOLE site. Only a Safety Officer resumes
stopped work (unchanged).

> **Known limitation — Stop Work activity linking (app).** The server
> supports activity-specific Stop Work: `recordStopWork` accepts an
> optional `baselineActivityItemId`, validates it against the site's
> active baseline (an active `activity` item) and stores it on the event,
> and `scheduleBlocks` then blocks only that activity. The CURRENT APP
> cannot set it — the Stop Work form sends no `baselineActivityItemId` —
> so every Stop Work recorded from the app names no baseline activity and
> blocks normal work across the WHOLE site until a Safety Officer resumes
> it. This errs on the safe side; it is not a bypass. Adding an activity
> picker to the app's Stop Work form is outstanding.

**Urgent make-safe.** The only exception: `kind: "urgentMakeSafe"`, one
day, mandatory reason, allowed despite a gap or a Stop Work but never
outside the baseline; flagged `authorizesNormalWork: false`, never
executable as normal work, never changes a Stop Work, and can only be
cancelled.

**Material changes.** A week is `draft` until issued. Every change to an
ISSUED week (adding, changing, cancelling, resequencing) needs a reason;
cancelling always does. Every change is in `history` with before/after,
and audited. Entries are never deleted.

**Execution** (`getScheduledActivityStatus`). Normal work is executable
only when its entry is `scheduled`, pinned to the CURRENT baseline and not
blocked right now.

> **Current limitation (R1–R4 evidence audit, finding AUD-A4, 2026-12).**
> "Executable", every block reason and every outstanding briefing is a
> server-COMPUTED, DISPLAYED status: `entryStatus` in
> `schedule_callable.ts` is the single calculation, returned only by
> `getScheduledActivityStatus` and `getScheduleWeekView`. No field
> workflow ENFORCES it. Since P5 (bounded, §6B) the daily meeting and the
> Pre-Start Check READ the issued schedule (which activities, which crew)
> and show briefing and Stop Work status — record-only; legacy meetings
> and checks (§6, §6A) still consult none of it. Nothing here currently
> PREVENTS work in the field.
> Enforcement depends on the Readiness / Field Operations phase, which
> must consume this same calculation (never a second one). See the
> methodology in `JVA_SAFETY_PLATFORM_RESTRUCTURING_PROPOSAL_v2.md` §S.

**Briefings.** Scheduling someone on an activity creates an `initial`
briefing requirement for that baseline version. When a new baseline is
published, `rebaseSchedulesForBaseline` (run after
`publishSafetyPlanVersion`) moves CURRENT and FUTURE weeks to it: entries
whose activity is new or materially changed (it or anything beneath it
newly transcribed, corrected or withdrawn — `changedActivities`) give their
people `changedActivity` (supplementary) requirements; unchanged ones are
`carriedForward`; entries whose activity left the baseline become
`needsReplanning`. PAST weeks are never touched — they remain evidence of
what was planned against which baseline. A person newly added to an
entry (e.g. a returning worker) gets a requirement for the current
version.

**R3 completion.**

- *Site time zone.* `site.timeZone` (IANA; default `Africa/Nairobi`,
  `siteTimeZone`) decides each site's "today", Monday and past/future
  checks for scheduling, issuing and re-basing. Only the Admin sets it
  (`updateSite {timeZone}`); it is a system setting, not operational
  access. The server refuses every other role (Site Manager, Safety
  Officer, Foreman, Worker), rejects anything that is not a valid IANA
  name (including empty or null — choose `Africa/Nairobi` to return to
  the default), still refuses identity fields alongside it, leaves the
  site's status unchanged, and audits each actual change as
  `site.timeZoneChanged` with `metadata {before, after}` (`before: null`
  = the default was in effect). Sites are server-written only, so no
  client can write the field directly. In the app the Admin changes it
  from Projects → Sites → *Time zone* (common zones as coloured choice
  rows, or any other IANA name typed); Site Managers and Safety
  Officers see the zone in effect, marked "(default)" when unset, but
  get no control.
- *Switch-over tracking and retry.* Publishing a version sets
  `site.scheduleRebase = {status: "pending", targetVersionId,
  requestedAt, attempts: 0}` in the publication transaction; the re-base
  then runs (`runTrackedScheduleRebase`) and records `status: "completed"
  | "failed"`, `attempts`, `lastAttemptAt`, `lastAttemptBy` (null =
  system) and `error`, audited as `schedule.rebaseCompleted` /
  `schedule.rebaseFailed`. A failed or pending switch-over is retried by
  a Site Manager with `retryScheduleRebase`; the re-base is idempotent
  (entries already on the new version are skipped).
- *Stale-week lock.* While a week's `baselineVersionId` is not the site's
  current active baseline, NOTHING may change it — no scheduling,
  changing, cancelling, resequencing or issuing — and its normal work is
  blocked (`supersededBaseline`) until the switch-over completes. Past
  weeks stay untouched and remain evidence.
- *Make-safe review.* Make-safe entries also carry `organizationId,
  siteId, scheduleId, weekStart` and `makeSafeReview {status:
  "pendingReview" | "reviewed", outcome?: "acknowledged" |
  "concernRaised", note?, reviewedBy?, reviewedAt?}`. The Safety Officer
  lists them organisation-wide (`listMakeSafeRecords`) and records an
  independent review (`reviewMakeSafeEntry`; history `makeSafeReviewed`,
  audit `schedule.makeSafeReviewed`). The review authorises nothing: the
  entry never becomes normal work and no Stop Work is resumed by it —
  resumption stays the Safety Officer's separate Stop Work action.
- *Briefing-based clearance.* `getScheduledActivityStatus` and
  `getScheduleWeekView` report `outstandingBriefings` (the entry's
  Foreman and crew with a `required` briefing for the entry's baseline
  version and activity). An entry is NOT executable — and the app never
  shows it as cleared — while any assigned person has one outstanding.
  R4/R5 will provide the workflows that satisfy them.
- *Week view.* `getScheduleWeekView {organizationId, siteId, weekStart}`
  returns the site's time zone and today, the week (with
  `onCurrentBaseline`), the current baseline, the switch-over state,
  `canSchedule`, entries with their clearance, and display names. Site
  Managers and Safety Officers see every entry; Foremen and Workers only
  entries they are assigned to. The Admin is refused.
- *Indexes — deployment prerequisite.* R3 adds four composite indexes
  to `firestore.indexes.json`:
  1. `entries` collection group: `organizationId` ↑, `kind` ↑ —
     `listMakeSafeRecords`;
  2. `memberships` collection group: `organizationId` ↑, `siteIds`
     array-contains — the planner's people list
     (`getSiteScheduleCatalogue`);
  3. `briefing_requirements`: `baselineVersionId` ↑, `activityItemId` ↑,
     `status` ↑ — outstanding briefings (`getScheduledActivityStatus`,
     `getScheduleWeekView`);
  4. `work_schedules`: `siteId` ↑, `weekStart` ↑ — the switch-over
     re-base across current and future weeks.

  The local emulators do not need them, so every test passes without
  them. A real Firebase project DOES: until they are deployed and have
  finished building, those queries fail with `FAILED_PRECONDITION`
  (the make-safe list, the planner's people, briefing-based clearance
  and the schedule switch-over would all fail). They must therefore be
  deployed (`firebase deploy --only firestore:indexes`), and reported as
  built in the console, BEFORE the R3 functions and app are released to
  any environment. They have NOT been deployed — deployment is outside
  this work and needs separate approval.
- *App.* `/work-schedule` (`WorkScheduleScreen`): the Site Manager's
  weekly planner (site and week pickers, open/issue week, schedule
  normal or make-safe work, change, cancel, reorder, retry a failed
  switch-over); Foremen and Workers see their assigned work read-only;
  the Safety Officer sees every site read-only plus the make-safe review
  queue. Not in the Admin's route allowlist or menu. All decisions come
  from the callables; the app holds no scheduling rules.
- *Deferred.* Four-pillar reporting, R4 video briefings and R7
  notifications are not part of R3.

### 1D. R4 safety learning videos and briefings *(callable-only)*

`video_callable.ts`, `video_model.ts`, `briefing_satisfaction.ts`.
Fixtures in the tests are synthetic.

```
organizations/{orgId}/learning_videos/{videoId}
  organizationId, siteId, planId, title
  activityItemIds[], activityNames[]          // baseline activities; one video per activity
  workTypeKeys[]                              // derived from the source brief
  sharedWorkTypeApprovalVersionId?, sharedWorkTypeKeys[],
  sharedWorkTypeApprovedBy?, sharedWorkTypeApprovedAt?
  latestVersionId, latestVersionNumber, latestStatus
  published: {versionId, versionNumber, activityItemIds,
              coveredBaselineVersionIds[], sharedWorkTypeKeys[],
              sharedWorkTypeApprovedBy?, languages{en|sw: {durationSeconds, sizeBytes}}} | null
  reviewRequired: {baselineVersionId, baselineVersionNumber, versionId,
                   changedActivityItemIds[], at} | null
  createdBy, createdAt, updatedAt

  video_versions/{versionId}
    versionNumber, status   // draft → inReview → approved → published → superseded
                            // inReview → rejected; published|superseded → withdrawn
    planId, briefBaselineVersionId, briefBaselineVersionNumber
    activityItemIds[], workTypeKeys[]
    sharedWorkTypeKeys[], sharedWorkTypeApprovedBy?, sharedWorkTypeApprovedAt?
    brief: {activities: [{activityItemId, name, description, workPackageName, trade,
              workTypeKeys[],
              ahas[{id, title, description, hazards[{id, description, riskRating,
                controls[{id, description, controlType}]}]}], ppe[],
              citations[{itemId, documentRevisionId, page, section}]}],
            preparedFrom: "approvedSafetyPlan", generator: "sourceBrief", aiGenerated: false}
    activityHashes: {activityItemId: sha256}    // safety-content fingerprint
    languages: {en|sw: {storagePath, sha256, sizeBytes, contentType, fileName,
                        durationSeconds, uploadedBy, uploadedAt}}
    coveredBaselineVersionIds[]                 // baselines it is accurate for
    submittedBy?, submittedAt?
    decision?: {decision: "approved" | "rejected",
                inPersonReview: {reviewerName, capacity: "ceoOrProjectManager" |
                                 "qualityAnalyst", reviewedAt},
                rejectionReason, note, reviewedFiles{lang: {sha256, sizeBytes}},
                decidedBy, decidedByName, decidedAt}      // Admin + time: server-derived
    publishedBy?, publishedAt?, supersededBy?, supersededAt?
    withdrawal?: {reason, withdrawnBy, withdrawnAt, previousStatus}
  video_history/{id}: {kind, versionId, actorUid, details, at}

organizations/{orgId}/video_upload_sessions/{id}      // chunked-upload bookkeeping
organizations/{orgId}/video_playback/{versionId}_{lang}_{uid}
  workerUid, videoId, versionId, language, durationSeconds
  segments[{start, end}]   // played parts, merged; seeks never count
  coverage, watched (coverage ≥ 0.9), methods[], enteredBy[], updates, firstAt, updatedAt
organizations/{orgId}/learning_acknowledgements/{video_{versionId}_{uid} | briefing_{briefingId}_{uid}}
  workerUid, declaredBy (= workerUid), enteredBy, method: ownDevice | sharedDevice | assisted
  credentialConfirmedAt?    // assisted: the worker's own fresh sign-in, server-verified
  subject: {kind: "video", videoId, versionId, versionNumber, language,
            activityItemIds, sharedWorkTypeKeys, fileSha256}
         | {kind: "alternativeBriefing", briefingId, baselineVersionId, activityItemId}
  coverage?, statementVersion, statements, answers (all four true), question?
  capturedAt (device), clientRequestId?, receivedAt (server)     // immutable
organizations/{orgId}/alternative_briefings/{id}     // in-person; NOT video learning
  siteId, planId, baselineVersionId, activityItemId, activityName
  content (the activity's approved brief), contentHash
  reason: "noApprovedVideo" | "videoNotWatched", videoAtTheTime?: {videoId, versionId}
  method: "inPerson", workerUids[], acknowledgedBy[]
  deliveredBy, deliveredByRole: foreman | safetyOfficer, deliveredAt, note?, recordedAt
  acknowledgements/{workerUid}     // the person's OWN acknowledgement - separate
    briefingId, baselineVersionId, activityItemId, deliveredBy, workerUid,
    declaredBy (= workerUid), enteredBy, method: ownDevice | sharedDevice | assisted,
    credentialConfirmedAt?, statementVersion "R4-briefing-2026-11", statements,
    answers (all four true), question?, capturedAt, clientRequestId?, receivedAt
organizations/{orgId}/learning_concerns/{id}         // operational: never the Admin
  siteId, raisedBy, enteredBy, kind: concern | question | languageUnavailable
  requestedLanguage?: en | sw, subject, text
  status: open | answered, response?, respondedBy?, respondedAt?
briefing_requirements/{id}   // R3, now settled by R4:
  status: "required" | "satisfied"
  satisfiedBy: {kind: "video", acknowledgementId, videoId, versionId}
             | {kind: "alternativeBriefing", acknowledgementId, briefingId} | null
  videoWatched, videoFollowUp: null | "awaitingVideo" | "videoAvailable", settledAt
  history/{id}: {from, to, cause, actorUid, at}
```

Work-type keys are open vocabulary: labels are normalized and common aliases
are folded together, while new specialties remain usable without schema
changes. A published video remains site-specific by default. A Safety Officer
may explicitly approve its current version for the work types in its
source-grounded brief; only then can it satisfy matching requirements at
other project sites. Approval is audited and version-bound. Publishing a
replacement or withdrawing the current version removes its shared coverage;
new versions require their own approval. Scheduling creates the existing
briefing requirement and notification flow; no parallel push system is used.

**Video sources (2026-12-02).** A language of a version is EITHER an
uploaded file (`sourceType` absent or `"upload"`: `storagePath`, `sha256`,
`sizeBytes`, `contentType`, `fileName`) OR a YouTube link (`attachVideoLink`;
`sourceType: "youtube"`, `youtubeId`, canonical `url`
`https://www.youtube.com/shorts/{id}`, `durationSeconds`,
`usagePermittedConfirmedBy` — the Admin's confirmation that its licence or
terms allow briefing use). A link is never downloaded or copied, and
`readVideoChunk` refuses it. Review, decision (which records the reviewed
`url`), publication and assignment are the same for both. Nothing can be
measured outside JVA Safety, so a link's ONLY playback evidence is the
person's explicit declaration of a full watch (`recordVideoPlayback` with
`declaredFullyWatched: true` → `methods: ["declaredExternal"]`); the
acknowledgement stays a separate, explicit act. AI-generated video is not
available (no approved generation service).

Storage (server-only — no client access, no download URL or token;
create-only, `Cache-Control: private, no-store`):
`organizations/{org}/learning_videos/{videoId}/{versionId}/{en|sw}/{sha256}.{mp4|webm}`
and staging `organizations/{org}/learning_video_upload_staging/{session}/{n}`.
`storage.rules` is unchanged: these paths fall through to the default deny
(D2 Revision 5 unchanged; emulator tests prove it). Create-only writes go
through `storage_write.ts` `saveCreateOnly` (also used by R2 documents): a
write whose reply was lost (e.g. a connection reset) and whose retry is
refused with HTTP 412 counts as written ONLY when the existing object holds
exactly the same bytes; anything else stays a conflict, and nothing is ever
overwritten.

> **Verification limit - Storage emulator.** The Storage emulator does NOT
> enforce `ifGenerationMatch: 0`: a second create-only write silently
> overwrites (reproduced in isolation). Real Cloud Storage enforces it.
> So the D2 "never overwritten" guarantee and the 412 handling above
> cannot be proven against the emulator; the 412 path is unit-tested with
> a simulated Storage file, and must be confirmed in staging once staging
> is authorised.

**Content (Admin only — content governance, no operational access).**
`createVideo` prepares version 1 for one or more activities of the site's
ACTIVE published baseline and builds its source-grounded brief (activity,
work package, AHAs, hazards, controls, PPE and every citation). Nothing
is invented: an activity that is unverified, blocked by an outstanding
plan gap, or has no AHA hazard is refused. Video files are
HUMAN-PRODUCED and uploaded in R4 (`aiGenerated: false`); AI generation
(R10) will feed this same pipeline. Each version carries an English
and/or Kiswahili MP4/WebM (≤ 100 MB, 10 s – 30 min), uploaded in 2 MB
chunks and checked (size, SHA-256, container signature). A replaced draft
file is kept in Storage and in the history.

**Review, decision, publication.** `submitVideoForReview` freezes the
files. After the MANDATORY in-person review by EITHER the CEO/Project
Manager OR the Quality Analyst, an active Admin records the formal
decision (`recordVideoDecision`, using R1's
`validateVideoApprovalDecision`): reviewer name, capacity and date/time
for BOTH outcomes, the exact version (id and number), and a reason for a
rejection. The review must postdate the files' upload. The Admin's
identity and the decision time are server-derived; the files reviewed are
recorded by hash. Any active Admin may decide, including one who prepared
the video. `publishVideoVersion` makes an approved version current (the
previous one is superseded) — refused if a newer baseline has changed
its content. `withdrawVideoVersion` (with a reason) stops a published or
superseded version counting. No CEO/PM or QA role, reviewer permission or
membership type exists.

**Accuracy across baselines.** `activityHashes` fingerprint the safety
content per activity — independent of item ids and order. On every
baseline publication (`runTrackedScheduleRebase`, before the schedule
switch-over), a version whose fingerprint still matches covers the new
baseline too (`coverageCarried`), so carried-forward requirements are met
by the existing acknowledgement (the returning worker does not re-watch
unchanged content). A published version whose content changed is flagged
`reviewRequired` (audited `video.reviewRequired`); people on the changed
activity need a new briefing. Note: an R3 `changedActivity` requirement
whose activity's TEXT is unchanged (e.g. a correction that left the
wording identical) is met by the existing video, because it teaches the
same content.

**Learning (Foremen and Workers, each for themselves).**
`getMyBriefings` lists their requirements with the covering video (and
their playback), alternative briefings awaiting their acknowledgement and
their concerns. `recordVideoPlayback` stores only parts actually played
(a seek never counts). `acknowledgeLearning` (VIDEO only) records their
OWN acknowledgement — all four video statements confirmed, optional
question —
once ≥ 90 % has been played; on their own phone (`ownDevice`) or a shared
site device they signed in to (`sharedDevice`). Re-sending returns the
existing record, so the offline outbox is safe; `capturedAt` (device) and
`receivedAt` (server) are both kept. A person who cannot confirm the
statements raises a concern instead; the briefing stays outstanding.

**Foreman-assisted (no smartphone).** `recordAssistedLearning` (video) and
`recordAssistedBriefingAcknowledgement` (in-person briefing): a Foreman
of a site the worker is on plays the video (or delivered the briefing) on
the Foreman's device; the WORKER confirms by signing in with their OWN
email and password in a temporary, separate Firebase instance on that
device. The server verifies that ID token (`verifyIdToken`, revocation
checked), that it is the worker's, and that the sign-in is under 10
minutes old. The record is `declaredBy` the worker and `enteredBy` the
Foreman. A Foreman never acknowledges for anyone, nor uses this for
themself. Online only (the confirmation expires).

**Alternative activity-specific briefings.** The existing decision: a
Foreman may brief in person a worker who has not completed the required
lesson, and the lesson stays due (§4A "Briefed in person"; proposal H.5
"briefed in meeting" fallback). `recordAlternativeBriefing` therefore
applies to anyone whose briefing on the activity is still outstanding —
whether no approved video exists yet (`reason: noApprovedVideo`) or they
have not watched the one that does (`videoNotWatched`).

- *Content.* Only the APPROVED baseline's hazards and controls for that
  activity, snapshotted with their citations — the same completeness
  checks as a video brief: refused for an unverified activity, one blocked
  by an outstanding plan gap, or one with no AHA hazards.
- *Who.* Delivered by a Foreman of the site or a Safety Officer, to people
  with that requirement outstanding under the current baseline; never the
  deliverer (a Foreman's own briefing is delivered by a Safety Officer or
  another Foreman).
- *Record.* The briefing (deliverer, role, time, activity, baseline,
  content, the people), then each person's OWN acknowledgement in
  `alternative_briefings/{id}/acknowledgements/{uid}` — its own statements
  ("I was briefed in person..."), its own callables
  (`acknowledgeAlternativeBriefing`; `recordAssistedBriefingAcknowledgement`
  with the worker's own sign-in). `acknowledgeLearning` refuses a briefing.
  Recording the briefing satisfies nobody by itself.
- *Separate from video.* Nothing is played; no playback or video
  acknowledgement is written; `videoWatched` stays false. The video stays
  due as a NON-blocking follow-up (`videoFollowUp`: `awaitingVideo` /
  `videoAvailable`). Watching it later upgrades the evidence to `video`.
- *No bypass.* It meets ONLY that person's requirement for that activity
  under that baseline. Stop Work, outstanding plan gaps, scheduling and
  assignment checks, and every other activity's briefing still apply
  (tested). The platform holds no qualification records today; none are
  implied.

**Requirements and the R3 block.** `briefing_satisfaction.ts` settles each
requirement from evidence, after the writes that change it (scheduling,
re-basing, publication, withdrawal, acknowledgement, and each time
`getMyBriefings` is loaded). A failure leaves it `required`, so the entry
is reported as not cleared (`getScheduledActivityStatus`) — a displayed
status, not yet field enforcement (see the limitation under R3
**Execution**, AUD-A4). Withdrawing a video re-opens the requirements it
satisfied (audited `briefing.requirementReopened`).

**Two definitions of "changed" (AUD-A6).** R3 decides an activity is
`changedActivity` from item metadata (`changedActivities` in
`schedule_model.ts`: new, corrected — `correctionCount > 0`, reset to 0
when an amendment copies items — or withdrawn). R4 decides whether a
video is still accurate from `activityContentHash` (text content,
independent of ids). They can disagree (a correction leaving the wording
identical is "changed" for R3, "unchanged" for R4). Both behaviours are
as implemented and tested; which rule governs future Safety Officer
re-review is an open decision (methodology §S, D2).

**Legacy YouTube completions are not R4 evidence (AUD-D1).** The legacy
learning module (§4, `video_source.dart`, `learning_detail_screen.dart`)
opens YouTube/Vimeo links outside the app and lets the worker tap "I've
Watched the Video"; those `worker_learning_records` reflect a link-open
plus a self-tap. `briefing_satisfaction.ts` never reads them, and they
must never be imported or interpreted as R4 playback or acknowledgement
evidence.

**Separate from Daily Safety Meetings.** Acknowledgements and attendance
are different records: neither creates, implies nor changes the other.
`daily_safety_meeting_callable.ts` is unchanged (tested); the meeting
redesign is R5.

**Concerns.** Operational records about workers. `raiseLearningConcern`
(workers/Foremen; also any question asked while acknowledging).
`listLearningConcerns`: Safety Officers and Site Managers see all;
Foremen their sites'. `respondToLearningConcern`: the Safety Officer
only. The system-only Admin has NO access — it reads no worker learning
evidence or operational concern (its route and menu entry are removed,
and both callables refuse it). A content problem the Safety Officer finds
is taken to the Admin outside the platform; the Admin's fix is a new
video version.

**Language.** Each version carries English and/or Kiswahili. Where the
approved video lacks the language a worker understands, the smallest
answer within the existing model is used — no language profile and no
new workflow: (1) the worker taps "I need it in <language>"
(`raiseLearningConcern` with `kind: languageUnavailable` and a
`requestedLanguage` the version lacks), which the Safety Officer sees;
(2) their Foreman briefs them in person meanwhile (above), so work is not
held up and no video is marked watched; (3) the Admin adds the language
as a new version, which goes through the same in-person review.

**Who reads what.** Admin: videos, versions, briefs, decisions and files
— never requirements, playback, acknowledgements, briefings or concerns.
Safety Officer: video detail read-only, every site's crew briefings,
concerns; may record an alternative briefing. Site Manager: crew
briefings and concerns (read-only); published/superseded files. Foreman:
own briefings; their sites' crew briefings, assisted recording,
alternative briefing. Worker: own briefings only. Every R4 collection is
`allow read, write: if false` in `firestore.rules` and excluded from the
organization catch-all; the callables check role and site on every call.

**App.** `/learning-videos` (`VideoLibraryScreen`, `VideoDetailScreen`):
Admin prepares, uploads, sends for review, records the decision,
publishes, withdraws; Safety Officer read-only. `/briefings`
(`BriefingsScreen`, `LearningPlayerScreen`): My briefings (watch in
English or Kiswahili, acknowledge, raise a concern) and the crew view
(assisted viewing, in-person briefing). `/learning-concerns`
(`LearningConcernsScreen`; the Safety Officer answers). The Admin's
allowlist has the video library only — never briefings or concerns. Video bytes are downloaded through
`readVideoChunk` into memory (a temporary file on phones, deleted after;
a revoked blob URL on the web). Offline video download stays deferred;
playback evidence and self-acknowledgements queue in the offline outbox.

**Indexes.** None new: every R4 query is a single-field equality or
array-contains (or the existing R3 composite).

**Not in R4.** AI video generation (R10), R7 notifications, the R5
meeting redesign and four-pillar reporting. The legacy `safety_learning`
library, quizzes and `worker_learning_records` are untouched (retirement
is a later phase).

---

### 1E. P1 weekly safety coordination *(callable-only)*

`safety_review_callable.ts`, `safety_review_model.ts`; hooks in
`schedule_callable.ts` (`entryStatus`, re-base) and `video_callable.ts`
(publish, withdraw). Implements proposal v2 §S.3.2–§S.3.3 with the owner's
decisions D1, D2 and D5 (§S.2 #13–#15, approved 2026-12-01). Fixtures in the
tests are synthetic.

```
organizations/{orgId}/work_schedules/{scheduleId}/
  safety_reviews/{entryId}          // one per reviewed NORMAL entry
    organizationId, siteId, scheduleId, entryId, activityItemId
    status: "reviewed" | "reopened"  // no record = "pending"
    round, reviewedBy, reviewedAt, note?          // note: Safety Officer only
    reviewedBaselineVersionId, reviewedActivityHash   // R4 fingerprint
    carriedFromBaselineVersionIds[]
    reopened?: {signals: ["changedActivity" | "contentFingerprint"],
                baselineVersionId, at}
    confirmation: {route: "video", videoId, versionId, versionNumber,
                   languages[], stale, staleReason?, staleAt?}
                | {route: "inPersonBriefing", reason}
  safety_findings/{findingId}
    entryId, activityItemId, activityName, siteId, scheduleId, weekStart
    kind: "operational" | "learningContent"
    category  // operational: planCoverage | schedule | other;
              // learningContent: videoMissing | videoOutdated |
              //   videoUnsuitable | languageMissing | other
    severity: "blocking" | "advisory", text, videoId?
    status: "open" | "closed", responses[{by, role, text, at}]
    raisedBy, raisedAt, closedBy?, closedAt?, closeNote?
  safety_review_history/{id}: {kind, entryId, findingId?, actorUid
    (null: system), details, at}
    kind: reviewRecorded | reviewReopened | reviewCarriedForward |
          confirmationStale | findingRaised | findingResponded | findingClosed
organizations/{orgId}/learning_content_issues/{findingId}   // Admin's view
  siteId, activityItemId, activityName, category, severity, text,
  videoId?, videoTitle?, status, responses[], raisedAt, closedAt?,
  scheduleId   // server-side locator only — never returned to the Admin
```

**Who.** Safety Officer (existing `verification.siteSafety`, any site of
the organisation): `getSafetyReviewQueue`, `getEntrySafetyReview`,
`recordEntrySafetyReview`, `raiseSafetyFinding`, `closeSafetyFinding`. Site
Manager: `getEntrySafetyReview` (without the Safety Officer's note or
history) and `respondToSafetyFinding` for OPERATIONAL findings. Admin:
`listLearningContentIssues` and `respondToLearningContentIssue` (content
only). Foremen and Workers: none. Only a Safety Officer closes a finding
(D5); responses never close it. No new role, capability or membership type;
the Safety Officer still cannot schedule, change, cancel, reorder or issue
(`requireScheduler`), and gains no Stop Work power.

**Review.** Only scheduled NORMAL entries on the site's CURRENT baseline
(urgent make-safe keeps its own review). The confirmation is either the
activity's CURRENT published video version that covers it under this
baseline (`versionCovers`), in languages that version has, or the in-person
briefing route with a reason. Confirming never changes a video. Each review
records the baseline and R4 fingerprint reviewed.

**Clearance (D1).** `entryStatus` — still the SINGLE calculation — adds,
ONLY for normal entries with `status === "scheduled"` in the current or a
future site-local week (approved clarification, proposal v2 §S.2 #16;
`reviewApplies`, with `currentSiteMonday` = the R3 week boundary in the
site's time zone): `awaitingSafetyReview` (no review, or a review made
under another baseline — the plan-version safety net, §S.3.3),
`safetyReviewReopened`, and `safetyFinding` (an open BLOCKING finding).
Past-week, completed, cancelled and needs-replanning entries carry none;
`recordEntrySafetyReview` and `raiseSafetyFinding` refuse past weeks; their
existing records stay readable (`getEntrySafetyReview` returns
`applies: false`, `canReview: false`). Advisory findings never affect clearance. Issuing
(`issueScheduleWeek`, which uses `scheduleBlocks`) and planning eligibility
are unchanged. **Displayed status only** — see the limitation under §1C
Execution; nothing here stops work in the field.

**Re-review (D2).** In the re-base transaction (`prepareSafetyReviewRebase`),
a reviewed entry RE-OPENS when R3 classed its activity `changedActivity`
OR its R4 fingerprint differs from the one reviewed (both signals
recorded); otherwise the review is CARRIED FORWARD to the new baseline.
Neither R3's nor R4's definition is changed. Crew, day and sequence changes
never touch the review. When a confirmed video version is superseded
(publication of a newer one) or withdrawn,
`markVideoConfirmationsStale` marks current and future confirmations of it
stale and returns those entries to the queue; the queue and detail also
detect staleness on read. Stale never blocks clearance.

**Queue.** An entry appears when its review is pending or re-opened, its
confirmation is (effectively) stale, it has ANY open BLOCKING finding —
before and after a Site Manager response, until a Safety Officer closes
it — or an open advisory finding has a response. Current and future
weeks only.

**Idempotent findings.** `raiseSafetyFinding` requires a client
`requestId` (8–64 of `[A-Za-z0-9_-]`, generated once per finding and reused
on retry; the app retries transient failures with the same id). The
finding id (shared by the content-only issue) is derived from the
organisation, Safety Officer, week, entry and request id: a retry returns
the original (`alreadyRecorded: true`) and writes nothing — no duplicate
finding, issue, history or audit entry. Reusing an id with different
content is refused (`already-exists`); different ids create distinct
findings.

**Stale marking.** `markConfirmationStaleIfCurrent` re-reads the review
inside its transaction and marks it stale only if it STILL confirms the
superseded or withdrawn version (a renewed confirmation is never touched);
retries are safe. The queue, entry detail and week-view summary
(`entryReviewSummary`) all use the same EFFECTIVE staleness (stored flag,
or detected on read), so a failed best-effort write is still shown stale.

**Closure.** Closing a learning-content finding copies the Safety
Officer's `closeNote` to the content-only issue with its status and
closing time (still no schedule, crew or reviewer identity).

**Isolation and audit.** All four collections are server-only:
`work_schedules` children other than `entries` and `history` are already
client-denied; `learning_content_issues` has its own deny block and is
excluded from the organisation catch-all. Review events go to
`safety_review_history` (server-only), never to the crew-readable R3
`history`; every write also adds an `audit_logs` entry in the same
transaction. Crews' week view carries only the clearance reason strings;
Site Managers and Safety Officers also get a `safetyReview` summary.

**Indexes.** None new and none changed: the queue reads weeks by
`weekStart` (single field) or the existing (`siteId`, `weekStart`)
composite; per-week reads are single-field.

**Offline.** P1 actions are online callables (no outbox), like other
review and governance actions.

**Not in P1.** D3 (absence cover), D4 (review deadlines/cadence) and C1
(roster) remain open: any active Safety Officer may act, and nothing
enforces timing. No notifications, field enforcement (Readiness / Field
Operations), Risk Assessment, AI or YouTube work.

---

## 2. Top-level collections

### `users/{uid}`  *(implemented — authentication foundation)*
The bridge between Firebase Auth identity and JVA Safety. Read (and streamed)
by `SessionController` after sign-in. Holds identity and account-level state
only — organization membership lives on the subcollection below.

**Top-level, deliberately not `organizations/{orgId}/users/{uid}`.** JVA
Safety uses self-registration + admin approval (PROJECT_CONTEXT.md §15), so a
user creates their profile *before* any organization is known — there is no
organization path to write into at registration time. Operational
collections remain org-scoped, so organization isolation for safety *data*
is still structural; only the identity document sits outside that tree.

```
uid: string
name: string
email: string              // bound to the Firebase Auth token email
phone: string
accountStatus: string      // pending | active | suspended | rejected
platformRole: string?      // "admin" | null — the ONLY value this field ever
                            // carries; every other role lives per-membership
                            // below, never here
createdAt: Timestamp       // server timestamp
updatedAt: Timestamp       // server timestamp
```

`accountStatus` is the **authoritative account-state field**. There is
deliberately no second `active` boolean (PROJECT_CONTEXT.md §19) — two
booleans would eventually disagree. Only `accountStatus == "active"` grants
operational access at all; it gates sign-in and app access globally,
independent of which (or how many) organizations the account belongs to.

`platformRole` is written only for Admin — the sole role with platform-wide
authority not scoped to any single organization (PROJECT_CONTEXT.md §12).
Every other person's role, worker type and trade are per-organization
fields, living on the membership document below, not here.

Client write permissions:

| Operation | Allowed? | Notes |
|---|---|---|
| Create own profile | yes | Only with `accountStatus: "pending"`, own uid as doc id, email matching the auth token, and **no** `platformRole` key. |
| Read own profile | yes | Needed so the pending screen sees approval live. |
| Read another profile | no client read | Reads of other org members' profiles go through Cloud Functions callables (e.g. `listOrganizationUsers`), which apply the caller's own membership role and org/site scope server-side — never a direct Firestore client read. |
| Update `name`, `phone` | yes | Plus a server `updatedAt`. |
| Update `accountStatus`, `uid`, `email`, `createdAt`, `platformRole` | **no** | Admin SDK only, via the approval callables. This is the field set that prevents self-approval and privilege escalation. |
| Delete | no | Rejection is a status, not a deletion — history is preserved. |

### `users/{uid}/memberships/{organizationId}`  *(implemented)*
One document per organization a person belongs to — the source of truth for
"does this person belong to this organization, and with what role/status."
Replaces what used to be a single `organizationId`/`platformRole`/
`workerType`/`trade`/`siteIds`/`supervisorUid` set of fields directly on the
profile: a Site Manager routinely operates several organizations at once,
and a contracted Foreman may be placed into more than one — a scalar field
on the profile cannot represent that.

```
organizationId: string      // == the document id, denormalized for queries
role: string                 // siteManager | foreman | worker | safetyOfficer — never "admin"; Admin holds no memberships
                              // safetyOfficer: granted/changed/suspended by Admin only; siteIds always [] (organization-wide scope)
                              //   Phase 2: READ-ONLY across every project/site of the org (firestore.rules
                              //   isOrgWideSafetyReader; functions/src/safety_oversight.ts) — no writes of any kind
workerType: string?          // jvaEmployee | contractor | subcontractor | other (typically worker-only)
trade: string?                // e.g. "Electrician", "Mason", "Plumber" (worker-only; never named "role")
siteIds: string[]             // explicit site assignment within this organization; default []
supervisorUid: string?        // for a worker: their supervising Foreman's uid
                                // for a foreman: the Site Manager who approved/manages them
status: string                 // active | suspended — PER ORGANIZATION, independent of accountStatus
approvedAt: Timestamp
approvedBy: string             // uid of the approver
createdAt: Timestamp
updatedAt: Timestamp
```

**`status` here is independent of `accountStatus` on the parent profile.**
`accountStatus` answers "can this person use JVA Safety at all"; a
membership's own `status` answers "can this person currently operate inside
*this* organization." A manager can suspend a Foreman's access to one
organization without touching that Foreman's other memberships or their
account-level status — e.g. Foreman X can be `active` in Organization A,
`suspended` in Organization B, and still `active` in Organization C, all
simultaneously.

A first-ever approval for a person sets `accountStatus: active` on the
profile AND creates their first membership document, in the same operation.
Placing an already-active person into an additional organization only
creates another membership document — it never touches `accountStatus` or
any other membership.

Client write permissions: read is limited to the owning uid or Admin (both
matching the profile's own read scope); write is Admin SDK only, exactly
like the fields it replaced — provisioned exclusively through
`approvePendingAccount` (first membership), `addOrganizationMembership` (an
additional organization for an already-active person),
`createOrganization` (the creating Site Manager's own membership), and
`suspendMembership`/`reinstateMembership` (toggling `status` only) — see
`functions/src/approval_callable.ts`/`organization_callable.ts`.

Approval, membership creation, and status transitions run through
`functions/src/account_approval.ts` and `functions/src/approval_callable.ts`
under the Admin SDK. Who may approve whom is gated by the approver's own
role against the hierarchy in PROJECT_CONTEXT.md §16: Admin approves Site
Managers (account activation; organization is usually left unset — the Site
Manager creates or is later placed into their own organization); a Site
Manager approves Foremen within an organization they belong to; a Foreman
approves Workers within their own assigned site(s). A caller can never
approve or promote themselves, and can never grant a role above their own
authority (e.g. a Foreman cannot approve another Foreman or grant
`siteManager`/`admin`). The very first Admin is created outside this flow
entirely, via a controlled deployment/operator process — see
PROJECT_CONTEXT.md §18.

### `organizations/{organizationId}`
```
name: string
country: string            // e.g. "KE", "IT" — supports future multi-country per PROJECT_CONTEXT.md
active: boolean
createdAt, createdBy, updatedAt, updatedBy
```

### `audit_logs/{logId}`
Append-only, Admin-SDK-only writes (which bypass rules). Captures privileged actions — account approvals, rejections, suspensions and reinstatements, and every Daily Safety Meeting event (§6 "Audit trail"); later record closures and deletions. Client reads are denied outright until roles exist to identify an administrator.

```
organizationId: string
actorUid: string
action: string              // e.g. "meeting.completed", "membership.roleChanged"
                            // membership.roleChanged metadata: {organizationId, targetUid, previousRole, newRole,
                            //   previousSiteIds, newSiteIds, actorName, actorEmail} — written in the same
                            //   transaction as the membership change (changeMembershipRole, Admin only)
targetCollection: string
targetDocId: string
metadata: map
createdAt: Timestamp
```

---

## 3. Organization structure

See §2 — user profiles are a **top-level** collection, not an
organization subcollection, under the self-registration model.

### `organizations/{orgId}/projects/{projectId}`
```
name: string
organizationId: string
status: string              // active | onHold | closed
createdAt, createdBy, updatedAt, updatedBy
```

### `organizations/{orgId}/sites/{siteId}`
```
name: string
organizationId: string
projectId: string
address: string?
status: string               // active | closed
foremanUids: string[]        // Foremen/Site Supervisors assigned to this site
createdAt, createdBy, updatedAt, updatedBy
```

Site Manager/Site Superintendent authority over a site is derived from
holding an active `siteManager` membership in that site's organization
(`users/{uid}/memberships/{organizationId}`), not from a per-site list — a
Site Manager manages every site within each organization they hold that
membership in, and may hold it in more than one organization at once.

### `organizations/{orgId}/activities/{activityId}`
Activity *types* performed on sites (e.g. Roofing, Electrical Works) — the link between work being done and required Safety Meeting Points / Safety Learning.

```
name: string
organizationId: string
siteId: string
projectId: string
requiredSafetyLearningIds: string[]   // -> safety_learning
recommendedMeetingPointIds: string[]  // -> safety_meeting_points, default suggestion set
status: string                        // active | completed
createdAt, createdBy, updatedAt, updatedBy
```

### `organizations/{orgId}/workers/{workerId}`  *(not yet implemented — design reference only)*
Worker roster entries — distinct from `users/{uid}` because not every worker necessarily has app login credentials (some may be registered by a Foreman without self-service access initially).

```
organizationId: string
siteId: string
projectId: string
uid: string?                // linked users/{uid} if this worker has app access
fullName: string
trade: string                // e.g. "Mason", "Electrician", "Plumber" — job discipline, NOT an authorization role
workerType: string           // jvaEmployee | contractor | subcontractor | other
supervisorUid: string        // the Foreman/Site Supervisor who registered/manages this worker
activityIds: string[]        // -> activities this worker is assigned to
phone: string?
active: boolean
createdAt, createdBy, updatedAt, updatedBy
```

**Never name this field `role`.** A worker's trade is a job discipline, not
a platform authorization role — the platform role for every document in this
collection that has a linked `uid` is `worker`, stored on the corresponding
`users/{uid}.platformRole`, never here.

---

## 4. Safety Learning *(retired 2026-12-02)*

> **RETIRED 2026-12-02 (owner's product direction).** The standalone
> Safety Learning module described in this section, the "Needed today"
> plan (§4A) and the manual-activity model (manually created `activities`
> and their `assignments`) are retired from the code: their callables,
> screens, routes and dashboard cards were removed, and nothing reads or
> writes these collections any more. Safety briefings now come from the
> Safety Plan/AHA-driven workflow: approved uploaded videos (R4,
> `learning_videos`) or an in-person briefing, per scheduled activity
> (R3 `briefing_requirements`), each acknowledged by the worker. Existing
> documents stay in Firestore, read-only, until the separately approved
> production cleanup (`JVA_SAFETY_LEGACY_CLEANUP_MANIFEST.md`). Old risk
> assessments are NOT retired here — they remain under the G5 archive
> process.


**Worker → Site → Activity → Required Safety Learning → Completion Status.**
This is the Phase 1 foundation for the LEARN → BRIEF → WORK workflow: before
a worker participates in a Daily Safety Meeting, JVA Safety can determine
whether they have completed the safety learning required for the
Activity/Site they are assigned to. This phase does not yet gate meeting
participation — see `daily_safety_meeting_callable.ts` (unmodified).

### `organizations/{orgId}/safety_learning/{itemId}`
The learning library (videos, courses, visual guides, documents, knowledge
checks). R1: a `siteManager` of the organization authors `video` items
(the system-only Admin authors nothing; non-video items are no longer
edited and stay as historical records), including their knowledge checks
— see
`requireLibraryAuthor` in `safety_learning_callable.ts`.

```
title: string
organizationId: string
type: string                 // video | course | visualGuide | document | knowledgeCheck
description: string?
contentReference: string     // a single opaque URL/reference — a direct video file URL for `video` items renders as an embedded player when recognisable, else falls back to a link
status: string                // active | inactive
minimumWatchSeconds: number?  // ANY type — see "Minimum engagement-time gate" below
passingScorePercent: number?  // 0-100 — see "Knowledge check gate" below; NOT confined to type == knowledgeCheck
createdAt, createdBy, updatedAt, updatedBy
```

**Minimum engagement-time gate.** ANY learning item (not just `video`) with
a positive `minimumWatchSeconds` cannot pass its content step until that many
seconds have elapsed, server-side, between the worker's own `startLearning`
call (a real `FieldValue.serverTimestamp()`) and their `completeLearning`
call. This is an honest elapsed-time signal, not verified playback/reading:
this architecture (a direct-URL `video_player` embed or an externally-
opened content link, no hosting/DRM/analytics service) has no way to
confirm actual watch position, scroll position, or reading completion from
the server, so no client-reported value of any of those is ever trusted.
`completeLearning` (`functions/src/worker_learning_callable.ts`) is the
single, callable-only authority on this — a worker can never write
`worker_learning_records.status = "completed"` directly (see
`firestore.rules`' denial below).

**Files are published server-side only.** No client may write under
`organizations/{orgId}/safety_learning/` in Storage. An author uploads to
their own staging folder `learning_uploads/{uid}/{uploadId}/{fileName}`
(`storage.rules`: creator-only, size and content-type limited), then calls
`publishLearningUpload` (`learning_upload_callable.ts`), which re-checks the
author (`requireLibraryAuthor`; a `siteManager` may publish video files
only), size and type, copies the file to
`organizations/{orgId}/safety_learning/{uploadId}/{fileName}` (refusing to
overwrite), deletes the staged copy and returns the download URL. This
keeps the Storage rules free of Firestore lookups.

**Deploy together.** The current app needs the Cloud Functions
(`publishLearningUpload`, `getVideoQuizSummary`, `practiceKnowledgeCheck`
and the updated `getKnowledgeCheckQuestions`/`completeLearning`), the
Storage rules (the `learning_uploads` staging folder) and the web build
deployed as one release. With the new rules but an older app, direct
uploads into `safety_learning` are refused; with the new app but older
functions or rules, uploads fail, quiz counts and practice quizzes are
reported as needing a server update, and quizzes of lessons not required of
the learner cannot open. The app reports these as "needs the latest server
update" (`ServerUpdateRequiredException`), never as a permission problem.

**Deactivating a video.** `updateSafetyLearning` refuses to set a `video`
item `inactive` while any ACTIVE `safety_requirements` document in the same
organization lists it in `requiredLearningIds` (`failed-precondition`,
naming those requirements) — they must be updated first. Inactive
requirements do not block it; the check reads the requirement documents
themselves, and a failed read fails the call. Reactivating is always
allowed. Records are never touched.

**Deleting a learning item** (`deleteSafetyLearning`,
`learning_delete_callable.ts`; library authors — a `siteManager` for videos
only). Permanent, so only for an item nothing depends on:
- any `worker_learning_records` document for it (any status) refuses it —
  that is training evidence; deactivate instead;
- any `safety_requirements` document listing it (active OR inactive)
  refuses it, naming the requirements;
- its `knowledge_check_questions` are deleted with it, and its uploaded
  library file (`organizations/{org}/safety_learning/...`, this
  organization only) when no other item uses the same file;
- `daily_learning_plans` are a self-healing per-day cache (they discard ids
  that are no longer active items) and do not block it.

**Not atomic across Firestore and Storage** (separate systems), so it
runs in recoverable steps, with the item document as the durable marker:
1. one transaction checks dependencies and MARKS the item —
   `status: inactive`, `deletion: {pending: true, previousStatus,
   requestedAt, requestedBy}`. From then on no requirement can newly list it
   (inactive items are refused), no learning record can be created for it,
   and `updateSafetyLearning` and every quiz-authoring callable refuse it;
2. dependencies are re-checked — if one appeared, the item is restored to
   its previous status and nothing is deleted — then the uploaded file is
   deleted unless another item uses it;
3. one transaction checks a last time and deletes the questions and item.

If step 2 or 3 fails, the item stays hidden with its marker and the manager
card shows "Deletion not finished" with Finish deleting; the scheduled
`finishPendingLearningDeletions` (every 6 hours) retries every marked item
the same way. An inconclusive check never deletes anything. Residual risk:
a requirement edit that read the item as active before step 1 and commits
only after step 3 would list a missing id — the resolvers already skip
missing items (`resolveLearningItemsById`), so it requires nothing.

**An inactive item is not learnable from anywhere.** It is left out of
every learner list; opened through an old record or link, the lesson
screen shows only a "no longer active" message and the learner's existing
record (status, dates, recorded quiz result) — no player, link, quiz or
practice, and no learning callable is made. The item and all records stay
as they are.

**Safety Videos is a view of this collection, not a second one.** Its
learner library lists every ACTIVE `type == "video"` item of the person's
organization (a direct read, allowed by `belongsToOrganization`) — no
Safety Requirement is needed to find, watch or practise one. A requirement
only decides whether the video is REQUIRED (and so formally completed and
counted for readiness/compliance); otherwise it is shown as General
learning and opens watch-only with an unrecorded practice quiz. Manager and
learner screens open the same item id in the same lesson screen.

### `organizations/{orgId}/safety_learning/{itemId}/knowledge_check_questions/{questionId}`
Multiple-choice knowledge-check questions for one learning item —
`siteManager`-authored for `video` items (never the system-only Admin, R1), via `addKnowledgeCheckQuestion`/
`updateKnowledgeCheckQuestion`/`removeKnowledgeCheckQuestion`
(`safety_learning_callable.ts`).

```
prompt: string
options: { id: string, text: string }[]  // 2-6 entries, unique ids
correctOptionId: string                   // must match one of options[].id
order: number
createdAt, updatedAt
```

**A knowledge check is NOT confined to `type == "knowledgeCheck"`** — any
learning item (including a `video`) may have questions configured, and a
video with both `minimumWatchSeconds` and questions requires BOTH gates to
pass independently — **when the quiz is required** (see `quizRequired`
under `safety_requirements`). Having questions never by itself makes a quiz
mandatory: a quiz on a non-required item, or one switched off by every
applicable requirement, is optional — `getKnowledgeCheckQuestions` serves it
for any active item, and `practiceKnowledgeCheck` grades a non-required
item's quiz without writing anything. The same applies to a lesson the
learner holds an unfinished record for but which is no longer required of
them (requirement removed, or they moved site): the record is kept, the app
labels it "No longer required — general learning" and offers only the
unrecorded practice quiz; a completed record stays as completion evidence. **A knowledge-check item with ZERO configured
questions has no knowledge-check gate at all** — it completes exactly like
any other item, keeping every item that predates this feature (or simply
has no quiz) unaffected.

**Answer-key security — the reason this is a subcollection, not fields on
the parent document.** `safety_learning/{itemId}` itself is readable by any
org member (unchanged, correct — workers need to see title/type/
description), but `correctOptionId` must never reach a worker. Firestore
rules are document-level, not field-level, so the two requirements cannot
coexist on one document; `firestore.rules` therefore denies EVERY client
read/write of `knowledge_check_questions` outright
(`allow read, write: if false`), and grants access only through two
narrow, audited callables:
- `getKnowledgeCheckQuestions` (`worker_learning_callable.ts`) — worker-
  facing, strips `correctOptionId` before the response is built (there is
  no field for it in that response type at all, not merely an omitted
  one).
- `listKnowledgeCheckQuestions` (`safety_learning_callable.ts`) —
  `siteManager` of the organization for a `video` item (never the system-only
  Admin, R1), returns the full question including `correctOptionId`, for
  the authoring UI. This is the one path in this codebase that ever
  returns a correct answer.

### `organizations/{orgId}/safety_requirements/{requirementId}`
Names which `safety_learning` items are mandatory, and for whom.

```
organizationId: string
name: string
category: string              // free text
risk: string                  // low | medium | high
description: string?
requiredLearningIds: string[] // -> safety_learning
status: string                 // active | inactive
gatesAttendance: bool?         // missing = true. FALLBACK for lessons with no learningSettings entry
requiredBeforeWork: bool?      // missing = false. FALLBACK for lessons with no learningSettings entry
learningSettings: map?         // { [learningId]: { gatesAttendance: bool, requiredBeforeWork: bool, quizRequired: bool? } } — per selected lesson, within THIS requirement only
quizRequired: bool?            // missing = true. FALLBACK for lessons whose learningSettings entry has no quizRequired
siteId: string?                // scopes this requirement to one site — mutually exclusive with activityId
activityId: string?            // scopes this requirement to one activity (implicitly that activity's own site too)
createdAt, createdBy, updatedAt, updatedBy
```

**Terminology: `gatesAttendance` is "blocks attendance".** Product
documents may call this setting `blocksAttendance` / "Blocks attendance"
(the label the Safety Requirements screen shows). The stored field is, and
stays, `gatesAttendance` — no rename or migration. Behaviour: a lesson
whose applicable requirement has `gatesAttendance != false` must be
completed before the person can be marked present at (or, for a Foreman,
start and complete) the Daily Safety Meeting; see "Required vs. pre-work
vs. attendance-gating" below.

**Scope resolution rule.** A requirement applies to a worker when:
- both `siteId` and `activityId` are absent (organization-wide — the
  original, still-default behavior; every pre-Phase-1 requirement reads back
  this way, unchanged), OR
- `siteId` matches a site the worker holds an `ActivityAssignment` at, OR
- `activityId` matches an activity the worker holds an `ActivityAssignment`
  for.

A worker's full required-learning set is the de-duplicated union of
`requiredLearningIds` across every ACTIVE, applicable requirement, narrowed
to ACTIVE `safety_learning` items. This is implemented in exactly two
places, deliberately kept in sync by convention rather than shared code:
`SafetyRequirementRepository.watchResolvedRequiredLearning` (Dart, drives
display) and `resolveRequiredLearning`/`workerWorkContext` in
`worker_learning_callable.ts` (TypeScript, the server-side source of truth —
re-derived fresh from the worker's own `ActivityAssignment` documents on
every call, never trusted from the client). At most one of `siteId`/
`activityId` may be set on a requirement; both are validated server-side to
name a real document in the same organization before writing.

**Required vs. pre-work vs. attendance-gating.** Three independent sets,
all resolved per learning id from the requirements that contribute it
(`resolveApplicableRequirementLearningIds`), never inferred after
flattening:
- *required*: every applicable requirement — `resolveRequiredLearningForScope`
  (compliance, `MySafetyLearningScreen`, start/complete checks). Unaffected
  by either flag.
- *attendance-gating*: at least one contributing requirement has
  `gatesAttendance != false` — `resolveAttendanceGatingLearningIds` (the only
  resolver the Daily Safety Meeting gates use).
- *pre-work*: at least one contributing requirement has
  `requiredBeforeWork == true` — `resolvePreWorkLearningIds`. Display only
  (Today's Safety Readiness); gates nothing.

Neither flag implies the other; all four combinations are valid. No
migration: legacy documents read back as gating and not pre-work.

**Per-lesson settings.** `requiredLearningIds` still decides WHICH lessons
belong to a requirement; `learningSettings[learningId]` decides how each
behaves within that requirement (the requirement→learning relationship —
never stored on `safety_learning`, so one lesson can differ between
requirements). A lesson's own entry wins; a lesson with no entry falls back
to the requirement-level flags, so requirements saved before this existed
behave unchanged. The callables only ever write a map covering exactly the
selected lessons (both booleans set), and when an update changes the lesson
list without resending settings, removed lessons' entries are dropped and
added lessons default to `{false, false}`. Flags are resolved per lesson,
per requirement, before ids are aggregated, so a lesson that is gating (or
pre-work) under ANY applicable requirement stays gating (or pre-work).
`quizRequired` follows the same rule: a lesson's quiz is mandatory if ANY
applicable requirement leaves it on (missing = on), so existing requirements
keep today's behaviour. Inactive learning items cannot be newly added to a
requirement; one already listed stays listed but is not required while
inactive.
`getMyTodaysSafetyReadiness` (worker, own data only) and
`getSiteCrewReadiness` (Foreman, own authorized site only, gating learning
only) are read-only callables built on these resolvers.

### `organizations/{orgId}/worker_learning_records/{workerUid}_{learningId}`
Per-worker progress against one required learning item — answers "did this
worker complete this instruction?" Deterministic composite document id
(`${workerUid}_${learningId}`) so at most one record exists per pair and
creation is idempotent.

```
workerUid: string
organizationId: string
learningId: string             // -> safety_learning
status: string                  // assigned | inProgress | completed
assignedAt: Timestamp
startedAt: Timestamp?
completedAt: Timestamp?
contentCompletedAt: Timestamp?  // the content (video) step passed; the record may still await a mandatory quiz
knowledgeCheckResult: { passed: boolean, score: number?, totalQuestions: number? }?
```

Materialized lazily: `getMyRequiredLearning` creates an `assigned` record
for each of the caller's currently-required items that has no record yet,
so both the worker's own view and a manager's compliance view are plain
queries over real documents, not runtime resolution re-run per viewer.
`startLearning`/`completeLearning` accept no `workerUid` argument at all —
the acting worker is always the caller's own auth uid, so a worker cannot
create, advance, or complete another worker's record.

**`knowledgeCheckResult` is SERVER-COMPUTED, never client-submitted.** The
client sends only `selectedAnswers: [{questionId, optionId}]` to
`completeLearning`; the server loads the authoritative questions (including
`correctOptionId`) via Admin SDK, grades the submission itself, and writes
this shape verbatim. No `passed`/`score`/`percent`/`completedAt` value the
client might send is ever read. A `questionId` in the submission that
doesn't match a real question for that item is silently ignored — it
affects neither the numerator nor the denominator, so it can neither
inflate a score nor shrink the pass threshold's denominator.

**Two-step completion.** `completeLearning` first checks the content step
(the `minimumWatchSeconds` gate, skipped once `contentCompletedAt` is set)
and records `contentCompletedAt`. If the item's quiz is required and no
passing answers came with the call, the record stays `inProgress` and the
call returns `{contentCompleted: true, quizOutstanding: true}`; the worker's
next action is the quiz. `status = "completed"` is written only when every
mandatory part is done. A completed record is final, except that an
optional quiz may be retaken (only `knowledgeCheckResult` changes). Sending
answers with the content step in one call still works for older clients.

**A failed knowledge check is an expected outcome, not an error.**
`completeLearning` does not throw when grading concludes `passed: false` —
it returns `{status: <unchanged>, knowledgeCheckResult: {passed: false,
score, totalQuestions}}`, the record stays `assigned`/`inProgress`, failed
attempts are not stored, and the worker may resubmit (no retry limit in
this phase). An unset `passingScorePercent` means 100%.

`score`/`totalQuestions` are absent on a record completed before this
phase (the old self-attested `{passed: true}` shape, written before any
question or grading logic existed) — `KnowledgeCheckResult.fromMap` (Dart)
and every reader of this field tolerate that shape, so an existing
completed record is never broken by this change.

---

## 4A. Daily learning plan — "Needed today" *(retired 2026-12-02 — see §4)*

### `organizations/{orgId}/daily_learning_plans/{uid}_{date}`  *(implemented, callable-only)*
Each Worker's / Foreman's small plan of the learning they must finish
before **today's** meeting. Clients never read it directly
(`firestore.rules` excludes it); `daily_learning_plan.ts` builds and serves
it to the readiness and meeting callables.

```
uid, date, siteId
byActivity: { [activityId]: learningId | null }  // one per activity they do today
general: learningId | null                       // one site/project/org-wide lesson
updatedAt
```

**The rule.** From "Before meeting" lessons only (per-lesson
`gatesAttendance`), not yet completed: **one per activity the person does
today** (from requirements scoped to that activity) plus **one general
lesson** (from requirements not tied to an activity) — highest requirement
risk first. Everything else is "When you can": still required, and later
days' plans draw from it, one per slot per day. No time budget is assumed.

**Today's work.** A worker: their activity assignments at today's site (or
the meeting's activities if they have none there). A Foreman: their
meeting's activities, or all active activities at their site before it
starts. When a specific meeting is being checked, that meeting is used.

**Stable for the day.** Completing a planned lesson does not pull the
next one into today. Tomorrow's plan is shown today ("Get ahead for
tomorrow") and never repeats today's lessons, so a lesson done the
evening before means nothing is needed in the morning. Picks are
re-checked on every read: if a Site Manager turns "Before meeting" off on a
planned lesson, or deactivates it, the slot is planned again.

---

## 5. Safety Meeting Points

### `organizations/{orgId}/safety_meeting_points/{pointId}`
The Safety Point Library (PROJECT_CONTEXT.md §4), managed by Site Managers
(never the system-only Admin, R1).

```
title: string                 // e.g. "Working at Height"
organizationId: string
category: string?
icon: string?                 // for visual/low-literacy presentation
applicableActivityIds: string[]?  // default recommendation linkage
active: boolean
createdAt, createdBy, updatedAt, updatedBy
```

---

## 6. Daily Safety Meetings

### `organizations/{orgId}/daily_safety_meetings/{meetingId}`
The structured record the foreman creates *after* physically conducting the meeting. This is the auditable safety record described in PROJECT_CONTEXT.md §6.

```
organizationId: string
projectId: string
siteId: string
activityIds: string[]
date: string                  // YYYY-MM-DD, for simple querying
startTime: Timestamp?
endTime: Timestamp?
foremanUid: string             // the conducting Foreman/Site Supervisor (implemented in code as `foremanId`)
meetingPointsCovered: [
  { pointId: string, title: string, covered: boolean }
]
foremanPointCount: number      // size of the foreman_points subcollection, kept by the server (0/absent on meetings without any)
concerns: [
  { description: string, raisedBy: string? }
]
correctiveActionIds: string[]  // -> corrective_actions created from this meeting
status: string                 // draft | completed
completedAt: Timestamp?
crewOutcome: string?           // go | goCorrected | stop — the Foreman's crew result, set on completion (null for meetings completed before this existed)
crewOutcomeNote: string?       // required for goCorrected / stop
ahaIds: string[]               // accepted risk_assessments (§7D) covered with the crew
ahasCovered: [{ id, featureOfWork, revision }]  // snapshot of ahaIds when recorded
suggestedPointIds: string[]    // meeting points suggested at the start, best first — written once by createDailySafetyMeeting, never changed (absent on older meetings)
suggestionReasons: map         // pointId -> string[] — why each suggested point was suggested
concernCount: number?          // size of the concerns subcollection, kept by the server (absent on older meetings until a concern is next added/removed)
createdAt, createdBy, updatedAt, updatedBy
```

**Meeting date.** `date` is the calendar day in **Africa/Nairobi** (UTC+3)
— `todaysMeetingDate()` on the server and `meetingDate()` in the app agree on
it whatever time zone the phone is set to. Meetings created before this used
the UTC day and keep their stored dates.

**Suggestion snapshot.** `getMeetingPointSuggestions` and
`createDailySafetyMeeting` both rank the active meeting points with
`meeting_point_suggestions.ts`: a point naming one of today's activities;
a point whose free-text `applicableRisks` matches the name/category of an
active Safety Requirement scoped to one of today's activities, or a hazard /
feature of work of an accepted risk assessment for the site that covers one
of today's activities (or the whole site); and points tied to no activity at
all ("general"). Each suggestion carries plain-language reasons. The set
at creation is stored as `suggestedPointIds`/`suggestionReasons` and no
other callable writes them, so accepting, removing or adding points only
changes `meetingPointIds` — the record always shows suggested vs. kept.

**Concern count.** `concernCount` is written in the same transaction as
every concern added or removed (`addMeetingConcern`, `removeMeetingConcern`,
a Pre-Start STOP becoming a concern — `meeting_concern_count.ts`). On a
meeting with no count yet, that transaction counts the existing concerns
first. The app counts the subcollection itself for meetings that still have
no count. The legacy `concerns` string list is no longer written.

**The Foreman's own points.** `foreman_points/{pointId}` under the meeting
holds points the Foreman typed for what the library does not cover:
`{ meetingId, organizationId, siteId, title (≤120), note? (≤500, what was
discussed), activityId? (one of the meeting's activities), recordedBy,
createdAt, updatedAt }`. They stay on that meeting and never become library
points. Written only by `saveMeetingForemanPoint` (add, or edit while
`inProgress`; adding still works after completion) and
`removeMeetingForemanPoint` (`inProgress` only), each keeping
`foremanPointCount` in step in the same transaction. `pointId` is chosen by
the app, so a point saved with no signal and sent twice is stored once.
`completeDailySafetyMeeting` needs at least one activity and at least one
point of either kind. Read access matches `point_notes`.

**Audit trail.** Meeting events are appended to `audit_logs` (§2) in the same
batch/transaction as the change: `meeting.created`, `meeting.updated`
(before/after of the changed fields only), `meeting.completed`,
`meeting.attendanceRecorded` (before/after status), `meeting.concernAdded`,
`meeting.concernUpdated`, `meeting.concernRemoved`,
`meeting.foremanPointAdded`, `meeting.foremanPointUpdated`,
`meeting.foremanPointRemoved` and `meeting.correctiveActionRaised`, each with `targetCollection:
"daily_safety_meetings"` and `targetDocId` the meeting id. Free text the
Foreman typed (concern descriptions, notes, their own points) is not copied
into the trail.

**Crew result.** `completeDailySafetyMeeting` takes an optional
`crewOutcome` (the app always sends one) using the same three values as a
worker's Pre-Start Check (§6A). A note is required for anything but `go`. A
`stop` notifies every active Site Manager of the organization.

**Risk assessment (AHA) coverage.** The Safety Plan: Foremen cover the
activity hazard analysis with the crew before work begins. The Foreman ticks
each accepted AHA for the meeting's site that was covered
(`updateDailySafetyMeeting` `ahaIds` — each must be an accepted AHA for that
site). `completeDailySafetyMeeting` refuses (`failed-precondition`) while
`ahaIds` is empty and the site has any accepted AHA; a site with none is not
held up.

**Auditability rule:** once `status == "completed"`, the document becomes immutable to clients (no field edits, no deletes) — enforced in `firestore.rules`, not just app logic. Corrections happen via new corrective actions/concerns, never by editing history.

**Safety Learning gate (Phase 2, LEARN → BRIEF → WORK).**
`completeDailySafetyMeeting` refuses to complete the meeting unless the
FOREMAN THEMSELF has a `completed` `worker_learning_records` entry for every
`safety_learning` item named by an ACTIVE `safety_requirement` that applies
to this meeting's own `siteId`/`activityIds` — resolved via
`resolveRequiredLearningForScope` (§4's scope-resolution rule, applied to
the meeting's own site/activities directly, not the foreman's assignments,
since a foreman holds no `ActivityAssignment`). A foreman with nothing
required of them for this meeting is never blocked. This gates only the
foreman completing the record, not individual attendees — attendee-level
gating is out of scope for this phase. The refusal is a `failed-precondition`
naming the outstanding learning item titles, surfaced verbatim to the
foreman by the existing error-banner path (no new client UI was needed).

### `organizations/{orgId}/daily_safety_meetings/{meetingId}/attendance/{workerId}`
```
workerId: string
status: string                 // present | absent
briefedInPerson: boolean       // present without today's lessons done — the Foreman briefed them face to face
briefedLearningTitles: string[]// the lessons that were outstanding (they stay due)
recordedAt: Timestamp
recordedBy: string
```

**Who may be marked present.** Only a worker's outstanding **"Needed
today"** lessons (§4A) block `present`. The Foreman may still mark them
present with `briefedInPerson: true`; that is recorded with the lesson
titles, and the lessons remain due.

---

## 6A. Daily Pre-Start Checks

### `organizations/{orgId}/pre_start_checks/{workerUid}_{date}`  *(implemented)*
A worker's daily "safe to start?" checklist (a Take 5 / Safety Green
Light), one per worker per day. `date` is the server's UTC `YYYY-MM-DD` —
the same day boundary Daily Safety Meetings use.

```
organizationId: string
workerUid: string
workerName: string
siteId: string                 // today's meeting site, else the worker's assigned site
projectId: string?
activityIds: string[]          // the worker's activities at that site
date: string
outcome: string                // go | goCorrected | stop — computed server-side
answers: [
  { questionId, prompt, kind: "standard" | "requirement", risk: string?,
    answer: "yes" | "fixed" | "cannotFix", note: string? }
]
issueCount: number             // answers other than "yes"
meetingId: string?             // the meeting a STOP concern was raised on
concernId: string?             // that concern
submittedAt, createdAt: Timestamp
```

**Questions** are never stored as configuration: `getMyPreStartCheck`
re-derives them on every call, asking only what today's work needs — the
five standard questions, plus **one line per activity the worker does
today that has HIGH-risk requirements** (naming them all), plus **one line
for high-risk requirements not tied to an activity**. Medium/low risk
requirements are left to learning and the meeting. "Today's work" is the
same context as the daily learning plan (§4A). `submitPreStartCheck` requires exactly one
answer per question and a note for every "no".

**Outcome:** any `cannotFix` → `stop`; otherwise any `fixed` →
`goCorrected`; otherwise `go`. A `stop` notifies every active Foreman whose
membership includes the site, and raises a concern (`source:
"preStartCheck"`) on today's meeting at that site — immediately if the
meeting exists, otherwise when `createDailySafetyMeeting` starts it.

**Warn-only.** No other callable reads this collection: a worker who has not
checked in, or who answered STOP, can still be marked present. Once
submitted a check is permanent — a second submission the same day is
refused.

---

## 6B. Schedule-linked field operations *(P5, bounded; implemented locally 2026-12-01, emulator-tested, not deployed)*

`field_operations.ts`, `field_operations_callable.ts`, and the extended
`daily_safety_meeting_callable.ts` / `pre_start_check_callable.ts`. The R3
weekly schedule is the SOURCE OF TRUTH for the field day: an entry is field
work today when its week is ISSUED, it is `scheduled`, and `days` contains
today (`todaysMeetingDate`, Africa/Nairobi — the existing field-day date
shared by meetings, Pre-Start Checks and STOP linking).

**RECORD-ONLY.** Nothing blocks or clears work. Briefing status, Stop Work,
open hazards and corrective actions are SHOWN and SNAPSHOTTED; the effect
of missing PPE (D-6) and attendance as a pre-work gate (D-11) are
undecided; field clearance enforcement (consuming `entryStatus`) is NOT
implemented. Stop Work and independent verification are unchanged.

**Field day** (`getMyFieldDay`, Foreman or Worker; other roles refused):
the Foreman's own entries (or the Worker's crew entries) at their sites
today, with the plan snapshot (AHAs, hazards, controls, PPE), whether a
Stop Work covers the entry (activity-specific or site-wide, as in R3), and
— for a Foreman — each crew member's R4 briefing status
(`briefing_requirements/{version}_{activity}_{uid}`: satisfied / required
/ none) and today's Pre-Start outcome; open hazards at the site and the
caller's open corrective actions.

**Schedule-linked meeting** — an ordinary `daily_safety_meetings/{id}`
(same read rules: Site Managers, org-wide Safety Officers, the conducting
Foreman, Workers at the site for the meeting itself; Admin none) with:

```
id: "sched-{siteId}-{date}-{foremanUid}"   // deterministic: no duplicates
source: "schedule"
scheduleLinks[]: {scheduleId, entryId, activityItemId, activityName, kind,
                  baselineVersionId, crewUids, ahas[{id,title}], ppe[]}
scheduleEntryIds[]
baselineAhaIds[]              // plan AHAs covered with the crew
supplementaryBriefings[]: {id (client), entryId, activityName, topic, note,
                  workerUids[], recordedBy, recordedAt, capturedAt,
                  afterCompletion}
activityIds: []               // never legacy activities
```

- `startScheduledMeeting` — only the entries' own Foreman (an active
  Foreman assigned to the site); every entry at that site, issued, scheduled
  today. One meeting per Foreman per site per day; a repeat returns it
  (concurrent starts create one); entries are added while in progress. The
  Foreman's existing "Needed today" learning rule still applies. Earlier
  Pre-Start STOPs of THAT CREW become concerns.
- Attendance (`recordMeetingAttendance`, extended): `present | late |
  absent`, optional `note` (≤ 300); on a schedule-linked meeting only the
  crew of a linked entry (as linked, or as the entry stands now); records
  `entryIds`. Legacy meetings keep their rules (any site worker); `late` is
  also accepted there.
- Topics: the existing Foreman points (`activityId` may name a linked
  entry). Concerns: the existing callable with an optional `entryId` (a
  linked entry only).
- `setScheduledMeetingAhaCoverage` (in progress) — the covered plan AHAs.
  Completion (`completeDailySafetyMeeting`, extended): ≥ 1 linked entry,
  ≥ 1 topic, and at least one covered plan AHA per linked entry that has
  AHAs — the existing "cover the AHA" rule applied to the baseline instead
  of legacy risk assessments. Legacy meetings complete as before.
  `updateDailySafetyMeeting` refuses legacy activities/AHAs on a
  schedule-linked meeting.
- `recordSupplementaryBriefing` — what was briefed, for which linked entry,
  to which of its crew; idempotent by client `briefingId` (a different
  payload under the same id is refused); also after completion (offline
  replay); at most 50. **A meeting record only: it never satisfies an R4
  briefing requirement, creates an acknowledgement or an alternative
  briefing.**
- Audit: `meeting.created` (source schedule), `meeting.scheduleLinksAdded`,
  `meeting.baselineAhasCovered`, `meeting.supplementaryBriefingRecorded`,
  plus the existing attendance/concern/point/completion entries.

**Pre-Start Check** (extended): when the worker is crew on entries today,
those entries are the context (legacy assignments otherwise). Questions =
the standard five + site-wide legacy high-risk requirements + per entry
`ppe-{entryId}` ("I have and am wearing the PPE it needs — …") and
`ctl-{entryId}` (the AHA's non-PPE controls). A "cannot fix" answer is the
worker's own STOP, as before. The check records `source: "schedule"`,
`scheduleEntries[]` (entryId, activity, foreman, briefing status, PPE,
`stopWorkActive` — a snapshot at submission) and `fieldStatus
{openHazardsAtSite, myOpenCorrectiveActions}`; `activityIds` stays `[]`.
A STOP goes to the entry Foreman's schedule-linked meeting when it exists.
Same id (`{uid}_{date}`), same `create` (a replay is refused).

**Historical records.** Nothing is migrated, copied or rewritten: legacy
meetings and checks keep their shape and rules; a schedule-linked meeting
is created only from an issued schedule, today.

**Limits.** The field day uses the Africa/Nairobi date (a site in another
time zone may differ near midnight); reporting/analytics still count only
`present` (late is shown in the meeting summary); the app's Stop Work form
still names no baseline activity (R3 limitation), so a Stop Work there is
site-wide; real-device and field use are untested (G1).

## 6C. R4/P5 completion — learning, meetings, review and oversight *(implemented locally 2026-12-02, emulator-tested, not deployed)*

**Video content governance (`video_governance_callable.ts`, `video_callable.ts`).**
`video_versions/{versionId}` gain `description` (≤ 2000) and
`learningObjectives` (1–10, each ≤ 300), set on a DRAFT by an Admin
(`setVideoVersionDetails`) and REQUIRED to submit for review. The
decision (`recordVideoDecision`) is refused to any Admin who uploaded a
file of the version or submitted it (separation of duties); the
decision stores `preparedBy`. `learning_videos/{videoId}.archived
{by, reason, at} | null` — `archiveVideo`/`restoreVideo` (reason
required; refused while a version is in progress or published; nothing
is deleted). `getVideoPreparationQueue` (Admin): scheduled activities in
the current and next site-local week with no suitable published video
or a missing language, with people COUNTS only (no names). History
events: `detailsUpdated`, `archived`, `restored`.

**Learning states (`learning_assignments.ts`).** `getMyBriefings` /
`getCrewBriefings` add `learningState` per requirement: `outstanding`
(required, current baseline, still assigned on the R3 schedule this or
next week), `completed`, `superseded` (required under an earlier
baseline), `reassigned` (no longer on that work). Derived only — the
requirement's own `status` is unchanged, so schedule clearance is
unaffected.

**Daily Safety Meetings.** New meeting fields: `summary` (≤ 2000,
`setMeetingSummary`), `startedLocalTime` (`HH:mm`, site zone),
`submissionCount`, `review {state: submitted | returned | accepted,
submissionNumber, by, at}`, `correction {reason, returnedBy, returnedAt,
submissionNumber} | null`, `returns[]` (append-only). Attendance
documents are written with MERGE (pre-D7 `briefedInPerson`/
`briefedLearningTitles` survive a re-mark) and may hold
`supplementaryBriefingIds` (late-arrival briefings, linked both ways:
`supplementaryBriefings[].lateArrival`). New subcollection
`daily_safety_meetings/{id}/submissions/{n}` — an immutable snapshot of
the meeting and its attendance, concerns, topics, point notes and
evidence metadata at each completion (`answersCorrection` names the
return it answers). Rules: read as the meeting's other records; no
client write.

**Offline-safe sync.** `startScheduledMeeting` accepts `forDate`: a
start replayed on a later day is REFUSED (never recorded on the wrong
day). `addMeetingConcern` accepts an app-chosen `concernId` (replay →
`alreadyRecorded`; same id, other content → `already-exists`).
`recordMeetingAttendance` accepts `basisStatus` (the status the phone
showed; `none` for no record): a mark changed meanwhile is refused
(`aborted`), never overwritten; an identical replay is a no-op. Refused
replays stay visible as failed outbox entries.

**D7 transition (attendance independence).** The legacy "Needed today"
learning gates were removed from `createDailySafetyMeeting`,
`startScheduledMeeting`, `completeDailySafetyMeeting` and the attendance
present/late check. Learning is shown, never enforced, at the meeting;
attendance never satisfies learning. Historical records are unchanged.

**Review and oversight (`meeting_review_callable.ts`).**
`returnMeetingForCorrection` / `acceptMeetingReview` — Site Manager
only (never the meeting's own Foreman; not the Safety Officer or
Admin). A return puts the meeting back `inProgress`; the Foreman
corrects it with the ordinary audited callables and completes it again
(next submission). `getMeetingOversight` (Site Manager, Safety Officer):
expected meetings = one per site, Foreman and scheduled day of an
ISSUED week (the schedule is the working calendar — the platform has
none other); states `missing`, `overdue`, `notStarted`, `inProgress`,
`returned`, `submitted`, `accepted`. Shifts and several crews under one
Foreman are NOT modelled. **D-17 CLOSED (2026-12-02, current scope):**
one routine meeting per site, Foreman and scheduled day is the approved
model (proposal v2 §O.3); reopened only through change control.
Emergency-response meetings (headcount, evacuation, hospital transfer)
are NOT routine daily meetings and are not recorded here; an
incident-linked headcount record (accounted for / missing / injured /
transported) is a DEFERRED dependency on D-21 and D-13 — not
implemented.

**Compliance (`learning_compliance_callable.ts`).**
`getLearningCompliance` (Safety Officer, Site Manager; read-only; Admin
denied): per site, activity/baseline and person — completed by video vs
in person (and in-person with the video still due), outstanding,
reassigned, superseded; language gaps; open learning concerns; open P1
learning-content issues and the next scheduled entry so the Safety
Officer raises a finding through the existing `raiseSafetyFinding`.

**Legacy retirement (2026-12-02).** The manual-activity meeting path
(`createDailySafetyMeeting`, activity-based point suggestions, the
learning previews/readiness callables) is removed; legacy meetings are
read-only records (they cannot be completed or have their activities /
legacy risk-assessment coverage edited). The Pre-Start Check needs
scheduled work today: its questions are the five standard ones plus each
scheduled activity's PPE and AHA controls; the old learning
`safety_requirements` no longer add questions, and the crew list comes
from today's schedule. Shared helpers (`todaysMeetingDate`,
`readMembership`) moved to `field_day_context.ts`.

**Audit actions added:** `meeting.summarySet`,
`meeting.returnedForCorrection`, `meeting.resubmitted`,
`meeting.reviewAccepted`.

**Notifications.** None added: no new event is authorised for P2a
delivery (D9 open).

## 7. Hazards & Corrective Actions

### `organizations/{orgId}/hazards/{hazardId}`
Worker-facing hazard report (PROJECT_CONTEXT.md §24). Mirrors the
`corrective_actions` creation pattern below: `organizationId` is derived
server-side from the caller's own profile, `siteId` is re-validated against
the reporting worker's own `siteIds` (reusing
`daily_safety_meeting_callable.ts`'s `requireWorkerAtSite` pattern), and
`projectId` is looked up server-side from the site document — never trusted
from the client request.

```
organizationId: string
projectId: string              // looked up server-side from the site document
siteId: string                 // re-validated: must be in the reporter's own siteIds
reportedByUid: string           // caller's own uid; never a request argument
kind: string                    // hazard | nearMiss — "could happen" vs "nearly happened"; absent on older docs = hazard
category: string                // workingAtHeight | electrical | equipment | ppe | housekeeping | environment | chemical | fire | other
description: string
location: string?               // free text (e.g. "East wing, 3rd floor"); geopoint deferred
photoUrl: string?                // Storage path under organizations/{orgId}/hazards/{hazardId}/..., optional
status: string                    // reported | acknowledged | correctiveActionCreated | closed
correctiveActionId: string?       // set once a corrective action is raised from this hazard
acknowledgedBy: string?           // uid of the reviewer who acknowledged it
acknowledgedAt: Timestamp?
closedBy: string?
closedAt: Timestamp?
createdAt, createdBy, updatedAt, updatedBy
```

When a worker chooses a verified requirement while reporting, the immutable
`safetyPlanContext` snapshot records its `planId`, `versionId`,
`versionNumber`, `activityItemId`/`activityName`, `ahaItemId`/`ahaTitle`,
`hazardItemId`/`hazardDescription`, and optional `riskRating`. The callable
revalidates the hazard and its active, verified AHA/activity against the
same site's project before storing this snapshot. It is an optional link on
the worker's report, not a copied plan hazard or a change to the published
Safety Plan.

Lifecycle: `reported → acknowledged → correctiveActionCreated → closed`.
`acknowledged` mirrors `safety_alerts`' own acknowledge/resolve split — a
reviewer can signal "seen, triaging" before committing to a formal corrective
action. A hazard does **not** require a corrective action to close: a
reviewer may set `status: closed` directly (no `correctiveActionId`) when no
remediation is warranted — e.g. the hazard is a duplicate or was already
resolved by observation. Once `correctiveActionCreated`, the linked
`corrective_actions` document's own status (`open | inProgress | completed |
overdue`) is the authoritative remediation-progress record; the hazard itself
does not duplicate `inProgress`/`overdue`, to avoid two competing status
sources for the same remediation.

The original report content (`kind`, `category`, `description`, `location`,
`photoUrl`) is immutable to clients from the moment of creation — only the
status-transition fields above are ever written by later callables, matching
how a completed meeting's concerns are never edited after the fact.

**Auditability rule:** once `status == "closed"`, the document becomes
immutable to clients (no field edits, no deletes) — enforced in
`firestore.rules`, not just convention.

**Photo-upload sequencing — decided.** The client pre-allocates the hazard's
document id locally (`FirebaseFirestore.collection(hazardsCollection).doc()`
generates an id without writing anything), uploads the photo directly to
Cloud Storage at `organizations/{orgId}/hazards/{hazardId}/{fileName}` using
that id — `StorageService.orgRef()` already documents exactly this path
shape — and only THEN calls `createHazard` with both the pre-allocated id and
the resulting Storage download URL as `photoUrl`. `createHazard` accepts the
id as an argument (unlike every other callable in this codebase, which lets
Firestore mint the id) specifically so the photo can be uploaded first
against a known path; the callable still performs every other validation
(site membership, organization membership) before writing, so a caller
cannot use the pre-allocated id to overwrite an existing hazard — creation
fails outright if a document already exists at that id. Uploading is
low-friction by design (`storage.rules` already permits any org member to
write under their own organization's path, ≤25MB), matching this feature's
field-usability requirement; there is no separate attach-photo callable.

### `organizations/{orgId}/corrective_actions/{actionId}`
```
organizationId: string
projectId: string
siteId: string
meetingId: string?              // originating meeting, if raised from one
concernId: string?              // originating meeting concern, if any (mutually exclusive with hazardId)
hazardId: string?               // originating hazard, if any (mutually exclusive with concernId)
title: string
description: string
assignedTo: string               // uid; never the creator's own uid
assignedBy: string                // uid of the creator
dueDate: Timestamp
evidenceRequired: boolean        // true when evidenceKinds is non-empty
evidenceKinds: string[]          // photo | confirmation — what the assignee must attach (older docs: none + evidenceRequired true = photo)
evidenceInstructions: string?    // e.g. "Photo of the new guard rail"
assignedToName: string?          // names stored at creation so no screen shows a uid
assignedByName: string?
completionNote: string?          // the assignee's "what I did", sent with submitCorrectiveActionForReview
evidencePhotos: {storagePath, downloadUrl}[]   // ≤5, uploaded under organizations/{orgId}/corrective_actions/{actionId}/
submittedAt: Timestamp?
submittedBy: string?
reviewFeedback: string?          // why a reviewer sent it back; cleared on resubmit
completedBy: string?             // the reviewer who approved it
completedByName: string?
status: string                    // open | inProgress | completed | overdue
completedAt: Timestamp?
createdAt, createdBy, updatedAt, updatedBy
```

**Reciprocal link:** creating a corrective action from a hazard sets
`corrective_actions.hazardId` on the new document AND
`hazards.correctiveActionId` + `hazards.status = "correctiveActionCreated"`
on the originating hazard, in the same write path — matching how
`daily_safety_meetings.correctiveActionIds` is kept in sync (`arrayUnion`,
same batch) when a meeting produces one. A corrective action names at most
one origin (`meetingId`+`concernId`, or `hazardId`) — never both. Actions
raised from a meeting before that link was kept are found through their own
`meetingId`.

**From a completed meeting.** A concern can still be added to a completed
meeting, so `createCorrectiveAction` accepts a completed meeting when — and
only when — it names one of that meeting's own concerns (`concernId`).
Without a concern, a completed meeting is refused as before. Only the
meeting's own Foreman may raise either.

**Auditability rule:** once `status == "completed"`, immutable to clients — reopening (if ever needed) happens via a new action referencing the old one, not by editing the closed record.

---

## 7A. Incidents

### `organizations/{orgId}/incidents/{incidentId}`  *(implemented, callable-only)*

Something that ACTUALLY happened — someone hurt, something damaged, a spill,
a dangerous event. Distinct from a hazard (could happen) and a near-miss
(`hazards.kind == "nearMiss"`, nearly happened). Created by
`createIncident` (any active member with the site in their `siteIds`), then
`startIncidentInvestigation` → `linkIncidentCorrectiveAction` (any number) →
`closeIncident`, all reviewer-only (`siteManager`/`foreman`; never the
system-only Admin, R1) — see
`functions/src/incident_callable.ts`.

```
organizationId, projectId, siteId   // projectId looked up from the site
reportedByUid: string               // caller's own uid
type: string                        // injury | propertyDamage | environmental | dangerousOccurrence
description: string
occurredAt: Timestamp               // when it happened; never in the future
location: string?
injuredPersonName: string?          // injury only; dropped for other types
immediateAction: string?            // what was done straight away
photoUrl: string?                   // Storage organizations/{orgId}/incidents/{incidentId}/...
status: string                      // reported | underInvestigation | closed
severity: string?                   // minor | moderate | serious — set by a reviewer when the investigation starts
investigationStartedBy, investigationStartedAt
correctiveActionIds: string[]       // appended by linkIncidentCorrectiveAction
rootCause: string?                  // required to close
closingNotes: string?
closedBy, closedAt
createdAt, createdBy, updatedAt, updatedBy
```

**Reads are restricted** (unlike hazards): only the reporter, a reviewer
role in the same organization (never the system-only Admin) — an incident can
name an injured person. `incidents` is also excluded from the operational
catch-all read rule for that reason. A corrective action raised from an
incident carries `incidentId` (exactly one of `meetingId`/`hazardId`/
`incidentId` is set). Completing it does **not** close the incident;
`closeIncident` refuses while any of its actions is incomplete, and requires
a root cause. Never deletable.

### In-app notifications (what is sent, and when)

> **Current state (R1–R4 evidence audit, AUD-C1–C6, 2026-12).** Every
> trigger below serves a legacy or pre-restructure module; besides these,
> only `daily_safety_meeting_callable.ts`, `pre_start_check_callable.ts`
> and R1 `stop_work_callable.ts` call `createNotification`. R2, R3 and R4
> send NO notifications. `sendPush` returns FCM's `successCount` and
> prunes dead tokens but stores NO per-message record, so there is no push
> delivery evidence. There are no user notification preferences and no
> server-side retry. Stop Work recipients (`stopWorkRecipients`) are
> active Safety Officers, Site Managers and the site's Foremen — NOT
> Workers. `sendDailyReminders` runs organisation-wide at 06:00
> Africa/Nairobi, not per site time zone. Registration stores the phone
> as typed (trimmed; client-written and self-editable under the profile
> rules) with no normalisation or verification; no email verification
> exists. The proposed pipeline is in the methodology (proposal v2 §S).
>
> **P2a update (2026-12-01, local only).** `createNotification` and
> `sendPush` now run on the pipeline below, which records per-message
> events and per-channel delivery records (push: provider acceptance, not
> device receipt) with bounded server-side push retries, and the
> membership-based recipient helpers also require an active user account.
> Everything else in this note still holds: no preferences, workers are not
> Stop Work recipients, 06:00 Nairobi, phone unverified.

`notification_triggers.ts` writes `notifications` (via `createNotification`)
by watching the records, so no callable changed and a notification failure
never blocks an action. Nobody is notified about their own action.

- `corrective_actions` created → assignee; → `submittedForReview` → assigner;
  → `completed` or sent back → assignee.
- `hazards` created → active Site Managers + the site's Foremen.
- `incidents` created → active Site Managers + the site's Foremen.
- `inspections` → `submitted` → Site Managers except the inspector.
- `risk_assessments` created as a draft → other Site Managers.
- `sendDailyReminders` (06:00 Africa/Nairobi): corrective actions due within
  ~2 days or overdue → assignee; incidents with no reporting level or an
  overdue reporting step → Site Managers. Fixed notification ids
  (`due-…-{date}-{uid}`, `report-…-{date}-{uid}`) send each at most once a day.

Types now also include `hazard`, `incident`, `inspection`, `riskAssessment`;
`relatedEntityType` decides which page tapping the notification opens.
**Push to devices.** Each device that allows notifications registers its
FCM token with `registerPushToken` at `users/{uid}/push_tokens/{sha256(token)}`
(`{token, platform, lastSeenAt}`; no client rule — callables only), and
removes it on sign-out (`unregisterPushToken`). `createNotification` then
calls `sendPush`, which pushes the same title/message to all of the
recipient's tokens with a link to the related page, and deletes tokens
reported as no longer valid. Web uses `web/firebase-messaging-sw.js` and the
project's public Web Push (VAPID) key; iPhones need the app added to the Home
Screen.

### P2a notification pipeline *(server-only; implemented locally 2026-12-01, emulator-tested, not deployed)*

`notification_pipeline.ts` sits UNDER the existing notification system.
Every existing caller still calls `createNotification` with the same
arguments; triggers, conditions, recipients (except the active-account
rule below), types, titles, messages, fixed ids, routing, the 06:00
schedule, the push payload and the Android `safety_alerts` channel are
unchanged. No new event, channel, preference or reminder time exists.

**Event** — `organizations/{orgId}/notification_events/{eventId}`. One per
`createNotification` call (each existing caller notifies one recipient per
call). `dedupeKey = "notification:{notificationId}"`; `eventId =
sha256(orgId|dedupeKey)[0..40]` (deterministic, so a logical notification
has at most one event).

```
organizationId, type, recipientUid, notificationId, dedupeKey
source: {entityType, entityId}          // relatedEntityType/Id, or null
channels: ["inApp", "push"]
urgent: bool
createdAt: server timestamp
interactions?: {opened?: {at, capturedAt, source}, clicked?: {...}}
```

**Delivery** — `organizations/{orgId}/notification_deliveries/{eventId}_{channel}`.
One per recipient per channel (deterministic id). NO email, phone, push
token or other contact detail.

```
organizationId, eventId, notificationId, recipientUid, channel
status, attempts, nextAttemptAt, leaseUntil, leaseId
providerMessageIds: string[], acceptedCount, lastErrorCode, lastOutcome
deviceCount, failedCount     // push: aggregate counts of the LATEST attempt
createdAt, updatedAt, lastAttemptAt: server timestamps
```

`deviceCount` (registered devices the attempt went to) and `failedCount`
(those not accepted) are `null` until the first attempt and are
overwritten by every attempt — never carried over. `noDevices` records
0 / 0; a whole-send failure counts every device as failed; if the token
read itself fails the device count is unknown and recorded as 0.

`inApp` status is `stored`: the inbox document, the event and both
deliveries are written in ONE transaction, which also enforces the fixed-id
once-only rule (an existing notification OR event with that id writes and
sends nothing — also under concurrent calls). The inbox document has exactly
its pre-P2a fields; nothing was added to it.

**Push statuses.** `pending` → `attempted` (claimed under a lease) →
`providerAccepted` (FCM accepted it for ≥ 1 device — **not** that every
device accepted it, and **not** that any device received, displayed or
showed it to anyone; real-device validation needs G1) | `retrying`
(no device accepted, a transient error) | `failed` (only permanent errors;
terminal) | `deadLettered` (transient errors until the attempt limit;
terminal) | `noDevices` (no registered device; terminal — as before,
nothing is sent). Dead tokens are still deleted on the provider's
"not registered / invalid" answers.

**Delivery status is AGGREGATE, not per device.** If at least one device
accepts, the delivery is `providerAccepted`; devices that failed in that
same (partially successful) attempt are **not** retried individually —
`deviceCount`/`failedCount` show it. Only an attempt in which NO device
accepted and a transient error occurred is retried, and that retry goes to
all of the recipient's current devices. Per-device delivery records are
not implemented.

**Retry.** At most 5 attempts; after failed attempt n the next is due
1 min, 5 min, 30 min, 2 h later. Transient = explicit FCM codes
(internal error, server unavailable, rate/quota exceeded, network) or a
whole-send exception; any other code is permanent. Each attempt is
claimed in a transaction (attempts + 1, a fresh `leaseId`, `leaseUntil` =
now + 2 min) and only that lease holder may write the outcome, so
concurrent sweeps make one attempt, a stale worker whose lease was taken
over cannot overwrite the newer attempt, and a crashed attempt is retried
after its lease expires.

**At-least-once, not exactly-once.** If a function stops after FCM
accepted a push but before the outcome is written, the lease expires and
the push is sent AGAIN (FCM has no idempotency key) — a duplicate push is
possible in that failure. If that was the final attempt, the delivery may
later show `deadLettered` (`retriesExhausted`) although FCM accepted it.
Before P2a a push was at most once (no retry at all).

**Retry sweep.** `retryNotificationPushes` (every 5 minutes, timeout
120 s) uses single-field equality queries only (`status == "pending" |
"retrying" | "attempted"`) — **no composite index;
`firestore.indexes.json` unchanged** — and orders in memory:
- per organisation, due deliveries OLDEST FIRST by the time they became
  due (`nextAttemptAt`, or `leaseUntil` for an expired attempt), ties by
  delivery id; at most 100 per organisation per run;
- organisations INTERLEAVED round-robin (the one with the oldest due
  delivery first, ties by organisation id), so a backlog in one
  organisation takes one turn per round and cannot hold others back;
- at most 500 attempts and 75 s of attempts per run; what is left is not
  touched and is due again next run, oldest first.
Remaining limits: each run READS every pending/retrying/attempted
delivery of every organisation (cost grows with the backlog); attempts
are sequential, so a backlog larger than one run's budget is worked
through over several runs and actual retry times can lag the backoff
schedule; the sweep has only been exercised on emulators.

**Adapters.** In-app (Firestore inbox) and push (`PushAdapter`; production
= FCM, `fcmPushAdapter`) are active. Email and SMS are inactive stubs
(`CHANNEL_ADAPTERS`, `sendViaInactiveChannel`): no provider, credential,
secret or dependency, and no delivery is ever created for them. The push
data payload gains `notificationId` and `organizationId` (for open
recording); title, body, route, urgency, icon, link and channel are
unchanged. `sendPush` keeps its signature and return value.

**Open / click** — `recordNotificationInteraction` (recipient only;
`kinds: ["opened"] | ["opened","clicked"]`, `source: inbox | push`,
optional device `capturedAt`). Written server-side onto the event,
first-write-wins per kind (offline replays and retries are idempotent; the
server time and the device time are both kept). The server time `at` is
authoritative; `capturedAt` is the device's clock — it may be wrong and
may even precede the notification's creation. It is rejected only if
more than 24 hours in the future (no lower bound). The app records an inbox
tap as opened (+ clicked when it navigates to a page) and an Android push
tap as opened + clicked, through the Outbox. It never changes `isRead` /
`readAt`, and marking read never records an open. **An open or click never
satisfies a briefing requirement, creates playback evidence, counts as
video completion, creates an acknowledgement or changes R4 learning
satisfaction** (regression-tested). Not recorded: web push clicks handled
by the service worker, foreground pop-up taps, and notifications created
before P2a (no event; the call returns `recorded: false`). An offline
open the server later REFUSES (e.g. a device clock more than 24 h ahead)
stays in the person's Outbox as a failed "Notification opened" entry
until they remove it.

**Recipients (Q9).** `managersOf`, `siteMembersAt`/`foremenAt`
(`notification_triggers.ts`), `foremenAtSite` and `siteManagersOf`
(`pre_start_check_callable.ts`, also used for the crew STOP) now require
an active membership AND `users/{uid}.accountStatus == "active"`
(`withActiveAccounts`); `stopWorkRecipients` already did. A pending,
suspended, rejected or disabled account (the account-denial path disables
the Auth user and sets the status together) is never notified, even with a
stale active membership. Recipients named DIRECTLY by a record — a
corrective action's assignee (created, approved, sent back, daily due /
overdue reminder) and assigner (evidence submitted), and the Stop Work
recorder told that work may resume — pass through `eligibleRecipients`
in `notify()` (`notification_triggers.ts`) and Stop Work `notifyAll()`:
active membership in the organisation, membership role not `admin`,
profile not `platformRole: "admin"`, active account. The helpers above
also leave out an Admin profile. So the Admin receives no operational
notification, including from legacy records naming an Admin as assigner.
Nobody is added; eligible recipients get the same notifications.

**Rules.** Both collections deny every client read and write and are
excluded from the organisation catch-all; `notifications` access is
unchanged.

**Identifier validation.** `publishNotification` accepts organisation
ids, recipient uids and fixed notification ids only of the form
`[A-Za-z0-9_-]{1,128}` (auto-generated Firestore ids, Firebase Auth uids
and the reminders' `due-…`/`report-…` ids all match). It does not require
the organisation document to exist (existing callers and tests never
needed one), nor check that the source entity belongs to it — callers are
trusted server code. **Compatibility with production identifiers has not
been validated** (no staging, G1 unmet); a non-matching id would make that
notification fail (logged; in the daily-meeting and pre-start STOP paths
the error reaches the caller after the record is saved).

**Retention (D17 — unresolved).** No retention period, expiry or deletion
is implemented; events and deliveries accumulate. Phone handling is
unchanged (Q10 deferred).

### Site emergency contacts (Safety Plan Section 9)

`sites/{siteId}.emergency`, written only by `updateSiteEmergencyInfo`
(`site_emergency_callable.ts`, Site Manager):

```
emergency: {
  clinicName, clinicAddress: string?, clinicPhones: string[],
  ambulancePhone: string?, otherNumbers: [{ label, number }],
  assemblyPoint, firstAidKitLocation: string?, firstAiders: string[],
  notes: string?, updatedAt, updatedBy, updatedByName
}
```

Shown with tap-to-call numbers on Worker and Foreman dashboards, in the daily
safety meeting and on the incident report form; edited from Projects → Sites.

### Incident reporting deadlines (Safety Plan Section 8)

On `incidents/{id}`, set by `setIncidentReportingLevel` /
`recordIncidentReportingStep` (`incident_reporting.ts`, Site Manager):

```
reportingLevel: string?        // immediate | lostTime | medical | minorDamage | firstAid
reportingSteps: [{ id, label, dueAt, doneAt?, doneByUid?, doneByName?, note? }]
reportingLevelSetBy, reportingLevelSetAt
```

Steps per level (deadline counted from `occurredAt`): every level — tell the
COR (immediately); immediate — phone the Safety Office and seal off the site
(immediately), ENG Form 3394 (5 days); lostTime — 24-hour notification, Form
3394 (5 days); medical — 24-hour notification, email record (24 h);
minorDamage — email record (24 h). `closeIncident` refuses until the level is
set and every step is done. Changing the level keeps steps already done.

## 7B. Site inspections (daily inspection, weekly HSE walk-down)

Safety Plan Section 7: daily inspections (Safety Manager, SSHO, Foremen) and
a deficiency log with follow-up. Callables in `functions/src/inspection_callable.ts`;
standard checklists in `functions/src/inspection_templates.ts`.

### `organizations/{orgId}/inspection_templates/{templateId}`  *(callable-only)*

```
organizationId, name, kind            // daily | weekly | environmental | welfare | other
description: string?
defaultKey: string?                   // set on the standard ones (installDefaultInspectionTemplates)
sections: [{title, items: [{id, text, hazardCategory}]}]
status: string                        // active | inactive
createdAt, createdBy, updatedAt, updatedBy
```

### `organizations/{orgId}/inspections/{inspectionId}`  *(callable-only)*

```
organizationId, projectId, siteId, siteName
templateId, templateName, kind
items: [{id, section, text, hazardCategory, result, note, photoUrl, hazardId}]
                                      // a SNAPSHOT of the template; result ok | notOk | na
status: string                        // inProgress | submitted | signedOff
inspectorUid, inspectorName
okCount, notOkCount, naCount          // set on submit
startedAt, submittedAt
signedOffBy, signedOffByName, signedOffAt, signOffNote
```

Start: a Foreman at their own site, or a Site Manager. Only the
inspector answers and submits; submit needs every item answered and a note on
each "Not OK". **Each "Not OK" becomes a deficiency** — a `hazards` document
with `inspectionId`, `inspectionItemId`, `inspectionName` — tracked through
hazard → corrective action → evidence → approval (the plan's deficiency log:
date identified, description, person responsible, target date, date
resolved). Sign-off: a Site Manager other than the inspector. Reads:
Site Manager/Foreman of the organization only (excluded from the
operational catch-all read rule).

## 7C. Weekly employee and monthly supervisory safety meetings

### `organizations/{orgId}/safety_meetings/{meetingId}`  *(callable-only)*
The Safety Plan's weekly employee safety meeting (Thursday 08:00) and monthly
supervisory safety meeting (Thursday 08:30). Separate from
`daily_safety_meetings` (the Foreman's daily toolbox talk, with its learning
gate, crew GO/STOP and "today's meeting"). Recorded once, after the meeting,
by `recordSafetyMeeting` (`safety_meeting_callable.ts`); never updated or
deleted.

```
organizationId: string
kind: string                  // weeklyEmployee | monthlySupervisory
siteId: string?               // null only for a monthly meeting covering every site
siteName: string?
date: string                  // yyyy-MM-dd the meeting was held (not future, ≤31 days back)
topics: string[]              // subjects covered (1–40)
attendeeUids: string[]        // active members of the organization
attendeeNames: map<uid, name> // stored at recording time
otherAttendees: string[]      // people without an account, by name
attendeeCount: number         // attendeeUids + otherAttendees (≥1)
concerns: string[]
notes: string?
facilitatorUid: string        // the caller
facilitatorName: string?
createdAt: Timestamp
```

Who records: weekly — a Foreman at one of their own sites, or a Site
Manager/Admin at any site; monthly — Site Manager only. Reads:
Site Manager/Foreman of the organization only (excluded from the
operational catch-all read rule).

## 7D. Risk assessments (Activity Hazard Analyses)

### `organizations/{orgId}/risk_assessments/{id}`  *(callable-only)*

> **Restructure status (R1–R4 evidence audit, AUD-B1–B3, 2026-12).** This
> LEGACY module is not part of the R2–R4 model: R3 scheduling and R4
> learning never read it. Writes are Site-Manager-only (`requireManager`
> refuses the Admin); there is no specific `firestore.rules` match (read
> via the organisation catch-all; client writes denied). Its remaining
> consumers are: Daily Safety Meeting completion (`requireAcceptedAhasAtSite`,
> `activitiesNeedingAha` in `daily_safety_meeting_callable.ts` — an activity
> with no applicable accepted AHA "needs nothing"), `meeting_point_suggestions.ts`,
> the `onRiskAssessmentCreated` trigger and `riskAssessment` notification
> type/push route, the dashboard "what's due" (`whats_due.dart`,
> `whats_due_card.dart`), the Risk Assessment screens and `aha_pdf.dart`.
> Legacy meetings use the legacy `activities` collection, which nobody can
> add to since R2. A creation freeze with a controlled correction /
> withdrawal path is PROPOSED (methodology §S, D7) — nothing is frozen,
> archived or changed today.
The Safety Plan's AHA (Section 10, Appendix X; EM 385-1-1 Figure 1-2): one per
phase / feature of work (the plan lists "Removals" and "Roof construction").
Written by `risk_assessment_callable.ts`.

```
organizationId, siteId, siteName, projectId
activityIds: string[]          // the site's activities covered; [] = whole site
featureOfWork: string          // e.g. "Removals"
activity, contractNo, location: string?
estimatedStartDate: string?    // yyyy-MM-dd
steps: [{ id, step, hazards: string[], controls: string[] }]   // principal steps, in order
equipment: string[]
inspectionRequirements: string[]
trainingRequirements: string[]
status: string                 // draft | accepted | superseded
revision: number               // 1, 2, ...
previousId: string?            // the revision this one replaces
revisionDraftId: string?       // on an accepted AHA: the revision being prepared
supersededById: string?, supersededAt: Timestamp?
preparedByUid, preparedByName  // whoever last saved the draft
acceptedByUid, acceptedByName, acceptedAt
corName: string?, acceptanceNote: string?
createdAt, updatedAt
```

`saveRiskAssessment` (create/edit a draft) and `reviseRiskAssessment`/
`discardRiskAssessmentDraft`: Site Manager. `acceptRiskAssessment`: a
Site Manager other than the preparer, once every step has a hazard and a
control and the three lists are filled in; accepting a revision supersedes
the previous one. An accepted AHA is never edited. Reads: every member of the
organization (operational catch-all); the app shows Workers and Foremen only
the accepted AHAs for their own sites.

### Many sites, many kinds of work

The company runs several sites doing different work (e.g. roofing at Rosslyn
Ridge, other work at the Italian Embassy), so nothing work-specific is
organization-wide:

- **Checklists** (`inspection_templates`) carry `siteIds: string[]` — empty =
  used at every site. `startInspection` refuses a checklist not used at the
  chosen site, and the app only offers the ones that are. The standard daily
  inspection and weekly walk-down are general; roofing checks live in the
  separate "Roof work inspection" (`defaultKey: roof-work-inspection`), to be
  limited to the roofing sites.
- **Checklist library.** `inspection_templates.ts` holds the standard
  checklists: the general ones (`core`: daily inspection, weekly walk-down —
  "Install standard checklists") and a library added one at a time
  (`installDefaultInspectionTemplates` with `keys`; listed by
  `listStandardInspectionTemplates`): Roof work, Scaffolds & ladders,
  Electrical & temporary power, Excavations & trenches, Machinery & cranes,
  Fire prevention & hot work, Demolition & removals, Site welfare &
  sanitation. A company's own checklists are entered with "Paste a list"
  (one item per line, headings start sections, categories guessed) or by
  duplicating an existing checklist.
- **AHAs** (`risk_assessments`) carry `activityIds: string[]` — the site's
  activities they cover; empty = the whole site. The daily meeting offers the
  AHAs for the activities worked that day, and EVERY one of the meeting's
  activities with an applicable accepted AHA must have one covered before it
  can be completed (`activitiesNeedingAha`). A new AHA starts from a blank
  form, a copy of any AHA (accepted or draft, any site), or a starting draft
  from the app's AHA library (general drafts for scaffolding, electrical
  work, excavation, lifting & machinery, hot work and demolition, plus the
  Rosslyn roofing drafts). A company's own AHA is entered with "Paste an
  AHA" (numbered steps, then "Hazards:"/"Controls:", then the three lists).
- **New and finished projects.** A new project only needs its sites and
  activities set up (Projects); general checklists (`siteIds: []`) and the
  weekly/monthly meetings apply straight away, and its AHAs are prepared per
  activity (blank or copied). Switching a project off (`updateProject`
  status `inactive`) switches off its sites; switching it back on does not
  reopen them. Every "choose a site" list for NEW work (reports,
  inspections, meetings, AHAs, checklist "Used at", placing new people)
  offers only active sites; history and filters still show closed ones.

## 8. Safety Alerts & Notifications

### `organizations/{orgId}/safety_alerts/{alertId}`
Management-issued alerts (PROJECT_CONTEXT.md §19).

```
organizationId: string
title: string
message: string
severity: string               // info | warning | emergency
affectedSiteIds: string[]
issuedByUid: string
active: boolean
createdAt, createdBy, updatedAt, updatedBy
```

### `organizations/{orgId}/notifications/{notificationId}`
Per-user inbox notifications written only by `createNotification` (server);
read by the recipient only. Fields as implemented (unchanged by P2a; the
pipeline's events and deliveries are separate collections — §7A "P2a
notification pipeline"):

```
organizationId: string
recipientUid: string
type: string                 // NotificationType
title: string
message: string
relatedEntityType: string?   // decides the page a tap opens
relatedEntityId: string?
isRead: boolean              // only via markNotificationRead/-AllRead
createdAt: Timestamp
readAt: Timestamp?
```

---

## 9. Auditability summary

Records that become immutable once completed/closed (client-side):

| Collection | Immutability trigger |
|---|---|
| `daily_safety_meetings` | `status == "completed"` |
| `corrective_actions` | `status == "completed"` |
| `hazards` | `status == "closed"` |
| `pre_start_checks` | on creation — never editable |

All other collections remain editable by their designated writer roles (§10) since they represent living configuration (safety learning library, meeting point library) or in-progress data (open hazards, draft meetings).

---

## 10. Per-collection write permissions (informs firestore.rules)

All writes to operational collections go through Cloud Functions callables
under the Admin SDK; `firestore.rules` denies client writes to these
collections outright (`allow write: if false`) and enforces read scope by
organization membership. The table below documents the authorization each
callable enforces server-side — the actual security boundary — using the
4-role model (`admin` / `siteManager` / `foreman` / `worker`).

| Collection | Read | Write (enforced in Cloud Functions callables) |
|---|---|---|
| `users` | self; `admin` for anyone | self: `name`/`phone` only, via direct Firestore write. `accountStatus`/`platformRole`/`createdAt`: **no client writes at all** — only via `account_approval.ts`/`approval_callable.ts` callables. No client create beyond self-registration, no delete. |
| `users/{uid}/memberships` | self; `admin` for anyone | **no client writes at all** — only via the approval/membership callables (`approvePendingAccount`, `addOrganizationMembership`, `createOrganization`, `suspendMembership`/`reinstateMembership`), gated by the approval hierarchy (Admin approves Site Managers; Site Manager approves Foremen in an org they belong to; Foreman approves Workers on their site). |
| `organizations` | members; `admin` for any | create: `siteManager` (creating their own organization) or `admin`. update: `siteManager` for the organization(s) they manage; `admin` for any — Admin retains platform-level intervention rights (reassign, suspend, manage) over every organization |
| `projects`, `sites` | org members; `admin` for any | `siteManager` for the organization(s) they manage; `admin` for any (system administration) |
| `activities` | org members (never `admin`) | `siteManager` for the organization(s) they manage — never `admin` (R1) |
| `workers` *(not yet implemented)* | org members | create/approve: `foreman` for their own assigned site(s); `siteManager`/`admin` for any worker in an organization they manage/any organization respectively |
| `safety_learning` (library) | org members (never `admin`) | `siteManager` of the organization for `video` items only (create/edit/activate/deactivate), checked against the stored type — via callables. R1: no role edits non-video items; never `admin` |
| `safety_requirements` | org members (never `admin`) | `siteManager` for the organization(s) they manage — via callables; never `admin` (R1) |
| `safety_learning/*/knowledge_check_questions` | **no client, admin included** (`allow read, write: if false`) | a `siteManager` of the organization for a `video` item's questions (never `admin`, R1) — and ONLY via callables — `addKnowledgeCheckQuestion`/`updateKnowledgeCheckQuestion`/`removeKnowledgeCheckQuestion` to write, `listKnowledgeCheckQuestions` (full, including `correctOptionId`) or `getKnowledgeCheckQuestions` (worker-safe, `correctOptionId` stripped) to read, `getVideoQuizSummary` (question counts only: every video for an author; ACTIVE videos only for any other active member, for the learner library's quiz badge) and `practiceKnowledgeCheck` (grades a non-required quiz; returns score only, writes nothing) — never a direct Firestore read/write by any client, ever |
| `worker_learning_records` | the owning worker (`workerUid == uid`), `siteManager`, Safety Officer — deliberately NOT `foreman` (compliance-viewing across the whole organization is a `siteManager` responsibility); never `admin` (R1) | the worker themself, and only their own record, via `startLearning`/`completeLearning`/`getMyRequiredLearning` (no `workerUid` argument exists on any of them) |
| `safety_meeting_points` (library) | org members (never `admin`) | `siteManager` of the organization — never `admin` (R1) |
| `pre_start_checks` | the owning worker, a `foreman` whose `siteIds` include the check's site, `siteManager`, Safety Officer — never `admin` (R1) | the worker themself, and only their own check for today, via `submitPreStartCheck` (no `workerUid` argument); **no client writes, no updates, no delete** |
| `daily_safety_meetings` | org members | `foreman` create/update while `draft`, for their own assigned site(s) only; **no client writes once `completed`** |
| `daily_safety_meetings/*/attendance/*` | org members | `foreman`, only while parent meeting is `draft`, only for workers on their own site |
| `hazards` | org members | any active org member with the hazard's own `siteId` in their `siteIds` can **create**; acknowledge/link a corrective action/close: `foreman` for their own site, or `siteManager` for the organization(s) they manage (never `admin`, R1); **no client writes once `closed`**; original report content (`category`/`description`/`location`/`photoUrl`) is never client-editable after creation, even before closure |
| `corrective_actions` | org members | create: the originating meeting's own `foreman` only, while that meeting is `inProgress` (hazard-originated actions: reuse the same reviewer set that can act on the hazard); status update: `foreman` (their own site) or `siteManager` (their organization(s)) — never `admin` (R1), and never anyone who did or submitted the work; **no client writes once `completed`**; no delete |
| `safety_alerts` | org members | create / acknowledge / resolve: `foreman` for their own assigned site(s) only (they are on the ground with the crew); `siteManager` for any site in the organization(s) they manage; never `admin` (R1) |
| `notifications` | recipient only (an `admin` recipient included) | Cloud Functions only (no client writes) |
| `stop_work_events` | Safety Officer, `siteManager` (all sites); `foreman`/`worker` (own sites); never `admin` | record: `foreman` (own sites) or Safety Officer; resume: Safety Officer only; link blocking action: `foreman` (own sites), `siteManager`, Safety Officer; unlink: Safety Officer with reason — via `stop_work_callable.ts` only, see §1A |

"`foreman`+" means `foreman`, `siteManager`. "`siteManager`+" means `siteManager`. R1: the system-only `admin` holds neither — it acts only on `users`, memberships, `organizations`, `projects`, `sites` and site assignment.

This table is the basis for the enforced authorization in `functions/src/*_callable.ts` and `firestore.rules` — see those files for the implementation.
