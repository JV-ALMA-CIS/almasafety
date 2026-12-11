# preferredLanguage Firestore rules: deployment review (review only, not approved)

Prepared 2026-12-09 on branch `r4-p5-completion-legacy-retirement`. Nothing
has been deployed, committed or pushed. All production access in this review
was read-only: one `GET` of the Firestore rules release and one of its
ruleset.

## 1. What production runs today

| | |
|---|---|
| Release | `projects/jva-safety/releases/cloud.firestore` |
| Ruleset | `eaa24898-9d58-4a1a-adeb-62d964a1f0ad` |
| Released | 2026-12-05 08:38:54 UTC |
| Source SHA-256 | `b66bf330a268060b4e117e6846e4467f82a3a22bf9bb48bbdb21edbac3004164` |
| Saved copy | `firestore.rules.production-eaa24898` (exact bytes) |

Production matches **no commit**. It is commit `d5a6511` (HEAD) plus one
uncommitted change: Site Managers may also read safety plan versions in
`reviewed` status (3 lines). Nobody recorded the 2026-12-05 release.

**Correction to `docs/deploy-review-phase1-2/DEPLOYMENT_REVIEW.md`.** That
review compared against ruleset `2d0fb1fa` / commit `386bb3d`, which was
no longer live. Against the real production rules:
- `ai_extraction_usage` is **already** server-only in production; it is not
  exposed.
- The org-wide catch-all, and with it the org `audit_logs` exposure (V2),
  **is** still live.
- Its rollback step (`git show 386bb3d:firestore.rules`) would also undo
  the 2026-12-05 changes. Roll back to `eaa24898` instead.

## 2. The language permission

Production refuses every `preferredLanguage` write. Its self-edit
allow-list is `['name', 'phone', 'updatedAt']`. This is the cause of the
"couldn't save your language" failure.

The exact change (`language-only.diff`, +8 −1):

```diff
     // A user may edit only these fields on their own profile.
+    // PHASE 3b (2026-12-09): plus their own app language.
     function onlySelfEditableFields() {
       return request.resource.data.diff(resource.data).affectedKeys()
-        .hasOnly(['name', 'phone', 'updatedAt']);
+        .hasOnly(['name', 'phone', 'preferredLanguage', 'updatedAt']);
+    }
+
+    // PHASE 3b: an app language, when present, is a supported code only.
+    function hasValidPreferredLanguage() {
+      return !('preferredLanguage' in request.resource.data)
+        || request.resource.data.preferredLanguage in ['en', 'sw'];
     }
@@ users/{userId}
       allow update: if isSelf(userId)
         && onlySelfEditableFields()
+        && hasValidPreferredLanguage()
         && !touchesProtectedFields()
         && request.resource.data.updatedAt == request.time;
```

The following stay exactly as they are in production:
- `isSelf(userId)`: your own profile only.
- `touchesProtectedFields()`: `accountStatus`, `approvedAt`, `approvedBy`,
  `uid`, `email`, `createdAt`, `platformRole`.
- The allow-list, which also blocks `organizationId`, `role`, `siteIds`,
  `workerType` and any other new field.
- The server-time `updatedAt` requirement.
- `allow delete: if false`.
- Memberships (role, sites, status): `allow write: if false`.
- Registration (`create`): unchanged. It does not accept
  `preferredLanguage`, and the client doesn't send it.

These lines are byte-identical to the language lines in the local
`firestore.rules`.

## 3. Everything else that differs (production vs local `firestore.rules`)

`production-vs-local.diff`: 12 hunks, +103 −96. Apart from the language
lines above, all of it is **undeployed Phase 2 and Phase 3a read
tightening**:

| Path | Production | Local |
|---|---|---|
| Org catch-all `{operationalCollection}/{doc=**}` | any member reads any unlisted collection (incl. org `audit_logs`) | removed |
| `assignments` (both rules) | any member | Site Manager, org-wide Safety Officer |
| `hazards` | any member | SO, SM, reporter, crew on that site |
| `corrective_actions` | any member | SO, SM, assignee, Foreman of that site |
| `incidents`, `inspections`, `safety_meetings` | Foreman org-wide | Foreman own sites only (3a) |
| `safety_alerts`, `risk_assessments` | any member | org-wide roles, or crew on that site (3a) |
| `man_hours`, `man_hours_reports` | via catch-all | SO, SM, Foreman of that site |
| New helpers | | `isSiteForeman`, `isOrgWideMember` |

The Site Manager `reviewed` safety plan read is the same in both.

