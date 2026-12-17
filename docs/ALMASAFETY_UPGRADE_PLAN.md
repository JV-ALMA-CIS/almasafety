# AlmaSafety Upgrade: plan and phase status

Specification: `Desktop/AlmaSafety Upgrade.docx` (2026-12-08, 11 sections). No
`AlmaSafety Upgrade(1).docx` exists; this is the only copy.

Standing rules for every phase:
- Five roles only: Admin, Site Manager, Safety Officer, Foreman, Worker.
- A subcontractor's Safety Officer is not a sixth role: they use the existing Foreman platform account and permissions, may be displayed as "Subcontractor Safety Officer", and that designation must not expand access beyond the existing Foreman permission and assigned-crew scope (D-4). No organisation-wide or cross-subcontractor crew access.
- Admin adopts → Safety Officer verifies → Site Manager publishes. The Site Manager owns scheduling. Exception for individual daily activity briefings (D-7, revised 2026-12-11): no Admin adoption or routine Admin access; the Safety Officer publishes in one step (revised 2026-12-16).
- The developer is also the platform Admin and edits authoritative content only through the existing Admin account and workflow: no separate Developer role, account type, permission set or approval path, and developer status bypasses no step. The Admin must still formally adopt, the Safety Officer independently verifies safety meaning, and the Site Manager publishes after verification (confirming operational accuracy where applicable). AI cannot approve, adopt, verify or publish authoritative safety content (D-6).
- English and Kiswahili for all new screens. Safety instructions are never machine-translated.
- No Storage-dependent features until D2 is approved.
- No deploys, commits, pushes or production data changes without explicit approval.

## Phase status

Commit `42519a4` was deployed on 2026-12-16 (see `JVA_SAFETY_DEPLOYMENT_RECORD.md`). Notes below that say "not deployed" were correct on their own dates.

| Phase | Content | Status |
|---|---|---|
| 0 | Governance decisions G1–G7; demo environment check | G1–G7 approved 2026-12-11. Demo check: no demo organisation, project or accounts exist in production. Creating them (Phase 0b) needs separate approval. |
| 1 | Weekly Planner and primary-crew model; Safety Officer schedule removal and Reviews inbox; Gantt dates feed the planner | Verified 2026-12-11 (Flutter 1632/1632). Local only, not deployed. |
| 2 | Alert engine: categories A–D, grouping, history, escalation, acknowledgement | **Closed 2026-12-11.** See below. Local only, not deployed. |
| 3 | Induction and training; activity safety briefings (text and video) | **3a backend implemented and tested locally, 2026-12-11.** Corrections C1 (membership breaks) and C2 (Kiswahili workflow) implemented and tested locally, 2026-12-11. **3b app screens implemented, locally tested and closed, 2026-12-11** (backend induction 42/42; Flutter induction 26/26), with the remaining limitations listed under Phase 3b. 3c-text decisions D-7 and D-8 were approved and revised 2026-12-11 (no Admin adoption; automatic publication after both approvals; AI-generated Kiswahili, interim — see Phase 3c-text); The 3c-text approval steps were implemented locally on 2026-12-16 (see "Permissions, briefing approval and Stop Work screens"); the rest of 3c-text has not been checked against the approved decisions. 3c-video/AI-generated videos are deferred for January (blocked on D-9). Local only, not deployed. |
| 4 | Daily meetings; weekly and monthly meetings | Not started. Subcontractor model (D-4): each subcontractor's Foreman and Safety Officer (the latter on the existing Foreman account) may conduct the daily safety meeting when the Foreman is late or unavailable; the JV ALMA CIS Safety Officer retains company-level oversight. See D-4. |
| 5 | Inspections v2; 5b occupant-protection alerts (category E) | Not started |
| 6 | Signature and acknowledgement record with PIN | Not started |
| 7 | After D2 approval: audio, photos, attachments, signature images, paper forms, close-out evidence | Blocked on D2 |
| 8 | Translation of reports into English with review | Not started |
| 9 | Final UX consolidation | Not started |

### January launch priorities (2026-12-11)

The immediate priority is completing, integrating and testing the essential AlmaSafety features for January project use. In priority order for that work:

- Phase 3c-text structured daily activity briefings, integrated with adopted Safety Plans, AHAs and the active Gantt/schedule.
- Safety Officer approval and Site Manager operational confirmation, automatic publication after both approvals, and individual Worker/Foreman acknowledgements.
- Stop Work reporting, notifications and safety alerts using existing authorised workflows.
- All five roles and their permissions.
- English/Kiswahili behaviour.
- Mobile usability and January production readiness.

Deferred beyond January (not approved for immediate implementation):

- Visitor/occupant Stop Work reporting by site-specific QR code and unauthenticated mobile reporting page (see Phase 3c-text, Stop Work).
- AI-generated safety videos and their provider, cost and Storage decisions (D-9/D2). January uses the approved text-first, visual-first briefing experience with existing illustrations and icons.

### January 2027 data preparation — Demo organisation isolation (prepared 2026-12-12, NOT executed)

Live inventory (2026-12-12, read-only) established: project `jva-safety`; sole organisation JV ALMA CIS `WuRNtRXLWKSFrYVwLt4l` (not demo-marked); 8 Auth accounts (7 enabled: 2 platform Admins with no memberships + 5 operational accounts — Site Manager `6tmw…`, Safety Officers `Utlv…`/`wIZO…`, Foreman `yzTU…`, Worker `z7XQ…`, each with one JV membership; plus the disabled synthetic Gemini test Admin `DkqM…`, suspended 2026-12-02 after the A8 Vertex test and to remain untouched). All current JV operational data is demo/testing data; the JV organisation identity is preserved for January production use.

Approved approach: the five operational accounts become demo-only (backend `demo_isolation.ts` boundary already enforces demo-account ↔ demo-organisation exclusivity; Admins exempt and unchanged), in a new organisation with `isDemo: true`; JV memberships are removed only after Demo memberships verify; JV operational data is then wiped org-wide while preserving accounts, profiles, memberships (until migration), the org document, and historical evidence (`audit_logs`, `notification_events`, `notification_deliveries`, `ai_extraction_usage`).

Prepared locally (dry-run by default, focused fake-DB tests passing, nothing executed, no Firebase access taken during preparation):

