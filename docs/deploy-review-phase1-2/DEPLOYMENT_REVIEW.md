# Phase 1 + 2 deployment review (review only — not deployment approval)

Prepared 2026-12-09 on branch `r4-p5-completion-legacy-retirement`
(uncommitted working tree). Nothing has been deployed, committed or pushed.
Production reads below were read-only (`firebase functions:list`,
`gcloud functions describe`).

> **Scope note (added after Phase 3a):** this review covers the Phase 1/2
> rules snapshot `firestore.rules.reviewed`. The working-tree
> `firestore.rules` now also contains the Phase 3a Foreman site-scoping,
> which is **not** part of this review and must not be deployed with it
> without its own review. Phase 3a changes Flutter queries too, so its
> rules and the matching client must go out together.

## 1. Worker and Foreman emulator smoke test

`functions/test/client_query_smoke.rules.test.js` replays the exact
Firestore reads the Flutter screens issue, as a Worker and as a Foreman,
against the reviewed rules (`firestore.rules.reviewed`, SHA-256
`395c1d4682347b373bd1b541c682141b6c6d6353d6d6ca2225175db6cfd6f9a8`).

Result: **46 / 46 pass** (Worker 25, Foreman 21).

- Worker can: own profile/memberships, org, projects, own site, activities,
  My Hazards, My Incidents, My Corrective Actions, inbox + unread badge,
  today's meeting and own attendance, alerts, risk assessments, meeting
  points.
- Worker is denied: all-hazards list, another project's hazard, all
  corrective actions, all incidents, man-hours, inspections, org
  `audit_logs`, another organization.
- Foreman can: hazards (per site and org-wide), corrective actions (org,
  site, meeting), incidents, inspections, templates, safety meetings,
  man-hours month and report, own daily meetings and attendance, alerts,
  risk assessments. Denied: another Foreman's meeting, org audit log, other
  organization.

**Caveat (material):** the Firestore emulator does not reproduce
production's static proof of list queries. A comment in
`site_repository.dart` records a production rejection of a `hasAny` list
query that the emulator accepts. The new hazard rule uses `hasAny` only as
an OR branch after the role check and the `reportedByUid` branch; the
Worker's list query is `reportedByUid == uid`, which the second branch
proves on its own. Production acceptance is still **unverified** — see §7.

## 2. Exact rules change (vs production ruleset `2d0fb1fa`, commit `386bb3d`)

`firestore.rules` only (69+, 86−). `storage.rules` unchanged.

| Path | Production today | After deploy |
|---|---|---|
| `assignments` (both rules) | any org member | Site Manager or org-wide Safety Officer |
| `hazards` | any org member | SO; SM/Foreman; reporter; Worker on that site |
| `corrective_actions` | any org member | SO; SM/Foreman; assignee |
| `{operationalCollection}/{doc=**}` catch-all | any org member reads every collection not on the exclusion list | **removed** |
| `risk_assessments` | via catch-all | explicit: any org member |
| `man_hours`, `man_hours_reports` | via catch-all | SO, SM, Foreman |
| `ai_extraction_usage` | readable via catch-all (**exposed today**) | denied |
| org `audit_logs` | readable via catch-all (**exposed today**, V2) | no rule → denied |
| safety plan versions | SM reads `published`, `superseded` | also `reviewed` (your earlier uncommitted change, not Phase 2) |

Any collection that relied silently on the catch-all is now denied. The
smoke test and 298 rules tests cover every collection the client reads;
none regressed.

## 3. Functions that would change

- A full `firebase deploy --only functions` updates code for **all 197**
  functions; none are added or removed (195 always exported + 2 gated).
- `runSafetyPlanAiExtraction` and `runProjectGanttExtraction` are exported
  only when `AI_EXTRACTION_DEPLOY=enabled` (`functions/.env.jva-safety`).
  If that value is missing at deploy time the CLI will offer to **delete**
  both. Answer no / keep the env file.
