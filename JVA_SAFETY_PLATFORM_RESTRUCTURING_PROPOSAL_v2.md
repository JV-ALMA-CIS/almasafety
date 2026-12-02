# JVA Safety — Platform Restructuring Proposal (v2)

**Phase 0: audit, requirements analysis and target architecture**
Status: **WORKING DRAFT v2 (corrected) — proposal not approved; nothing
implemented.** Prepared: 2026-11-24 · Source audit: `master` @ `cd5d6d8`;
59 uncommitted entries (the Phase 1/2 Safety Officer work) were present at
the time of that audit. Canonical document remains
`JVA_SAFETY_PLATFORM_RESTRUCTURING_PROPOSAL.md` (v1) until this v2 is
reviewed and promoted.

> **2026-12 update.** R1–R4 have since been implemented (see
> `FIRESTORE_DATA_MODEL.md` §1A–§1D). **Section S** records the
> operational methodology, roadmap, release gates and decision register
> for R5 onward, revised against the R1–R4 evidence audit. Where this v2
> text conflicts with the implemented platform or §S, §S and the data
> model take precedence. §S approves no open decision.

> Reading guide. Sections A–C describe what exists today, with file
> references. Sections D–L are the proposed design. M–N cover migration and
> roadmap. Section O is the single consolidated decision register; Section
> P walks through acceptance scenarios; Section Q summarises the proposal
> for decision-makers; Section R records the v2 changes. Decision
> references (D-n) point to Section O. Items remain open until JV
> management decides them.

---

## A. Executive assessment

### A.1 What the platform does today

JVA Safety is a working multi-tenant Flutter + Firebase app (web + Android
APK) organised around **one organisation → projects → sites → activities**,
with four membership roles plus a platform Admin and the new Safety Officer.
Its strongest, most reusable parts are:

- A hardened authorisation boundary: **every client write is denied** in
  `firestore.rules`; all writes go through ~90 Cloud Functions callables
  that re-derive the caller's identity and scope server-side.
- A complete **Daily Safety Meeting** workflow (attendance, concerns,
  meeting points, evidence photos, crew GO/STOP outcome, AHA coverage,
  learning gate, audit trail, PDF).
- A **Daily Pre-Start Check** per worker (5 standard + activity questions,
  GO / GO-corrected / STOP, STOP raises a meeting concern and notifies).
- **Activity Hazard Analyses** (`risk_assessments`) with revisions,
  independent acceptance and supersession.
- **Hazards / near misses → corrective actions → evidence → independent
  review**, incidents with reporting deadlines, inspections with checklists
  and a deficiency log, safety alerts.
- A **safety learning library** (video/course/document) with per-activity
  and per-site Safety Requirements, a "needed today" daily learning plan,
  completion records and optional knowledge checks.
- In-app + push notifications driven by Firestore triggers; an offline
  outbox for poor signal; printable PDFs for most records.
- Good test infrastructure: 28 callable suites (754 tests), 265 Firestore
  rules tests, 18 Storage rules tests, 1,452 Flutter tests, all green.

### A.2 What the new platform must do

Become **site-centred and activity-driven**: an approved, versioned site
Safety Plan is analysed (with AI assistance) into traceable activities →
hazards → controls → requirements; the Site Manager schedules work week by
week; the schedule determines who must learn what, wear what and confirm
what; readiness is evidenced at three independent levels (worker
declaration, Foreman confirmation, Safety Officer verification); Stop Work,
hazard reporting and corrective action run as first-class,
history-preserving workflows; and everything reports by site, activity,
crew and **safety pillar** with honest denominators.

### A.3 The major differences

| Today | Required |
|---|---|
| No Safety Plan concept; AHAs are typed or pasted by hand (`aha_text.dart` regex parser). | Uploaded, versioned Safety Plan as the root of truth, with traceable AI-assisted extraction and human approval. |
| **No AI anywhere** (only an unused `AiGeneratedBadge` widget). | Document analysis, hazard extraction, lesson and video-script generation — all reviewable and traceable. |
| Activities are undated catalogue rows (`activities`, status `active/completed`). | A **Schedule of Works**: scheduled activity occurrences with dates, crews, history. |
| Learning is organisation-wide and **unversioned** (`worker_learning_records/{uid}_{learningId}`). | Versioned lessons; completion tied to a version; changed controls trigger targeted re-induction. |
| Quiz required by default (`quizRequired` missing ⇒ true). | Video-first; explicit acknowledgement; quizzes only where formally required. |
| PPE is one yes/no pre-start question. | Itemised PPE self-check from approved requirements, Foreman crew roster, Safety Officer physical verification, discrepancy tracking. |
| Foreman "crew outcome" on the meeting is the only readiness sign-off. | Three separate, immutable assurance levels; a confirmation never overwrites another. |
| No Stop Work record (pre-start STOP is a personal "I can't start"). | Explicit Stop Work events with stop → control → investigate → correct → verify → authorise resume → close. |
| Safety Officer is read-only (Phase 2). | Safety Officer needs **narrow, explicit write powers** (verification, findings, Stop Work, resume authorisation). |
| One 06:00 Nairobi reminder job for all organisations; no email. | Site-timezone, configurable, de-duplicated in-app + push + **email** with delivery tracking. |
| Analytics load entire collections on the device. | Server-side aggregates with defined denominators; pillar reporting. |
| Site Manager has organisation-wide management access, with a `managedBy` fallback. | **Retain** cross-project management scope across all JV sites (D-1), without the `managedBy` fallback, distinct from Safety Officer safety oversight. |

### A.4 Most important architectural implications

1. **A new spine: Safety Plan Version → AHA revision → Requirement
   revision → Lesson version.** Every downstream record (schedule,
   induction, acknowledgement, PPE check, verification) stores the exact
   revisions it was based on. This is what makes "the plan changed after
   learning was completed" and "the worker returned after four weeks"
   answerable — and it is the single biggest change.
2. **Readiness becomes a computed, server-owned state**, not a flag a
   person sets. It is derived from the applicable operational prerequisites:
   versioned learning completion and acknowledgement, the daily worker
   check, and Foreman confirmation. Meeting attendance is a prerequisite
   only where approved as a pre-work gate (D-11); the effect of missing or
   damaged PPE is decided under D-6. Safety Officer verification is a
   separate assurance record, not a universal daily prerequisite (§H.6).
3. **Append-only evidence**: confirmations, verifications, Stop Work
   history and acknowledgements are never edited; later facts are new
   records that reference earlier ones.
4. **Security must move to custom claims** before evidence scales:
   Storage cannot currently isolate tenants, and the Safety Officer's new
   writes and the Foreman/Worker site scopes need a cheaper, uniform check.
5. **AI is an assistant inside a review pipeline, never a publisher.**
   Nothing AI-produced becomes mandatory until a named human approves it,
   and every item carries a source citation or an explicit
   "AI-proposed — not in source" flag.
6. **Incremental migration, not a rewrite.** ~70% of the backend
   (authorisation, meetings, AHAs, hazards, CAs, incidents, inspections,
   notifications, outbox) is reusable with extensions.

---

## B. Current-state architecture

### B.1 Flutter application

- **Structure:** `lib/features/<feature>/{data,domain,presentation}` (28
  feature folders; `projects/`, `sites/`, `administration/` are **empty**).
  `lib/core/` holds services (session, Firestore, Storage, push), widgets,
  theme, offline outbox, PDF reports.
- **State:** `SessionController` (ChangeNotifier via `provider`) owns auth
  status, profile, memberships and the active organisation; feature
  screens use repositories (`FirestoreRepository<T>`) and callable
  services directly — no global state store.
- **Routing:** `go_router` (`lib/routing/app_router.dart`) with a pure
  `authRedirect` (status + role flags + the Safety Officer allowlist);
  `AppShell` builds role-specific menus and phone bottom tabs.
- **Offline:** `lib/core/offline/outbox.dart` queues callables and photo
  uploads when the signal is poor.
- **Reporting:** client-side PDF builders per record type
  (`daily_meeting_pdf.dart`, `incident_pdf.dart`, `aha_pdf.dart`, …).

### B.2 Firebase architecture

| Component | Current use |
|---|---|
| Auth | Email/password self-registration → `pending` → in-app approval. |
| Firestore | `users/{uid}` (+ `memberships/{orgId}`, `push_tokens`), `organizations/{orgId}/…` (≈22 subcollections), top-level `audit_logs`. |
| Rules | Deny-all writes; reads by membership role via per-request `get()` of the caller's membership document (`firestore.rules`). |
| Functions | ~90 `onCall` callables (TypeScript, v2), 7 Firestore triggers (`notification_triggers.ts`), 2 schedules (`sendDailyReminders` 06:00 Africa/Nairobi; `finishPendingLearningDeletions`). |
| Storage | `organizations/{orgId}/{folder}/…` evidence; learning files published server-side; **any signed-in user may read/write/delete outside the learning folder** (`storage.rules:76-92`). |
| Messaging | FCM web + Android; tokens under `users/{uid}/push_tokens`. |
| Email | **None.** |
| AI | **None.** |
| Hosting | Flutter web build. |

### B.3 Current data model (operational collections)

All under `organizations/{orgId}/` unless stated.

| Collection | Purpose | Notes relevant to restructuring |
|---|---|---|
| `projects`, `sites` | Org → project → site. | Sites have `foremanUids`, `emergency`; no timezone/workday config. |
| `activities` (+ `assignments/{uid}`) | Activity *types* per site; worker assignment. | No dates; `requiredSafetyLearningIds` duplicates requirements. |
| `safety_learning` (+ `knowledge_check_questions`) | Learning items. | Org-wide; `contentReference` URL; `minimumWatchSeconds`; **no versions**. |
| `safety_requirements` | Which lessons are required where. | Scope org/site/activity; `gatesAttendance`, `requiredBeforeWork`, `quizRequired` per lesson; `risk` low/med/high; **no source link to AHA**. |
| `worker_learning_records` | `{uid}_{learningId}` progress. | One record per lesson, **not per version**. |
| `daily_learning_plans` | Server-computed "needed today". | Callable-only. |
| `safety_meeting_points` | Library of talking points. | Free-text `applicableRisks` matching. |
| `daily_safety_meetings` (+ `attendance`, `concerns`, `point_notes`, `foreman_points`, `evidence`) | Foreman-run daily meeting. | One Foreman per meeting; `activityIds`, `ahaIds`, `crewOutcome`; immutable once completed. |
| `pre_start_checks` | `{uid}_{date}` worker check. | PPE is one question. |
| `risk_assessments` | AHAs. | `steps[{step, hazards[], controls[]}]`, `equipment[]`, `trainingRequirements[]`; strings only; draft→accepted→superseded. |
| `hazards` | Field hazard / near-miss reports + inspection deficiencies. | Single `correctiveActionId`; **readable by every org member**. |
| `corrective_actions` | From meeting/hazard/incident. | open→inProgress→submittedForReview→completed; evidence kinds; **readable by every member**. |
| `incidents` | Injury/damage/environmental/dangerous occurrence. | Reporting deadlines; root cause to close. |
| `inspections`, `inspection_templates` | Checklists, sign-off. | Template library incl. Rosslyn-derived roofing checks. |
| `safety_meetings` | Weekly / monthly meetings. | Separate from daily. |
| `safety_alerts` | Manager-raised alerts. | |
| `notifications` | Per-recipient inbox. | In-app + push. |
| `man_hours`, `man_hours_reports` | Monthly hours per site. | |
| `audit_logs` (top level) | Approvals, memberships, meetings. | **Unreadable by anyone**; not written for most safety transitions. |

### B.4 Roles and permissions (as implemented after Phase 2)

| Role | Stored as | Scope |
|---|---|---|
| Admin | `users/{uid}.platformRole` | Platform-wide; holds no memberships. |
| Site Manager | membership `role: siteManager` | **Whole organisation** for management functions; authority also accepted via the organisation's `managedBy` list (a fallback that ignores membership status — §L.6 #5). |
| Safety Officer | membership `role: safetyOfficer`, `siteIds: []` | Whole organisation, **read-only**. |
| Foreman | membership `role: foreman`, `siteIds` | Own sites (with known exceptions, §L.6). |
| Worker | membership `role: worker`, `siteIds`, `supervisorUid` | Own sites, own records. |

### B.5 Main workflows today

1. Register → approval (Admin→SM, SM→Foreman, Foreman→Worker; approval
   writes an audit entry) → site assignment (`assignWorkerToSite`) →
   activity assignment (`assignWorkerToActivity`). The site and activity
   assignment writes are **not** audited today; the separately audited
   onboarding sequence is a target-state rule (§F1).
2. SM/Admin authors learning + Safety Requirements; daily learning plan
   picks "needed today" lessons; worker completes (quiz if configured).