- `tool/demo-provisioning/provision-demo-org.mjs` (12 tests) — creates the Demo organisation, marks the five accounts `demoAccount: true`, creates Demo memberships with existing roles and `siteIds: []`, verifies, then deletes JV memberships; fail-closed on any inventory drift; Admins and synthetic Admin snapshot-verified untouched.
- `tool/demo-seeding/seed-demo-data.mjs` (11 tests) — creates/verifies the Demo project and assigns an existing site to Foreman/Worker memberships. It deliberately never creates a site document: sites originate only from publishing an approved Safety Plan (`SITES_FROM_SAFETY_PLAN`), so the Demo site is produced via the in-app plan flow and then assigned.
- `tool/demo-cleanup/cleanup-org-data.mjs` (11 tests) — separate org-wide JV wipe: enumerates every subcollection recursively (including unlinked Safety Plans), classifies preserved evidence (never candidates) vs operational vs unknown (unknown fails execution closed), full-export + MD5-verified Storage backup before deletion, batched idempotent deletes, post-delete preservation verification. The earlier project/site allowlist script (`cleanup-demo-data.mjs`) is unchanged.

Execution blockers/decisions remaining: local ADC refresh token is revoked (`gcloud auth application-default login` required before any run); Demo organisation document ID to be chosen explicitly at execution; verified backup to be taken at execution time. No data has been deleted, no organisation created, and no accounts migrated.

## Phase 2 closure (2026-12-11)

**Verified:**
- Backend emulator tests: 1,512/1,512 passing (callables 1,085, Firestore rules 371, Storage rules 56).
- Build successful; lint clean.
- Flutter: 1654/1654 passing; `flutter analyze` shows only issues that predate Phase 2.

**Implemented:**
- Alert categories A–D on every existing alert source, plus new category C activity reminders.
- Grouping of A, C and D alerts. Urgent (B) alerts are never grouped.
- Alert history in server-only collections (`alert_groups`, `alert_history`).
- Acknowledgement safeguards. Acknowledging records only that the person has seen the alert. It never means a hazard is controlled, a corrective action is complete, work can continue, or a briefing or training is done. Stop Work and clearance checks are unchanged.
- "Who has seen it" for Site Managers and Safety Officers on urgent alerts, checked server-side.

**Escalation is disabled.** The mechanism exists, but the policy is empty, so nothing escalates. It stays disabled until the operational policy is explicitly approved.

**Outstanding decisions:**
1. Escalation recipients, timings and number of levels, per alert kind.
2. Which alerts must be acknowledged. Today all categorised alerts can be acknowledged and none is mandatory.
3. Category C timing. Today reminders go out when the week is published, and to anyone added to a published activity.
4. Grouping window. Today alerts group while the open alert is unread and unacknowledged, with no time limit.

**Outstanding language review (updated 2026-12-11, B3 interim process):**
- The new Kiswahili alert wording, especially the acknowledgement disclaimers, gets an AI-assisted language-quality check: spelling, grammar, clarity, natural phrasing, consistency and comparison with the English meaning. AI flags uncertain wording and proposes corrections; it approves nothing.
- A human Safety Officer verifies that the safety meaning is preserved.
- No reviewer identity is invented, and AI is never described as a native Kiswahili speaker.
- **This is an interim measure, not a substitute for review by a qualified native Kiswahili speaker.**

**Known limitations:** alert titles and messages are English server text, as for all notifications. A deploy review is needed for the new functions and triggers.

## Permissions, briefings, Stop Work and scheduling (2026-12-16)

Implemented locally. Not committed or deployed.