## 4. Is an isolated deployment safe?

**Yes.** `firestore.rules.language-only` is the exact production source
plus only the hunk in §2 (SHA-256
`98b1a779987ca935bd87dd398c4649a0d74152a7ffb2c5547070dfe7aeedf69a`).
- It removes nothing and weakens nothing.
- It changes no read rule, so the current Phase 2/3a gaps stay exactly as
  they are in production today, neither better nor worse.
- When the Phase 2/3a rules go out later, the language lines are identical,
  so there is nothing to merge.

**Do not run a plain `firebase deploy --only firestore:rules`.**
`firebase.json` points at the working-tree `firestore.rules`, so that
command would publish all of §3. That set is unreviewed for Phase 3a, and
it needs the Phase 3a client and Phase 1/2 functions to go with it. Use the
dedicated config instead:

```
firebase deploy --only firestore:rules \
  --config docs/deploy-review-preferred-language/firebase.language-only.json \
  --project jva-safety
```

Before running it:
1. Check that `sha256sum` of the candidate still matches the value above.
2. Check that the live release is still `eaa24898`. If anyone has released
   since, this review is stale.

## 5. Validation (Firestore emulator, JDK 23)

**Focused test** (`language_candidate.rules.test.js`, 7 tests), run against
three rulesets:

| Ruleset | Result |
|---|---|
| Candidate `language-only` | 7 / 7 pass |
| Local `firestore.rules` | 7 / 7 pass |
| Production `eaa24898` | 4 / 7 (fails 3, as expected: every language write is refused) |

What it covers:
- All five roles, plus pending and suspended users, may set their own
  language to `en` and `sw`.
- Name and phone edits still work, with or without a language.
- These values are refused: `fr`, `""`, `SW`, `En`, `en-US`, `"sw "`, `1`,
  `true`, `null`, a list and a map.
- No role can set another user's language, and neither can a signed-out
  user.
- A language write carrying any of these is refused: `accountStatus`,
  `approvedAt`, `approvedBy`, `uid`, `email`, `createdAt`, `platformRole`,
  `organizationId`, `role`, `siteIds`, `workerType`, `status`. So is a
  client-supplied `updatedAt`.
- Memberships can't be edited.
- Profiles can't be deleted or created for someone else.

Writing a protected field's *current* value is a no-op. The rules see no
change and allow it, as they already do in production. That is harmless and
is recorded in the test.

**Existing suites** (`firestore.rules.test.js` and the client-query smoke
test, 371 tests):

| Ruleset | Result |
|---|---|
| Local `firestore.rules` | 371 / 371 pass (Phase 1/2, 3a, 3b) |
| Candidate | 338 pass, 33 fail |
| Production | 337 pass, 34 fail |

Candidate vs production: exactly one test changes, the Phase 3b "may set
their own app language" test, which now passes. **No test that passes on
production fails on the candidate.** The 33 shared failures are all
"denied"/scoping checks for the undeployed Phase 2/3a tightening in §3.

The temporary runners were removed from `functions/`. No production rules
were changed.

## 6. Risks to existing users

- **No data change:** nothing is migrated or rewritten.
- **Reads:** unchanged for every role.
- **Name/phone edits:** unaffected. The new check passes when the field is
  absent. No server or registration code writes `preferredLanguage`, so no
  existing profile can hold a value that would now block an edit.
- **No visible effect on its own:** the web client in production has no
  language selector, so nothing changes until a client with Phase 3b ships.
  The local build with Phase 3b/3c should then save successfully.
- **Residual:** this deploy leaves production's known read exposures
  (catch-all, V2 audit logs, broad Worker reads) as they are today. They
  are not made worse, but they are also not fixed.

## 7. Rollback

Takes effect within about a minute. Any of:
1. Firebase console → Firestore → Rules → history: restore the 2026-12-05
   08:38 UTC version (`eaa24898`).
2. `firebase deploy --only firestore:rules --config
   docs/deploy-review-preferred-language/firebase.rollback-eaa24898.json
   --project jva-safety`. This publishes the exact saved production bytes as
   a new ruleset.

Effect of rolling back: language saves fail again with "not allowed", and
nothing else changes. Language values already saved stay on profiles. They
are harmless under the old rules: they aren't writable, but they are still
readable by their owner, and name/phone edits don't touch them.

## 8. After an approved deploy

1. Record the release (ruleset id, time, SHA-256) and the unrecorded
   2026-12-05 release.
2. Read-only check: a test account switches language in the local build,
   restarts, and sees it restored.