3. Worker pre-start check → Foreman starts daily meeting (blocked until
   Foreman's own learning and AHA coverage are satisfied) → attendance →
   concerns → crew outcome → complete.
4. Hazard report → acknowledge → corrective action → assignee submits
   evidence → reviewer approves → hazard closes.
5. Incident → investigation (severity, reporting steps) → CAs → root cause
   → close.
6. Inspections → deficiencies become hazards → sign-off by another manager.

### B.6 Integrations

FCM push, Firebase Storage, PDF/print (`printing`), web service worker.
No email, AI, document OCR, calendar or external HR integration.

---

## C. Feature disposition matrix

Legend: **R** Retain · **RR** Retain but redesign · **M** Merge ·
**X** Replace · **D** Deprecate · **?** Investigate further.

| # | Feature (key files) | Disp. | Reason |
|---|---|---|---|
| 1 | Auth, registration, pending approval (`auth_service`, `approval_callable.ts`) | R | Sound and tested; extend roles only. |
| 2 | Membership model & role enum (`app_role.dart`, `account_approval.ts`) | RR | Keep the Site Manager's cross-project scope (D-1) and remove the `managedBy` fallback; add Safety Officer write capabilities and the narrowly scoped `approveSafetyLearningContent` capability (§G.1). Move authorisation facts to custom claims (§L). |
| 3 | Organisations / projects / sites | RR | Add site timezone, workday, reminder config, safety-plan link, status lifecycle. |
| 4 | Activities (`activities`) | RR | Becomes the **site activity catalogue** sourced from the approved plan; scheduling moves to a new Scheduled Activity entity. Drop `requiredSafetyLearningIds` (requirements own this). |
| 5 | Activity assignments (`activities/{id}/assignments`) | X | Replaced by assignments on scheduled activities (dated, crew-aware, audited). Migrate existing rows. |
| 6 | Site emergency contacts | R | Unchanged; also feed Stop Work and induction content. |
| 7 | Safety learning library (`safety_learning`) | RR | Add versions, source references, approval workflow, video-first presentation, site-relevance confirmation. |
| 8 | Safety Videos screen | RR | Becomes the worker's video-first lesson player with explicit acknowledgement; keep upload/publish pipeline (`learning_upload_callable.ts`). |
| 9 | Knowledge checks & quiz gate | RR | Keep the engine; default **off**; used only for requirements explicitly marked "assessment required". |
| 10 | `minimumWatchSeconds` engagement gate | RR | Keep as optional playback evidence; never the definition of completion. |
| 11 | Safety Requirements (`safety_requirements`) | X | Replaced by **derived, versioned requirements** generated from approved AHA controls (kind: learning / PPE / procedure / certification / inspection), with pillar and source. Manual requirements still allowed, flagged as such. |
| 12 | Daily learning plan ("needed today") | RR | Keep the "one per slot, stable for the day" UX; input becomes the schedule + induction status instead of meeting activities. |
| 13 | Worker learning records | RR | Key by lesson **version**; keep old records untouched. |
| 14 | Safety Meeting Points library | M | Merge into lesson/AHA content: talking points are generated from the day's hazards and controls; keep the library for general topics. |
| 15 | Meeting point suggestions | RR | Re-base on scheduled activities + AHA hazards instead of free-text `applicableRisks` matching. |
| 16 | Daily Safety Meetings (+ subcollections) | RR | Strong foundation. Re-link to date/shift + scheduled activities + crew; move "crew outcome" into a separate **Foreman Confirmation** record; keep attendance, concerns, evidence, immutability, PDF. |
| 17 | Foreman learning gate on meetings | ? | Keep the principle; confirm the product owner still wants a meeting blocked by the Foreman's own learning. |
| 18 | Weekly / monthly safety meetings | R | Independent of the daily flow. |
| 19 | Daily Pre-Start Check | RR / M | Merge with the new **PPE self-check** into one daily worker check (fitness + standard questions + itemised PPE). Two separate daily forms would hurt adoption. |
| 20 | Risk assessments / AHAs | RR | Keep revisions and acceptance; add structured hazards, risk ratings (only where the source gives them), typed controls, PPE items, stable ids and source citations; link to Safety Plan Version. |
| 21 | AHA paste parser & standard drafts (`aha_text.dart`, `standard_ahas.dart`) | M | Becomes a fallback input path into the same review pipeline as AI extraction. |
| 22 | Hazards / near misses (`hazards`) | RR | Becomes **Hazard Report**: add immediate-danger flag, crew/activity, multiple CAs, de-duplication link, reopen, reporter-only visibility for workers. |
| 23 | Corrective actions | RR | Generalise source (Stop Work, verification finding, PPE finding), evidence policy per action, explicit independent verifier rule (D-7), multiple CAs per hazard. |
| 24 | Incidents & reporting deadlines | R | Add optional link to Stop Work event; keep separate. |
| 25 | Inspections, templates, deficiency log | R | Remain the checklist walk-down; findings feed Hazard Reports/Verification Findings. |
| 26 | Safety alerts | ? | Overlaps with notifications and Stop Work broadcasts; keep for org/site-wide warnings unless product owner prefers to fold into Stop Work notices. |
| 27 | In-app notifications & push | RR | Keep inbox + FCM; add notification jobs, email channel, site timezone scheduling, preferences, delivery tracking. |
| 28 | `sendDailyReminders` | X | Replaced by per-site scheduled reminder jobs. |
| 29 | Man-hours | R | Useful as an exposure denominator for incident rates. |
| 30 | Analytics & Reports (`analytics_repository.dart`, `reports_repository.dart`) | X | Client-side full-collection scans do not scale and lack denominators; replace with server-side aggregates (§K). Keep PDF builders. |
| 31 | Offline outbox | R | Essential on site; extend to PPE checks, acknowledgements, hazard reports, Stop Work. |
| 32 | Audit logs | RR | Write for every safety transition (including assignment changes); make readable to authorised roles (D-22). |
| 33 | Safety Officer Phase 1/2 | RR | Keep role/governance/read model; add explicit verification writes (§G.1). |
| 34 | "Report a Safety Issue" chooser | RR | Add Stop Work as a first-class choice; keep one entry point. |
| 35 | What's Due card, dashboards | RR | Re-base on readiness state per role. |
| 36 | `projects/`, `sites/`, `administration/` empty folders | D | Remove during clean-up. |
| 37 | `organizations/{org}/workers` (documented, not implemented) | D | Superseded by membership + crew model; remove from docs. |

---

## D. Proposed target architecture

### D.1 Shape

Keep the proven pattern: **Flutter client → Cloud Functions callables
(all domain-state writes) → Firestore/Storage**, rules for reads only. File
bytes may be uploaded by clients only to a tightly scoped staging path;
the server validates, moves and links them (§L.2). Add four server-side
subsystems, each a separate functions module:

```
┌───────────────── Flutter (web + Android) ─────────────────┐
│ Field UX (worker/foreman)  │ Office UX (SM/SO/approver)  │
└──────────────┬─────────────┴──────────────┬──────────────┘
               │ callables (writes)          │ reads (rules + claims)
┌──────────────▼─────────────────────────────▼──────────────┐
│ Cloud Functions                                           │
│  1. Plan ingestion & analysis pipeline (Storage trigger,  │
│     task queue, OCR/AI, citation verifier)                │
│  2. Requirements & readiness engine (deterministic,       │
│     recomputes on plan/schedule/assignment/learning events)│
│  3. Notification scheduler (jobs, site timezone, email,   │
│     push, in-app, retries, dedupe)                        │
│  4. Reporting aggregator (daily/weekly site rollups)      │
│  + existing callables (meetings, hazards, CAs, …)         │
└──────────────┬────────────────────────────────────────────┘
               │
   Firestore (org-scoped)   Storage (org-scoped, claims rules)
   Vertex AI / Document AI (supported region, no training on data)
```

### D.2 Why this architecture

- **Determinism where safety matters.** Which lessons a worker needs,
  whether a crew is ready and whether a pillar requirement was missed are
  computed by plain code from approved records — never by an AI call at
  runtime. AI is used only to draft content that humans approve.
- **One authorisation path per action** (the existing principle) is kept;
  readiness and requirement records are server-written only.
- **Event-driven recomputation** (Firestore triggers + Cloud Tasks) keeps
  readiness current when a plan is revised, a worker is reassigned or a
  lesson is approved, without nightly batch drift.
- **Firestore remains adequate**: data is naturally partitioned by
  organisation and site; volumes (tens of sites, low thousands of workers)
  are well within limits if reporting is pre-aggregated.
- **Rejected alternatives:** a relational backend (Cloud SQL) would ease
  reporting but would discard the tested rules/callable model and the
  offline client; a full rewrite carries unacceptable risk before field
  roll-out. Both are listed in §O.2 as deferrable.

---

## E. Proposed domain model

### E.1 Principles

1. **Tenant root** stays `organizations/{orgId}` — every entity below it.
2. **Site is the operational context**; every operational record carries
   `siteId` (and `projectId`) and is validated against the site.
3. **Revisions are immutable.** Approved Plan Versions, AHA revisions,
   Requirement revisions and Lesson versions are never edited; changes are
   new revisions linked by `previousId`.
4. **Evidence is append-only.** Declarations, confirmations,
   verifications, acknowledgements and Stop Work history are new documents.
5. **Embed what is owned, reference what is shared.** Hazards and controls
   live *inside* an AHA revision (they are owned by it and versioned with
   it) with stable `hazardKey`/`controlKey` ids so later revisions can be
   compared; requirements, lessons and schedule entries are separate
   because they have independent lifecycles.
6. **Derived records are server-owned** and reproducible from their inputs.

### E.2 Entities

| Entity | Storage (proposed) | Key fields | Owner / lifecycle |
|---|---|---|---|
| Organisation | `organizations/{orgId}` (existing) | name, timezone default | Admin. |
| Project | `…/projects/{id}` (existing) | name, status | SM. |
| Site | `…/sites/{id}` (existing, extended) | `timezone`, `workdays`, `shiftStart`, `reminderPolicy`, `activePlanVersionId`, `emergency` | SM; active/closed. |
| Safety Plan | `…/safety_plans/{planId}` | siteId, title, `currentVersionId` | One per site by default; several for phased sites only if approved (D-17). |
| Safety Plan Version | `…/safety_plans/{planId}/versions/{v}` | storagePath, sha256, pageCount, uploadedBy, sourceType (text/scanned), status (§H.1), approvals[] | Immutable file; status evolves. |
| Plan Analysis | `…/versions/{v}/analysis/{runId}` | model, promptVersion, startedAt, items count, verifier stats | One per AI run; several runs allowed. |
| Extracted Item | `…/analysis/{runId}/items/{itemId}` | kind (activity / hazard / control / ppe / procedure / training / rating), text, `applicability` (applicable / notApplicable / unclear, as stated in source), `sourceRef {page, section, quote, bbox?}`, `origin` (extracted / ai_proposed / manual), `citationVerified` bool, confidence, reviewStatus, reviewer, correction | Review queue rows; never deleted. |
| Activity (catalogue) | `…/activities/{id}` (existing, extended) | siteId, name, trade, `planVersionId`, `sourceItemIds[]`, status | Created from approved items or manually ("off-plan", flagged). |
| Risk Assessment (AHA revision) | `…/risk_assessments/{id}` (existing, extended) | activityIds, `planVersionId`, `hazards[{hazardKey, scenario, initialRisk?, residualRisk?, ratingSource, sourceRef, controls[{controlKey, type, text, ppeItemKey?, sourceRef, origin}]}]`, `ppe[{ppeItemKey, label, condition}]`, revision, status | draft → accepted → superseded (existing). |
| PPE Catalogue | `…/ppe_items/{key}` | label, icon, category | Org-level list referenced by AHAs (avoids "hard hat" vs "helmet" duplicates). Not itself a requirement. |
| Safety Requirement | `…/requirements/{reqId}` + `revisions/{r}` | siteId, scope (site-wide / activity), kind (learning / ppe / procedure / certification / inspection / induction), `pillarId?`, `source {ahaId, revision, controlKeys[]}` or `manual`, `appliesToTrades?`, status | Generated on AHA acceptance; reviewed; revised on change. Replaces `safety_requirements`. |
| Learning Module | `…/safety_learning/{id}` (existing) | title, scope (org-reusable / site-specific), `currentVersionId` | |
| Learning Version | `…/safety_learning/{id}/versions/{v}` | video (storagePath / duration / captions), description (≤ ~400 chars), keyControls[], ppe[], hazardsCovered[], `sourceRefs[]`, `aiDraftRef?`, `assessmentRequired`, status (§H.5), approvals[], `siteConfirmations{siteId: {by, at}}` | Immutable once published. |
| Pillar | `…/safety_pillars/{id}` | name, definition, order, active | Supplied by JV management (D-10). |
| Crew / Work Group | `…/crews/{crewId}` | siteId, name, trade, foremanUid, status | SM/Foreman; mandatory or optional per D-17. |
| Scheduled Activity | `…/scheduled_activities/{id}` | siteId, activityId, `weekStart`, startDate, endDate, crewIds[], foremanUids[], `ahaRevisionId`, `requirementRevisions{reqId: r}`, status (§H.3) + `changes/{c}` history | SM schedules; history append-only. |
| Assignment | `…/scheduled_activities/{id}/assignments/{uid}` | uid, role (worker/foreman), crewId, from, to, status, assignedBy | SM/Foreman. Replaces `activities/{id}/assignments`. Every change audited. |
| Induction Status | `…/inductions/{uid}_{siteId}_{scopeKey}` | uid, siteId, scope (site / activity:{activityId}), `requiredSet[{reqId, revision, learningVersionId}]`, `satisfiedSet[]`, state (§H.6), `computedAt`, `reason` | **Server-computed**, one per worker per scope; transitions logged in `history/{h}`. |
| Learning Completion | `…/worker_learning_records/{uid}_{learningId}_v{n}` | uid, learningId, versionId, playback evidence, completedAt, assessmentResult? | Worker via callable; immutable after completion. |
| Acknowledgement | `…/acknowledgements/{id}` | uid, siteId, scope, `learningVersionIds[]`, `planVersionId`, `ahaRevisionId`, `statementVersion`, `answers{received, understoodHazards, understoodControls, hadChanceToAsk}`, `questionsRaised?`, meetingId?, ackAt, device, `method` (self / assisted), `enteredByUid` | Immutable. |
| Daily Worker Check | `…/pre_start_checks/{uid}_{date}` (existing, extended) | standard answers + `ppe[{ppeItemKey, status, note, photo?}]`, `checklistVersion`, scheduledActivityIds, crewId, outcome, `method`, `enteredByUid` | Worker; immutable after submit; a correction is a new check with `supersedes`. |
| Daily Safety Meeting | `…/daily_safety_meetings/{id}` (existing) | + `date`, `shift`, `scheduledActivityIds[]`, `crewIds[]` | Foreman. Attendance/concerns/evidence subcollections retained. |
| Foreman Confirmation | `…/confirmations/{id}` | type (`crewReadiness` / `briefing`), siteId, date, crewId, scheduledActivityIds, `rosterSnapshot[{uid, checkOutcome, ppeExceptions[], action}]`, statements, confirmedBy, confirmedAt | Immutable. Never changes worker records. |
| Safety Officer Verification | `…/verifications/{id}` | siteId, date, target (scheduledActivity / crew / meeting / confirmation / area), checklist of controls (`controlKey` → result), `outcome` (§H.8), findings[] | Immutable; follow-ups are new verifications referencing `previousVerificationId`. |
| Finding (non-compliance / observation) | `…/verifications/{id}/findings/{f}` | type (ppe / control / procedure / housekeeping / other), `uid?` (worker involved), `controlKey?`, pillarId?, severity, immediateAction, evidenceIds, `correctiveActionIds[]`, `stopWorkId?` | Immutable; status lives on the CA. |
| Stop Work Event | `…/stop_work_events/{id}` + `history/{h}` | siteId, scheduledActivityIds, crewIds, raisedBy, raisedAt, reason, hazardDescription, immediateAction, severity, status (§H.9), investigatorUid, correctiveActionIds, `resumeAuthorisation{bySafetyOfficerUid, verificationIds, at, conditions}`, linked hazardReportId / incidentId | Any person on site may raise; **only the Safety Officer** authorises resumption; lifecycle via callables only. |
| Hazard Report | `…/hazards/{id}` (existing, extended) | + `immediateDanger`, `stopWorkId?`, crewId, activityId, `correctiveActionIds[]`, `duplicateOfId?`, `reopenedCount` | Worker/any member raises. |
| Incident | `…/incidents/{id}` (existing) | + `stopWorkId?` | Unchanged lifecycle. |
| Inspection | existing | + `verificationId?` | Unchanged. |
| Corrective Action | `…/corrective_actions/{id}` (existing, generalised) | `source {type, id}`, `assigneeUid` (never a Safety Officer), `evidencePolicy` (none / optional / required kinds — D-8), `verifierRule` (independent role/person per D-7; never the assignee; Stop Work blocking actions always independently verified), status (§H.10) | |
| Evidence | `…/evidence/{id}` | storagePath, contentType, sha256, uploadedBy, uploadedAt, `linkedTo[{type, id}]`, capturedAt, gps? | Immutable metadata; bytes in Storage `organizations/{org}/evidence/{id}/…`. |
| Notification | `…/notifications/{id}` (existing) | | Inbox row; system record of truth for notification. |
| Notification Job | `…/notification_jobs/{dedupeKey}` | recipientUid, channels, templateId, payload, `scheduledFor` (site tz), per-channel status, attempts, lastError | Server only. |
| Audit Event | `audit_logs/{id}` (existing) | + every state transition above | Append-only. |
| Requirement Occurrence (reporting ledger) | `…/requirement_occurrences/{id}` | siteId, date, scheduledActivityId, requirementId+revision, pillarId, subject (worker uid / crew / site), outcome (§K.2) | Server-written; the denominator source for pillar and readiness reporting. |
| Report Rollup | `…/report_rollups/{siteId}_{period}` | counters per metric | Scheduled aggregation. |

### E.3 What is deliberately *not* a separate entity

- **Hazard and Control Measure** are embedded in the AHA revision (with
  stable keys), not separate collections — they have no life outside their
  revision, and embedding keeps a revision atomic and auditable.
- **Lesson vs Video** — a Learning Version *has* a video; a separate Video
  entity adds nothing.
- **Foreman** and **Worker** remain users with memberships; "crew" and
  "assignment" express the relationship.
- **Pillar Requirement** is a Safety Requirement with `pillarId`.
- **Activity Induction** and **Site Induction** are the same Induction
  Status entity with different `scope`.

### E.4 Relationships

```mermaid
erDiagram
  ORGANISATION ||--o{ PROJECT : has
  PROJECT ||--o{ SITE : has
  SITE ||--o{ SAFETY_PLAN : has
  SAFETY_PLAN ||--o{ PLAN_VERSION : "is revised as"
  PLAN_VERSION ||--o{ ANALYSIS_RUN : "is analysed by"
  ANALYSIS_RUN ||--o{ EXTRACTED_ITEM : produces
  EXTRACTED_ITEM }o--o| ACTIVITY : "approved into"
  SITE ||--o{ ACTIVITY : catalogue
  ACTIVITY ||--o{ AHA_REVISION : "assessed by"
  AHA_REVISION ||--|{ HAZARD : embeds
  HAZARD ||--|{ CONTROL : embeds
  CONTROL }o--o{ REQUIREMENT : "generates"
  REQUIREMENT }o--o| PILLAR : "classified under"
  REQUIREMENT ||--o{ LEARNING_VERSION : "satisfied by"
  ACTIVITY ||--o{ SCHEDULED_ACTIVITY : "scheduled as"
  SCHEDULED_ACTIVITY ||--o{ ASSIGNMENT : staffs
  CREW ||--o{ ASSIGNMENT : groups
  ASSIGNMENT }o--|| USER : "worker/foreman"
  USER ||--o{ INDUCTION_STATUS : has
  INDUCTION_STATUS }o--o{ LEARNING_COMPLETION : "satisfied by"
  USER ||--o{ ACKNOWLEDGEMENT : signs
  USER ||--o{ DAILY_WORKER_CHECK : declares
  SCHEDULED_ACTIVITY ||--o{ DAILY_MEETING : briefed_in
  DAILY_MEETING ||--o{ ATTENDANCE : records
  CREW ||--o{ FOREMAN_CONFIRMATION : "confirmed by foreman"
  SCHEDULED_ACTIVITY ||--o{ VERIFICATION : "verified by SO"
  VERIFICATION ||--o{ FINDING : records
  FINDING }o--o{ CORRECTIVE_ACTION : raises
  HAZARD_REPORT }o--o{ CORRECTIVE_ACTION : raises
  STOP_WORK ||--o{ CORRECTIVE_ACTION : requires
  STOP_WORK }o--o| INCIDENT : "may relate to"
  CORRECTIVE_ACTION }o--o{ EVIDENCE : supported_by
```

---

## F. End-to-end workflows

Each workflow lists actor → server action → records written. All
domain-state writes are callables; every transition writes an Audit Event.

**F1. Create a site and onboard people.** SM (or Admin) creates
project/site with timezone (default `Africa/Nairobi`), workdays, shift
start and reminder policy → `sites/{id}`; site-wide induction requirement
placeholder created once a plan is approved. Site Manager management
access is cross-project (D-1); it is not restricted to a site-assignment
list. Worker onboarding is three separately permission-checked and
audited actions: **registration** (self-service, `pending`) → **membership
approval** by the Foreman who knows the worker, for the Foreman's site →
**crew/activity assignment**. Approving a membership never assigns a crew
or activity by itself.

**F2. Upload a Safety Plan.** SM uploads PDF to a staging path →
`createPlanVersion` stores hash/page count, detects text vs scanned →
version `uploaded`. Re-upload of an identical hash is refused (dedupe).
Uploading records receipt only; it does not make the plan approved for
operational use (D-3).

**AHA interpretation rule (applies to F3–F5 and AI extraction).** A
generic AHA section or hazard category is not, by itself, a scheduled work
activity. The Site Manager's approved Schedule of Works determines which
activities are planned and when. Site-wide controls remain distinct from
activity-specific controls. The Rosslyn/Lone Tree AHA includes generic
sections such as mobilisation, demolition, scaffolding/fall protection,
electrical work, construction/civil works and loading/offloading;
excavation/trenching is marked not applicable. The platform must preserve
that applicability and must not infer that every generic section is
scheduled, or invent detailed roofing steps that the source does not
state. Ambiguous applicability is sent for human review.

**F3. Analyse and approve.** Pipeline (§I) runs → items in review queue
with citations → reviewer (SM drafts; approver per D-3) accepts /
corrects / rejects each item, resolves duplicates, adds missing items
(`origin: manual`) → `approvePlanVersion` refuses while any item is
unreviewed or any high-risk activity lacks a reviewed control set → on
approval: catalogue activities upserted (matched by `activityKey`), AHA
draft revisions generated per activity from approved items, then the
normal AHA acceptance (existing independent-acceptance rule) → accepted
AHAs generate Requirement revisions (§F5).

**F4. Schedule weekly work.** SM opens the week grid → picks catalogue
activities (only those with an accepted AHA; generic AHA headings do not
schedule work; off-plan activities require an explicit "not in plan —
interim assessment" path, §P scenario 6) → sets dates (single or
multi-week), crews/Foremen → `scheduleActivity` snapshots the current AHA
revision + requirement revisions → engine computes affected people and
their induction gaps → notification jobs.

**F5. Generate safety requirements.** On AHA acceptance: each control
yields a requirement by type — PPE control → PPE requirement (feeds the
daily check), training/briefing control → learning requirement (needs a
lesson), certification → certification requirement, procedure →
procedure requirement, inspection → inspection requirement. A procedure
requirement is checked during Safety Officer verification **where a
verification is performed** (sampled/targeted assurance); it does not
create a universal pre-work inspection gate. Whether any specific activity
requires SO verification before work starts is D-6. Site-wide hazards (scope `site`) → site-wide requirements.
Only PPE explicitly present in an approved plan/AHA or a separately
approved site-wide requirement becomes a PPE requirement; there is no
universal PPE list. Reviewer confirms pillar classification. Changed
controls create new requirement revisions; unchanged keys keep their
revision (so existing completions remain valid).

**F6. Generate and approve learning.** For each learning requirement
without an approved lesson covering its controls: reuse an existing
approved version whose `controlKeys` cover it (org library), else AI drafts
title, description, objectives, hazard explanation, controls, PPE, video
script — **only from the cited approved items** (§I.4) → content review →
video produced (§I.5) → approval by the holder of the narrowly scoped
`approveSafetyLearningContent` capability (covering script **and** final
rendered video) → **Site Manager site-relevance confirmation** for that
site → `published` → becomes mandatory for that site's requirement. The
approver receives access only to lesson drafts, cited sources, review
history and approval/withdrawal actions.

**F7. Notifications.** Schedule, assignment or publication events create
notification jobs per affected person (dedupe key = person + requirement
revision + scheduled activity). Sent in-app + push immediately and by
email (email tracked with provider-accurate states, §J); reminders at the site's configured times; suppressed when the
requirement is already satisfied (§J).

**F8. Worker induction.** Worker opens "Before you start: Roof removal"
→ watches each required lesson (playback evidence) → reads the short
description → acknowledges (four statements, optional question) →
completion + acknowledgement records → engine recomputes Induction Status
→ `acknowledged`. Site induction is the same flow for site-wide scope.

**F9. Daily safety meeting.** Foreman starts the meeting for today's date
and shift; the server pre-fills scheduled activities, their hazards and
controls (talking points), the crew roster with each worker's induction
status and today's check. Attendance, questions, concerns as today.
Attendance is recorded separately from learning completion.

**F10. Foreman confirmation.** From the crew roster (§P PPE scenario 4)
Foreman reviews exceptions, records an action per exception, then
confirms. The confirmation snapshots the roster and records exceptions and
actions taken; it never overwrites a worker's own check. Whether a missing
or damaged PPE item excludes the worker from readiness is decided under
D-6 and is not encoded before that decision.

**F11. Safety Officer verification.** SO selects site/activity/crew across
the JV project portfolio, walks the control checklist (from the AHA
revision in force), records per-control result and findings (incl.
specific workers), evidence, immediate action; raises findings, requests
CAs or raises Stop Work. Outcome stored separately; the Foreman
confirmation is untouched and the discrepancy is reportable.

**F12. Stop Work.** Anyone taps "Stop Work" → minimal form (site, activity
if known, what is unsafe, photo optional) → event `raised`; affected
scheduled activities flagged `stopped`; immediate notifications to
Foreman, SM, SO → follows §H.9 to closure.

**F13. Corrective action and resumption.** Investigator assigns CAs
(operational management assigns remediation; the Safety Officer is never a
remediation assignee) → assignee records action → ordinary CAs are
verified per D-7. For Stop Work, every blocking CA requires independent
verification and **only the Safety Officer authorises resumption, at every
severity level**. The Site Manager coordinates the response and the
operational restart but cannot authorise resumption. The scheduled
activity returns to `active` only after that authorisation.

**F14. Absence and return.** No "absence" flag is needed for readiness: on
any day a worker is assigned, the engine evaluates their induction against
**today's** scheduled activities and **current** requirement revisions.
Whether absence periods are recorded (for reporting) is D-16.

**F15. Safety Plan revision.** New version uploaded → analysed → diff
against the previous approved version by `activityKey`/`hazardKey`/
`controlKey` → reviewer approves → new AHA revisions → requirement
revisions only where controls changed → affected inductions move to
`refresherRequired` for exactly the changed requirements; old evidence
remains linked to the old revisions.

**F16. Management reporting.** Nightly + on-demand rollups per site/day
from the occurrence ledger and event collections → dashboards and PDFs
filterable by org/project/site/date/activity/trade/Foreman/SO/pillar
(§K).

---

## G. Role–permission matrix

Scopes: **O** = whole JV organisation (all projects and sites); **S** =
sites the user is assigned to (Foreman and Worker only); **Own** = own
records/crew. The Site Manager's management scope is **O** (D-1), distinct
from the Safety Officer's **O** safety-oversight scope. Admin (platform)
not shown — it retains configuration and break-glass powers. The
`approveSafetyLearningContent` capability is listed separately (§G.1).

| Function | Site Manager | Safety Officer | Foreman | Worker |
|---|---|---|---|---|
| Sites, projects | View/Create/Edit **O** | View **O** | View own sites **S** | View own site |
| Safety Plan upload | Create **O** | View **O** | — | — |
| Plan analysis review | Edit/Review **O** | Review/comment **O**; approve? (D-3) | — | — |
| AHA accept | Approve **O** (not own draft) | Co-approve? (D-3) | View | View accepted, own activities |
| Requirements / pillars mapping | Review **O** | Review **O** | View own | — |
| Lesson site-relevance confirmation | Confirm **O** (per site) | View **O** | View | — |
| Lesson publication approval | — (unless holding the capability) | — (unless holding the capability) | — | — |
| Schedule of Works | Create/Edit/Reschedule **O** | View **O** | View own; propose changes? (D-16) | View own assignments |
| Crews & assignments | Assign **O** | View **O** | Assign workers within own crew/site | View own |
| Learning & acknowledgement | View **O** | View **O** | View crew; assisted capture? (D-9) | Complete/acknowledge **Own** |
| Daily worker check (PPE) | View **O** | View **O** | View crew; record action on exceptions | Create **Own** |
| Daily meeting | View **O**; run if acting Foreman | View **O** | Create/run **Own crew** | Attend; ask questions |
| Foreman confirmation | View **O** | View **O** | Create **Own crew** | View own status |
| SO verification & findings | View **O** | **Create O** | View own crew's | View findings about self |
| Hazard report | Create/Acknowledge/Assess **O** | Create **O**; assess **O**? (D-21) | Create; acknowledge own sites | Create; view **Own** progress |
| Corrective action | Create/Assign **O**; verify per D-7 | Request/create from findings **O**; verify per D-7; **never an assignee** | Create (own site); record action; verify per D-7 | Record action when assigned |
| Stop Work raise | Yes **O** | Yes **O** | Yes | Yes |
| Stop Work investigate | Yes **O** | Yes **O** | Assist | — |
| Stop Work resume authorisation | **No** (coordinates restart only) | **Yes — sole authoriser at every severity level**, after independent verification of all blocking CAs | No | No |
| Incidents | Investigate/close **O** | View **O**; investigate? (D-21) | Report; view own sites | Report; view own |
| Inspections | Run/sign-off **O** | Run **O**; sign-off — (not granted unless management decides otherwise) | Run own sites | — |
| Reports | All JV sites | All JV sites | Own crew/site | Own history |
| Audit history | Per D-22 | Per D-22 | — | — |
| Users / roles | Approve Foremen **O** | — | Approve Workers own site | — |
| Delete anything | **No** (records are permanent; void-with-reason only) | No | No | No |

### G.1 Role-model changes required

1. **Site Manager scope — confirmed (D-1).** Site Managers retain
   cross-project management access across all JV projects and sites. Their
   management permissions remain distinct from the Safety Officer's
   cross-project safety oversight. Authority is an **active `siteManager`
   membership in the organisation**; remove the `managedBy` fallback (§L.6
   #5). Do not introduce site-restricted claims for Site Managers.
2. **Learning-content approver — no fifth operational role.** Use the
   narrowly scoped `approveSafetyLearningContent` capability, granted by
   Admin to a named person. It grants access only to lesson drafts, cited
   sources, review history and the approve/withdraw actions — no
   operational, worker or hazard data. Named holder and backup are D-2.
3. **Safety Officer writes** — replace Phase 2's read-only boundary with an
   explicit allowlist: create verifications/findings; raise and
   investigate Stop Work; request/create corrective actions from findings
   and Stop Work; verify CAs where assigned as independent verifier
   (including Stop Work blocking actions); authorise resumption after Stop
   Work (sole authority); run inspections. The SO must not be assigned
   remediation work, submit remediation evidence, or verify their own
   work. Operational management assigns remediation. Nothing else is
   implied by this allowlist.
4. **Foreman crew scope** — confirmations apply to workers assigned to the
   Foreman's crews/scheduled activities; fix the existing org-wide review
   and incident/inspection read exceptions (§L.6 #3–4). Membership
   approval and crew/activity assignment are separate audited actions.

---

## H. State machines and business rules

Notation: `state → state (actor; guard)`. Every transition is a callable,
writes an audit event, and never deletes earlier data.

**H.1 Safety Plan Version:** `uploaded → analysing (system) →
inReview (system; analysis finished) → approved (approver per D-3; all
items reviewed, no unresolved conflicts) → superseded (system; a newer
version approved)`; `inReview → rejected (approver; reason)`; `analysing →
analysisFailed (system) → analysing (retry)`. Only one `approved` version
per plan is *current*; superseded versions remain readable. Approval of the
source document's operational use, approval of the extracted items and
acceptance of the generated AHA are three separately recorded acts (D-3).

**H.2 Extracted Item review:** `pending → accepted | corrected (new text
kept alongside original) | rejected (reason) | merged(duplicateOf)`.
AI-proposed items (`origin: ai_proposed`) cannot be accepted silently —
the reviewer must tick "I confirm this applies although the plan does not
state it", recorded separately. Items the source marks not applicable stay
`notApplicable` unless a reviewer records a reason to change that.

**H.3 Scheduled Activity:** `planned → active (date reached) →
completed`; `planned|active → rescheduled` (new dates; history row);
`active → stopped (Stop Work) → active (Safety Officer resume
authorisation)`; `planned|active → cancelled (SM; reason)`. A change of
AHA revision while `active` writes a history row and triggers
re-evaluation, never a silent overwrite of the snapshot.

**H.4 Safety Requirement revision:** `draft (generated) → active
(reviewed) → superseded (new revision)`; `active → retired (control
removed)`. A superseded requirement keeps every completion that referenced
it.

**H.5 Learning Version:** `aiDraft → inEditorialReview → videoInProduction
→ pendingContentApproval → contentApproved → published (site-confirmed per
site)`; `any pre-publish → rejected`; `published → superseded`. **Urgent
correction** (factual safety error): the holder of
`approveSafetyLearningContent` may `withdraw` a published version
immediately (the requirement falls back to the previous version or to
"briefed in meeting" until a replacement is approved). The exact urgent
path is D-4.

**H.6 Induction Status** (per worker × scope; computed):

| State | Meaning |
|---|---|
| `notRequired` | Worker has no assignment needing this scope. |
| `required` | Needed, nothing done (incl. lesson not yet published → `blockedNoContent`, shown to SM). |
| `inProgress` | Some required versions completed. |
| `completed` | All learning done, acknowledgement missing. |
| `acknowledged` | Complete + acknowledged for the current required set. |
| `refresherRequired` | Previously acknowledged, but the required set changed (new revision of ≥1 requirement); lists only the changed items. |
| `superseded` | Scope no longer applies (activity finished/reassigned); kept for history. |
| `expired` | Only if an approved expiry policy exists for that requirement kind (none by default; D-5). |

**Readiness rule.** Readiness for a given day is computed from the
applicable operational prerequisites:

1. current site induction and every assigned-activity induction at
   `acknowledged`;
2. the worker's daily check submitted, including the required PPE items —
   the effect of a `missing` / `damaged` / `needsReplacement` item on
   readiness is **D-6** and is not encoded before that decision; the
   deficiency is always shown and the Foreman can always intervene;
3. Foreman confirmation for the relevant crew;
4. meeting attendance **only** where the site has approved it as a pre-work
   gate (**D-11**).

These components are shown separately, never collapsed into one
unexplained badge. A Safety Officer's physical verification is a separate
assurance/oversight record; it is **not** a missing daily prerequisite for
every worker when no verification has been scheduled or performed. Where
an SO finding identifies a blocking non-compliance, the affected
worker/activity is restricted until the finding is corrected and the
applicable clearance is recorded. Whether any specific activity requires an
SO verification before work starts is D-6.

**H.7 Daily meeting:** existing `inProgress → completed` retained;
completion no longer writes readiness — the Foreman Confirmation does.

**H.8 Safety Officer Verification outcome** (one per verification, plus
per-control results):

| Outcome | Use |
|---|---|
| `verified` | All checked controls in place. |
| `verifiedWithObservations` | In place; minor observations, no CA required. |
| `partiallyVerified` | Some controls not checkable (e.g. area inaccessible) — not a failure. |
| `nonCompliant` | ≥1 required control missing; findings + CAs required. |
| `stopWorkInitiated` | Non-compliance severe enough to stop; links the Stop Work event. |

"Corrective action required" is a property of findings, not an outcome, to
avoid double counting. A follow-up verification references the previous
one (`resolves: previousVerificationId`).

**H.9 Stop Work:** `raised → workStopped (Foreman/SM confirms which work
stopped, or auto for the raiser's activity) → riskControlled (immediate
action recorded) → underInvestigation → correctiveActionsAssigned →
awaitingVerification → resumeAuthorised → closed`; `raised →
notSubstantiated (investigator; reason; raiser notified, no blame)`; any
state can attach an incident link. Rules: any person on site may raise
Stop Work without approval; the raiser is never required to justify beyond
stating what is unsafe; `resumeAuthorised` requires every blocking CA to be
independently verified **and** an explicit authorisation by the **Safety
Officer alone, at every severity level**, recording the verification
basis, conditions/restrictions and timestamp. The Site Manager coordinates
the response and operational restart but cannot authorise resumption.
Severity may affect urgency and escalation, not who authorises.

**H.10 Corrective Action:** existing `open → inProgress →
submittedForReview → completed` becomes `open → inProgress →
actionRecorded → verified (closed) | returned (→ inProgress)`; `verified →
reopened` if the hazard recurs (new history row). The verifier is set at
creation by the policy decided under **D-7** and is always independent of
the person who performed the work; nobody verifies their own action
(existing rule kept). One rule is already fixed: **Stop Work blocking CAs
are always independently verified before the Safety Officer authorises
resumption.** No other default verifier is encoded until D-7 is decided.
The Safety Officer is never a remediation assignee.

**H.11 Hazard Report:** `submitted → acknowledged → underAssessment →
actionAssigned → actionInProgress → awaitingVerification → closed`;
`closed → reopened`; `submitted → duplicate(of)`; `submitted →
escalatedToStopWork` (immediate danger). Status derives from linked CAs
where possible to avoid two competing statuses (existing design principle).

**Propagation without destroying history.** Changes create new revisions
and recompute *derived* records (induction status, requirement
occurrences). Evidence records reference the exact revision they were made
against, so an old acknowledgement always reads "acknowledged Roof Removal
lesson v2 under Plan v1 / AHA rev 3", even after v3 exists.

---

## I. AI architecture

### I.1 Principles

1. **Extraction before generation.** First find what the plan says, with
   citations; only then generate lessons — and only from approved items.
2. **Every AI output carries a citation or an explicit "not in source"
   flag.** Citations are *verified by code* (quote must appear in the OCR
   text of the cited page, normalised for whitespace/hyphenation); failed
   verification ⇒ item marked `citationVerified: false` and cannot be
   bulk-accepted.
3. **Humans approve; AI never publishes.** No AI output becomes an active
   requirement, AHA control or mandatory lesson without a named approver.
4. **Reproducibility.** Each run stores model id, prompt template version,
   input hashes, raw output and parsed output.
5. **No invention.** No risk rating where the source gives none; no legal
   references, standards, PPE or work steps that the source or a reviewed
   library does not state.

### I.2 Ingestion

| Input | Handling |
|---|---|
| Text PDF | Text + layout extraction (page, block, table cells). |
| Scanned PDF / photos of pages | OCR with layout and table detection (Google Document AI layout parser, or Gemini multimodal page images); store per-page OCR confidence; pages below threshold flagged for manual entry. |
| Risk matrices / AHA tables | Table extraction to rows (step / hazard / control / rating); ratings imported **only** when present in the source, with the matrix legend captured. |
| Word documents | Convert to PDF server-side first, if DOC/DOCX are accepted at all (D-15). |

### I.3 Extraction

Gemini (via Vertex AI, structured JSON output with a schema) is given the
page text/images in chunks with instructions to output only items stated in
the document, each with `{page, section, verbatim quote}` and the source's
own applicability marking. A second, separate prompt lists *potential
gaps* (hazards typical for an identified activity that the plan does not
address) — output as `ai_proposed`, visually distinct, never
auto-accepted. Duplicate detection: deterministic normalisation +
embedding similarity across sections and against the previous plan
version, proposed as merges for the reviewer.

### I.4 Lesson generation

Input = approved activity + its accepted AHA hazards/controls/PPE + the
cited quotes + site context (no free web knowledge). Output = title,
≤ 60-word description, 2–4 objectives, hazard explanation, key controls,
PPE list, a proposed short-form video script and shot list (an initial
60–120 second target to validate with workers, not a fixed duration
rule), and optional knowledge-check questions (only if
`assessmentRequired`). A **content validator** (code) rejects drafts that
mention controls/PPE not in the input set or omit any required control.
Language: English first; Kiswahili or other language versions as separate
versions with their own approval (D-12).

### I.5 Video production — realistic options

| Option | Quality risk | Recommendation |
|---|---|---|
| A. Narrated slide/animation assembled automatically from the approved script (TTS + stock icons + site photos) | Low — every frame traceable to approved text | **Default** for routine lessons. |
| B. Short clips filmed on site by the SM/SO following the AI shot list, uploaded via the existing upload pipeline | Low — real conditions | Preferred for high-risk activities. |
| C. Curated library clips (vetted, licensed) | Medium — may show different practice | Allowed when the content approver approves. |
| D. Text-to-video generative models | **High** — may depict wrong PPE, unsafe acts, fabricated equipment | Not for mandatory content until a frame-by-frame review step exists; acceptability is D-4. |

Generating a video is **not** a correctness guarantee; the content
approval covers script **and** final rendered video.

### I.6 Mandatory human review points

1. Every extracted item before plan approval.
2. Every AI-proposed gap.
3. AHA acceptance (existing independent-acceptance rule).
4. Requirement/pillar classification.
5. Lesson script and final rendered video (holder of
   `approveSafetyLearningContent`) and site relevance (Site Manager, per
   site).
6. Any change to a published lesson.

### I.7 Data protection & operations

Vertex AI in a supported region with data not used for training; documents
never sent to consumer endpoints; cost guard (per-org monthly budget, page
caps); retries via Cloud Tasks; failures leave the version in
`analysisFailed` with the manual paste/entry path available. Kenya Data
Protection Act 2019 assessment for any personal data in plans (names,
phone numbers) and in worker photos (D-13). Quality targets and release
thresholds for extraction are D-19.

---

## J. Notification architecture

- **Event → job.** Domain events (schedule created/changed, assignment
  added, lesson published, induction state change, Stop Work raised, CA
  assigned/due) are handled by triggers that upsert `notification_jobs`
  with a deterministic `dedupeKey`, e.g.
  `learn:{uid}:{reqId}:{rev}:{scheduledActivityId}`. Re-running a trigger
  cannot duplicate a job.
- **Scheduling.** `scheduledFor` is computed in the **site timezone** from
  the site's `reminderPolicy` (defaults proposed: on publication; 07:00 on
  the work day before shift if still incomplete; 18:00 the evening
  before). Per-user quiet hours/preferences for non-urgent messages. Stop
  Work and immediate-danger notices ignore quiet hours.
- **Dispatch.** A Cloud Tasks queue (or a 5-minute scheduler) sends due
  jobs: in-app row (`notifications`), push (existing `sendPush`), email
  (provider per D-14, e.g. Firebase *Trigger Email* extension via
  SMTP/SendGrid, or a provider API). Per-channel status
  `pending / queued / providerAccepted / bounced / failed / suppressed`.
  Provider acceptance is **not** proof of inbox delivery; the in-app
  record is the system record of truth. Attempts use exponential backoff
  (max 5), then dead-letter; failures are visible to the Site Manager.
- **Suppression.** At send time the job re-checks the condition (worker
  already acknowledged, schedule cancelled) and marks `suppressed` instead
  of sending.
- **Late joiners.** A new assignment produces jobs immediately with a
  compressed reminder schedule.
- **Fallback.** Email failure → in-app and push are still sent; no channel
  succeeded within N hours → Foreman sees the worker as "not notified" on
  the roster (the Foreman can brief in person).
- **Content.** Site, activity, lesson, why it is relevant (the hazard it
  addresses), deadline ("before your 07:30 meeting on Mon 2 Dec"), and a
  deep link.

---

## K. Reporting architecture

### K.1 Approach

Server-side, incremental: triggers update per-site/day rollups; a nightly
job reconciles them from source records. Dashboards read rollups (cheap,
fast); drill-downs read source records with the user's normal permissions.

### K.2 Requirement occurrence ledger (denominators)

For each work day, the engine writes one occurrence per applicable
(requirement revision × subject) where the subject is the **worker** for
learning/PPE/acknowledgement requirements and the **scheduled activity or
crew** for control/procedure requirements. Outcomes:

| Outcome | Counted in denominator? |
|---|---|
| `notApplicable` (requirement does not apply to this subject/day) | No |
| `notScheduled` (activity not worked that day) | No |
| `pending` (day not over) | No (until closed) |
| `notCompleted` (due and not done by deadline) | **Yes — missed** |
| `completedUnverified` (done/declared, no SO check that day) | Yes — completed |
| `verified` | Yes — completed & verified |
| `failedVerification` | Yes — gap found |
| `correctedVerified` | Yes — gap corrected |

Absence of a verification is **never** counted as a failure;
"verification coverage" is reported separately. Worker, crew, activity
and site occurrences are never combined in one percentage; each metric
states its unit (D-18).

### K.3 Core metrics (definitions)

| Metric | Unit | Formula |
|---|---|---|
| Learning completion rate | worker × requirement revision | acknowledged ÷ required, for assignments active in period |
| Overdue learning | worker × requirement revision | required past deadline and not acknowledged |
| Re-induction load | transitions | count `refresherRequired` transitions in period |
| PPE self-check completion | worker-day | checks submitted ÷ workers assigned on work days |
| PPE deficiency declarations | PPE item | items `missing`/`damaged`/`needsReplacement` (shown as **supply/condition**, never as worker misconduct) |
| Declaration–observation discrepancy | finding | SO PPE findings on workers whose same-day check declared the item `worn` |
| Post-confirmation gap rate | verification | verifications with outcome `nonCompliant` or `stopWorkInitiated` occurring after a Foreman confirmation for the same crew/day ÷ **all** SO verifications occurring after a Foreman confirmation for the same crew/day |
| Verification coverage | activity-day | scheduled activity-days with ≥1 SO verification ÷ scheduled activity-days |
| Pillar missed requirements | occurrence | `notCompleted` + `failedVerification` by pillar (enabled only after D-10) |
| Stop Work | event | raised / open / closed / notSubstantiated; median time raised→riskControlled and raised→resumeAuthorised |
| Hazard response | report | median time submitted→acknowledged; acknowledged→closed (business-hours basis D-18); reopen rate |
| CA | action | assigned / verified / overdue (due date passed, not verified) |
| Incident rates | man-hours | per 200,000 or 1,000,000 man-hours using existing man-hours data (basis D-18) |

Filters: organisation, project, site, date range, activity, trade/crew,
Foreman, Safety Officer, pillar. Reporting cutoff uses the site timezone.
Personal data (names) only for users who may read the underlying records;
management summaries are aggregate.

---

## L. Security architecture

### L.1 Tenant and role facts in custom claims

A function maintains a compact claim, e.g. `request.auth.token.m =
{orgId: {r: role, s: [siteIds], st: status}}`, on every membership change
(with forced token refresh via a `claimsVersion` field the client
watches). `s` is populated only where the role is site-scoped (Foreman,
Worker); Site Manager and Safety Officer are organisation-scoped. Firestore
rules then check claims instead of `get()`-ing membership documents on
every read (cheaper, enables collection-group queries), and **Storage
rules can finally isolate tenants without the cross-service Firestore call
that failed in production** (`storage.rules` header). Membership documents
remain the source of truth; claims are a compact cache with a version
check. The design must specify revocation and token-refresh behaviour,
claim-size limits, and denial of stale tokens, with emulator tests for
suspension and reassignment. Claims alone do not enforce record-level
visibility.

### L.2 Storage

- All evidence under `organizations/{org}/evidence/{evidenceId}/{file}`;
  rules: read if the claims show an active membership in `{org}` **and**
  the evidence metadata is readable (via `firestore.get` on a narrowly
  scoped evidence doc, or by issuing short-lived signed URLs from a
  callable — D-15); **writes only to a per-user staging path**, moved
  server-side after the callable validates linkage (pattern already used
  for learning uploads). Untrusted staged files are never readable as
  approved evidence.
- Stop persisting long-lived `downloadUrl` tokens in Firestore (they bypass
  rules); store `storagePath` and resolve at read time.
- No client delete on evidence, ever.

### L.3 Firestore

- Keep deny-all writes. Reads: organisation-wide management scope for the
  Site Manager (D-1); organisation-wide safety-oversight read for the
  Safety Officer; site/crew scope for Foremen; own records plus own site's
  published content for Workers.
- The **holder of `approveSafetyLearningContent`** reads only lesson
  drafts, the cited source extracts, review history and approval records —
  no worker, hazard, incident or other operational data (unless that
  person also holds another role granting it).
- **Hazard reports and CAs** are currently readable by every org member —
  restrict workers to their own reports/assigned CAs and a sanitised status
  view; investigation notes readable by SM/SO/assigned Foreman only (D-21).
- Incidents keep reporter + reviewer visibility; injured-person details
  restricted further to SM/SO (D-21).

### L.4 Server-side validation

Every callable: identity from `request.auth.uid`; active account; active
membership with the exact role/capability; site within scope where the
role is site-scoped; referenced records in the same org/site;
state-machine guard; append-only writes in transactions with their audit
event.

### L.5 Auditability

Audit Event for every transition in §H and every assignment change, written
in the same transaction as the change (fixing today's after-the-fact
writes and today's unaudited assignment writes). Readable by Admin, the
Safety Officer and the Site Manager across the organisation, with
sensitive-field redaction — exact visibility is D-22.

### L.6 Existing security issues — reassessed

| # | Issue | Status in new model |
|---|---|---|
| 1 | **Storage cross-tenant read/write/delete** (`storage.rules:76-92`) | **Critical; fix first** via claims-based rules + staging (L.1–L.2). Blocks any expansion of evidence. |
| 2 | Long-lived download URLs stored in Firestore | Fix with path-only storage (L.2). |
| 3 | Foreman can acknowledge/close hazards and verify CAs **org-wide** (`requireOrganizationScopedReviewer`) | Fix with site/crew scope and the D-7 verifier policy (H.10). |
| 4 | Foreman reads every incident and inspection org-wide (`firestore.rules` `role in ['admin','siteManager','foreman']`) | Fix with site scope. |
| 5 | Suspended Site Manager keeps power via `managedBy` fallback | Site Manager authority = an **active `siteManager` membership in the organisation**; remove the `managedBy` fallback. No site-restricted claims for Site Managers (D-1). |
| 6 | Site Manager can suspend any membership in the org | Restrict by **role hierarchy**: a Site Manager may suspend Foremen and Workers, never Safety Officers (already Admin-only since Phase 1), Admins or other Site Managers. |
| 7 | Suspension audit written after the update (non-atomic) | Transactional audit (L.5). |
| 8 | Safety Officer assignable to a CA, enabling evidence submission despite "read-only" | **Resolved by design** (§G.1 #3, F13): the Safety Officer is never a remediation assignee and never submits remediation evidence; the server refuses such an assignment. |
| 9 | Hazards & CAs readable by every member (workers see all) | Restrict (L.3, D-21). |
| 10 | Analytics read whole collections client-side | Replaced by rollups; also a data-exposure reduction. |
| 11 | `audit_logs` unreadable, incomplete | Complete + readable to authorised roles (L.5, D-22). |

---

## M. Migration strategy

Principle: **additive first, switch per site, retire last.** No historical
record is rewritten in place.

1. **Security foundations first** (claims, Storage isolation) — invisible
   to users.
2. **Introduce new collections alongside old ones** (plans, scheduled
   activities, requirement revisions, learning versions, inductions,
   confirmations, verifications, stop work, evidence, jobs). Old screens
   keep working.
3. **Backfill as "version 1" without changing old docs:**
   - each `safety_learning` item → `versions/v1` copy; old
     `worker_learning_records/{uid}_{id}` mapped to v1 in the induction
     engine (read-through), not rewritten;
   - each accepted AHA → keys generated for steps/hazards/controls (stored
     on a *new* revision, or as a sidecar map, so accepted AHAs are never
     edited); generic sections and N/A entries mapped without inventing
     scheduled work (D-23);
   - each `safety_requirement` → a `manual` requirement revision 1, with
     `quizRequired` mapped to `assessmentRequired: false` unless flagged as
     formal assessment;
   - `activities/{id}/assignments` → open-ended scheduled activity per
     active activity ("legacy continuous schedule") so readiness still
     works;
   - hazards `correctiveActionId` → `correctiveActionIds[]` read-adapter.
4. **Per-site feature flag** (`sites/{id}.platformVersion: 1|2`): a site
   switches to the new flow once it has an approved plan and a schedule;
   Rosslyn is the natural pilot (existing AHAs, checklists).
5. **Dual-read period**: dashboards read both models until all active
   sites are on v2.
6. **Retire** old requirement editor, activity-level learning ids, client
   analytics, global reminders — only after a defined period with no v1
   sites.
7. Emulator-tested migration functions; dry-run mode producing a report;
   run against production only with explicit approval and a backup export.

---

## N. Phased implementation roadmap

> **2026-12:** for sequencing, superseded by §S.5 (R-phases, feature
> phases P1–P11 and release gates G1–G8). Kept for history.

Each milestone ships independently, behind flags, with tests.

| # | Milestone | Scope | Depends on | Key risks | Tests | Acceptance |
|---|---|---|---|---|---|---|
| M0 | Decisions & design sign-off | Resolve §O.1 blockers; UI wireframes for SM schedule, worker lesson, Foreman roster (pillar definitions, D-10, are not required here — M11 pillar reporting is gated on D-10) | — | Scope creep | — | Signed decision log; signed role/permission, state-transition and readiness definitions |
| M1 | Security foundation | Claims, Storage isolation + staging, path-only evidence, fix L.6 issues 3–7 and 9, audit atomicity | M0 | Token refresh UX; breaking uploads | Rules/storage emulator suites, cross-tenant matrix | L.6 #1–7 and #9 closed with tests |
| M2 | Site & role model | Organisation-scoped Site Manager authority without `managedBy`; `approveSafetyLearningContent` capability; Safety Officer write-capability scaffolding (incl. never-assignee rule); site timezone/workday config; crews | M1 | Over-broad Safety Officer writes; capability leakage | Role matrix tests | Matrix §G enforced server-side |
| M3 | Versioned learning core | Learning versions, approval workflow (content approval + site confirmation), video-first player, explicit acknowledgement, quiz default off, completion per version | M2 | Content migration | Callable + widget tests | Scenarios P.2-11, P.2-12, P.2-13 |
| M4 | Daily worker check with PPE + Foreman roster + Foreman confirmation | Extend pre-start; PPE catalogue; roster for 50+ workers; confirmation snapshots; D-6 rule applied once decided | M2 | Field usability | Load tests (100-worker roster), widget tests | PPE scenarios P.2-1 to P.2-4 |
| M5 | Stop Work + hazard report redesign + generalised CAs | Events, history, Safety-Officer-only resume authorisation, multi-CA, D-7 verifier policy, reporter-only visibility | M1, M2 | Culture (must stay frictionless) | Workflow tests per state | Scenarios P.1-11 to P.1-13; P.2-7 to P.2-10 |
| M6 | Safety Officer verification | Verifications, findings, discrepancy detection | M4, M5 | Over-broad SO writes | Permission tests | Scenario P.1-10; P.2-5 and P.2-6 |
| M7 | Safety Plan ingestion (no AI) | Upload, versions, manual/paste item entry, review queue, approval, AHA generation from items | M2 | — | Pipeline tests | Plan can be entered and approved without AI |
| M8 | Requirements & readiness engine + Schedule of Works | Requirement revisions, scheduled activities, induction status, notification jobs (in-app/push) | M3, M7 | Recompute correctness | Property tests on engine; scenario tests | Scenarios P.1-1 to P.1-9 |
| M9 | AI extraction & lesson drafting | Vertex AI pipeline, citation verifier, AI-proposed gaps, lesson drafts, slide-video assembly | M7, M3 | Hallucination, cost, scanned docs | Golden-document tests (Rosslyn plan), citation precision | Targets per D-19 met on the golden set |
| M10 | Email + reminders | Email channel, site-tz reminders, preferences, provider-accurate delivery states | M8 | Deliverability | Job/dedupe tests | Notification requirements (§J) |
| M11 | Reporting & pillars | Occurrence ledger, rollups, pillar reports (after D-10), new dashboards | M6, M8 | Metric misreading | Metric unit tests with fixed fixtures | Scenario P.1-14; PPE/hazard metrics |
| M12 | Migration & retirement | Backfills, per-site switch, retire v1 | all | Data loss | Dry-run reports, emulator migration tests | All sites on v2; v1 removed |

Note: M7 deliberately precedes M9 — the platform must work with
human-entered plans before AI is added, so AI is an accelerator, not a
dependency.

---

## O. Consolidated decision register

> **2026-12:** see §S.6 — §S.2 lists decisions since established, §S.6.2
> the open methodology decisions (D1–D18, M1, C1 — no hyphen), and §S.6.3
> maps each D-n below to its current status.

This is the single register of management decisions and detailed-design
questions. **D-1 is confirmed.** Stop Work resumption authority (Safety
Officer alone, every severity) is a confirmed product rule, not a
decision. All other items remain open unless explicitly marked otherwise.
Recommendations are not approval.

| ID | Topic | Status | Decision required / recommendation |
|---|---|---|---|
| D-1 | Site Manager scope | **CONFIRMED** | Site Managers retain cross-project management access across all JV projects/sites, via an active `siteManager` membership (no `managedBy` fallback). Distinct from the Safety Officer's cross-project safety oversight. |
| D-2 | Content approver and backup | OPEN | Name the holder and backup for `approveSafetyLearningContent`; the capability is narrowly scoped and is not a fifth operational role. |
| D-3 | Safety Plan and AHA approval | OPEN | Who approves the source plan's operational use, the extracted items and the AHA; whether the uploader may approve their own submission; whether independent acceptance is required. |
| D-4 | Lesson approval and urgent withdrawal | OPEN | Confirm content approval plus Site Manager site-relevance confirmation; define the urgent correction/withdrawal path; decide whether AI-generated text-to-video footage is acceptable. |
| D-5 | Refresher and expiry | OPEN | Define only refresher/expiry periods with an operational or legal basis; otherwise no arbitrary expiry. |
| D-6 | PPE readiness effect | OPEN | Whether a missing/damaged PPE item blocks readiness, requires stand-down, or records an exception without automatic exclusion; whether any activity requires SO verification before work. Not encoded before decision. |
| D-7 | Ordinary corrective-action verifier | OPEN | Who verifies ordinary CAs (e.g. Foreman for low-risk with SO escalation, or SO for all). Fixed: nobody verifies own work; Stop Work blocking CAs are independently verified before the SO authorises resumption. |
| D-8 | Photos on ordinary reports | OPEN | Optional or required by report/action type, considering field usability, connectivity and privacy. Recommended: optional for ordinary hazard/PPE reports. |
| D-9 | Smartphones and assisted capture | OPEN | Confirm worker smartphone access; if shared devices or assisted capture are used, record who made the declaration and who entered it. A Foreman must not impersonate a worker's self-declaration. |
| D-10 | Safety pillars | OPEN | Supply the four pillar names, definitions and mapping rules before pillar reporting is enabled. |
| D-11 | Meeting attendance | OPEN | Pre-work gate (all sites / selected sites or activities) or reporting record only; if gated, define exceptions and make-up process. |
| D-12 | Language and accessibility | OPEN | English/Kiswahili, literacy support, audio narration, captions; whether translated versions need separate approval. |
| D-13 | Data protection | OPEN | Kenya Data Protection Act review: worker photos, personal data, purpose, access, retention, consent/notice. |
| D-14 | Email provider | OPEN | Provider, sender identity/domain, delivery-event support, operational ownership. |
| D-15 | Evidence formats and access | OPEN | Accepted plan/evidence formats (PDF/DOC/DOCX/scanned), file limits, secure access approach (signed URL lifetime or authenticated retrieval), export permissions. |
| D-16 | Schedule changes and absence | OPEN | Foreman proposal rights, Site Manager approval, change history and absence recording. |
| D-17 | Crew and plan structure | **CLOSED for the current meeting-identity scope (2026-12-02)** | Approved: one routine Daily Safety Meeting per site, Foreman and scheduled day; no shift or crew entities in the current scope; reopen only through formal change control on new operational evidence. Emergency-response meetings are distinct and will be incident-linked — implementation DEFERRED, dependent on D-21 and D-13 (§O.3). Not decided by this closure: whether a site may have several active Safety Plans. |
| D-18 | Reporting definitions | OPEN | Denominator units, business-hours basis, incident-rate exposure basis, exclusions, late-entry correction and privacy thresholds. Not scheduled and N/A remain outside failure counts. |
| D-19 | AI quality and acceptance | OPEN | Golden-document set, citation-verification precision/recall targets, human review sampling and release thresholds. |
| D-20 | Evidence retention | OPEN | Retention periods and archival/deletion policy consistent with legal and operational requirements. |
| D-21 | Hazard and incident visibility | OPEN | Reporter privacy, role-based access, escalation and investigation visibility for workers, Foremen, Site Managers and Safety Officers; whether SO assesses hazard reports and investigates incidents. |
| D-22 | Audit visibility | OPEN | Which authorised roles can inspect audit history and which sensitive fields are redacted. |
| D-23 | Legacy AHA migration | OPEN | How existing AHA revisions, generic sections, N/A entries and source provenance are mapped without inventing scheduled work. |

### O.1 Decisions that block permission and workflow sign-off

D-2, D-3, D-4, D-6, D-7, D-9, D-11, D-16, D-17 and D-21 should be resolved
before the signed role/permission matrix, state-transition matrix and
readiness definition are approved. D-1 is already confirmed.

### O.3 D-17 — meeting identity: decision (closed 2026-12-02)

**Status: CLOSED for the current meeting-identity scope**, by the owner's
decision of 2026-12-02 (after the operational clarification recorded on
2026-12-02: *"When an incident occurs, a Foreman may conduct a safety
meeting for headcount and emergency response, including evacuation,
hospital transfer or other emergency arrangements."*).

**1. Routine Daily Safety Meetings — approved model.** One routine meeting
per **site, Foreman and scheduled day** (`sched-{siteId}-{date}-{foremanUid}`)
is the approved model for the current implementation scope. No shift or
crew entity and no other meeting identity is introduced. The emergency
clarification is not evidence of separate routine crews or shifts. If
future operational evidence shows a need for separate routine meetings,
D-17 is reopened through formal change control.

**2. Emergency-response meetings — distinct.** A meeting held because of
an incident (headcount, evacuation, hospital transfer or other emergency
arrangements) is NOT a routine Daily Safety Meeting and must not be
recorded as one merely because the same Foreman holds it on the same day
(it would collide with, or be merged into, that day's routine record, and
its attendance would read as routine attendance). Emergency headcount is to
be **linked to the incident**. Proposed headcount categories: **accounted
for, missing, injured, transported to hospital or another location**.

**3. Deferred implementation dependency (not implemented).** No emergency
headcount module exists or is implemented by this decision. Prerequisites
before identifiable injury/headcount records are built:
- **D-21** (hazard and incident visibility) and **D-13** (data protection)
  must be decided;
- collect **no unnecessary medical detail** (a category and a destination,
  not diagnoses);
- injured people's identities must **not** appear on general operational
  dashboards.

Existing functionality checked when this was assessed: incidents
(`incidents/{id}`; the immediate response is one free-text
`immediateAction`), site emergency information (reference data), Stop
Work, Daily Safety Meeting attendance and weekly/monthly meetings — none
records an emergency headcount. Recommended direction when unblocked: an
incident-linked record (e.g. `incidents/{id}/response_meetings/{clientId}`)
reusing the existing offline-safe, audited attendance conventions.

**Not decided by this closure:** whether a site may have several active
Safety Plans (the plan-structure part of the original D-17 wording).

The completed R4/P5 implementation is unchanged; existing meetings,
attendance and evidence are preserved.

### O.2 Detailed-design and safely deferrable items

D-5, D-8, D-10, D-12 to D-15, D-18 to D-20, D-22 and D-23 can be progressed
in detailed design, but must be resolved before the affected features are
released. Relational reporting warehouse (BigQuery export), iOS native
app, GPS/geofence on evidence, offline video download, HR/payroll
integration and weather-based prompts remain separately deferrable.

### O.3 Contradictions and risks to preserve

1. Plan-document approval, extraction approval and AHA acceptance are
   distinct decisions (D-3).
2. The lesson approver is a scoped capability, not a fifth operational
   role (D-2).
3. Stop Work resumption authority is settled: only the Safety Officer may
   authorise restart at every severity level.
4. PPE readiness consequences, meeting-attendance gating and ordinary CA
   verification remain open (D-6, D-11, D-7); do not silently choose
   defaults.
5. A worker declaration entered on a shared device must not be
   misattributed to the device operator (D-9).
6. AI-proposed gaps must remain visually and semantically separate from
   source-extracted items until a named human approves them.
7. Reporting must distinguish applicable, scheduled, N/A and not-scheduled
   occurrences; missing records must not become automatic failure counts.
8. Kenyan regulatory references must come from the source plan or a
   reviewed library; the platform must not invent them.
9. Offline capture is safety-critical: show pending sync, prevent
   duplicate submissions, keep captured time and server receipt time, and
   resolve conflicting schedule/requirement versions explicitly
   (carried from the product-owner review; to be detailed in M4/M5).

---

## P. Acceptance scenarios

### P.1 Restructuring scenarios

**1. Rosslyn schedules roof removal for Week 1.** *Data:* Plan v1
(approved) → activity "Removals" (catalogue) → AHA "Removals" rev 2
accepted. *Flow:* SM selects Week 1, "Removals", crew "Roofing A" →
`scheduled_activities/{sa1}` snapshots AHA rev 2 + requirement revisions.
*Permissions:* active Site Manager of the JV organisation (organisation
scope, D-1). *States:* sa1 `planned`; workers' activity inductions
`required`. *Evidence:* schedule history row, audit event.

**2. Correct hazards and learning derived.** *Data:* AHA rev 2 hazards and
the controls the source actually states for them, each cited →
requirements (e.g. PPE named in the AHA; learning for edge-protection
controls; procedure: exclusion zone) → published lesson versions covering
those controls. No roofing steps or PPE are invented beyond the source.
Nothing from other sites' plans is reachable because requirements are
site-scoped and sourced from Rosslyn's AHA.

**3. Mombasa steel + concrete, different Foremen.** Two scheduled
activities in the same week with crews "Steel" (Foreman A) and "Concrete"
(Foreman B). Each Foreman's roster and confirmation cover only their crew;
both share Mombasa site-wide requirements.

**4. Concrete worker does not receive steel learning.** Induction scope is
per assigned scheduled activity; the worker's only assignment is Concrete,
so steel requirements are `notApplicable` for them; no notification job is
created.

**5. Site-wide hazard applies to all.** A site-scope requirement (e.g.
"overhead crane operations — keep clear") is included in every assigned
worker's site induction regardless of trade, de-duplicated so it is not
prompted twice.

**6. Activity added mid-week.** SM schedules it Wednesday → engine
computes new requirements → late-joiner notification jobs with compressed
reminders → affected workers show `required` until acknowledged. If the
activity is **not in the plan**, scheduling requires an "off-plan" interim
AHA (SM drafts, approver per D-3 accepts) before the activity can be
started; the occurrence is reported as off-plan work.

**7. Plan revised after learning completed.** Plan v2 approved → diff
shows control "use of roof ladders" changed → AHA rev 3 → only that
requirement gets revision 2 → its lesson gets v2 → workers with prior
acknowledgement move to `refresherRequired` for that one item; other
acknowledgements stay valid. Old acknowledgements still reference Plan v1.

**8. Worker returns after four weeks.** Site now runs "Roof
construction". On the first assigned day the engine evaluates the worker's
current assignment: site induction still `acknowledged` (unless site-wide
requirements changed), "Roof construction" activity induction `required`
(never done). The daily check and roster show "not ready — activity
induction" until done. Prior "Removals" induction becomes `superseded`,
kept in history.

**9. Old lesson, changed controls.** Same mechanism as 7: completion is of
lesson v1, requirement now needs v2 → `refresherRequired` listing just the
changed lesson.

**10. Foreman confirms, SO finds missing controls.** Foreman confirmation
C1 (crew ready, 08:10) stays unchanged. SO verification V1 (10:30) outcome
`nonCompliant`, finding "no edge protection on east side" → finding
recorded and a CA requested; operational management assigns remediation
(never the SO) and the verifier follows D-7. Report counts one
post-confirmation gap. Both records visible side by side with timestamps.

**11. Worker raises Stop Work.** Any authenticated member of the site;
event `raised`; scheduled activity `stopped`; Foreman/SM/SO notified
immediately (quiet hours ignored). Worker sees status progress but not
investigation notes.

**12. SO raises Stop Work at another site.** SO physically at Rosslyn opens
another JV site under the organisation-wide safety-oversight scope and
raises the event; authorisation is by role and organisation, never by
location.

**13. CA before resumption.** Stop Work → CAs `assigned` → `actionRecorded`
→ each blocking CA independently verified → **Safety Officer authorises
resumption, regardless of severity** → scheduled activity `active`. A
resume attempt with any blocking CA unverified, or by anyone other than
the Safety Officer (including the Site Manager), is refused server-side.

**14. Missed requirements & Stop Work by pillar.** Occurrence ledger
outcomes grouped by `pillarId` (from requirement) for the period; Stop Work
events grouped by the pillar of the requirement/control they relate to (or
`unclassified`). Denominators exclude `notApplicable`/`notScheduled`.
Enabled only after the pillars are defined (D-10).

**15. Two organisations isolated.** All records under
`organizations/{org}`; rules check claims for that org; Storage rules check
the same claims; callables validate org membership; cross-tenant tests
(existing pattern, extended to evidence and new collections).

### P.2 PPE, hazard reporting and video-first scenarios

**1. Worker completes the PPE check.** Daily check generated only from
explicitly approved site-wide PPE requirements (if any) and the PPE
requirements explicitly listed in the AHA for today's scheduled activity;
no universal hard-hat/boots list is inferred (checklist version = hash of
item set). Items `wornAvailable`. Record immutable.

**2. Worker reports damaged helmet.** Item `damagedUnsuitable` + optional
photo (D-8) → automatic PPE exception on the roster + notification to
Foreman; counted as a supply/condition metric, not a performance penalty.

**3. Foreman confirms the rest of the crew.** Roster shows the exception
with "action required"; Foreman records "replacement issued" or "worker
stood down"; the confirmation snapshot records the exception and action
taken. Whether missing/damaged PPE blocks readiness or requires standing
down is D-6; automatic exclusion is not encoded until management decides.

**4. Foreman with 50+ workers.** Paged/virtualised roster sorted
exceptions-first, filters (not submitted / exceptions / ok), bulk "confirm
all without exceptions" that skips any worker with a missing submission or
an open exception; server query by `siteId + date + crewId` with an index.

**5. SO finds a worker without a hard hat despite a self-check.** SO
creates a verification with a PPE finding naming the worker and item.

**6. SO records the discrepancy.** The finding is linked to the worker's
check (declared `worn`) → discrepancy metric; immediate action ("worker
stopped until fitted"); CA requested if a supply issue (assigned by
operational management); follow-up verification closes it. No earlier
record is edited.

**7. Worker reports an exposed cable.** Hazard report from the phone, no
approval needed; `immediateDanger` asked first; routed to Foreman + SM,
visible to SO.

**8. Foreman/SM assigns a CA.** Hazard `actionAssigned`; CA with evidence
policy (photo optional for routine; required for electrical isolation if
configured — D-8).

**9. Corrective-action verification.** The ordinary CA verifier follows
D-7; SO-only verification of all ordinary actions is not hard-coded. Stop
Work blocking CAs are independently verified before the SO authorises
resumption. Nobody verifies their own work.

**10. Immediate hazard → Stop Work.** Answering "Is anyone in immediate
danger? Yes" offers Stop Work as the primary action; the hazard report
links the Stop Work event.

**11. Video + short description + acknowledgement, no 80% quiz.** Lesson
version with `assessmentRequired: false`; completion = playback evidence +
explicit acknowledgement; no quiz shown.

**12. Content approver approves, SM confirms relevance.** Version
`pendingContentApproval → contentApproved` by the holder of
`approveSafetyLearningContent`; becomes mandatory at Rosslyn only after
the Rosslyn SM's `siteConfirmations.rosslyn`; other sites need their own
confirmation.

**13. Historical PPE check and acknowledgement available.** Both
immutable, keyed by worker/date/version, with plan/AHA revision
references; visible to SM/SO and the worker's own history; exportable to
PDF.

---

## Q. Summary for decision-makers

**Most significant architectural changes**

1. Versioned spine Plan → AHA → Requirement → Lesson, with every evidence
   record pinned to revisions.
2. Server-computed readiness from separate, immutable evidence records;
   Safety Officer verification is assurance, not a universal daily gate.
3. Schedule of Works as a new core entity replacing undated activity
   assignment; generic AHA sections do not schedule work and N/A stays N/A.
4. Three-level assurance (declaration / Foreman confirmation / SO
   verification) and first-class Stop Work; only the Safety Officer
   authorises resumption, at every severity level, after independent
   verification of blocking actions.
5. Claims-based security with real Storage tenant isolation; distinct
   organisation-wide Site Manager management and Safety Officer safety
   scopes.
6. AI as a citation-verified drafting assistant inside human approval.
7. Server-side reporting with an occurrence ledger for honest
   denominators.

**Reusable:** callable/rules authorisation pattern; Daily Safety
Meetings; Pre-Start (extended); AHAs (extended); hazards/CAs/incidents/
inspections; learning upload/publish pipeline and player; daily learning
plan UX; notifications + push; offline outbox; PDFs; Phase 1/2 Safety
Officer governance; test infrastructure.

**Needs substantial redesign:** Safety Requirements (replace), learning
versioning/approval, activities/assignments → schedule, readiness, Safety
Officer write model, removal of the `managedBy` fallback, notifications
(jobs, email, timezone), analytics (server rollups), hazard report
visibility, audit.

**Security issues requiring attention:** L.6 items 1–11 (item 8 resolved
by design), with Storage isolation (1–2) as the first milestone.

**Recommended implementation sequence:** M0 → M1 → M2 → (M3, M4, M5 in
parallel) → M6 → M7 → M8 → M9 → M10 → M11 → M12.

---

## R. v2 change log

**v2 (product-owner revision, 2026-11-24)**

- Applied product-owner corrections throughout the proposal body rather
  than leaving them only in a review register.
- Confirmed Site Manager cross-project management scope (D-1); kept it
  distinct from Safety Officer cross-project safety oversight.
- Replaced the proposed fifth operational role with the narrowly scoped
  `approveSafetyLearningContent` capability; named holder and backup
  remain open (D-2).
- Made the Safety Officer the sole Stop Work resumption authoriser at every
  severity level; blocking corrective actions require independent
  verification. The Site Manager coordinates but cannot authorise restart.
- Separated worker readiness from Safety Officer assurance; no universal
  daily Safety Officer verification gate.
- Removed automatic PPE exclusion and universal PPE assumptions (D-6
  open); ordinary corrective-action verifier policy remains D-7.
- Clarified worker onboarding: registration → Foreman membership approval
  → separate crew/activity assignment.
- Clarified that the Schedule of Works determines scheduled activities;
  generic AHA headings do not schedule work, and N/A remains N/A.
- Recast 60–120 seconds as a validation target, not a fixed video rule.
- Replaced email `delivered` claims with provider-accurate states.
- Consolidated open questions into D-1–D-23; D-1 marked confirmed.

**v2 consistency corrections (2026-11-24)**

- **D-1 applied throughout:** removed "add Site-Manager site scope" (C #2);
  Site Manager scope changed from **S** to **O** in §G (including Reports:
  all JV sites); L.1 claims carry site lists only for Foreman/Worker; L.3,
  L.5, L.6 #5–6, M2 and P.1-1 rewritten for organisation-scoped Site
  Manager authority via active membership without `managedBy`; Q no longer
  lists Site Manager scoping as a redesign.
- **D-6 and D-11 kept open:** H.6 readiness rule restored to the reviewed
  wording (PPE effect → D-6; attendance gate → D-11; SO verification is
  assurance, not a universal prerequisite); A.4 #2 aligned.
- **D-7 kept open:** H.10 no longer encodes a default verifier; only the
  fixed Stop Work rule remains. E.2, G, P.1-10, P.2-6 and P.2-9 aligned.
- **Safety Officer never a remediation assignee:** L.6 #8 marked resolved
  by design; E.2 corrective-action row and G aligned.
- **Content approver access:** L.3 restricted to lesson drafts, cited
  sources, review history and approval records; H.5 and I.6 #5 refer to
  the `approveSafetyLearningContent` holder instead of "PM"; I.5 option C
  aligned.
- **Decision references renumbered** to the D-1–D-23 register: DOCX
  (I.2) → D-15; languages (I.4) → D-12; Data Protection Act (I.7) → D-13;
  email provider (J) → D-14; evidence access (L.2) → D-15; plan/crew
  structure (E.2) → D-17; absence (F14) → D-16; incident/hazard SO powers
  (G) → D-21; audit (L.5) → D-22; AI targets (N, I.7) → D-19; pillars
  → D-10; photos → D-8.
- **Text repairs:** garbled I.4 duration sentence fixed; duplicated
  backoff fragment in §J removed.
- **B.5 accuracy:** current-state onboarding restored to what the code
  does (approval audited; site/activity assignment writes not audited);
  the separately audited onboarding sequence moved to F1 as target state.
- **Restored from the product-owner review** (dropped in the v2 draft):
  the AHA interpretation rule (§F, before F3); separate approval acts for
  plan/extraction/AHA (H.1); offline-capture rule (O.3 #9); unit-per-metric
  rule (K.2–K.3).

**v2 review fixes (2026-11-24, after independent review of the corrected
file)**

- **§G Inspections row:** Safety Officer inspection sign-off removed so the
  matrix matches the G.1 #3 allowlist (run inspections only); sign-off is
  not granted unless management decides otherwise.
- **K.3 Post-confirmation gap rate:** denominator corrected to all SO
  verifications after a Foreman confirmation for the same crew/day
  (previously numerator and denominator were the same set, giving 100%).
- **N, M0:** pillar definitions removed from M0 scope; D-10 stays in O.2
  and M11 pillar reporting remains gated on it.
- **F5 procedure requirements:** clarified as checked during SO
  verification where performed — not a universal pre-work gate; any
  activity-specific pre-work verification is D-6.

**Pre-circulation fixes (2026-11-24, after the final pre-commit audit)**

- **H.6:** activity-specific pre-work SO verification now references D-6
  only (previously "D-6/D-11"; D-11 is meeting attendance), matching F5
  and the D-6 register entry.
- **F7 and §J fallback:** "delivered" wording replaced with "sent", so the
  prose matches the provider-accurate email states in §J.

**P15 staging IAM package — proposed (2026-12-01)**

- Added `JVA_SAFETY_P15_GEMINI_IAM_STAGING_PACKAGE_PROPOSED.md`: proposed,
  not approved, not executed. Staging-only service account, custom roles,
  conditional bindings, deny-policy proposal, procedure, rollback,
  negative tests and approval points A1–A8. Unverified permissions are
  marked and excluded. No decision changed status; P15, G1, G2, G6, G7
  open.

**P15 extraction runtime configuration (2026-12-01)**

- Code only: `AI_EXTRACTION_SERVICE_ACCOUNT` and
  `AI_EXTRACTION_FUNCTION_REGION` deploy parameters on
  `runSafetyPlanAiExtraction`; prerequisites in `FIRESTORE_DATA_MODEL.md`
  §1B-AI. No account, IAM, API or deployment change; P15, G1, G6, G7 open.

**P6 document scope and region validation (2026-12-01)**

- §S.5.4 and `FIRESTORE_DATA_MODEL.md` §1B-AI: permitted document roles
  and the eligible-region allowlist with a formal approval reference. No
  decision changed status; G6, G7, P15 and the region choice remain open.

**Legacy learning and manual-activity retirement (2026-12-02)**

- Owner's product direction: Admin uploads the approved Safety Plan and
  AHA → Gemini proposes work packages, activities, hazards and controls →
  humans review and adopt → adopted activities drive site operations,
  briefings, meetings, PPE checks, inspections, hazards, corrective
  actions and Stop Work. Accordingly the standalone Safety Learning module
  and the manual-activity meeting / pre-start paths were retired from the
  code (server, app, routes, dashboards, reports, analytics, tests). The
  uploaded-video workflow and its approval process are retained; old risk
  assessments stay under the G5 archive process; the meeting-point library
  is preserved pending review. Production data is untouched; the cleanup
  is proposed in `JVA_SAFETY_LEGACY_CLEANUP_MANIFEST.md` and needs separate
  approval. No decision-register entry changed status.

**R4/P5 Safety Learning and Daily Briefings completion (2026-12-02)**

- Implemented locally (emulator-tested, not deployed); see
  `FIRESTORE_DATA_MODEL.md` §6C. Governance applied as instructed by the
  owner in the 2026-12-01 implementation brief: video separation of
  duties (another Admin records the decision), alternative briefing
  permitted even when a video exists, attendance independent of learning
  with the legacy learning gates removed "as part of the approved D7
  transition", and Site Manager return-for-correction with immutable
  submissions. No decision-register entry changed status here.
- Meeting identity per SHIFT or per CREW under one Foreman: not
  implemented — D-17 was later CLOSED (2026-12-02, §O.3) keeping one routine
  meeting per site, Foreman and day (the platform has no shift or crew
  entity). Meetings remain one per site, Foreman and day.

**P5 schedule-to-field link (2026-12-01)**

- Added §S.5.5 and the P5 status in §S.5.1: field operations now read the
  issued schedule, record-only. No decision changed status (D-6, D-11, D7
  open); enforcement remains outstanding.

**P6 Gemini extraction (2026-12-01)**

- Owner chose Google Gemini as the D15 provider; recorded in §S.6.2 with
  the data-protection part still open. Added §S.5.4 and the P6 status in
  §S.5.1. G6 and G7 remain unmet; nothing is transmitted.

**P2a acceptance corrections (2026-12-01)**

- §S.5.3 updated after the P2a acceptance audit: Q9 completed for
  directly named recipients (Admin excluded), fair bounded retry sweep,
  aggregate `deviceCount`/`failedCount`, and the confirmed limits
  (aggregate status, at-least-once retry, unvalidated identifier
  compatibility, device time). No §S.6 decision changed status.

**P2a notification pipeline infrastructure (2026-12-01)**

- Added §S.5.3 and the P2a status in §S.5.1 (implemented locally,
  emulator-tested, not deployed). Q8, Q9 and Q10 applied as approved; no
  §S.6 decision changed status — D8–D12, D17 and M1 remain unresolved.

**P1 audit corrections (2026-12-01)**

- Added §S.2 #16 (approved clarification: historical entries) and the
  plan-version safety-net rule in §S.3.3. No other decision changed.

**P1 decisions (2026-12-01)**

- The owner approved D1, D2 and D5 for P1 (§S.2 #13–#15); §S.3.2, §S.3.3,
  §S.5.1, §S.6 and §S.9 updated. D3, D4 and C1 remain unresolved.

**Methodology update (2026-12, documentation only)**

- Added Section S: operational methodology for weekly Safety Officer
  coordination, Risk Assessments inside the Safety Plan package,
  notifications and conditional YouTube Shorts; revised roadmap with
  mandatory release gates; decision register; audit-based change summary
  and information still needed — all revised against the R1–R4 evidence
  audit (§S.1). Added precedence notes at the top and in §N and §O.
  No decision approved; no code, tests, configuration or Firebase
  resources changed.

---

## S. Operational methodology update after R1–R4 (2026-12), revised against the R1–R4 evidence audit

**Status: METHODOLOGY PROPOSAL — documentation only.** Nothing in this
section approves an open decision, implements a feature, or authorises
staging, production, deployment, archival or any change to `managedBy`.
Approved (established) decisions are listed in §S.2 and are not reopened;
everything in §S.6.2 is **unresolved** until JV management decides it.

**Precedence.** The R1–R4 platform as implemented and documented in
`FIRESTORE_DATA_MODEL.md` §1A–§1D, and the owner decisions recorded there,
supersede any conflicting text in Sections D–O of this v2 draft. For
sequencing, §S.5 supersedes the M0–M12 milestones of §N. §O's D-n register
remains the reference for the items it still governs; §S.6.3 maps it to the
methodology register below. The D2 Storage decision record (Revision 5
accepted baseline; later revisions) is referenced, never changed, here.

**Audit basis.** "AUD-xn" refers to the read-only *R1–R4 evidence audit*
(2026-12-01). Its findings are reproduced in §S.1 so every citation here
resolves inside the repository.

### S.1 Audit findings used as the baseline

Status key: **IT** implemented and tested (local emulators) · **I**
implemented, not adequately tested · **D** documented, not implemented ·
**P** proposed · **U** unknown/unverified. Emulator tests prove local
behaviour only — never production security or external-provider behaviour.

| ID | Finding | Evidence | Status |
|---|---|---|---|
| AUD-A1 | `verification.siteSafety` exists and is held by the Safety Officer only; `admin` holds no capability | `functions/src/permissions.ts` `ROLE_CAPABILITY_IDS`, `ROLE_CAPABILITIES` | IT |
| AUD-A2 | It currently gates: Safety Plan item verification/review (`requirePlanSafetyOfficer`, `requireAdminOrSafetyOfficer` in `safety_plan_callable.ts`), plan file reads (`readSafetyPlanDocumentChunk`), make-safe review (`requireOverseer` in `schedule_callable.ts`), R4 oversight (`isOfficer` in `video_callable.ts`) | same files | IT |
| AUD-A3 | An independent review can be recorded on a schedule entry without scheduling/issuing authority — precedent `reviewMakeSafeEntry` (entry field + `history` + `audit_logs`, authorises nothing); scheduling/issuing require `requireScheduler` (organisation operational scope), which a Safety Officer never has | `schedule_callable.ts`; `functions/test/schedule_callable.test.js` | IT |
| AUD-A4 | **Clearance is computed and displayed only.** `entryStatus` is the single calculation, returned by `getScheduledActivityStatus` and `getScheduleWeekView`; no other server path or field workflow consumes it; legacy meetings and pre-start checks never consult R3 clearance or briefing requirements | search of `functions/src`, `lib` for `entryStatus`/`executable` | IT (display), no enforcement |
| AUD-A5 | A new entry-level block can be added inside `entryStatus` without weakening existing blocks (`BLOCK_MESSAGES`, `schedule_model.ts`) | code | P |
| AUD-A6 | **Two "changed" definitions:** R3 `changedActivities` (new / `correctionCount > 0` / withdrawn; `correctionCount` reset to 0 and ids kept when an amendment copies items) vs R4 `activityContentHash` (text content) | `schedule_model.ts`; `safety_plan_callable.ts` (amendment copy); `video_model.ts` | IT (each), inconsistent |
| AUD-A7 | Schedule children other than `entries`/`history` are client-denied by default; crews can read entry fields (`isScheduleReader`) | `firestore.rules` `match /work_schedules/{scheduleId}` | IT |
| AUD-B1 | Legacy `risk_assessments`: `risk_assessment_callable.ts` (`save`/`accept`/`revise`/`discardRiskAssessmentDraft`, Site Manager only via `requireManager`); no specific rule (organisation catch-all read; writes denied); app `lib/features/risk_assessments/**` incl. `standard_ahas.dart`, `general_ahas.dart`, `aha_pdf.dart` | code; `functions/test/risk_assessment_callable.test.js` | IT |
| AUD-B2 | R3/R4 never read legacy records | `schedule_*.ts`, `video_*.ts`, `briefing_satisfaction.ts` | I (no regression test) |
| AUD-B3 | **Full legacy consumer list:** meeting completion gate `activitiesNeedingAha` and `requireAcceptedAhasAtSite` (`daily_safety_meeting_callable.ts`); `meeting_point_suggestions.ts`; `onRiskAssessmentCreated` trigger, `riskAssessment` notification type and push route; dashboard `whats_due.dart`, `whats_due_card.dart`; RA screens and `aha_pdf.dart`; `firestore_paths.dart`. Legacy meetings use the legacy `activities` collection, which nobody can add to since R2 | code | IT/I |
| AUD-B4 | A full write freeze would remove the only way to revise a wrong accepted legacy AHA (no withdraw path exists); an activity with no applicable accepted AHA "needs nothing", so a CREATION freeze cannot block meeting completion | `activitiesNeedingAha`; `reviseRiskAssessment` | analysis |
| AUD-B5 | R2 `DOCUMENT_ROLES` = `safetyPlan, appendix, aha, drawing, approvalEvidence, other` — **no `riskAssessment` role; `aha` exists** | `safety_plan_model.ts` | IT |
| AUD-B6 | R2 provides immutable revisions, citations, `corrections`, independent verification (`assertIndependentVerifier(officer.uid, [item.createdBy, item.lastCorrectedBy])`), issues (incl. AI-origin via `recordAiSafetyPlanFindings`, issues only), materiality (`determineSafetyPlanAmendmentImpact`), evidence (`recordSafetyPlanApprovalEvidence`), publication | `safety_plan_callable.ts`, `safety_plan_document_callable.ts`, tests | IT |
| AUD-B7 | No PDF/OCR/AI/email/SMS dependency exists | `functions/package.json` | — |
| AUD-C1 | Notifications: `notifications` collection (server-created via `createNotification`; read own only); triggers serve legacy/pre-restructure modules; direct callers are meetings, pre-start and R1 Stop Work; **R2–R4 send none** | `notification_callable.ts`, `notification_triggers.ts` | IT |
| AUD-C2 | `sendPush` (`sendEachForMulticast`) returns `successCount`, prunes dead tokens, **stores no per-message record** | `push_callable.ts` | IT |
| AUD-C3 | **No notification preferences; no server-side retry**; `sendDailyReminders` is organisation-wide 06:00 Africa/Nairobi | code | IT |
| AUD-C4 | Admin excluded from operational recipients (`managersOf`); **Stop Work recipients are Safety Officers, Site Managers and the site's Foremen — not Workers** (`stopWorkRecipients`) | `notification_triggers.ts`, `stop_work_callable.ts` | I |
| AUD-C5 | Registration captures name, email, phone; **phone is client-written and self-editable** (profile rules), trimmed only; **no email or phone verification** | `register_screen.dart`; `firestore.rules` profile rules | IT |
| AUD-C6 | Offline: `Outbox` (callables incl. R4 playback/acknowledgements), Firestore persistence, fixed-id dedupe, Android `safety_alerts` default-sound channel, web `requireInteraction` for urgent; `markNotificationRead` not via outbox | `outbox.dart`, `main.dart`, `push_callable.ts` | IT |
| AUD-C7 | `briefing_satisfaction.ts` reads no notification data | code | I (no explicit test) |
| AUD-D1 | **Legacy YouTube:** opened externally, worker then self-taps "I've Watched" (`learning_detail_screen.dart`, `video_source.dart`) — link-open plus self-tap | code | IT |
| AUD-D2 | R4 playback record `${versionId}_${language}_${uid}`, `methods self/assisted`; versions carry hosted `languages{…}` only | `video_callable.ts` | IT |
| AUD-D3 | Platforms present: android, web, ios, windows, macos, linux; supported: Android APK + web (iPhone deferred); `video_player` only, no WebView/YouTube package | repo, `pubspec.yaml` | — |
| AUD-D4 | YouTube embedding/IFrame API/WebView feasibility | none | U |
| AUD-G1 | Admin denied operational and worker-evidence callables (81 cases incl. R3/R4 and concerns); R3/R4 rules tests | `admin_operational_denial_callable.test.js`, `firestore.rules.test.js` | IT (emulator) |
| AUD-G2 | Acknowledgements are personal (caller uid; assisted requires `verifyIdToken`, uid match, sign-in under 10 minutes) | `video_callable.ts` `requireWorkerConfirmation`; tests | IT (emulator) |
| AUD-G3 | Several people holding the Safety Officer role: no uniqueness constraint found, **no test** | code | U |
| AUD-G4 | P15 (IAM) open, high priority; R3's four indexes undeployed; R4 create-only Storage not enforced by the emulator | D2 record Rev 6; `FIRESTORE_DATA_MODEL.md` §1C, §1D | D |

### S.2 Established decisions (approved; not reopened)

Recorded from the owner's instructions during R0–R4 and implemented in
`FIRESTORE_DATA_MODEL.md` §1A–§1D:

1. Exactly five roles — Admin, Site Manager, Safety Officer, Foreman,
   Worker; no other role, membership type or organisation-only category.
2. Admin: system administration plus content governance only; no
   operational safety access and no access to worker learning evidence or
   learning concerns (§1A, §1D).
3. Site Manager: cross-project operational scope (D-1); sole scheduler and
   issuer of the weekly schedule (§1C).
4. Safety Officer: independent cross-project safety oversight; **sole
   authority to authorise Stop Work resumption, at every severity**;
   Foreman and/or Safety Officer record stops (§1A).
5. Safety Plans: Admin uploads after external joint CEO/Project Manager +
   Quality Analyst approval and records the evidence; amendments — the
   Safety Officer alone determines materiality (AI advisory only); material
   amendments need external joint approval evidence before activation;
   non-material need none (§1B).
6. Sites and activities derive only from published plans; no manual
   activity creation (§1B).
7. Video content: in-person review by EITHER the CEO/Project Manager OR the
   Quality Analyst; an active Admin records the formal decision (reviewer,
   capacity, date/time for both outcomes; rejection reason); no reviewer
   role or capability (§1D).
8. Learning is video-only; an in-person activity-specific briefing for
   anyone who has not watched the required video, with the person's own
   separate acknowledgement — no video marked watched; the video stays due
   (§1D).
9. Assisted recording uses the worker's own fresh sign-in; nobody
   acknowledges for another (§1D).
10. D2 Storage Revision 5 is the accepted baseline; M1a local only;
    staging, archive and production access unauthorised; `managedBy` is
    removed only after membership-based access is proven.
11. Four-pillar reporting is deferred pending the Quality Analyst's
    definitions.
12. AI never invents safety content, approves, verifies or decides whether
    work is safe.

**Approved by the owner on 2026-12-01 for P1** (see §S.6.1):

13. **D1 — Clearance.** Each NORMAL schedule entry displays as not cleared
    until its Safety Officer review is complete and it has no open blocking
    finding. Issuing the weekly schedule is unaffected. In P1 this is a
    DISPLAYED status only; field enforcement remains for Readiness / Field
    Operations (P4–P5).
14. **D2 — Re-review.** The review re-opens when EITHER R3 `changedActivity`
    OR the R4 content fingerprint indicates a relevant change. Crew, day and
    sequence changes alone do not re-open it. If a confirmed video is
    withdrawn or superseded, its confirmation is marked stale and the entry
    returns to the Safety Officer's review queue; this does not by itself
    block clearance.
15. **D5 — Finding ownership and closure.** The Site Manager responds to
    operational findings; the Admin responds to learning-content findings;
    only a Safety Officer may close a finding.
16. **P1 clarification — historical entries (approved 2026-12-01, P1 audit
    corrections).** The review clearance reasons apply only to NORMAL
    entries with `status === "scheduled"` in the current or a future
    site-local week (the site's time zone and the existing R3 week
    boundary). Completed, cancelled, needs-replanning and other
    non-scheduled entries, and entries of past weeks, carry no review
    requirement; new reviews and new findings are refused for past weeks.
    Existing review and finding records are preserved and stay readable
    under existing permissions.

### S.3 Methodology and architecture

#### S.3.1 Role boundaries for the changes below

| Role | In these workflows | Never |
|---|---|---|
| Admin | Uploads plan and Risk Assessment documents; adopts/edits/rejects AI proposals; manages video content and publication through §S.2 #7; reads Safety-Officer-authored *content issues* (no worker identity) | Operational records, worker evidence, learning concerns, operational notifications, scheduling |
| Site Manager | Prepares, changes and issues the week; acts on findings that concern the schedule | Records safety reviews or confirmations; authors Risk Assessment requirements; resumes Stop Work |
| Safety Officer | Reviews scheduled entries' safety coverage, confirms applicable approved content, raises and closes findings, verifies items, decides materiality, resumes Stop Work (existing) | Schedules, reorders, cancels or issues work; approves video content; publishes |
| Foreman / Worker | Unchanged (briefings, acknowledgements, Stop Work recording by Foreman) | — |

The weekly review grants **no** Stop Work power and does not affect the
Safety-Officer-only resumption rule; Stop Work checks remain the separate
`stopWork.*` capabilities (AUD-A1).

#### S.3.2 Weekly Safety Officer coordination

- **Separation (AUD-A3).** Scheduling and issuing stay behind
  `requireScheduler`. The Safety Officer's review, confirmations and
  findings are separate records written by Safety-Officer-only callables
  gated on the existing `verification.siteSafety` (AUD-A1/A2) — following
  the make-safe review precedent: entry field + `history` + `audit_logs`
  in one transaction, authorising nothing.
- **Unit of review: the individual normal entry**, never the whole week or
  site. Urgent make-safe entries keep their existing after-the-fact review.
- **Interim status — stated honestly (AUD-A4).** A missing review or an
  open blocking finding would add a reason inside the existing `entryStatus`
  calculation (AUD-A5), so the entry is *displayed* as not cleared. Until
  Readiness / Field Operations consumes `entryStatus`, **nothing prevents
  work in the field** — exactly as for today's R3 blocks and outstanding
  briefings. No second or competing clearance calculation is to be built.
- **Issuing is unaffected (D1, approved 2026-12-01, §S.2 #13).** Review
  applies per normal entry; the Site Manager keeps issuing.
- **Records protected from clients (AUD-A7).** Findings text lives in a
  separate subcollection served by callables (entry fields are visible to
  crews); every write audited; all client writes denied.
- **Content problems reach the Admin** as Safety-Officer-authored content
  issues (content only, no worker identity), consistent with §S.2 #2.

#### S.3.3 Change classification and video confirmation

| Kind of change | Signals available today | Effect on Safety Officer review (D2, approved 2026-12-01, §S.2 #14) |
|---|---|---|
| Changed activity or safety requirement (new activity entry; or a new baseline changes the activity, its AHAs, hazards or controls) | R3 `changedActivity` (metadata) and/or R4 `activityContentHash` differs (AUD-A6) | Re-open review for that entry when **either** signal indicates change (conservative union); neither definition itself is changed |
| Unchanged activity carried forward to a new plan version | R3 `carriedForward` **and** fingerprint unchanged | No re-review; prior review stands |
| Crew, day or sequence change | R3 entry history (reasons required once issued) | No re-review; R3 already creates a briefing requirement for each added person |
| Changed or withdrawn learning video (new version published, withdrawn, review-required flag) | R4 video status, `reviewRequired` | A withdrawn or superseded confirmed video makes the confirmation *stale* and returns the entry to the Safety Officer's queue; stale does not by itself block clearance |

**Plan-version safety net.** A review only counts for the plan baseline
version against which it was completed or explicitly carried forward. A
mismatch is treated as awaiting Safety Officer review. (Neither R3
`changedActivity` nor the R4 fingerprint is changed by this.)

**Operational confirmation ≠ content approval.** The Safety Officer's
confirmation records which already-approved version and languages apply to
an entry (or that the in-person briefing route applies); it never changes a
video's status. Content approval remains §S.2 #7.

#### S.3.4 Risk Assessments inside the Safety Plan package

**Architecture (unchanged in substance).** Risk Assessment documents are
part of the Safety Plan source package; their content becomes ordinary plan
items (activity → AHA → hazard → control, PPE = `ppe` controls) with
verbatim source text and page citations; nothing becomes operational except
through publication. No separate safety-requirements system and no second
approval regime.

**Document role (AUD-B5).** R2 has an `aha` role and no `riskAssessment`
role. Whether a distinct role is needed is **not assumed**: it depends on
whether JV's Risk Assessments are the same documents as the Safety Plan's
AHAs (§S.8 #1–#3). If needed, it is a validation-list and picker change.

**The six flows, on existing R2 machinery (AUD-B6):**
1. *Initial RA in a plan package.* Admin uploads to the plan version's
   draft (chunked, SHA-256, create-only); items are transcribed or adopted
   from AI proposals; missing/ambiguous source → `gap`/`ambiguity` issue.
2. *Operational availability.* Only via publication: Safety Officer
   verifies every item (never one they created or corrected —
   `assertIndependentVerifier`), completes the review; original-plan
   external evidence recorded; Admin publishes; R3/R4 consume the baseline.
3. *New RA after publication.* An amendment version (unchanged items keep
   verification); same steps; Safety Officer determines materiality.
4. *Revised/replaced RA.* New document revision in an amendment draft →
   citing items `citationOutdated` and unverified (with dependents);
   corrected, withdrawn or added; re-verified.
5. *Materiality.* `determineSafetyPlanAmendmentImpact`, Safety Officer only.
6. *Material change.* `substantiveAmendment` evidence before publication.

**AI extraction (P — AUD-B6/B7).** AI output is a *proposal* in a separate
record (page, excerpt, model, prompt version, confidence); the Admin adopts
(as an ordinary unverified item with the Admin as `createdBy`), edits or
rejects it; the Safety Officer verifies items. AI never creates verified or
approved items, fills gaps or decides materiality. Extracted page text is
kept server-side. **Local development uses a fake provider and synthetic
documents only; no real Safety Plan or Risk Assessment is sent to any
external provider until provider, privacy and security approval (D15, G6,
G7).**

**Legacy `risk_assessments` (AUD-B1–B4) — proposed controlled
transition; nothing is active or changed today.**
- *Consumers to protect:* meeting completion and accepted-AHA checks,
  meeting-point suggestions, notification trigger/type/route, dashboard
  "what's due", RA screens and PDF output (AUD-B3).
- *Proposed step 1 (with the Risk Assessment phase):* a **creation freeze**
  (no new legacy drafts) plus a **controlled correction/withdrawal path**
  for a wrong accepted legacy AHA, so meetings never show uncorrectable
  content. Not a full write freeze (AUD-B4). Decision D7.
- *Proposed step 2 (Field Operations):* redesigned meetings use baseline
  items; legacy consumers retired.
- *Proposed step 3 (Cutover):* archive under the approved archive process,
  after gate G5.
- Required before step 1: a regression test that R3/R4 read no legacy
  records (AUD-B2) and tests that meeting completion is unaffected.

#### S.3.5 Notifications

**Current state (AUD-C1–C6).** R2–R4 send no notifications; FCM sends
create no per-message record; no preferences; no server retry; phone
client-editable and unverified; no email verification; Workers are not
Stop Work recipients; reminders are organisation-wide 06:00 Nairobi.

**Seven separate facts — never merged, never inferred from each other:**
1. notification created in-app (a record exists);
2. push submitted to FCM (message id; FCM gives no per-message delivery
   receipt);
3. provider delivery evidence, where available (email: accepted /
   delivered to the receiving mail server / bounced / complained, via
   signed webhooks; SMS: carrier delivery report, coverage varies);
4. notification opened (recorded by the app);
5. link/action clicked (recorded by the app);
6. video playback (R4 `video_playback`);
7. personal acknowledgement (R4 video or briefing acknowledgement).

Only 6 + 7 can contribute to a briefing requirement, through the existing
R4 rules (AUD-C7). **An open or click never satisfies a learning
requirement**; an explicit regression test is required.

**Proposed pipeline (P).** Domain event (dedupe key) → recipients resolved
from the existing visibility rules (Admin: system notifications only) →
per recipient × channel delivery record (attempts, back-off, dead-letter,
provider status) → audit. Channel adapters with **local stubs**; per-site
time-zone reminders; preferences.

**Recommended channel use** — subject to D9 (unresolved):

| Event | In-app | Push | Email | SMS |
|---|---|---|---|---|
| Stop Work at your site — current recipients (Safety Officers, Site Managers, site Foremen) | ✓ | ✓ urgent | — | ✓ |
| Stop Work to Workers at the site | **only if M1 approves** | | | |
| Your outstanding briefing for upcoming work | ✓ | ✓ | — | optional |
| Week issued / material change affecting you | ✓ | ✓ | — | — |
| Safety review requested / completed / findings | ✓ | ✓ | ✓ | — |
| Content issue (Admin) | ✓ | — | ✓ | — |
| Concern answered; corrective actions | ✓ | ✓ | managers' digest | — |
| Daily meeting / pre-start | after Field Operations | | | |

**Registration (changes only).** Normalise phone to E.164 (`+254…`);
server-set `phoneVerified`, **reset server-side whenever the
client-editable phone changes** (AUD-C5); SMS only to verified numbers;
email verification before email notifications; recorded consent and
notice; SMS opt-out. Wording and retention: D17.

**Offline (AUD-C6).** Preserve the outbox, persistence, fixed-id dedupe,
the gentle Android channel and web urgent behaviour. New client actions
that must be idempotent and outbox-capable: open/click records, preference
changes, and (as in R4) playback and acknowledgements. Server sends are
idempotent by event dedupe key.

**Local vs external.** Locally buildable now: pipeline, records,
preferences, open/click, stubs, normalisation, consent fields, webhook
handlers tested with signed fixtures. External (blocked): live email/SMS
(D11, D12), OTP sending (D12), privacy approval (D17, G7), and
**real-device push, which needs staging (G1)**.

#### S.3.6 External YouTube Shorts — conditional

- **Current state (AUD-D1).** Legacy YouTube support opens external links
  and accepts a self-tap; those records are **never** R4 evidence.
- **Evidence integrity (AUD-D2).** R4 evidence belongs to an exact approved
  version and its playback/acknowledgement workflow. A YouTube source would
  be a **distinct version** (`source: youtube`, absent = hosted) and never
  reuse hosted-video evidence.
- **Unverified (AUD-D4):** consistent Shorts embedding on web and Android
  WebView, IFrame Player API event adequacy, WebView maintenance,
  embedding-disabled/unavailable handling, detection of material edits
  under the same id, and tracking accuracy. Playback tracking would be
  client-reported and never proof of understanding.
- **Four separate facts:** link opened (never counts) · embedded video
  played · playback events recorded · personal acknowledgement.
- **Conditional on a separately approved, time-boxed feasibility spike
  (D13)**; governance details D14; privacy and data cost D16; Data API key
  D18. The in-person briefing route remains.

#### S.3.7 Data-model impact (all proposed; server-only writes)

| Item | Existing equivalent | New or extension | Validation | Rules | Indexes | Audit / offline / history |
|---|---|---|---|---|---|---|
| Entry `safetyReview`, `videoConfirmation` | `makeSafeReview` on entries | Extension of `entries` | Safety Officer only; entry `scheduled`, normal; version must be published and cover the activity | Writes already denied; fields visible to crews (acceptable: status only) | Collection-group `entries` (`organizationId`, `safetyReview.status`) for the review queue | History + audit per write; server-only; older entries without the field read as "not reviewed" — must not be shown as failed |
| `work_schedules/{id}/safety_findings/{id}` | none | New | kind, severity, entry/activity exist; Safety Officer closes | Default-denied child (AUD-A7) — keep; rules test | Per-schedule queries single-field | Audit; never deleted |
| New `entryStatus` reasons | `BLOCK_MESSAGES` | Extension | — | — | — | Displayed only until P4–P5 |
| Learning content issues | none | New collection | Safety Officer author; no worker data | Server-only; Admin/Safety Officer via callables | small | Audit |
| Document role (if needed) | `aha` role | Extension of `DOCUMENT_ROLES` | template-dependent | none | none | Existing revisions unaffected |
| Page text, proposals, extraction runs | `recordAiSafetyPlanFindings` (issues only) | New | proposals never verified/approved | Server-only (under `safety_plans/**` rules) | per-version queries | Proposals kept with outcome; adoption audited |
| Rating fields | free-text `riskRating` | Extension, **after JV's template** | template-dependent | — | — | Old items keep text only |
| Legacy RA correction/withdrawal path | `reviseRiskAssessment` | Extension (D7) | Site Manager, as today | none | none | Audited; historical meetings keep `ahaIds` |
| Notification events / deliveries / preferences / open-click | `notifications`, `push_tokens` | New (+ fields on `notifications`) | recipient visibility; provider signatures | Server-only; own-read as today | Sweep (`status`, `nextAttemptAt`) | Audited; dedupe keys; outbox for client actions |
| Phone/email verification and consent | profile `phone` | Extension | E.164; server-set flags | Profile rules: flags not client-writable | none | Flag reset on phone change |
| Video version `source`/`external` (conditional) | hosted `languages` | Extension | spike-dependent | Server-only (existing) | none | Absent `source` = hosted; legacy YouTube records excluded |

### S.4 Dependency map

```
Safety Plan package (S.2 #5 governance)
  └─ Risk Assessment documents (inside the package; D6/D7)
       AI proposals (local/synthetic until D15+G6+G7) ─► Admin adopts ─► unverified items
       ─► Safety Officer verifies; gaps flagged; materiality; external evidence if material
  ▼
Published baseline (activity → AHA → hazard → control/PPE)
  ├─► R3 schedule (Site Manager prepares/issues)
  │     └─ Safety Officer entry review + video confirmation + findings (P1)
  │          └─ content issues ─► Admin ─► new video version (S.2 #7)
  ├─► R4 content: hosted | YouTube (only after D13 spike + approvals)
  ▼
entryStatus — single clearance calculation (displayed today, AUD-A4)
  ▼
Briefing requirements ◄── own video acknowledgement (after playback)
                     ◄── own in-person briefing acknowledgement
  ▼
Readiness / Field Operations (P4–P5, MANDATORY) ── the first point where
  clearance is ENFORCED in the field (meetings, pre-start, Foreman confirmation)
  ▼
Notifications (P2): created ≠ submitted ≠ delivered ≠ opened ≠ clicked ≠ played ≠ acknowledged
  ▼
Assurance · Reporting (four pillars deferred) · Cutover
Release gates G1–G8 apply to every release, independent of feature order.
```

### S.5 Roadmap

#### S.5.1 Feature phases

| Phase | Scope | Proceeds locally (emulators, stubs, synthetic data) | Blocked by management decisions | Blocked by provider / privacy / staging |
|---|---|---|---|---|
| **P1** Weekly safety coordination (new) — *implemented locally 2026-12-01, emulator-tested, not deployed (`FIRESTORE_DATA_MODEL.md` §1E)* | Entry review, video confirmation, findings, content issues, new `entryStatus` reasons — **displayed status only until P4–P5** | Yes | D1, D2, D5 approved 2026-12-01. D3, D4 and C1 remain open and do not block P1: no absence cover, deadlines or roster assumptions are implemented | — |
| **P2** Notification core (brought forward from R7) — *P2a (infrastructure) implemented locally 2026-12-01, emulator-tested, not deployed (§S.5.3); P2b not started* | Pipeline, records, preferences, open/click, stubs, registration changes, per-site reminders, existing triggers migrated | Yes | D8, D9, D10, D17, M1 | Live email D11; live SMS/OTP D12; privacy D17 + G7; **real-device push G1** |
| **P3** Risk Assessments in the plan package (manual path) + legacy step 1 | Flows 1–6; role decision; rating fields after template; creation freeze **plus** correction/withdrawal path; regression tests (AUD-B2) | Yes (after template) | D6, D7 | — |
| **P4** Readiness (old R5) — **mandatory, not postponed** | Readiness consuming `entryStatus`; legacy learning stack retirement plan | Yes | Existing open readiness decisions | — |
| **P5** Field Operations (old R6) — **mandatory, not postponed**; legacy step 2 — *schedule-to-field link implemented locally 2026-12-01, RECORD-ONLY (§S.5.5); enforcement not started* | Meetings, pre-start, Foreman confirmation ENFORCING clearance; meeting/pre-start notifications on P2 | Yes | Existing open decisions (meeting gating D-11, PPE effect D-6) — still open; nothing is enforced | — |
| **P6** AI extraction (split from R10) — *implemented locally 2026-12-01 with Gemini on Vertex AI behind a closed transmission gate; mocked-provider tested; nothing sent (§S.5.4)* | Proposals framework | Yes — mocked provider, synthetic documents only | D15 provider = Gemini (owner, 2026-12-01); data-protection arrangement still open | **G6 + G7 before any document is sent**; Vertex AI IAM grant (G6/P15) |
| **P7** YouTube Shorts (conditional) | Spike first; build only if approved | No (spike contacts YouTube) | D13, D14, D16, D18 | D13 approval to run the spike |
| **P8** Assurance (old R8) | Safety Officer verification/findings, hazard and corrective-action redesign | Yes | Existing open decision (ordinary corrective-action verifier) | — |
| **P9** Reporting (old R9) | Non-pillar reporting; **four pillars deferred pending the Quality Analyst's definitions** | Non-pillar parts | Reporting definitions | — |
| **P10** AI video generation (rest of R10) | Same governance pipeline | Framework only | Existing open decisions | Provider approval |
| **P11** Cutover (old R11); legacy step 3 | Archive verification, approved cutover, reconciliation, controlled retirement | Rehearsal on emulators only | Existing archive decisions | G1, G5, production approval |

P4 and P5 may start in parallel with P2/P3. P1's review must not be
described as field enforcement before P4–P5 ship.

#### S.5.2 Mandatory release gates (track independent of feature order)

None is satisfied; none may be marked complete on emulator tests or
documentation alone; none is authorised by this document.

| Gate | Content | Before |
|---|---|---|
| **G1** | Staging authorised and created (existing M0 prerequisites) | Any staging activity, real-device push |
| **G2** | D2 Storage: M1a deployment prerequisites (U8, live-rules check, released-build compatibility, separate approval) and **P15 IAM** (open, high priority) | Staging/production rules |
| **G3** | Staging access-control validation (Firestore + Storage rules, Admin denials, role boundaries) **including R4 create-only Storage behaviour** (not enforced by the emulator, AUD-G4) | Production |
| **G4** | Firestore indexes deployed and built: **R3's four** plus new ones | Releasing R3 and later features |
| **G5** | Backup, restore and archive verification | Cutover or any retirement/archival |
| **G6** | Provider configuration, secrets and webhook security review | Live notifications, AI |
| **G7** | Data-protection approval (contact data, AI document processing, YouTube) | Corresponding live features |
| **G8** | Production readiness: monitoring, rollback, released-build compatibility, `managedBy` safeguards (membership proof before removal) | Production |

#### S.5.3 P2a — notification pipeline infrastructure (implemented locally)

Implemented 2026-12-01 on emulators only; not deployed, not
production-ready. Detail: `FIRESTORE_DATA_MODEL.md` §7A "P2a notification
pipeline". Approved inputs: Q8 (rebuild existing paths underneath their
callers, behaviour preserved), Q9 (active membership AND active account
for every membership-based recipient helper), Q10 (phone normalisation
deferred — nothing about phones changed).

- **Records.** One server-only event per notification
  (`notification_events`, deterministic id from the dedupe key) and one
  server-only delivery per recipient per channel
  (`notification_deliveries/{eventId}_{channel}`), without contact
  details. Inbox document, fixed ids and once-only semantics unchanged
  (now enforced transactionally).
- **Adapters.** In-app and FCM push active; email and SMS inactive stubs
  with no provider or credentials (D11, D12, G6, G7 open).
- **Push and retry.** `providerAccepted` means FCM accepted the message
  for at least one device — not every device, and never receipt, display
  or viewing (G1). Status is aggregate per recipient: failed devices in a
  partially successful attempt are not retried individually;
  `deviceCount`/`failedCount` describe the latest attempt. Attempts with
  no accepted device and a transient error retry at 1 min, 5 min, 30 min,
  2 h (max 5 attempts), then `deadLettered`; permanent failures are
  `failed`. Lease-based claims stop concurrent or stale workers from
  making or overwriting the same attempt, but delivery is
  **at-least-once, not exactly-once**: a crash after FCM acceptance and
  before the outcome is recorded resends after the lease expires, and a
  final such attempt may show `deadLettered`.
- **Retry sweep.** Single-field queries only (no composite index; G4 not
  affected or satisfied); due deliveries oldest first per organisation
  (ties by id, ≤ 100), organisations interleaved round-robin, ≤ 500
  attempts and 75 s per run. Each run still reads every due-status
  delivery; a large backlog is worked through over several runs.
- **Open/click.** Created ≠ provider-accepted ≠ opened ≠ clicked ≠ read ≠
  played ≠ acknowledged. Opens/clicks are server-recorded,
  first-write-wins, Outbox-replayable telemetry; they never change read
  state and never satisfy any learning or briefing requirement
  (regression-tested, §S.3.5).
- **Recipients (Q9, completed by the acceptance corrections).** Every
  recipient — helper-selected or named directly by a record (corrective
  action assignee/assigner and reminders, Stop Work recorder on
  resumption) — needs an active membership in the organisation, a
  non-Admin role and profile, and an active account. Nobody is added.
- **Identifiers.** Organisation, recipient and fixed notification ids must
  match `[A-Za-z0-9_-]{1,128}`; compatibility with production identifiers
  is **not validated** (G1 unmet).
- **Interaction times.** Server time is authoritative; the device's
  `capturedAt` may be wrong or precede the notification (only > 24 h in
  the future is refused).
- **Not done (excluded):** preferences, muting and quiet hours (D8),
  new events (D9), Workers as Stop Work recipients (M1), reminder times
  or per-site schedules (D10 — still 06:00 Nairobi), email (D11), SMS and
  OTP (D12), email/phone verification, provider webhooks, consent and
  notice wording and retention (D17 — **unresolved**: no retention
  period, expiry or deletion), meeting/pre-start redesign, real-device
  push (G1). Gates G1, G4, G6 and G7 remain unmet.
- **Known limits.** Web push clicks (service worker) and foreground
  pop-up taps are not recorded; notifications created before P2a have no
  event and cannot record interactions; an offline interaction the server
  refuses stays failed in the Outbox until the person removes it; the
  pre-P2a notification history is untouched; D17 retention unresolved —
  no expiry or deletion.

#### S.5.5 P5 (bounded) — schedule-linked field operations (implemented locally)

Implemented 2026-12-01 on emulators; not deployed. Detail:
`FIRESTORE_DATA_MODEL.md` §6B.

- **Source of truth.** The issued R3 week: a Foreman's scheduled entries
  today, their crews and plan snapshots drive the daily meeting; a
  worker's crew entries drive their Pre-Start Check (PPE and control
  questions, briefing/Stop Work/hazard/corrective-action status).
- **Meeting.** One schedule-linked meeting per Foreman, site and day
  (deterministic id; idempotent), in the existing meeting collection and
  rules: attendance of the scheduled crew only (present / late / absent
  with notes), topics and concerns linked to an entry, plan AHAs covered
  (completion needs one per entry — the existing AHA rule on the
  baseline), supplementary briefings (a meeting record, never R4
  evidence), crew outcome.
- **Record-only.** Statuses are shown and snapshotted; nothing blocks or
  clears work. D-6 (PPE effect) and D-11 (attendance gate) remain open;
  Foreman confirmation and clearance ENFORCEMENT (the rest of P5) are not
  implemented and nothing here may be described as field enforcement.
- **Unchanged.** Legacy meetings and checks (D7 transition still open),
  Stop Work and its Safety-Officer-only resumption, independent
  verification, R4 evidence, P1 review, roles and rules.

#### S.5.4 P6 — Gemini extraction into proposals (implemented locally)

Implemented 2026-12-01 on emulators with a MOCKED provider and synthetic
documents only. Detail: `FIRESTORE_DATA_MODEL.md` §1B-AI.

- **Provider (D15, provider part).** Google Gemini, chosen by the owner,
  called through Vertex AI with the Functions service identity (no API
  key). The data-protection arrangement, region and model remain open.
- **Transmission gate.** Off unless deliberately enabled and configured,
  and never on emulators or `demo-` projects. **No document has been sent
  and none may be until G6 and G7 are cleared.**
- **Proposals, not content.** Each run writes server-only proposals with
  page citations and quoted source text; invalid output is dropped and
  reported; non-verbatim values, AI classifications and unresolved
  parents are flagged; the model's ambiguity/missing/conflict flags are
  kept. Findings become proposals for issues.
- **Human decision.** The Admin adopts (optionally correcting) or rejects
  every proposal; an adopted proposal is an ordinary UNVERIFIED item
  through the single item-creation path, with provenance. Submission for
  review is refused while any proposal is undecided. The Safety Officer
  verifies as before. AI never verifies, approves, publishes, resolves,
  fills gaps or decides materiality (§S.3.4 unchanged).
- **Scope and region (2026-12-01).** Only `safetyPlan`, `aha` and
  `appendix` documents may be sent (approval evidence and every other or
  unknown role are excluded before Storage is read and again before
  transmission). The region must be an eligible regional Vertex AI
  location (never `global`) AND carry a formal approval reference; none
  is approved yet.
- **Runtime identity (P15 code, 2026-12-01).** Only the extraction
  callable runs as a dedicated service account in a pinned region, set by
  deploy parameters with no defaults and re-validated at runtime; every
  other function is unchanged. The account, its IAM bindings and P15
  itself (Editor on the default account) remain open.
- **Not done / open.** Real Gemini calls (G6, G7, IAM); accuracy on real
  documents; DOCX; documents over 15 MB per run; amendment impact flags
  from AI (`recordAiSafetyPlanFindings` unchanged and unused); D6/D7 and
  the AHA template/risk matrix (§S.8 #1–3).

### S.6 Decision register

#### S.6.1 Approved — see §S.2 (not reopened). D1, D2 and D5 were approved by the owner on 2026-12-01 (§S.2 #13–#15); their rows below are kept for the record.

#### S.6.2 Unresolved — recommendations only, not approved (except where marked APPROVED)

| ID | Question | Recommendation | Rationale | Risks; consequences of alternatives | Phase |
|---|---|---|---|---|---|
| **D1** — **APPROVED 2026-12-01** (§S.2 #13) | Must Safety Officer review precede work, and at what level? | Per normal entry: not cleared until reviewed with no open blocking finding; issuing unaffected | Keeps issuing with the Site Manager; contains delays | Week-level gate: one late review blocks a site's week. Advisory only: unsuitable content unflagged. Either way, field effect only after P4–P5 | P1 |
| **D2** — **APPROVED 2026-12-01** (§S.2 #14) | Re-review triggers | Conservative union: re-open when R3 `changedActivity` **or** the R4 fingerprint indicates change; crew/day/sequence do not; stale video confirmation returns to the queue without blocking | Two definitions exist (AUD-A6); union never misses a real change | Union may cause some unnecessary re-reviews (identical-text corrections). Single-signal rules risk missing changes or over-triggering | P1 |
| **D3** | Safety Officer unavailable for review | Cover by another active Safety Officer (subject to C1), lead time and reminders; otherwise entries stay not cleared | No override given to the scheduler | Site Manager "proceed pending review" override: faster but moves a safety judgement to the scheduler. No cover: single point of failure | P1 |
| **D4** | Weekly cadence/lead time | Request by a fixed day/time before the week; review by a fixed time (site time zone) | Predictable workload | JV operational choice | P1 |
| **D5** — **APPROVED 2026-12-01** (§S.2 #15): Site Manager responds to operational findings, Admin to learning-content findings, only a Safety Officer closes | Who closes findings | Owner acts; only the Safety Officer closes | Independence | Owner closes: weakens the check | P1 |
| **D6** | Adopt "Risk Assessments inside the Safety Plan package" (§S.3.4) | Adopt | Single source; reuses R2 governance | Separate system: conflicting sources and a second regime. Adopting means RA changes reach the field only by amendment (Stop Work and make-safe cover urgency) | P3 |
| **D7** | Legacy transition | Creation freeze **plus** controlled correction/withdrawal path until P5; no full write freeze | Meetings keep working; wrong AHAs stay correctable (AUD-B4) | Full freeze: uncorrectable content in meetings. No freeze: new conflicting requirements authored by Site Managers | P3, P5 |
| **D8** | Non-mutable categories; quiet hours | Stop Work at your site, your outstanding briefing, material change to your schedule; quiet hours 20:00–06:00 site time except Stop Work | Reachability with gentle defaults | Fewer: missed safety information; more: fatigue | P2 |
| **D9** | Channel policy | §S.3.5 table | SMS reserved for safety-critical events | Wider SMS: cost, fatigue | P2 |
| **D10** | Reminder times | 07:00 and evening, site time zone | Original operating model | JV choice | P2 |
| **D11** | Email provider, sender domain, email verification | Choose provider; authenticated domain (SPF/DKIM/DMARC); verify emails first | Deliverability; evidence quality | Unauthenticated domain: spam; unverified addresses | P2 |
| **D12** | SMS provider, sender ID, budget, OTP method | Choose a provider with Kenyan coverage; register sender ID; budget cap; OTP via the same provider | Delivery reports; coverage | Firebase phone-auth changes sign-in; sender-ID lead time; cost scales | P2 |
| **D13** | Approve a YouTube feasibility spike | Approve a time-boxed spike (web + representative Android WebView, public test Shorts) | Feasibility is unverified (AUD-D4) | No spike: unknown risk; decline: hosted only | P7 |
| **D14** | YouTube governance details (if feasible) | §S.2 #7 unchanged plus suitability checklist, JV-approved channels, duration-mismatch block, periodic re-review | Edits under the same id are possible | Open channels / no re-review: drift | P7 |
| **D15** | AI extraction provider and data-protection arrangement | **Provider: Google Gemini — chosen by the owner 2026-12-01.** Still open: the data-protection arrangement/contract, region and model; nothing is sent until then | G6, G7 | Delay keeps AI local; manual path works | P6 |
| **D16** | YouTube privacy and mobile-data cost | Notice + acceptance, or decline (hosted only); who bears data cost | Worker data and cost | Declining removes YouTube | P7 |
| **D17** | Notification log retention; consent and notice wording | Defined retention; legally reviewed wording | Kenya Data Protection Act | Unbounded retention: exposure | P2 |
| **D18** | YouTube Data API key (only if D13 succeeds) | Not initially; oEmbed + player checks | Avoids key, quota, extra terms | Weaker server-side duration/status checks | P7 |
| **M1** | Should Workers at the site receive Stop Work notifications? (not today, AUD-C4; their visibility already allows it) | Management choice — no recommendation imposed; if yes, in-app + push, SMS per D9 | Workers are the people who must stop | Yes: wider reach, SMS cost; no: Workers rely on in-person instruction | P2 |
| **C1** | Multi-Safety-Officer coverage | **Unverified** (AUD-G3): confirm the actual roster and add a test before D3 relies on it | — | Relying on untested cover | P1 |

#### S.6.3 Mapping to §O (D-n)

| §O | Status relative to §S |
|---|---|
| D-1 | Confirmed (unchanged) |
| D-2, D-3, D-4 | Superseded by established decisions §S.2 #5, #7 (no content-approver capability; Admin records decisions after in-person review; amendment governance) |
| D-9 | Assisted capture settled (§S.2 #9); shared devices supported |
| D-10 | Deferred (§S.2 #11) |
| D-12 | English/Kiswahili per version; language gaps handled by concerns + in-person briefing (§1D) |
| D-13 | Split into D15, D16, D17 (and gate G7) |
| D-14 | Now D11 |
| D-19 | Part of D15 (AI quality on reference documents) |
| D-5, D-6, D-7, D-8, D-11, D-15–D-18, D-20–D-23 | Unchanged, still open in §O |

### S.7 Change summary — what changed because of the R1–R4 audit

| Change | Audit finding | Document section |
|---|---|---|
| Clearance described as displayed status; enforcement assigned to mandatory P4–P5; no second calculation | AUD-A4, A5 | §S.3.2, §S.5; `FIRESTORE_DATA_MODEL.md` §1C "Execution" note |
| Review recorded via Safety-Officer-only callables on the make-safe pattern; no scheduling/issuing power | AUD-A1–A3 | §S.3.1, §S.3.2 |
| Findings text kept off entry documents | AUD-A7 | §S.3.2, §S.3.7 |
| Two "changed" definitions identified; conservative union recommended (D2, unresolved) | AUD-A6 | §S.3.3; `FIRESTORE_DATA_MODEL.md` §1D note |
| Complete legacy consumer map; creation freeze plus correction/withdrawal path, not a full freeze | AUD-B1–B4 | §S.3.4; `FIRESTORE_DATA_MODEL.md` §7D note |
| "`riskAssessment` role" corrected: only `aha` exists; need depends on the template | AUD-B5 | §S.3.4 |
| AI proposals as separate records; verifier separation confirmed | AUD-B6, B7 | §S.3.4 |
| Notification current state corrected (R2–R4 none, no FCM records, no preferences/retry, Workers not Stop Work recipients, phone client-editable/unverified, no email verification) | AUD-C1–C5 | §S.3.5; `FIRESTORE_DATA_MODEL.md` "In-app notifications" note |
| Seven separate notification/learning facts; click never counts; regression test required | AUD-C7 | §S.3.5 |
| Offline behaviour preserved; idempotent client actions listed | AUD-C6 | §S.3.5 |
| M1 added; D17 placed in P2; real-device push tied to G1 | AUD-C4; report consistency | §S.5, §S.6.2 |
| Legacy YouTube completions excluded from R4 evidence; distinct YouTube versions; feasibility unverified; D18 placed in P7 | AUD-D1–D4 | §S.3.6; `FIRESTORE_DATA_MODEL.md` §1D note |
| Multi-Safety-Officer coverage marked unverified (C1) | AUD-G3 | §S.6.2 |
| Gates G1–G8 kept mandatory and unsatisfied | AUD-G4 | §S.5.2 |

### S.8 Information still needed from JV ALMA

1. Risk Assessment template(s) and representative examples (redacted
   acceptable for design; real documents only after D15/G7 for AI).
2. The risk-rating matrix: scales, combination rule, initial/residual
   ratings, acceptance thresholds.
3. How Risk Assessments relate to the Safety Plan's AHAs (same documents,
   task-level RAs, or site-condition RAs; per activity or per task).
4. Current RA practice: who prepares, signs and revises them; review
   frequency; whether they fall under the CEO/PM + QA joint approval.
5. Document formats (digital PDF, Word, scanned) and languages.
6. The Rosslyn Safety Plan or a redacted reference set (none is in the
   repository).
7. Safety Officer roster, site coverage and absence cover (D3, C1).
8. Weekly planning cadence today (D4).
9. Device and connectivity facts: share of workers with their own phones,
   shared devices, Android and WebView versions, data plans (P2, P7).
10. Communications identity: sender domain, display names, SMS sender
    name, budget owner (D11, D12).
11. Privacy inputs: data protection contact, approved notice and consent
    wording, retention policy (D16, D17).
12. YouTube: candidate Shorts/channels and intended use (D13, D14).
13. AI: preferred or prohibited providers; data-residency requirements
    (D15).
14. The Quality Analyst's four-pillar definitions (reporting stays
    deferred until then).

### S.9 Validation of this section

| Check | Result |
|---|---|
| Displayed clearance described as existing field enforcement? | No — §S.3.2, §S.4, §S.5 state it is displayed only until P4–P5 |
| Safety Officer given scheduling or issuing authority? | No — §S.3.1, §S.3.2 |
| Safety-Officer-only Stop Work resumption weakened? | No — §S.2 #4, §S.3.1 |
| Legacy Risk Assessments frozen without a safe transition? | No — proposed creation freeze plus correction/withdrawal path; nothing active (§S.3.4, D7) |
| Notification clicks treated as learning evidence? | No — §S.3.5 |
| Legacy YouTube completions treated as R4 evidence? | No — §S.3.6; `FIRESTORE_DATA_MODEL.md` §1D |
| Staging or production approval implied? | No — §S.5.2, status line |
| Four-pillar reporting finalised? | No — deferred (§S.2 #11, P9) |
| Any open decision converted to approved? | Only by the owner: D1, D2 and D5 approved 2026-12-01 (§S.2 #13–#15); all other §S.6.2 items remain unresolved |


---

*Document-only working draft. No application code, Cloud Functions,
Firestore/Storage rules, Firebase configuration, dependencies, production
data, deployments, commits or pushes were modified. The canonical v1
proposal is unchanged. This proposal is not approved for implementation.*