- **Inspections (G3):** the Admin and Safety Officers manage checklists; the Site Manager does not. The Site Manager or a Safety Officer signs off an inspection, never the person who did it. JV ALMA CIS has one Site Manager, so a Safety Officer signs off that person's inspections.
- **Daily briefings (D-7, revised 2026-12-16):** one step. The Safety Officer publishes or returns a briefing. The Site Manager does not confirm it. Publishing also covers the same activity's other identical days. Kiswahili is labelled AI-written and AI-checked, and English is authoritative (D-8).
- **Safety Officer reporting:** Safety Officers can report hazards and incidents at any site, and the site's crew are alerted. Workers get a general incident alert without names or description.
- **Stop Work, who can stop:** every operational role records a stop. Occupants and visitors have no account, so anyone with the app records it for them.
- **Stop Work, what is recorded:** who called it and why, the emergency response (what was done, anyone hurt or taken to hospital), each Foreman's headcount, corrective actions and the resumption. Work cannot resume until the emergency record exists, everyone is accounted for where there was danger, and every linked action is complete. Only a Safety Officer authorises work to resume.
- **Scheduling, one page:** the Site Manager picks one or several activities, adds activities and sub-activities by hand, picks any days from today onwards, and picks Foremen. "Type of work" is gone. An urgent mark notifies the crew.
- **Scheduling, crews:** each Foreman's crew is added automatically. Foremen can set their own crew. The Site Manager does not pick Workers.
- **Scheduling, controls:** an activity that is not in the Safety Plan stays "not cleared" until a Safety Officer sets its controls.
- **Scheduling, reasons:** changing or cancelling published work needs a reason (one tap). Adding work or marking it urgent does not.
- **Week calendar:** the Site Manager sees every project's week as a colour-coded calendar (a column per day and a row per project; day by day on a phone). Each activity has its own colour, the same on every project. Red is urgent.
- **Safety alerts are reminders (user, 2026-12-16):** each person on the day's work gets one short reminder at 07:00 (today's work) and 19:00 (tomorrow's work, with what to do when sick): the plan's PPE, a tip per kind of work, water, sun and rain. The crew briefing has the detail. The weather lines use the day's forecast for the site's town (see below). The general tips are fixed text a Safety Officer has not yet reviewed.
- **Ready for work:** the crew and Foreman confirm a briefing with "I've read this. I'm ready to work safely". This is stored as `ready: true` and, as before (P3-13), satisfies only that activity's briefing requirement.
- **Escalation:** stays off. The user describes safety alerts as reminders.
- **Weather by town (user, 2026-12-16):** the reminders use the Google Maps Platform Weather API (user's choice), called with the functions' own identity, no API key. Only the town's fixed coordinates are sent. The town is read from the site's location in its published Safety Plan against a fixed list of Kenyan towns. With no known town or a failed request, the reminder says "if it is sunny / if it rains". Google restricts storing forecasts, so the stored reminder holds words and advice, not figures, and credits Google Maps.
- **Daily meeting recorders (user, 2026-12-16):** only the Foreman account (shared with the subcontractor's Safety Officer) and the company Safety Officer. A Worker, subcontractor or not, can no longer record one.
- **Emergency button (2026-12-16):** anyone on site raises a fire, collapse, burst water, storm, electrical or other danger in two taps. Everyone on the site (crew, Foremen) plus the Safety Officers and the Site Manager is alerted at once, in English and Kiswahili. It is a Stop Work for the whole site, so the headcount and the Safety Officer's all-clear apply; the crew also gets the all-clear. Repeats of the same emergency within 30 minutes join one record. With no signal the app says nobody has been alerted. The instructions are fixed texts a Safety Officer and a Kiswahili speaker have not yet checked.
- **Storm watch (2026-12-16):** every hour from 06:00 to 17:00 the people at work that day, and the Safety Officers, are warned when hail or a likely thunderstorm (60% or more) is forecast for the site's town in the next three hours, at most once per half day.
- **Safety Officer edits a sent daily meeting (2026-12-16):** the review list shows the Foreman's summary with "Edit summary" before "Publish". The Foreman's own version stays in the submission. Attachments and audio wait for D2.
- **PIN per worker (user, 2026-12-16):** decided: each worker confirms with a PIN on the Foreman's device; a Foreman never confirms for them. Sites without phones do allow the Foreman's device (phone, tablet or computer). Built 2026-12-17, see "Workers on the Foreman's device".
- **Crew briefings as picture cards (2026-12-16):** the crew goes through the work, each hazard with its controls, the PPE and the approved wording, then confirms they are ready. The Safety Officer can preview it as the crew sees it. Pictures are chosen from words in the plan; they illustrate and never replace the text. Past days are collapsed.
- **Pre-Start follows the day's work (2026-12-16):** PPE, tools and controls are asked only when the plan names them for the activities scheduled that day.
- **Safety Officer plan review in three steps (2026-12-16):** put every item in its place, check the items, confirm and send to the Site Manager. The officer may now also adopt, reject or defer proposals while the version is in review. Verifying a draft opens the review. An officer still cannot verify wording they changed.
- **Still open:** AI videos need D-9 and D2. Evidence-file access waits for D2. New Kiswahili text needs checking.

## Phase 3: Induction and training

**Status:**
- 3a (backend) is implemented and tested locally, with corrections C1 and C2.
- 3b (app screens) is implemented and tested locally (2026-12-11), with known limitations.
- 3c-text (activity text briefings) decisions approved (revised 2026-12-11); implementation not started — the immediate January priority.
- 3c-video (AI-generated activity videos) is deferred for January (blocked on D-9); January uses the text-first, visual-first briefing experience with existing illustrations and icons.
- Not deployed.

### Decisions (2026-12-11)
| # | Decision |
|---|---|
| P3-1 | Provisional assignment is allowed. The person shows "Not inducted – Not cleared". A Pre-Start **GO** is refused when an assigned worker is not inducted. Meeting attendance stays independent of induction (D7). |
| P3-2 | PIN is deferred to Phase 6. Phase 3 uses the worker's own signed-in account, including a fresh sign-in on a shared device. Every acknowledgement is an individual, auditable record. |
| P3-3 | No National ID or passport number is collected, and there is no identity view. These details need an established necessity and an approved privacy and retention policy first. |
| P3-4 | Induction content: Admin adopts → Safety Officer verifies → Site Manager publishes. Kiswahili follows B3 and the Kiswahili workflow below, and is never machine-translated. |
| P3-5 | The Safety Officer and Site Manager conduct inductions. Foremen may assist, but cannot record or acknowledge an induction for a worker. |
| P3-6 | The refresher capability is built with no intervals switched on. |
| P3-7 | A newly published induction version requires everyone to acknowledge it again. The time-gap trigger for returning workers stays off. |
| P3-8 | At most 2 seconds of a video may be left unplayed, checked the same way in the app and on the server. Existing valid acknowledgements stay valid. |
| P3-9 | Existing workers are grandfathered in through an explicit Site Manager sign-off that names each person and is audited. Nobody is blocked automatically. |
| P3-10 | Phase 3 covers people with accounts only. |
| P3-11 | **Activity safety briefings: text and video.** See "Activity safety briefings" below. |
| P3-12 | **Induction video is optional.** Induction works without a video. A video is never a prerequisite for induction or acknowledgement. Existing activity-video access permissions are not widened for it. |
| P3-13 | **Text briefing acknowledgement counts (approved 2026-12-11).** A worker's own acknowledgement of an approved activity text briefing completes that briefing requirement, even when no video exists. See "Activity safety briefings" below. |

**Also required:**
- Project induction, activity briefings, video completion, acknowledgement and work clearance stay separate records and separate checks.
- The register stays simple and is pre-filled from existing project, site and crew membership.
- The five roles and existing security and governance are unchanged.
- No ID collection, no PINs, no Storage-dependent features, and no refresher or time-gap trigger switched on.

### Where Phase 3 departs from the specification
- **ID (spec §5):** not collected (P3-3).
- **Signature (spec §4–5):** an acknowledgement through the worker's own signed-in account. PIN comes in Phase 6; drawn signatures and paper forms wait for D2 (Phase 7).
- **Kiswahili review (B3):** an interim AI-assisted check plus Safety Officer verification, not a qualified native-speaker review.

### Blocker decisions (approved 2026-12-11; B3 updated 2026-12-11)
- **B1. Enforcement start and grandfathering.**
  - Induction applies to a project from the moment its first induction version is published.
  - At that moment, the existing members of the project and its sites are snapshotted as **Awaiting sign-off**. Awaiting sign-off stays a separate status from Inducted.
  - Their Pre-Start GO is not refused automatically.
  - Each one leaves Awaiting sign-off through the Site Manager's individual, audited sign-off, or by being inducted.
  - Workers added after that moment must complete induction before a GO is accepted.
  - The exemption lasts only while the person stays on the project without a break. Removal ends it; see C1.
- **B2. New induction versions.**
  - Publishing a new version makes earlier acknowledgements insufficient. The affected workers become **Re-acknowledgement due**.
  - A Pre-Start GO is refused until they acknowledge the new version. STOP is always available. There is no grace period.
  - The Site Manager and Safety Officer can see who is affected.
  - Recommended practice: publish new versions around shift changes.
- **B3. Language (interim process; replaces the named-reviewer requirement).**
  - English and Kiswahili must both be complete before publication, and both belong to the same published version.
  - Kiswahili content is never machine-translated and published automatically.
  - Editing and verification follow the Kiswahili workflow below.
  - AI may check language quality: spelling, grammar, clarity, natural phrasing, consistency, and comparison with the English meaning. AI flags uncertain wording and proposes corrections. It never approves anything and never verifies safety meaning.
  - The Safety Officer stays responsible for verifying that the Kiswahili safety instructions keep the intended safety meaning.
  - Each version records the AI review result, its date, the content version it covered, and the Safety Officer's own verification.
  - No human reviewer's name is ever invented, and AI is never described as a native Kiswahili speaker.
  - **This AI review is an interim quality-control measure. It is not a substitute for review by a qualified native Kiswahili speaker.**
  - A named human reviewer is not a condition for publication.
- **Assigned worker (P3-1).** A worker is assigned when they are on an activity scheduled for today in an issued week, using the existing field-day rule.

### Kiswahili editing and independent verification (approved 2026-12-11)
- The Admin (including the developer, who is also the platform Admin — D-6) or the Safety Officer may propose or edit Kiswahili wording, through the existing Admin workflow.
- If the Safety Officer edits the content, it goes back to the Admin for adoption.
- The Safety Officer then independently verifies the adopted version.
- The Site Manager publishes.
- AI checks language quality and flags uncertainty. It never approves anything and never verifies safety meaning.
- Safety instructions are never machine-translated.

### Activity safety briefings: text and video (P3-11, P3-13)
**Text briefings:**
- Concise, activity-specific text is generated from the adopted Safety Plan and AHA when activities are scheduled.
- It never invents or independently changes hazards, controls, PPE requirements or safety instructions, and it keeps references to the source sections that support it.
- Every text briefing is approved before delivery. Any substantive change to safety content needs human verification before delivery.
- A briefing counts as complete only when both English and Kiswahili exist. For activity briefings, the Kiswahili is AI-generated from the approved English briefing and separately AI-checked (meaning, omissions, terminology, consistency), recorded as AI-generated and AI-checked — not human-verified — with the English authoritative if discrepancies arise; this is interim until a qualified human reviewer is available (D-8, revised 2026-12-11). This briefing-only exception does not change induction, where safety instructions are never machine-translated.
- The text is always available, even when video generation fails, is late or isn't possible. A worker may receive text only, or text and video. Video generation never holds up delivery of the text.

**Acknowledging a text briefing (P3-13):**
- The worker's own individual acknowledgement of an approved text briefing completes that one briefing requirement, even when no video exists.
- The record holds the worker, the activity, the briefing version and the time.
- It meets only that briefing requirement. It does **not** satisfy project induction, video completion where that is separately required, Pre-Start, hazard controls, or any other clearance requirement.
- The existing in-person alternative briefing stays available.
- Briefing completion and work clearance stay separate.

**AI-generated videos:**
- Optional.
- They must use approved source material, and the existing video approval process (mandatory in-person review and the Admin's decision) applies before workers see them.
- No new Storage workflow is assumed to be approved.
- **Blocked** until the provider, the cost and an acceptable storage approach under D2 are confirmed.
- Video availability is never a condition for work clearance.

### Corrections to Phase 3a
- **C1. A break in project membership: implemented and tested locally, 2026-12-11. Not deployed.**
  - Removal from the project ends the person's grandfathering exemption: both Awaiting sign-off and the Site Manager's sign-off.
  - Someone added back after enforcement has started must complete induction before a Pre-Start GO. They don't inherit an old Awaiting sign-off exemption.
  - Old induction clearance is never silently carried across a break in project membership.
  - The B1 rules are unchanged for members who stay on the project without a break.
  - Membership changes that need emulator tests, each with project scope and GO/STOP behaviour checked:
    1. removed from every site of the project, then added back;
    2. membership suspended, then reactivated;
    3. membership ended, then created again.
  - **How it works (corrected 2026-12-11: enforcement is synchronous):**
    - A person is on a project while their account is active, their membership is active, and one of their sites belongs to that project.
    - Every function that changes these facts records an induction break in the **same commit** as the change (`induction_breaks.ts`). Pre-Start GO never waits for a trigger. Leaving a project is a break, and so is joining one the person was not on, so clearance from an earlier stint never comes back. The mutation paths are:
      - account approval (`approveAccount`) and adding a membership (`addOrganizationMembership`);
      - membership suspension and reinstatement (`suspendMembership`, `reinstateMembership`);
      - site assignment and removal (`assignWorkerToSite`, `removeWorkerFromSite`);
      - role change (`changeMembershipRole`), which clears sites when moving into the Safety Officer role;
      - account suspension and reinstatement (`suspendActiveAccount`, `reinstateSuspendedAccount`; D-10).
    - Creating an organization gives the Site Manager a membership with no sites, so it puts nobody on a project.
    - A break is stored on the project's induction programme as `membershipBreaks.{uid}` (the commit time). An audit entry gives the reason and cause: suspended, terminated, removed from the project, account suspended, or joined the project.
    - The membership trigger (`onMembershipChangedForInduction`, retried on failure) is now only a reconciliation backstop. It catches writes made outside these functions, such as a console edit or deletion, records any break not already recorded, and audits only what it adds.
    - The status rule used by Pre-Start GO, schedule clearance, the register, sign-off and the worker's own view ignores any induction or sign-off given at or before the break. It also ignores the B1 snapshot once a break follows enforcement.
    - Records, their history and the snapshot are kept unchanged for audit.
    - Moving between sites of the same project (added before removed), changing other membership details, or a temporary absence is not a break.
  - **Tests:**
    - Synchronous enforcement, with no trigger delivered: removal from the last project site and re-assignment; same-day membership suspension and reinstatement; termination and recreation through the app; account suspension and same-day reinstatement across two projects; a temporary absence. Each checks that GO is refused and STOP accepted.
    - Reconciliation through the trigger: all three membership changes, a temporary absence, project scoping, idempotent redelivery, and a break before enforcement.
- **C2. Kiswahili workflow: implemented and tested locally, 2026-12-11. Not deployed.**
  - The named-reviewer requirement (`recordInductionKiswahiliReview`) is removed. No reviewer name is recorded or invented.
  - The Admin owns the draft and edits it (`saveInductionDraft`).
  - A Safety Officer may edit the Kiswahili of a draft or adopted version (`editInductionKiswahili`). The English stays the Admin's. The edit returns the version to draft for the Admin to adopt again, clears the AI check, and records the editor.
  - The Admin or a Safety Officer records the AI language-quality check (`recordInductionLanguageCheck`):
    - the result (no issues found, or issues flagged);
    - the six areas checked: spelling, grammar, clarity, natural phrasing, consistency, alignment with the English;
    - each finding, with an optional suggestion and an "uncertain" flag;
    - the date checked;
    - the exact content checked (content hash and version number). The server refuses a check of different text.
  - The check changes no status. It never approves, adopts, verifies or publishes. Every view of it carries the notice that it is interim QA and not a substitute for review by a qualified native Kiswahili speaker.
  - The Admin adopts only a complete bilingual version with a check of exactly its current text.
  - A Safety Officer verifies with an explicit confirmation that the Kiswahili keeps the safety meaning of the English. The verifier must differ from the creator, the adopter and **every Safety Officer who edited that version** (D-5 decided 2026-12-11: a different person). The editor stays excluded even after a return and re-adoption.
  - The Site Manager publishes only a verified version, independently of everyone above.
  - The developer is also the platform Admin, with no separate Developer role, account type, permission set or approval path: they prepare and edit through the existing Admin account and workflow, and the Admin must still formally adopt. Developer status bypasses no governance step (D-6, approved 2026-12-11).

### Pending decisions
- **D-1. Previously inducted workers after a break:** approved 2026-12-11 and implemented in C1. They become Not inducted and must acknowledge the currently published version before a Pre-Start GO. Earlier records are kept unchanged.
- **D-2. Short suspensions:** approved 2026-12-11 and implemented in C1. Any actual suspension or termination of project membership is a break, even if reactivated the same day. A temporary absence that doesn't end or suspend the membership is not.
- **D-3. People signed off and then a new version:** approved 2026-12-11, already implemented by B2 in 3a.
  - When a new induction version is published, previously inducted Workers and Foremen, subcontracted or not, become **Re-acknowledgement due**.
  - So do Workers and Foremen who had an individual, audited Site Manager sign-off exemption.
  - Pre-Start GO stays refused until the person's own acknowledgement of the current version. STOP stays accepted.
  - Nobody's role or subcontractor status changes.
- **D-4. Phone number visibility:** approved 2026-12-11. JV ALMA CIS Safety Officers may view phone numbers for Workers and Foremen at sites within their safety oversight. Site Managers retain their existing phone-number access. Subcontractor Foremen retain existing access to phone numbers for their assigned crews. The register currently withholds phone numbers from the Safety Officer; this decision approves the visibility above within that oversight scope. A subcontractor's Safety Officer uses the existing Foreman platform account and permissions, and their displayed designation may be "Subcontractor Safety Officer". This designation is not a new platform role, account type or permission set — do not create a sixth role — and displaying it must not silently expand access beyond the existing Foreman permission and assigned-crew scope. Subcontractor personnel are not granted organisation-wide access or access to other subcontractors' crews. See the subcontractor operating model below.
- **D-5. Independence after a Safety Officer's edit:** decided 2026-12-11. A different Safety Officer must verify (implemented in C2). Where a site has only one Safety Officer, they should not edit the Kiswahili themselves if they are to verify it.
- **D-6. Developer/Admin content editing:** approved 2026-12-11. The developer is also the platform Admin. The developer may prepare and edit authoritative induction and activity-briefing drafts through the existing Admin account and Admin workflow. No separate Developer role, account type, permission set or approval path is required. The Admin must formally adopt the completed content, the Safety Officer independently verifies safety meaning, and the Site Manager publishes after verification and confirms operational accuracy where applicable. Developer status does not bypass the established governance workflow. AI cannot approve, adopt, verify or publish authoritative safety content. For individual daily activity briefings, Admin adoption and routine Admin access were removed on 2026-12-11 (D-7 revision) and AI-generated Kiswahili is a briefing-only exception (D-8 revision); the formal adoption step and human-authored Kiswahili continue to apply to induction content.
- **D-7. Activity/crew briefing approval:** **revised 2026-12-16: the Safety Officer publishes in one step, with no Site Manager confirmation. The two-approval wording below is superseded.** Approved 2026-12-11; revised 2026-12-11, superseding the earlier requirement for Admin adoption of every activity briefing. AI prepares an initial English draft and an AI-generated Kiswahili version only from the adopted Safety Plan/AHA and the specific scheduled activity, and must not invent safety requirements. The Safety Officer prepares/edits the briefing as necessary and approves its safety content. The Site Manager confirms operational accuracy against the scheduled work, assigned crew and actual site conditions. AlmaSafety automatically publishes once both approvals are recorded — there is no separate Site Manager Publish action — and assigned Workers and Foremen then individually acknowledge. The Admin has no routine role in the individual daily activity briefing workflow: Admin responsibility is project setup (uploading authoritative Safety Plans, AHAs and Gantts) and addressing platform/feature issues, and the Admin should not be required to monitor or approve daily briefings. STOP conditions may be included only where explicitly supported by authoritative source information and verified by the Safety Officer. See Phase 3c-text.
- **D-8. Activity briefing Kiswahili:** approved 2026-12-11; revised 2026-12-11 for activity briefings only. There are currently no reliable human Kiswahili authors/reviewers. AI may generate the Kiswahili from the approved English briefing and perform a separate quality check (meaning, omissions, terminology, consistency); the translation is recorded as AI-generated and AI-checked, not human-verified, and the English remains authoritative if discrepancies arise. This is an interim approach until a qualified human reviewer becomes available. It applies to activity briefings only and does not extend to induction content, whose human-authored B3/C2 workflow is unchanged. No reviewer identities are invented or assumed. See Phase 3c-text.
- **D-9. AI video generation:** provider, cost, and storage approach under D2.
- **D-10. Account-level suspension:** approved 2026-12-11 and implemented in C1. Suspending an account ends induction clearance on every project of every membership the person holds. Reactivation, even on the same day, does not restore it; the person must acknowledge the currently published version before a GO. A temporary absence without account suspension is unaffected.

**Subcontractor operating model (D-4, approved 2026-12-11):**
- Each subcontractor company has its own Foreman and Safety Officer.
- They work together to supervise and manage their assigned Workers/crew.
- Either the Foreman or the subcontractor Safety Officer may conduct the daily safety meeting when the Foreman is late or unavailable.
- The existing Foreman account is used when the subcontractor Safety Officer performs this function.
- The JV ALMA CIS Safety Officer retains the independent company-level safety oversight and review responsibilities.
- Existing meeting records, attribution and auditability are preserved. The subcontractor Safety Officer is not represented as a separate platform role: "Subcontractor Safety Officer" is a displayed designation on the existing Foreman account and permissions only, with no organisation-wide access and no access to other subcontractors' crews.

### Implementation sequence
1. **3a, backend:** done and tested locally.
2. **3a corrections:**
   - C1 and C2 are implemented and tested locally (2026-12-11). Not deployed.
3. **3b, app screens:** implemented, locally tested and closed, 2026-12-11. Not deployed. Includes the app-side 2-second video rule, the induction screens and register, a visible notice when an offline GO is refused, Foreman assigned-assistant session access, and server-backed open-session visibility in the register. See Phase 3b below for test results and remaining limitations.
4. **3c-text, activity text briefings (P3-11, P3-13):** decisions approved (revised 2026-12-11), not started — the immediate January priority, to be completed, integrated and tested for January project use. Approved workflow: AI prepares the initial English draft and AI-generated Kiswahili version → Safety Officer prepares/edits and approves safety content → Site Manager confirms operational accuracy → automatic publication (no Admin adoption, no separate Site Manager Publish action) → individual acknowledgement by assigned Workers/Foremen. Kiswahili is recorded as AI-generated and AI-checked, not human-verified, with English authoritative; this briefing-only interim does not change induction. See Phase 3c-text below for the full revised decisions. Will update the briefing-satisfaction rules and tests so an approved text briefing acknowledgement completes its own requirement, keeping the in-person option.
5. **3c-video, AI-generated activity videos:** deferred for January; blocked on D-9. January uses the approved text-first, visual-first briefing experience with existing illustrations and icons.

### Phase 3a: backend (2026-12-11)
**Status:** implemented and tested locally, with corrections C1 and C2. Not deployed.

**Tests:**
- Backend emulator tests: 1,537/1,537 passing (callables 1,109, Firestore rules 372, Storage rules 56).
- Build successful; lint clean (one existing warning in `video_callable.ts`).
- After C2 (2026-12-11): induction suite 27/27 passing; build and lint of the changed files clean. Other suites were not rerun, as no other code they exercise changed.
- After C1 (2026-12-11): induction suite 34/34 passing. The directly affected suites (Pre-Start, schedule, site assignment and the two that load every export) pass 161/161. Build and lint of the changed files clean.
- After the C1 synchronous-enforcement correction and D-10 (2026-12-11): 11 affected suites pass 325/325, including induction 39/39. The suites cover induction, approval, site assignment, the Safety Officer role and read access, demo isolation, organization, Pre-Start, schedule, operational denial and runtime configuration. Build and lint of the changed files clean.

**Implemented:**
- The content chain, with the updated B3 and the Kiswahili workflow (C2).
- The B1 snapshot and Site Manager sign-off.
- Individual acknowledgement on the person's own device, a shared device or an assisted device.
- B2 re-acknowledgement.
- Pre-Start GO refused while STOP is always accepted.
- "Not inducted – Not cleared" in schedule clearance.
- The induction register.
- Refresher and time-gap checks built but switched off.
- G5: at most 2 seconds of a video left unplayed.
- No induction video (P3-12).

### Phase 3b: app screens (2026-12-11)
**Status: closed.** Implemented and locally tested, 2026-12-11. Not deployed. The original screens needed no backend, rules, index or configuration change; the session-visibility fixes below (2026-12-11) added one narrowly scoped callable.

**Screens (menu item "Project Induction"):**
- **Admin:** creates and edits drafts (a new draft starts from the current version), records the AI language check, and adopts. Adopt stays disabled until the content is complete in both languages and checked.
- **Safety Officer:** edits the Kiswahili with the English shown for reference, records the AI language check, returns a version to the Admin, and verifies after confirming the safety meaning. Verify is disabled, with an explanation, for a Safety Officer who edited or adopted that version. The server check (D-5) still applies.
- **Site Manager:** publishes a verified version (first-version and next-version explanations), sees the register, starts and closes sessions (with an optional assisting Foreman), and signs off people who are Awaiting sign-off.
- **Foreman and Worker:** see their own status per project and the induction content, and acknowledge their own induction when a session is open, from their own phone or with a fresh sign-in on a shared phone. A Foreman never acknowledges for a worker. Assisted acknowledgement needs the worker's own PIN (their own email and password until 2026-12-17) on the conductor's device, or — for a session recorded with that Foreman as the assisting Foreman — on the Foreman's own device (see the fixes below). A subcontractor's Safety Officer works through this existing Foreman account, displayed designation only and not a sixth role (D-4).
- **Register:** pre-filled list of people with status, colour and icon (Awaiting sign-off, Not inducted, Inducted, Re-acknowledgement due). Choosing people from the list is the only data entry. The Safety Officer sees the register but cannot sign off. Phone numbers are shown to the Site Manager only (from the server); D-4 (approved 2026-12-11) approves JV ALMA CIS Safety Officer visibility of Workers' and Foremen's phone numbers at sites within their safety oversight, while the register currently withholds them from the Safety Officer.
- Induction stays a separate menu item and record, apart from briefings, meetings and alerts.

**Video rule:** the app now uses the server rule (G5): at most 2 seconds unplayed, measured from actual playback, with gaps of 1 second or less joined as on the server. The previous 90% threshold is removed. Existing valid acknowledgements are unchanged.

**Pre-Start:**
- A worker who is not cleared sees why before answering, with a link to Project Induction. STOP stays available.
- A GO saved offline is shown as "Not confirmed yet", never as approved. If the person is not cleared, the app says the GO will be refused.
- A GO refused after sync because of induction shows a clear card: not cleared, complete the induction first, STOP is still accepted.

**Languages:** all new screens and messages are in English and Kiswahili. Server errors in Kiswahili are mapped to Kiswahili messages; unknown errors fall back to a general Kiswahili message, never raw English. The new Kiswahili strings are AI-drafted and need Safety Officer verification under B3 before field use.

**Session-visibility fixes (2026-12-11):**
- **Foreman assisted sessions:** the new `getForemanAssistedInductionSessions` callable lists only OPEN sessions recorded with the caller as the assisting Foreman (`assistingForemanUid`), on live projects one of their active sites belongs to. It requires an active Foreman membership; no other role may call it, and listing grants nothing — a Foreman still cannot start, close, publish or manage a session, and the assisted acknowledgement still needs the invitee's own fresh sign-in (the server now also checks that an assisting-Foreman device holder is still on a live site of the session's project). The Foreman's Project Induction screen shows these sessions ("Induction sessions you are assisting"), with no close button and no assisted button for the Foreman's own invitee entry. No phone numbers are returned.
- **Persistent open sessions in the register:** `getInductionRegister` now also returns the project's currently open sessions (invitee names and who has acknowledged; phone numbers only as before, Site Manager only). The register renders them from that server response on every entry or revisit and reloads after starting, closing, signing off or an assisted acknowledgement — screen-local session state was removed. There is deliberately no polling or live subscription, so a session started or closed elsewhere appears the next time the register or the Foreman's list loads.

**Tests:** `test/features/induction/induction_test.dart` (26 tests: statuses, the 2-second rule, role actions, independent verification, register sign-off, own acknowledgement, Kiswahili errors, Pre-Start induction card, offline GO, refused GO after sync in Kiswahili, routes, plus open-session listing/refresh and the Foreman assisted boundaries). The affected suites pass: Pre-Start, routing, learning videos, work schedule and dashboard. Backend: induction callable suite 42/42 (including 3 new open-session visibility tests), and the two suites that load every export pass with the new callable exported; TypeScript build clean; backend lint shows only the one pre-existing `video_callable.ts` warning. `flutter analyze` shows only three pre-existing issues, all in files 3b didn't touch.

**Known limitations:**
- No live cross-device session updates: open-session lists refresh on screen entry and after the user's own actions, with no polling or subscription, so a session started or closed on another device appears at the next load.
- The Foreman's assisted list shows open sessions only, not closed-session history.
- The new Kiswahili strings are AI-drafted and await Safety Officer verification under B3 before field use.
- No real-device testing: the new screens have not been tried on field devices.
- The AI language check result is entered by hand; the app makes no AI call.
- Not deployed.

### Phase 3c-text: activity text briefings (decisions approved and revised; approval steps implemented 2026-12-16)

**Status:** D-7 and D-8 approved 2026-12-11 and revised 2026-12-11. Implementation not started — the immediate January priority, to be completed, integrated and tested for January project use. This revision supersedes the earlier D-7 requirement for Admin adoption of every activity briefing and the earlier human-authored-Kiswahili requirement for activity briefings. Induction governance is unchanged.

**Update 2026-12-16:** D-7 is now one step: the Safety Officer publishes, and the Site Manager does not confirm. This and the AI Kiswahili check are implemented locally and not deployed. The remaining decisions in this section, including the warning for an active Stop Work at briefing time, have not been checked against the code.

**Approved workflow:**
1. AI prepares an initial English draft and an AI-generated Kiswahili version from the adopted Safety Plan/AHA and the specific scheduled activity.
2. Safety Officer edits the briefing if necessary and publishes it.
3. Assigned Workers and Foremen receive and individually acknowledge the briefing.

**D-7 — Activity/Crew Briefing Approval (approved 2026-12-11, revised 2026-12-16):**
1. AI prepares drafts only from the adopted Safety Plan, AHA and the specific scheduled activity. It must not invent safety requirements. AI assists but cannot approve or publish.
2. The Safety Officer publishes. No second approval is needed.
3. The Safety Officer owns safety content, not scheduling. The Site Manager has no briefing task.
4. Workers and Foremen individually acknowledge the approved text briefing.
5. Admin does not participate in routine daily briefing governance. The Admin's role is project setup — uploading authoritative Safety Plans, AHAs and Gantts — and addressing platform/feature issues when necessary; the Admin should not be required to monitor or approve daily briefings. No new role or permission set is introduced.

**D-8 — Activity Briefing Kiswahili (approved 2026-12-11, revised 2026-12-11):**
1. There are currently no reliable human Kiswahili authors/reviewers available.
2. AI may generate the Kiswahili from the approved English briefing, and perform a separate quality check for meaning, omissions, terminology and consistency.
3. The translation is recorded as AI-generated and AI-checked, not human-verified. The English remains authoritative if discrepancies arise.
4. This is an interim approach, with a controlled transition to qualified human Kiswahili review when a reviewer becomes available. No reviewer identities are invented or assumed.
5. This applies to activity briefings only. It does not extend to induction content, whose human-authored B3/C2 workflow is unchanged.

**Stop Work:**
- AI must never invent, infer or initiate a Stop Work event.
- Anyone present on site may raise a Stop Work concern, including Site Managers, Foremen, crew members, occupants during renovations and visitors.
- AlmaSafety documents the event, circumstances, injuries (if any), immediate actions, notifications, investigation, corrective actions and the report/audit trail. AI may assist with report organisation and summarisation but cannot fabricate events.
- Any STOP conditions included in activity briefings must be explicitly supported by authoritative source information and verified by the Safety Officer. No STOP taxonomy is introduced by this plan.
- **January process (revised 2026-12-16):** visitors and occupants tell anyone on site who has the app, and that person records the stop for them. No visitor accounts, sixth role, public reporting endpoints or QR functionality are created for January, and current permissions are not assumed to support unauthenticated reporting.
- **Deferred proposal (not approved for immediate implementation):** a site-specific QR code linking to an unauthenticated mobile reporting page, preserved as a future feature. It requires a separate access-design review; the separate Stop Work reporting/management workflow is otherwise unchanged.
- **Active Stop Work at briefing time:** if a Stop Work event is active when a briefing is due, the briefing is still delivered with a prominent warning: **STOP WORK ACTIVE — DO NOT START THIS ACTIVITY**. Appropriate notifications and safety alerts are also sent to affected people, following the existing approved recipient and site-scoping rules. Acknowledging a briefing or an alert does not resolve Stop Work.

**Citations:**
- Workers and Foremen see simple source references in briefings, including the Safety Plan/AHA document, page and section.
- Supervisors retain full citation details.
- All parties also receive hard copies of project safety information, hazards and controls during induction.

**Legacy data:**
- There are no existing user-facing daily activity briefings requiring migration. Existing data belongs to a demo project that will not be visible to January users.
- The new structured workflow applies from the first real project. No legacy briefing migration or grandfathering is needed, and demo data is not deleted or modified.

**Important distinctions:**
- Safety Officer approval covers safety content and meaning. Site Manager confirmation covers operational accuracy only. Both are mandatory before release, after which publication is automatic.
- The Safety Officer may edit and approve the same daily briefing version; no second Safety Officer is required for daily briefings. This briefing-specific clarification does not change induction independence rules.
- Individual text acknowledgement satisfies only that specific activity briefing requirement; it does not replace induction, video completion where separately required, Pre-Start clearance, hazard controls or other work-clearance requirements. Acknowledging a briefing or alert never resolves Stop Work.
- The in-person briefing alternative is preserved.
- AI assists but cannot approve or publish. The Admin does not participate in routine daily briefing governance.

**Previously approved requirements:**
- Text is generated from the adopted Safety Plan/AHA for scheduled activities.
- AI must not invent safety requirements.
- Approved text must remain available even when video generation fails or is unavailable.
- A worker's own acknowledgement of approved activity text satisfies that specific briefing requirement.
- This does not replace induction, video completion where separately required, Pre-Start clearance, hazard controls or other work-clearance requirements.
- In-person briefing remains an alternative.

3c-video (AI-generated activity videos) is separate and deferred for January: provider, cost and Storage decisions (D-9/D2) remain deferred, and January uses the approved text-first, visual-first briefing experience with existing illustrations and icons.

## Decisions of 2026-12-17

**D2 file storage — approved by the owner.** Attachments and audio on daily meetings may be built on the existing project storage. The stricter M1a Storage rules are live since 2026-12-15. Milestones that need a staging project, new Google identities, IAM changes, or moving or deleting stored files still need their own approval.

**Advisory notes before verifying.** The Admin uploads the Safety Plan, AHA and Gantt; AI reads them; the Admin clicks Adopt all. That call also hands the package to the Safety Officer as soon as the site is in the draft, taking unplaced items and advisory notes with it. Both officers (SSHO and Site Engineer) are notified with the number of notes. The notes are at the top of the Safety Officer's review and on their dashboard. Verify all and sending to the Site Manager are refused by the server until each note has a decision. This replaces the earlier rule that AI findings never block the review.

**One blank box for a decision.** "Clarified / Corrected / Not applicable" and the required source document are gone. The officer writes the decision in their own words; name and time are kept (`decided`). Older resolutions stay readable. One choice remains, only for a gap that names the work it affects: keep that work stopped until the plan is corrected.

**"Network error" on Extract and Adopt all.** Not a network fault: the server took 105 s and 91 s and finished, but the app gave up after about a minute. The app now waits up to 10 minutes and says it is still working.

**Daily meeting files.** After a Foreman sends a daily meeting, the company Safety Officer can add documents, photos and audio (and remove them until publishing). The Site Manager opens them. The server refuses a file that was never uploaded. The Foreman can also record the meeting inside the app (any language, at most 60 minutes), choose an audio file, or photograph notes written on paper. A meeting with audio cannot be sent without a written summary. A recording that could not be uploaded is kept on the open page to send again.

**Two Safety Officer titles.** SSHO and Site Engineer are both the Safety Officer role with the same permissions. The Admin chooses the title when approving, or later under users. It is shown in the app and kept on meeting records.

**PIN sign-in.** Two ways to sign in: email and password, or a 4-digit PIN. People stay signed in until they sign out.
- A PIN works only on a device where that person has signed in once with email and password, because four digits alone can be guessed.
- Five wrong PINs lock it on that device for 15 minutes; ten need the password again. Changing the password also needs the password once more on each device.
- A year of birth is allowed. Repeated digits and runs such as 1234 are refused.
- Nobody can see or set another person's PIN. The server keeps only a scrambled form.

**Workers on the Foreman's device.** The Foreman opens "My crew on this device". A worker taps their name and enters their PIN, and gets their own page: confirm today's briefing, do the Pre-Start Check, report a hazard, near miss or incident. "Done" passes the device on.
- The PIN opens a session for that worker only (`crew_sessions`, 20 minutes). The server then treats each action as the worker's own and keeps whose device it was (`onForemanDevice`). Without the PIN there is no session, so the Foreman cannot confirm for anyone.
- The list holds the Foreman's crew and whoever is scheduled under them today.
- First time, or a forgotten PIN: the worker chooses one there with their own email and password, while the Foreman stays signed in. This does not let the worker sign in on that device.
- Five wrong PINs lock it for 15 minutes, ten need a new PIN. Counted per worker, on all devices together.
- It needs a connection: nothing a worker confirms is kept on the Foreman's device to send later.
- Project induction on the conductor's or assisting Foreman's device takes the person's own PIN in the same way. The wrong-PIN count is the same one. The record keeps `confirmedWith` (`pin`, or `password` from an older app version).
- The assisted acknowledgement of a safety video or an in-person briefing also takes the PIN. No screen opens it at present: the video library only plays videos, and daily briefings are text.

**Notifications people can use (2026-12-17).**
- The inbox lists Safety alerts, Crew briefings and Other apart, next to All, Unread and To acknowledge.
- A reminder has short sections (Wear, Watch out for, Do this), one point per line. A long one opens with "Read all", and only then can be acknowledged.
- Lines about running the plan itself (Admin uploads, Gemini, adoption, publication) and section titles are kept in the plan but never shown to Foremen and workers (`crew_text.ts`). The patterns are narrow: a line that may be a safety instruction is always shown.
- Pop-ups: a message over 4 KB used to be refused, and the server then removed every device it was meant for. Pop-ups now carry the start of the message, and a refused message removes nothing. A device address that stopped working is replaced when the app is opened.

**Incident, from the worker to the Site Manager.** The worker reports (their own account, or their PIN on the Foreman's device). The Foreman adds the actions taken. The company Safety Officer edits a report that starts from both texts, adds files, and sends it to the Site Manager. The original report is never changed, and earlier versions of the officer's text stay in the audit log. The Site Manager is still alerted the moment an incident is reported and can investigate without waiting. A Foreman can still report what happened to themselves.

**Both names.** A Foreman enters the name of the Safety Officer who shares their account, once (Settings, or when writing actions taken). It is kept on daily meetings when they are sent and on incident actions.