- Behaviour changes are in 24 modified source files plus new
  `demo_isolation.ts`:
  - AI extraction: new prompt `jva-plan-extract-2026-12-08a`, three finding
    categories, findings advisory (non-blocking) until a reviewer raises
    them; Adopt-all skips findings.
  - Safety plans: `blocking` on issues; review gate counts items only.
  - Notifications: recipient re-check (inactive, non-member, demo
    boundary) at publish and at push retry; suppressions audited.
  - Approvals/memberships: demo-boundary refusal.
  - Org/project/site/site-assignment: audit entries.
  - Daily briefings: audit writes moved to top-level `audit_logs`.
- Production deploy history: the record says 184 functions as of
  2026-12-03, but 197 are live and `getDailyBriefings` /
  `runSafetyPlanAiExtraction` were last updated **2026-12-06** (18:03–18:39
  UTC). That deploy is not in the deployment record — please record it
  before the next one, and confirm which source it came from.

## 4. `getDailyBriefings`

**Deployed** (revision `getdailybriefings-00003`, updated 2026-12-06). So
the daily-briefing audit entries written to `organizations/{org}/audit_logs`
are readable by every org member through the production catch-all today
(V2 is live, not theoretical).

## 5. Outstanding notification test failure

`notification_triggers_callable.test.js` → "Safety Plan transitions notify
the next role once": `officerNotifications[0].id` is `undefined` because the
test's `inbox()` helper returns `d.data()` (no id). The test file is in your
pre-existing uncommitted changes and the failure is in the test helper,
not in Phase 1/2 code. **Pre-existing; left untouched.**

## 6. Compatibility risks

1. **Workers lose broad reads** (hazards, corrective actions, assignments,
   man-hours, audit logs). Any old client screen that lists those as a
   Worker will show an error/empty state. The current client only uses
   the allowed shapes (smoke test). Installed Android APKs older than the
   current source are unknown (D2 U8) — they may still issue old queries.
2. **Old web client vs new server**: findings now carry `category`; older
   clients ignore it and still render findings. Safe.
3. **Legacy AI "gap" issues** already adopted stay `blocking` (no field =
   blocking). Nothing is migrated; reviewers resolve them as before.
4. **Org-level `audit_logs` documents** stay in place but become unreadable
   to clients. New daily-briefing audits go to top-level `audit_logs`.
5. **Prover risk** (§1): if production rejects a list query the emulator
   accepted, the affected screen fails closed (no data exposure).

## 7. Recommended sequence

1. Record the unrecorded 2026-12-06 deploy; confirm `AI_EXTRACTION_DEPLOY`.
2. Commit the reviewed tree (separate approval).
3. Deploy **functions first** (server becomes tolerant of both clients;
   audits move to top-level).
4. Deploy **Firestore rules** from the committed `firestore.rules`
   (verify its SHA-256 matches §1).
5. Read-only production check with a test Worker and test Foreman: My
   Hazards, inbox, today's meeting, Foreman dashboard, hazards management,
   corrective actions, man-hours. Watch for `permission-denied`.
6. Deploy the web client.

## 8. Rollback

- Rules: `git show 386bb3d:firestore.rules > firestore.rules.rollback` and
  deploy that file, or re-release ruleset `2d0fb1fa` in the console. Takes
  effect within about a minute. Note: rollback re-exposes V2 and
  `ai_extraction_usage`.
- Functions: redeploy from the commit that produced the 2026-12-06 deploy
  (to be identified, §3), with `AI_EXTRACTION_DEPLOY=enabled`.
- No data migration to undo: Phase 1/2 write only new fields
  (`category`, `blocking`) and new audit documents.

## 9. Risk to existing production users and data

- No production data is deleted, migrated or rewritten.
- No auth accounts, roles or memberships are changed by the deploy.
- New refusals apply only to **new** actions (demo-boundary approvals,
  ineligible recipients).
- Main user-visible risk: Workers on old APKs hitting denied queries
  (fails closed), and the unverified production list-query proof (§1).
