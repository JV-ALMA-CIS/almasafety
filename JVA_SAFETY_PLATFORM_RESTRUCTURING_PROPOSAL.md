# JVA Safety — Platform Restructuring Proposal

**Phase 0: audit, requirements analysis and target architecture**
Status: **PROPOSAL — not approved, nothing implemented.**
Prepared: 2026-11-21 · Branch audited: `master` @ `cd5d6d8` + 59 uncommitted
entries (the Phase 1/2 Safety Officer work, unchanged by this phase).

> Reading guide. Sections A–C describe what exists today, with file
> references. Sections D–L are the proposed design. M–O cover migration,
> roadmap and the decisions the product owner must make. Section P walks
> through every acceptance scenario. Items marked **[DECISION]** cannot be
> settled by engineering and are collected in Section O.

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

Become **site-centred and activity-driven**: an approved, versioned
site Safety Plan is analysed (with AI assistance) into traceable
activities → hazards → controls → requirements; the Site Manager schedules
work week by week; the schedule determines who must learn what, wear what
and confirm what; readiness is evidenced at three independent levels
(worker declaration, Foreman confirmation, Safety Officer verification);
Stop Work, hazard reporting and corrective action run as first-class,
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
| PPE is one yes/no pre-start question. | Itemised PPE self-check from the AHA, Foreman crew roster, Safety Officer physical verification, discrepancy tracking. |
| Foreman "crew outcome" on the meeting is the only readiness sign-off. | Three separate, immutable assurance levels; a confirmation never overwrites another. |
| No Stop Work record (pre-start STOP is a personal "I can't start"). | Explicit Stop Work events with stop → control → investigate → correct → verify → authorise resume → close. |
| Safety Officer is read-only (Phase 2). | Safety Officer needs **narrow, explicit write powers** (verification, findings, Stop Work, resume clearance). |
| One 06:00 Nairobi reminder job for all organisations; no email. | Site-timezone, configurable, de-duplicated in-app + push + **email** with delivery tracking. |
| Analytics load entire collections on the device. | Server-side aggregates with defined denominators; pillar reporting. |
| Site Manager is organisation-wide. | Site Manager scoped to **authorised sites**. |

### A.4 Most important architectural implications

1. **A new spine: Safety Plan Version → AHA revision → Requirement
   revision → Lesson version.** Every downstream record (schedule,
   induction, acknowledgement, PPE check, verification) stores the exact
   revisions it was based on. This is what makes "the plan changed after
   learning was completed" and "the worker returned after four weeks"
   answerable — and it is the single biggest change.
2. **Readiness becomes a computed, server-owned state**, not a flag a
   person sets. It is derived from immutable evidence records (learning
   completion, acknowledgement, PPE self-check, meeting attendance,
   Foreman confirmation, Safety Officer verification).
3. **Append-only evidence**: confirmations, verifications, Stop Work
   history and acknowledgements are never edited; later facts are new
   records that reference earlier ones.
4. **Security must move to custom claims** before evidence scales:
   Storage cannot currently isolate tenants, and Site-Manager site scoping
   plus Safety-Officer writes need a cheaper, uniform check.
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
| Site Manager | membership `role: siteManager` | **Whole organisation** (no site scoping). |
| Safety Officer | membership `role: safetyOfficer`, `siteIds: []` | Whole organisation, **read-only**. |
| Foreman | membership `role: foreman`, `siteIds` | Own sites (with known exceptions, §L.6). |
| Worker | membership `role: worker`, `siteIds`, `supervisorUid` | Own sites, own records. |

### B.5 Main workflows today

1. Register → approval (Admin→SM, SM→Foreman, Foreman→Worker) → site
   assignment → activity assignment.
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
| 2 | Membership model & role enum (`app_role.dart`, `account_approval.ts`) | RR | Add Site-Manager site scope, Safety Officer write capabilities, possibly a Project Manager approver (§G). Move authorisation facts to custom claims (§L). |
| 3 | Organisations / projects / sites | RR | Add site timezone, workday, reminder config, safety-plan link, status lifecycle. |
| 4 | Activities (`activities`) | RR | Becomes the **site activity catalogue** sourced from the approved plan; scheduling moves to a new Scheduled Activity entity. Drop `requiredSafetyLearningIds` (requirements own this). |
| 5 | Activity assignments (`activities/{id}/assignments`) | X | Replaced by assignments on scheduled activities (dated, crew-aware). Migrate existing rows. |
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
| 20 | Risk assessments / AHAs | RR | Keep revisions and acceptance; add structured hazards, risk ratings, typed controls, PPE items, stable ids and source citations; link to Safety Plan Version. |
| 21 | AHA paste parser & standard drafts (`aha_text.dart`, `standard_ahas.dart`) | M | Becomes a fallback input path into the same review pipeline as AI extraction. |
| 22 | Hazards / near misses (`hazards`) | RR | Becomes **Hazard Report**: add immediate-danger flag, crew/activity, multiple CAs, de-duplication link, reopen, reporter-only visibility for workers. |
| 23 | Corrective actions | RR | Generalise source (Stop Work, verification finding, PPE finding), evidence policy per action, explicit verifier rule, multiple CAs per hazard. |
| 24 | Incidents & reporting deadlines | R | Add optional link to Stop Work event; keep separate. |
| 25 | Inspections, templates, deficiency log | R | Remain the checklist walk-down; findings feed Hazard Reports/Verification Findings. |
| 26 | Safety alerts | ? | Overlaps with notifications and Stop Work broadcasts; keep for org/site-wide warnings unless product owner prefers to fold into Stop Work notices. |
| 27 | In-app notifications & push | RR | Keep inbox + FCM; add notification jobs, email channel, site timezone scheduling, preferences, delivery tracking. |
| 28 | `sendDailyReminders` | X | Replaced by per-site scheduled reminder jobs. |
| 29 | Man-hours | R | Useful as an exposure denominator for incident rates. |
| 30 | Analytics & Reports (`analytics_repository.dart`, `reports_repository.dart`) | X | Client-side full-collection scans do not scale and lack denominators; replace with server-side aggregates (§K). Keep PDF builders. |
| 31 | Offline outbox | R | Essential on site; extend to PPE checks, acknowledgements, hazard reports, Stop Work. |
| 32 | Audit logs | RR | Write for every safety transition; make readable to authorised roles. |
| 33 | Safety Officer Phase 1/2 | RR | Keep role/governance/read model; add explicit verification writes (§G). |
| 34 | "Report a Safety Issue" chooser | RR | Add Stop Work as a first-class choice; keep one entry point. |
| 35 | What's Due card, dashboards | RR | Re-base on readiness state per role. |
| 36 | `projects/`, `sites/`, `administration/` empty folders | D | Remove during clean-up. |
| 37 | `organizations/{org}/workers` (documented, not implemented) | D | Superseded by membership + crew model; remove from docs. |

---

## D. Proposed target architecture

### D.1 Shape

Keep the proven pattern: **Flutter client → Cloud Functions callables
(all writes) → Firestore/Storage**, rules for reads only. Add four
server-side subsystems, each a separate functions module:

```
┌───────────────── Flutter (web + Android) ─────────────────┐
│ Field UX (worker/foreman)  │ Office UX (SM/SO/PM)        │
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
   Vertex AI / Document AI (EU or nearest region, no training on data)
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
  roll-out. Both are listed in §O as deferrable.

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
| Safety Plan | `…/safety_plans/{planId}` | siteId, title, `currentVersionId` | One per site (several allowed for phased sites — **[DECISION]**). |
| Safety Plan Version | `…/safety_plans/{planId}/versions/{v}` | storagePath, sha256, pageCount, uploadedBy, sourceType (text/scanned), status (§H.1), approvals[] | Immutable file; status evolves. |
| Plan Analysis | `…/versions/{v}/analysis/{runId}` | model, promptVersion, startedAt, items count, verifier stats | One per AI run; several runs allowed. |
| Extracted Item | `…/analysis/{runId}/items/{itemId}` | kind (activity / hazard / control / ppe / procedure / training / rating), text, `sourceRef {page, section, quote, bbox?}`, `origin` (extracted / ai_proposed / manual), `citationVerified` bool, confidence, reviewStatus, reviewer, correction | Review queue rows; never deleted. |
| Activity (catalogue) | `…/activities/{id}` (existing, extended) | siteId, name, trade, `planVersionId`, `sourceItemIds[]`, status | Created from approved items or manually ("off-plan", flagged). |
| Risk Assessment (AHA revision) | `…/risk_assessments/{id}` (existing, extended) | activityIds, `planVersionId`, `hazards[{hazardKey, scenario, initialRisk, residualRisk, ratingSource, sourceRef, controls[{controlKey, type, text, ppeItemKey?, sourceRef, origin}]}]`, `ppe[{ppeItemKey, label, condition}]`, revision, status | draft → accepted → superseded (existing). |
| PPE Catalogue | `…/ppe_items/{key}` | label, icon, category | Org-level list referenced by AHAs (avoids "hard hat" vs "helmet" duplicates). |
| Safety Requirement | `…/requirements/{reqId}` + `revisions/{r}` | siteId, scope (site-wide / activity), kind (learning / ppe / procedure / certification / inspection / induction), `pillarId?`, `source {ahaId, revision, controlKeys[]}` or `manual`, `appliesToTrades?`, status | Generated on AHA acceptance; reviewed; revised on change. Replaces `safety_requirements`. |
| Learning Module | `…/safety_learning/{id}` (existing) | title, scope (org-reusable / site-specific), `currentVersionId` | |
| Learning Version | `…/safety_learning/{id}/versions/{v}` | video (storagePath / duration / captions), description (≤ ~400 chars), keyControls[], ppe[], hazardsCovered[], `sourceRefs[]`, `aiDraftRef?`, `assessmentRequired`, status (§H.5), approvals[], `siteConfirmations{siteId: {by, at}}` | Immutable once published. |
| Pillar | `…/safety_pillars/{id}` | name, definition, order, active | Product owner supplies the four. |
| Crew / Work Group | `…/crews/{crewId}` | siteId, name, trade, foremanUid, status | SM/Foreman; optional for small sites (**[DECISION]**). |
| Scheduled Activity | `…/scheduled_activities/{id}` | siteId, activityId, `weekStart`, startDate, endDate, crewIds[], foremanUids[], `ahaRevisionId`, `requirementRevisions{reqId: r}`, status (§H.3) + `changes/{c}` history | SM schedules; history append-only. |
| Assignment | `…/scheduled_activities/{id}/assignments/{uid}` | uid, role (worker/foreman), crewId, from, to, status | SM/Foreman. Replaces `activities/{id}/assignments`. |
| Induction Status | `…/inductions/{uid}_{siteId}_{scopeKey}` | uid, siteId, scope (site / activity:{activityId}), `requiredSet[{reqId, revision, learningVersionId}]`, `satisfiedSet[]`, state (§H.6), `computedAt`, `reason` | **Server-computed**, one per worker per scope; transitions logged in `history/{h}`. |
| Learning Completion | `…/worker_learning_records/{uid}_{learningId}_v{n}` | uid, learningId, versionId, playback evidence, completedAt, assessmentResult? | Worker via callable; immutable after completion. |
| Acknowledgement | `…/acknowledgements/{id}` | uid, siteId, scope, `learningVersionIds[]`, `planVersionId`, `ahaRevisionId`, `statementVersion`, `answers{received, understoodHazards, understoodControls, hadChanceToAsk}`, `questionsRaised?`, meetingId?, ackAt, device, method (self / foreman-assisted) | Immutable. |
| Daily Worker Check | `…/pre_start_checks/{uid}_{date}` (existing, extended) | standard answers + `ppe[{ppeItemKey, status, note, photo?}]`, `checklistVersion`, scheduledActivityIds, crewId, outcome | Worker; immutable after submit; a correction is a new check with `supersedes`. |
| Daily Safety Meeting | `…/daily_safety_meetings/{id}` (existing) | + `date`, `shift`, `scheduledActivityIds[]`, `crewIds[]` | Foreman. Attendance/concerns/evidence subcollections retained. |
| Foreman Confirmation | `…/confirmations/{id}` | type (`crewReadiness` / `briefing`), siteId, date, crewId, scheduledActivityIds, `rosterSnapshot[{uid, checkOutcome, ppeExceptions[], action}]`, statements, confirmedBy, confirmedAt | Immutable. Never changes worker records. |
| Safety Officer Verification | `…/verifications/{id}` | siteId, date, target (scheduledActivity / crew / meeting / confirmation / area), checklist of controls (`controlKey` → result), `outcome` (§H.8), findings[] | Immutable; follow-ups are new verifications referencing `previousVerificationId`. |
| Finding (non-compliance / observation) | `…/verifications/{id}/findings/{f}` | type (ppe / control / procedure / housekeeping / other), `uid?` (worker involved), `controlKey?`, pillarId?, severity, immediateAction, evidenceIds, `correctiveActionIds[]`, `stopWorkId?` | Immutable; status lives on the CA. |
| Stop Work Event | `…/stop_work_events/{id}` + `history/{h}` | siteId, scheduledActivityIds, crewIds, raisedBy, raisedAt, reason, hazardDescription, immediateAction, severity, status (§H.9), investigatorUid, correctiveActionIds, resumeAuthorisation{by, at, conditions}, linked hazardReportId / incidentId | Any member raises; lifecycle via callables only. |
| Hazard Report | `…/hazards/{id}` (existing, extended) | + `immediateDanger`, `stopWorkId?`, crewId, activityId, `correctiveActionIds[]`, `duplicateOfId?`, `reopenedCount` | Worker/any member raises. |
| Incident | `…/incidents/{id}` (existing) | + `stopWorkId?` | Unchanged lifecycle. |
| Inspection | existing | + `verificationId?` | Unchanged. |
| Corrective Action | `…/corrective_actions/{id}` (existing, generalised) | `source {type, id}`, `evidencePolicy` (none / optional / required kinds), `verifierRule` (assigner / safetyOfficer / siteManager), status (§H.10) | |
| Evidence | `…/evidence/{id}` | storagePath, contentType, sha256, uploadedBy, uploadedAt, `linkedTo[{type, id}]`, capturedAt, gps? | Immutable metadata; bytes in Storage `organizations/{org}/evidence/{id}/…`. |
| Notification | `…/notifications/{id}` (existing) | | Inbox row. |
| Notification Job | `…/notification_jobs/{dedupeKey}` | recipientUid, channels, templateId, payload, `scheduledFor` (site tz), status, attempts, lastError, deliveredAt per channel | Server only. |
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

Each workflow lists actor → server action → records written. All writes
are callables; every transition writes an Audit Event.

**F1. Create a site.** SM (or Admin) creates project/site with timezone
(default `Africa/Nairobi`), workdays, shift start, reminder policy, Site
Managers authorised for it. → `sites/{id}`; site-wide induction
requirement placeholder created once a plan is approved.

**F2. Upload a Safety Plan.** SM uploads PDF to a staging path →
`createPlanVersion` stores hash/page count, detects text vs scanned →
version `uploaded`. Re-upload of an identical hash is refused (dedupe).

**F3. Analyse and approve.** Pipeline (§I) runs → items in review queue
with citations → reviewer (SM drafts, **approver per [DECISION D-3]**)
accepts / corrects / rejects each item, resolves duplicates, adds missing
items (`origin: manual`) → `approvePlanVersion` refuses while any item is
unreviewed or any high-risk activity lacks a reviewed control set → on
approval: catalogue activities upserted (matched by `activityKey`), AHA
draft revisions generated per activity from approved items, then the
normal AHA acceptance (existing independent-acceptance rule) → accepted
AHAs generate Requirement revisions (§F5).

**F4. Schedule weekly work.** SM opens the week grid → picks catalogue
activities (only those with an accepted AHA; off-plan activities require
an explicit "not in plan — interim assessment" path, §P scenario 6) →
sets dates (single or multi-week), crews/Foremen → `scheduleActivity`
snapshots the current AHA revision + requirement revisions → engine
computes affected people and their induction gaps → notification jobs.

**F5. Generate safety requirements.** On AHA acceptance: each control
yields a requirement by type — PPE control → PPE requirement (feeds the
daily check), training/briefing control → learning requirement (needs a
lesson), certification → certification requirement, procedure →
procedure requirement (verified by SO), inspection → inspection
requirement. Site-wide hazards (scope `site`) → site-wide requirements.
Reviewer confirms pillar classification. Changed controls create new
requirement revisions; unchanged keys keep their revision (so existing
completions remain valid).

**F6. Generate and approve learning.** For each learning requirement
without an approved lesson covering its controls: reuse an existing
approved version whose `controlKeys` cover it (org library), else AI drafts
title, description, objectives, hazard explanation, controls, PPE, video
script — **only from the cited approved items** (§I.4) → content review →
video produced (§I.5) → **Project Manager approval** → **Site Manager
site-relevance confirmation** for that site → `published` → becomes
mandatory for that site's requirement.

**F7. Notifications.** Schedule, assignment or publication events create
notification jobs per affected person (dedupe key = person + requirement
revision + scheduled activity). Delivered in-app + push immediately and by
email; reminders at the site's configured times; suppressed when the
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
confirms. The confirmation snapshots the roster; workers with open
exceptions are listed as **excluded / pending**, never as ready.

**F11. Safety Officer verification.** SO selects site/activity/crew (any
JV site), walks the control checklist (from the AHA revision in force),
records per-control result and findings (incl. specific workers), evidence,
immediate action; raises CAs or Stop Work. Outcome stored separately; the
Foreman confirmation is untouched and the discrepancy is reportable.

**F12. Stop Work.** Anyone taps "Stop Work" → minimal form (site,
activity if known, what is unsafe, photo optional) → event `raised`;
affected scheduled activities flagged `stopped`; immediate notifications
to Foreman, SM, SO → follows §H.9 to closure.

**F13. Corrective action and resumption.** Investigator assigns CAs
(evidence policy per CA) → assignee records action → verifier
(SO / SM per rule) verifies → when all blocking CAs are verified, the
authorised person records resume authorisation with conditions →
scheduled activity returns to `active`.

**F14. Absence and return.** No "absence" flag is needed for readiness:
on any day a worker is assigned, the engine evaluates their induction
against **today's** scheduled activities and **current** requirement
revisions. Optionally SM/Foreman records an absence period (for
reporting) — **[DECISION]**.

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

Scopes: **S** = sites the user is authorised for; **O** = whole JV
organisation; **Own** = own records/crew. Admin (platform) not shown — it
retains configuration and break-glass powers.

| Function | Site Manager | Safety Officer | Foreman | Worker |
|---|---|---|---|---|
| Sites, projects | View/Create/Edit **S** | View **O** | View own sites | View own site |
| Safety Plan upload | Create **S** | View **O** | — | — |
| Plan analysis review | Edit/Review **S** | Review/comment **O**; **approve? [D-3]** | — | — |
| AHA accept | Approve **S** (not own draft) | **Co-approve? [D-3]** | View | View accepted, own activities |
| Requirements / pillars mapping | Review **S** | Review **O** | View own | — |
| Lesson content approval | Confirm site relevance **S** | View **O** | View | — |
| Lesson publication approval | — | — | — | — (**Project Manager**, §G.1) |
| Schedule of Works | Create/Edit/Reschedule **S** | View **O** | View own; propose changes? **[D]** | View own assignments |
| Crews & assignments | Assign **S** | View **O** | Assign workers within own crew/site | View own |
| Learning & acknowledgement | View **S** | View **O** | View crew; may record assisted ack **[D-9]** | Complete/acknowledge **Own** |
| Daily worker check (PPE) | View **S** | View **O** | View crew; record action on exceptions | Create **Own** |
| Daily meeting | View **S**; run if acting Foreman | View **O** | Create/run **Own crew** | Attend; ask questions |
| Foreman confirmation | View **S** | View **O** | Create **Own crew** | View own status |
| SO verification & findings | View **S** | **Create O** | View own crew's | View findings about self |
| Hazard report | Create/Acknowledge/Assess **S** | Create **O**; assess **O**? **[D]** | Create; acknowledge own sites | Create; view **Own** progress |
| Corrective action | Create/Assign/Verify **S** | Create from findings **O**; **Verify O** | Create (own site); record action | Record action when assigned |
| Stop Work raise | Yes **S** | Yes **O** | Yes | Yes |
| Stop Work investigate | Yes **S** | Yes **O** | Assist | — |
| Stop Work resume authorisation | **[D-6]** | **[D-6]** | No | No |
| Incidents | Investigate/close **S** | View **O**; investigate? **[D]** | Report; view own sites | Report; view own |
| Inspections | Run/sign-off **S** | Run **O**; sign-off **O** | Run own sites | — |
| Reports | Own sites | All JV sites | Own crew/site | Own history |
| Users / roles | Approve Foremen **S** | — | Approve Workers own site | — |
| Delete anything | **No** (records are permanent; void-with-reason only) | No | No | No |

### G.1 Role-model changes required

1. **Site Manager site scope** — add `managedSiteIds` to `siteManager`
   memberships (empty = none, never "all"); remove the `managedBy` fallback
   (§L.6). **[D-1]**: confirm SM should not see every site.
2. **Project Manager approver** — the brief requires a JV-office Project
   Manager to approve video content, but the four operational roles have no
   such role. Options: (a) a fifth membership role `projectManager`
   (approve content, view all sites, no operational writes); (b) an
   **approval capability** grantable to an Admin/SM/SO. Recommend (a) for
   clean accountability. **[D-2]**
3. **Safety Officer writes** — replace Phase 2's read-only boundary with
   an explicit allowlist: create verifications/findings, raise and
   investigate Stop Work, raise CAs from findings/Stop Work, verify CAs,
   run inspections, (optionally) authorise resumption. Nothing else.
4. **Foreman crew scope** — replace "all workers sharing a site" with
   "workers assigned to my crews/scheduled activities" for confirmations;
   fix the existing org-wide review and incident/inspection read
   exceptions (§L.6).

---

## H. State machines and business rules

Notation: `state → state (actor; guard)`. Every transition is a callable,
writes an audit event, and never deletes earlier data.

**H.1 Safety Plan Version:** `uploaded → analysing (system) →
inReview (system; analysis finished) → approved (approver; all items
reviewed, no unresolved conflicts) → superseded (system; a newer version
approved)`; `inReview → rejected (approver; reason)`; `analysing →
analysisFailed (system) → analysing (retry)`. Only one `approved` version
per plan is *current*; superseded versions remain readable.

**H.2 Extracted Item review:** `pending → accepted | corrected (new text
kept alongside original) | rejected (reason) | merged(duplicateOf)`.
AI-proposed items (`origin: ai_proposed`) cannot be accepted silently —
the reviewer must tick "I confirm this applies although the plan does not
state it", recorded separately.

**H.3 Scheduled Activity:** `planned → active (date reached) →
completed`; `planned|active → rescheduled` (new dates; history row) ;
`active → stopped (Stop Work) → active (resume authorised)`;
`planned|active → cancelled (SM; reason)`. A change of AHA revision while
`active` writes a history row and triggers re-evaluation, never a silent
overwrite of the snapshot.

**H.4 Safety Requirement revision:** `draft (generated) → active
(reviewed) → superseded (new revision)` ; `active → retired (control
removed)`. A superseded requirement keeps every completion that referenced
it.

**H.5 Learning Version:** `aiDraft → inEditorialReview → videoInProduction
→ pendingPmApproval → pmApproved → published (site-confirmed per site)`;
`any pre-publish → rejected`; `published → superseded`. **Urgent
correction** (factual safety error): PM may `withdraw` a published version
immediately (requirement falls back to the previous version or to "briefed
in meeting" until a replacement is approved). **[D-4]**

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
| `expired` | Only if an approved expiry policy exists for that requirement kind (none by default). **[D-5]** |

Rule: readiness for a given day = `acknowledged` for site induction +
every activity the worker is assigned that day, **plus** the daily check
without unresolved PPE exceptions, **plus** meeting attendance if the
site requires it before work. Each component is shown separately.

**H.7 Daily meeting:** existing `inProgress → completed` retained;
completion no longer writes readiness — the Foreman Confirmation does.

**H.8 Safety Officer Verification outcome** (one per verification,
plus per-control results):

| Outcome | Use |
|---|---|
| `verified` | All checked controls in place. |
| `verifiedWithObservations` | In place; minor observations, no CA required. |
| `partiallyVerified` | Some controls not checkable (e.g. area inaccessible) — not a failure. |
| `nonCompliant` | ≥1 required control missing; findings + CAs required. |
| `stopWorkInitiated` | Non-compliance severe enough to stop; links the Stop Work event. |

"Corrective action required" is a property of findings, not an outcome,
to avoid double counting. A follow-up verification references the
previous one (`resolves: previousVerificationId`).

**H.9 Stop Work:** `raised → workStopped (Foreman/SM confirms which work
stopped, or auto for the raiser's activity) → riskControlled (immediate
action recorded) → underInvestigation → correctiveActionsAssigned →
awaitingVerification → resumeAuthorised → closed`; `raised →
notSubstantiated (investigator; reason; raiser notified, no blame)`; any
state can attach an incident link. Rules: raising requires no approval;
the raiser can never be required to justify beyond "what is unsafe";
`resumeAuthorised` requires all blocking CAs `verified` and an authorised
person per [D-6] (proposal: Low/Medium severity → Site Manager or SO;
High/critical → **both** SO verification and SM authorisation).

**H.10 Corrective Action:** existing `open → inProgress →
submittedForReview → completed` becomes `open → inProgress →
actionRecorded → verified (closed) | returned (→ inProgress)`; `verified →
reopened` if the hazard recurs (new history row). Verifier rule set at
creation (default: SO for Stop-Work/finding CAs; assigner otherwise);
nobody verifies their own action (existing rule kept).

**H.11 Hazard Report:** `submitted → acknowledged → underAssessment →
actionAssigned → actionInProgress → awaitingVerification → closed`;
`closed → reopened`; `submitted → duplicate(of)`; `submitted →
escalatedToStopWork` (immediate danger). Status derives from linked CAs
where possible to avoid two competing statuses (existing design principle).

**Propagation without destroying history.** Changes create new revisions
and recompute *derived* records (induction status, requirement
occurrences). Evidence records reference the exact revision they were
made against, so an old acknowledgement always reads "acknowledged
Roof Removal lesson v2 under Plan v1 / AHA rev 3", even after v3 exists.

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

### I.2 Ingestion

| Input | Handling |
|---|---|
| Text PDF | Text + layout extraction (page, block, table cells). |
| Scanned PDF / photos of pages | OCR with layout and table detection (Google Document AI layout parser, or Gemini multimodal page images); store per-page OCR confidence; pages below threshold flagged for manual entry. |
| Risk matrices / AHA tables | Table extraction to rows (step / hazard / control / rating); ratings imported **only** when present in the source, with the matrix legend captured. |
| Word documents | Convert to PDF server-side first (**[D-7]**: allow DOCX?). |

### I.3 Extraction

Gemini (via Vertex AI, structured JSON output with a schema) is given the
page text/images in chunks with instructions to output only items stated in
the document, each with `{page, section, verbatim quote}`. A second,
separate prompt lists *potential gaps* (hazards typical for an identified
activity that the plan does not address) — output as `ai_proposed`,
visually distinct, never auto-accepted. Duplicate detection: deterministic
normalisation + embedding similarity across sections and against the
previous plan version, proposed as merges for the reviewer.

### I.4 Lesson generation

Input = approved activity + its accepted AHA hazards/controls/PPE + the
cited quotes + site context (no free web knowledge). Output =
title, ≤ 60-word description, 2–4 objectives, hazard explanation, key
controls, PPE list, 60–120 s video script and shot list, optional
knowledge-check questions (only if `assessmentRequired`). A **content
validator** (code) rejects drafts that mention controls/PPE not in the
input set or omit any required control. Language: English first;
Kiswahili versions as separate versions with their own approval **[D-8]**.

### I.5 Video production — realistic options

| Option | Quality risk | Recommendation |
|---|---|---|
| A. Narrated slide/animation assembled automatically from the approved script (TTS + stock icons + site photos) | Low — every frame traceable to approved text | **Default** for routine lessons. |
| B. Short clips filmed on site by the SM/SO following the AI shot list, uploaded via the existing upload pipeline | Low — real conditions | Preferred for high-risk activities. |
| C. Curated library clips (vetted, licensed) | Medium — may show different practice | Allowed when PM approves. |
| D. Text-to-video generative models | **High** — may depict wrong PPE, unsafe acts, fabricated equipment | Not for mandatory content until a frame-by-frame review step exists; treat as **[D-4]**. |

Generating a video is **not** a correctness guarantee; the PM approval
covers script **and** final rendered video.

### I.6 Mandatory human review points

1. Every extracted item before plan approval.
2. Every AI-proposed gap.
3. AHA acceptance (existing independent-acceptance rule).
4. Requirement/pillar classification.
5. Lesson script and final video (PM) and site relevance (SM).
6. Any change to a published lesson.

### I.7 Data protection & operations

Vertex AI in a supported region with data not used for training;
documents never sent to consumer endpoints; cost guard (per-org monthly
budget, page caps); retries via Cloud Tasks; failures leave the version in
`analysisFailed` with the manual paste/entry path available. Kenyan Data
Protection Act 2019 assessment for any personal data in plans (names,
phone numbers) **[D-10]**.

---

## J. Notification architecture

- **Event → job.** Domain events (schedule created/changed, assignment
  added, lesson published, induction state change, Stop Work raised, CA
  assigned/due) are handled by triggers that upsert `notification_jobs`
  with a deterministic `dedupeKey`, e.g.
  `learn:{uid}:{reqId}:{rev}:{scheduledActivityId}`. Re-running a trigger
  cannot duplicate a job.
- **Scheduling.** `scheduledFor` is computed in the **site timezone** from
  the site's `reminderPolicy` (defaults proposed: on publication; 07:00
  on the work day before shift if still incomplete; 18:00 the evening
  before). Per-user quiet hours/preferences for non-urgent messages.
  Stop Work and immediate-danger notices ignore quiet hours.
- **Dispatch.** A Cloud Tasks queue (or a 5-minute scheduler) sends due
  jobs: in-app row (`notifications`), push (existing `sendPush`), email
  (Firebase *Trigger Email* extension via SMTP/SendGrid, or SendGrid API —
  **[D-11]**). Per-channel status `pending/sent/delivered/failed/
  suppressed`, attempts with exponential backoff (max 5), dead-letter
  after that, visible to SM.
- **Suppression.** At send time the job re-checks the condition (worker
  already acknowledged, schedule cancelled) and marks `suppressed` instead
  of sending.
- **Late joiners.** A new assignment produces jobs immediately with a
  compressed reminder schedule.
- **Fallback.** Email failure → in-app/push still delivered; no channel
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
"verification coverage" is reported separately.

### K.3 Core metrics (definitions)

| Metric | Formula |
|---|---|
| Learning completion rate | acknowledged required (worker × requirement rev) ÷ required, for assignments active in period |
| Overdue learning | required past deadline and not acknowledged |
| Re-induction load | count `refresherRequired` transitions in period |
| PPE self-check completion | checks submitted ÷ workers assigned on work days |
| PPE deficiency declarations | items `missing`/`damaged`/`needsReplacement` (shown as **supply/condition**, never as worker misconduct) |
| Declaration–observation discrepancy | SO PPE findings on workers whose same-day check declared the item `worn` |
| Post-confirmation gap rate | verifications with outcome `nonCompliant` or `stopWorkInitiated` occurring after a Foreman confirmation for the same crew/day ÷ such verifications |
| Verification coverage | scheduled activity-days with ≥1 SO verification ÷ scheduled activity-days |
| Pillar missed requirements | occurrences `notCompleted` + `failedVerification` by pillar |
| Stop Work | raised / open / closed / notSubstantiated; median time raised→riskControlled and raised→resumeAuthorised |
| Hazard response | median time submitted→acknowledged; acknowledged→closed (business hours **[D]**); reopen rate |
| CA | assigned / verified / overdue (due date passed, not verified) |
| Incident rates | per 200,000 or 1,000,000 man-hours using existing man-hours data (**[D]** which basis) |

Filters: organisation, project, site, date range, activity, trade/crew,
Foreman, Safety Officer, pillar. Personal data (names) only for users who
may read the underlying records; management summaries are aggregate.

---

## L. Security architecture

### L.1 Tenant and role facts in custom claims

A function maintains `request.auth.token.m = {orgId: {r: role, s:
[siteIds], st: status}}` on every membership change (with forced token
refresh via a `claimsVersion` field the client watches). Firestore rules
then check claims instead of `get()`-ing membership documents on every
read (cheaper, enables collection-group queries), and **Storage rules can
finally isolate tenants without the cross-service Firestore call that
failed in production** (`storage.rules` header). Membership documents
remain the source of truth; claims are a cache with a version check.

### L.2 Storage

- All evidence under `organizations/{org}/evidence/{evidenceId}/{file}`;
  rules: read if the claims show an active membership in `{org}` **and**
  the evidence metadata is readable (via `firestore.get` on a narrowly
  scoped evidence doc, or by issuing short-lived signed URLs from a
  callable — **[D-12]**); **writes only to a per-user staging path**, moved
  server-side after the callable validates linkage (pattern already used
  for learning uploads).
- Stop persisting long-lived `downloadUrl` tokens in Firestore (they bypass
  rules); store `storagePath` and resolve at read time.
- No client delete on evidence, ever.

### L.3 Firestore

- Keep deny-all writes. Reads: site-scoped for SM (`managedSiteIds`),
  Foreman (crew/sites), Worker (own + own site's published content);
  org-wide read for Safety Officer and Project Manager.
- **Hazard reports and CAs** are currently readable by every org member —
  restrict workers to their own reports/assigned CAs and a sanitised status
  view; investigation notes readable by SM/SO/assigned Foreman only.
- Incidents keep reporter + reviewer visibility; injured-person details
  restricted further to SM/SO.

### L.4 Server-side validation

Every callable: identity from `request.auth.uid`; active account; active
membership with the exact role/capability; site within scope; referenced
records in the same org/site; state-machine guard; append-only writes in
transactions with their audit event.

### L.5 Auditability

Audit Event for every transition in §H, written in the same transaction
as the change (fixing today's after-the-fact writes). Readable by Admin,
Safety Officer (org) and SM (own sites) **[D]**.

### L.6 Existing security issues — reassessed

| # | Issue | Status in new model |
|---|---|---|
| 1 | **Storage cross-tenant read/write/delete** (`storage.rules:76-92`) | **Critical; fix first** via claims-based rules + staging (L.1–L.2). Blocks any expansion of evidence. |
| 2 | Long-lived download URLs stored in Firestore | Fix with path-only storage (L.2). |
| 3 | Foreman can acknowledge/close hazards and verify CAs **org-wide** (`requireOrganizationScopedReviewer`) | Fix with site/crew scope and verifier rules (H.10). |
| 4 | Foreman reads every incident and inspection org-wide (`firestore.rules` `role in ['admin','siteManager','foreman']`) | Fix with site scope. |
| 5 | Suspended Site Manager keeps power via `managedBy` fallback | Remove fallback; `managedSiteIds` only. |
| 6 | Site Manager can suspend any membership in the org | Restrict by role hierarchy and site scope. |
| 7 | Suspension audit written after the update (non-atomic) | Transactional audit (L.5). |
| 8 | Safety Officer assignable to a CA, enabling evidence submission despite "read-only" | Resolved by design: SO gets explicit write capabilities; decide whether SO may be a CA *assignee* (recommend **no** — SO verifies, does not remediate) **[D]**. |
| 9 | Hazards & CAs readable by every member (workers see all) | Restrict (L.3). |
| 10 | Analytics read whole collections client-side | Replaced by rollups; also a data-exposure reduction. |
| 11 | `audit_logs` unreadable, incomplete | Complete + readable (L.5). |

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
   - each accepted AHA → keys generated for steps/hazards/controls
     (stored on a *new* revision 1-k, or as a sidecar map — **[D]** to avoid
     editing accepted AHAs);
   - each `safety_requirement` → a `manual` requirement revision 1;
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
   analytics, global reminders — only after a defined period with no
   v1 sites.
7. Emulator-tested migration functions; dry-run mode producing a report;
   run against production only with explicit approval and a backup export.

---

## N. Phased implementation roadmap

Each milestone ships independently, behind flags, with tests.

| # | Milestone | Scope | Depends on | Key risks | Tests | Acceptance |
|---|---|---|---|---|---|---|
| M0 | Decisions & design sign-off | Resolve §O.1; pillar definitions; UI wireframes for SM schedule, worker lesson, Foreman roster | — | Scope creep | — | Signed decision log |
| M1 | Security foundation | Claims, Storage isolation + staging, path-only evidence, fix issues 3–7, 9, audit atomicity | M0 | Token refresh UX; breaking uploads | Rules/storage emulator suites, cross-tenant matrix | Issue table L.6 #1–7, 9 closed with tests |
| M2 | Site & role model | `managedSiteIds`, Project Manager role/capability, SO write capability scaffolding, site timezone/workday config, crews | M1 | Existing SM access narrowed | Role matrix tests | Matrix §G enforced server-side |
| M3 | Versioned learning core | Learning versions, approval workflow (PM + site confirmation), video-first player, explicit acknowledgement, quiz default off, completion per version | M2 | Content migration | Callable + widget tests | Scenario P-11, P-12, P-13 |
| M4 | Daily worker check with PPE + Foreman roster + Foreman confirmation | Extend pre-start; PPE catalogue; roster for 50+ workers; confirmation snapshots | M2 | Field usability | Load tests (100-worker roster), widget tests | PPE scenarios 1–4 |
| M5 | Stop Work + hazard report redesign + generalised CAs | Events, history, resume authorisation, multi-CA, reporter-only visibility | M1, M2 | Culture (must stay frictionless) | Workflow tests per state | Scenarios P-10, P-11, P-12, P-13; PPE 7–10 |
| M6 | Safety Officer verification | Verifications, findings, discrepancy detection | M4, M5 | Over-broad SO writes | Permission tests | Scenario P-10, PPE 5–6 |
| M7 | Safety Plan ingestion (no AI) | Upload, versions, manual/paste item entry, review queue, approval, AHA generation from items | M2 | — | Pipeline tests | Plan can be entered and approved without AI |
| M8 | Requirements & readiness engine + Schedule of Works | Requirement revisions, scheduled activities, induction status, notification jobs (in-app/push) | M3, M7 | Recompute correctness | Property tests on engine; scenario tests | Scenarios P-1…P-9 |
| M9 | AI extraction & lesson drafting | Vertex AI pipeline, citation verifier, AI-proposed gaps, lesson drafts, slide-video assembly | M7, M3 | Hallucination, cost, scanned docs | Golden-document tests (Rosslyn plan), citation precision | ≥ target citation verification rate on golden set **[D]** |
| M10 | Email + reminders | Email channel, site-tz reminders, preferences, delivery tracking | M8 | Deliverability | Job/dedupe tests | Notification requirements §7 |
| M11 | Reporting & pillars | Occurrence ledger, rollups, pillar reports, new dashboards | M6, M8 | Metric misreading | Metric unit tests with fixed fixtures | Scenario P-14; PPE/hazard metrics |
| M12 | Migration & retirement | Backfills, per-site switch, retire v1 | all | Data loss | Dry-run reports, emulator migration tests | All sites on v2; v1 removed |

Note: M7 deliberately precedes M9 — the platform must work with
human-entered plans before AI is added, so AI is an accelerator, not a
dependency.

---

## O. Open decisions

### O.1 Must be answered before architecture approval

| ID | Decision |
|---|---|
| D-1 | Should Site Managers be limited to assigned sites (recommended) — and who assigns them? |
| D-2 | Project Manager: new role vs approval capability? Who approves when the PM is unavailable? |
| D-3 | Who approves a Safety Plan analysis and AHAs — SM alone, SM + SO, or PM? Can the uploader approve their own plan? |
| D-4 | Are both PM approval **and** SM site confirmation required before a lesson is mandatory? Urgent-correction path? Is generative text-to-video acceptable at all? |
| D-5 | Any expiry/refresher periods with an operational or regulatory basis (e.g. certifications)? Otherwise none. |
| D-6 | Who may authorise resumption after Stop Work, by severity? |
| D-9 | Do all workers have smartphones? If not: shared site device, Foreman-assisted acknowledgement/PPE check (recorded as `method: assisted`), or paper capture with photo evidence? |
| D-13 | The four safety pillars — names, definitions, and which requirement kinds map to each. |
| D-14 | Is meeting attendance a prerequisite for starting work, or reported only? |

### O.2 Resolve during detailed design

D-7 accepted document formats; D-8 languages (English/Kiswahili) and
literacy (audio narration); D-10 Data Protection Act assessment, photo
consent; D-11 email provider; D-12 evidence access method (signed URLs vs
rules); SO as CA assignee; Foreman ability to propose schedule changes;
absence recording; business-hours definition for response metrics;
incident-rate basis; golden-set accuracy targets for AI extraction; crew
model mandatory or optional; one plan per site vs several; retention
period for evidence.

### O.3 Safely deferrable

Relational reporting warehouse (BigQuery export); iOS native app;
GPS/geofence on evidence; offline video download; integration with HR or
payroll; automatic weather-based hazard prompts; generative video (D).

### O.4 Contradictions and risks found in the brief

1. **Project Manager approval vs four roles** — the approver does not
   exist in the role model (D-2).
2. **"Any person can raise Stop Work"** vs the Phase 2 strictly read-only
   Safety Officer — the SO must gain explicit writes.
3. **"Site Manager uploads the *approved* Safety Plan"** yet the platform
   must also approve its analysis — two different approvals (of the
   document and of the extraction) must be named separately (D-3).
4. **Video-first with no routine quiz** vs existing `quizRequired`
   default `true` — existing requirements must be migrated to `false`
   except where flagged as assessment.
5. **Worker self-check vs no smartphone** — a self-declaration made on a
   Foreman's phone is not a self-declaration (D-9).
6. **Readiness computed from many records** risks confusing field users;
   the UI must show *which* component is missing, not one red badge.
7. **AI hazard "gap" proposals** may be read as the plan's content —
   strict visual separation and separate acceptance are required.
8. **Pillar reporting before pillar definitions** — reporting design is
   blocked on D-13.
9. **Kenyan regulatory references** (OSHA 2007, DOSHS) must come from the
   source plan or a reviewed library; the platform must not invent them.

---

## P. Acceptance scenarios

### P.1 Restructuring scenarios

**1. Rosslyn schedules roof removal for Week 1.** *Data:* Plan v1
(approved) → activity "Removals" (catalogue) → AHA "Removals" rev 2
accepted. *Flow:* SM selects Week 1, "Removals", crew "Roofing A" →
`scheduled_activities/{sa1}` snapshots AHA rev 2 + requirement revisions.
*Permissions:* SM with Rosslyn in `managedSiteIds`. *States:* sa1
`planned`; workers' activity inductions `required`. *Evidence:* schedule
history row, audit event.

**2. Correct hazards and learning derived.** *Data:* AHA rev 2 hazards
(falls from roof edge, falling materials, fragile sheets…) each with cited
controls → requirements (PPE: harness/hard hat; learning: "Roof removal —
edge protection"; procedure: exclusion zone) → published lesson versions
covering those controls. Nothing from other sites' plans is reachable
because requirements are site-scoped and sourced from Rosslyn's AHA.

**3. Mombasa steel + concrete, different Foremen.** Two scheduled
activities in the same week with crews "Steel" (Foreman A) and "Concrete"
(Foreman B). Each Foreman's roster and confirmation cover only their crew;
both share Mombasa site-wide requirements.

**4. Concrete worker does not receive steel learning.** Induction scope is
per assigned scheduled activity; the worker's only assignment is
Concrete, so steel requirements are `notApplicable` for them; no
notification job is created.

**5. Site-wide hazard applies to all.** A site-scope requirement (e.g.
"overhead crane operations — keep clear") is included in every assigned
worker's site induction regardless of trade.

**6. Activity added mid-week.** SM schedules it Wednesday → engine
computes new requirements → late-joiner notification jobs with compressed
reminders → affected workers show `required` until acknowledged. If the
activity is **not in the plan**, scheduling requires an "off-plan"
interim AHA (SM drafts, SO/approver accepts) before the activity can be
started; the occurrence is reported as off-plan work.

**7. Plan revised after learning completed.** Plan v2 approved → diff
shows control "use of roof ladders" changed → AHA rev 3 → only that
requirement gets revision 2 → its lesson gets v2 → workers with prior
acknowledgement move to `refresherRequired` for that one item; other
acknowledgements stay valid. Old acknowledgements still reference Plan v1.

**8. Worker returns after four weeks.** Site now runs "Roof
construction". On the first assigned day the engine evaluates the
worker's current assignment: site induction still `acknowledged` (unless
site-wide requirements changed), "Roof construction" activity induction
`required` (never done). The daily check and roster show "not ready —
activity induction" until done. Prior "Removals" induction becomes
`superseded`, kept in history.

**9. Old lesson, changed controls.** Same mechanism as 7: completion is
of lesson v1, requirement now needs v2 → `refresherRequired` listing just
the changed lesson.

**10. Foreman confirms, SO finds missing controls.** Foreman confirmation
C1 (crew ready, 08:10) stays unchanged. SO verification V1 (10:30)
outcome `nonCompliant`, finding "no edge protection on east side" → CA
assigned, verifier SO. Report counts one post-confirmation gap. Both
records visible side by side with timestamps.

**11. Worker raises Stop Work.** Any authenticated member of the site;
event `raised`; scheduled activity `stopped`; Foreman/SM/SO notified
immediately (quiet hours ignored). Worker sees status progress but not
investigation notes.

**12. SO raises Stop Work at another site.** SO physically at Rosslyn
opens Italian Embassy (org-wide scope, no site assignment needed — the
Phase 2 model) and raises the event; authorisation is by role and org,
never by location.

**13. CA before resumption.** Stop Work → CAs `assigned` → `actionRecorded`
→ SO `verified` → resume authorisation by the person required for that
severity ([D-6]) → scheduled activity `active`. A resume attempt with any
blocking CA unverified is refused server-side.

**14. Missed requirements & Stop Work by pillar.** Occurrence ledger
outcomes grouped by `pillarId` (from requirement) for the period;
Stop Work events grouped by the pillar of the requirement/control they
relate to (or `unclassified`). Denominators exclude `notApplicable`/
`notScheduled`.

**15. Two organisations isolated.** All records under
`organizations/{org}`; rules check claims for that org; Storage rules
check the same claims; callables validate org membership; cross-tenant
tests (existing pattern, extended to evidence and new collections).

### P.2 PPE, hazard reporting and video-first scenarios

**1. Worker confirms hard hat and boots.** Daily check generated from
site minimum PPE + the AHA PPE of today's assigned activity (checklist
version = hash of item set). Items `wornAvailable`. Record immutable.

**2. Worker reports damaged helmet.** Item `damagedUnsuitable` + optional
photo → automatic PPE exception on the roster + notification to Foreman;
counted as a supply/condition metric, not a performance penalty.

**3. Foreman confirms the rest of the crew.** Roster shows the exception
with "action required"; Foreman records "replacement issued" or "worker
stood down"; confirmation snapshot lists the worker as `excluded` until a
corrected check (new record with `supersedes`) clears it.

**4. Foreman with 50+ workers.** Paged/virtualised roster sorted
exceptions-first, filters (not submitted / exceptions / ok), bulk
"confirm all without exceptions" that skips any worker with an open
exception; server query by `siteId + date + crewId` with an index.

**5. SO finds a worker without a hard hat despite a self-check.** SO
creates a verification with a PPE finding naming the worker and item.

**6. SO records the discrepancy.** The finding is linked to the worker's
check (declared `worn`) → discrepancy metric; immediate action
("worker stopped until fitted"); CA if a supply issue; follow-up
verification closes it. No earlier record is edited.

**7. Worker reports an exposed cable.** Hazard report from the phone,
no approval needed; `immediateDanger` asked first; routed to Foreman + SM,
visible to SO.

**8. Foreman/SM assigns a CA.** Hazard `actionAssigned`; CA with
evidence policy (photo optional for routine; required for electrical
isolation if configured).

**9. SO verifies before closure.** Verifier rule `safetyOfficer`; CA
`verified` only by SO; hazard closes when all its CAs are verified.

**10. Immediate hazard → Stop Work.** Answering "Is anyone in immediate
danger? Yes" offers Stop Work as the primary action; hazard report links
the Stop Work event.

**11. Video + short description + acknowledgement, no 80% quiz.** Lesson
version with `assessmentRequired: false`; completion = playback evidence
+ explicit acknowledgement; no quiz shown.

**12. PM approves, SM confirms relevance.** Version `pendingPmApproval →
pmApproved`; becomes mandatory at Rosslyn only after the Rosslyn SM's
`siteConfirmations.rosslyn`; other sites need their own confirmation.

**13. Historical PPE check and acknowledgement available.** Both
immutable, keyed by worker/date/version, with plan/AHA revision
references; visible to SM/SO and the worker's own history; exportable
to PDF.

---

## Q. Summary for decision-makers

**Most significant architectural changes**
1. Versioned spine Plan → AHA → Requirement → Lesson, with every
   evidence record pinned to revisions.
2. Server-computed readiness from separate, immutable evidence records.
3. Schedule of Works as a new core entity replacing undated activity
   assignment.
4. Three-level assurance (declaration / Foreman confirmation / SO
   verification) and first-class Stop Work.
5. Claims-based security with real Storage tenant isolation.
6. AI as a citation-verified drafting assistant inside human approval.
7. Server-side reporting with an occurrence ledger for honest denominators.

**Reusable:** callable/rules authorisation pattern; Daily Safety
Meetings; Pre-Start (extended); AHAs (extended); hazards/CAs/incidents/
inspections; learning upload/publish pipeline and player; daily learning
plan UX; notifications + push; offline outbox; PDFs; Phase 1/2 Safety
Officer governance; test infrastructure.

**Needs substantial redesign:** Safety Requirements (replace), learning
versioning/approval, activities/assignments → schedule, readiness, Safety
Officer write model, Site Manager scoping, notifications (jobs, email,
timezone), analytics (server rollups), hazard report visibility, audit.

**Security issues requiring attention:** L.6 items 1–11, with Storage
isolation (1–2) as the first milestone.

**Recommended implementation sequence:** M0 → M1 → M2 → (M3, M4, M5 in
parallel) → M6 → M7 → M8 → M9 → M10 → M11 → M12.

---

*No code, configuration, rules, Firebase settings, production data or
deployments were changed in producing this proposal. The only file created
is this document.*
