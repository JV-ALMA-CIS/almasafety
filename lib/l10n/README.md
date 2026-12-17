# App languages: English and Kiswahili (Phase 3b)

## Files

| File | What it is |
|---|---|
| `app_en.arb` | English strings. This is the template: every key starts here, with a `@key` description. |
| `app_sw.arb` | Kiswahili. It has the same keys and no descriptions. |
| `generated/` | Created by `flutter gen-l10n` (or any `flutter run`/`build`). Don't edit these files. |
| `l10n.dart` | `context.l10n`, `AppLanguage`, `localizedRole`, `localizedNavLabel` and the delegate list. |
| `safety_labels.dart` | Phase 3c: hazard, incident, corrective-action, inspection, meeting, account, organization and video labels (`localizedHazardCategory`, `localizedIncidentSeverity`, `localizedReportingStep`, `localizedReportProgress`, `localizedError`, …). |

Keys are grouped by prefix: `nav…` (menus, tabs, page titles), `role…`,
`action…` (common buttons), `settings…`, `appearance…`, `textSize…`,
`language…` and `signOut…`. Phase 3c adds `common…`, `error…`, `time…`,
`hazard…`/`hz…` (hazards and near-misses), `incident…`/`inc…`/`reporting…`
(incidents), `ca…`/`progress…` (corrective actions), `issue…` (the Report a
Safety Issue chooser, including `issueStop…`), `person…` (person picker) and `emergency…`, `sos…` (the EMERGENCY button and its screen).
Inspections add `inspection…`/`insp…` (inspections) and `def…` (Deficiency
Log), and `loadError…` (the shared load-error view).
Meetings add `meeting…` (weekly/monthly kinds, schedules, audiences and
checklist subjects), `dailyMeetingStatus…`, `attendance…`,
`concernCategory…`, `evidenceType…`, `briefing…`, `mtg…` (shared),
`fd…` (the Foreman's field day), `dsm…` (daily meeting review and
summary), `ov…` (expected meetings), `sm…` (weekly and monthly meetings),
`pt…` (safety meeting points) and `promptReasonRequired`.
Safety Plans and schedules add `sp…` (plans landing page), `pi…` (plan
intake), `doc…`/`docRole…` (plan documents), `planStatus…`,
`planVersionLabel`/`planOriginal`/`planAmendment`, `planItemType…`,
`planItemStatus…`, `planIssueType…`, `planResolution…`, `ps…` (one plan),
`pd…` (plan dialogs, including `pdField…` item field labels and `pdRole…`
upload document types), `pv…` (plan version workspace), `og…`
(the Safety Officer's three-step plan review), `ax…`/`aiFlag…`/
`aiCitationLabel` (AI extraction panel), `controlType…`, `ws…` (Work
Schedule), `sd…` (change and make-safe forms), `pw…`
(the Schedule work page and Foremen's crews), `sr…` (weekly safety review),
`reviewStatus…`/`reviewNotApplicable` and `finding…` (review findings).
Man-hours, alerts and risk assessments add `mh…` (monthly man-hours),
`al…` (Safety Alerts list and form), `alertSeverity…`/
`alertSeverityHint…`, `alertStatus…`, `alertCategory…`, `siteSelect…`
(the shared site picker), `orgScope…` (the shared organization picker),
`ra…` (Risk Assessments list and AHA details) and `riskStatus…`. Month
names in man-hours come from `localizedMonthLabel`/`localizedShortDay`
(intl's Kiswahili month names; English is unchanged).
Sign-in, registration, account approval and settings add `auth…` (sign
in, create account, and the fixed sign-in/registration failures),
`account…` (approval failures), `accountStatus…`, `workerType…`, `pend…`
(waiting for approval), `denied…` (suspended, rejected, no profile,
access unavailable), `adm…` (Administration hub), `pa…` (Pending
Approvals and the approve dialog), `ou…` (Active and Suspended / Rejected
Users), `set…` (Settings rows) and `dah…` (the "alerts on this computer"
how-to). `localizedAccountError` translates the services' fixed English
failure messages (AuthService, UserProfileRepository,
AccountApprovalService) by matching them exactly; English shows the
message unchanged.
Upgrade Phase 1 adds `wp…` (the Site Manager's Weekly Planner and the
Crews page), `tw…` ("This Week on Site", the Safety Officer's read-only
week), `inbox…` (the Safety Officer's Reviews inbox), more `dashSo…` keys
(her priority cards) and `navWeeklyPlanner`, `navThisWeekOnSite`,
`navReviews` and `navPlanReviews`. Retired with the separate make-safe
review (G4) and the old Site Manager schedule page, but kept so nothing
else breaks: `wsMakeSafe…` queue keys, `wsAwaitingYourReview`,
`wsReview…`, the `sd…` review-dialog keys and `navSchedulesMakeSafe`.
Stop Work adds `stopWork…` (the Stop Work page, recording a stop, one stop's
details, the emergency record and headcounts) and `navStopWork`.

Daily briefings and site emergency contacts add `br…` (Briefings page and
the daily briefings panel), `briefingStatus…`, `visual…` (briefing
illustrations) and more `emergency…` keys (built-in call labels and the
contacts-by-site section). A crew member's briefing text now opens in the
app's language (Kiswahili when the app is in Kiswahili); the
English/Kiswahili switch still changes it, and English users see English
first as before.
Organizations, sites and the video library add `org…` (shared project and
site words, counts, the company set-up screen and `orgRecord…` statuses),
`prj…` (Projects), `sit…` (Sites and the Admin's site time zone), `sw…`
(Site Workers / Workforce), `mw…` (My Workers), `videoLang…`,
`videoStatus…`, `prep…` (video preparation queue), `vid…` (video library
and video page), `vd…` (video dialogs), `pv…` (video player), `lc…`
(Learning Concerns: questions and concerns) and `ci…` (learning-content
issues). New helpers: `localizedOrganizationRecordStatus`,
`localizedVideoLanguage`, `localizedVideoStatus`,
`localizedPreparationState`, `localizedPreparationWhen`,
`localizedCannotPrepare` and `localizedReviewerCapacity`. On a narrow card
the site workspace's "Sites" back button now sits under the site name, so
a long Kiswahili label does not squeeze the name; wider screens are
unchanged.
The Daily Pre-Start Check adds more `preStart…` keys: the check screen,
the scheduled-work card, the answers (`preStartAnswer…`), the
`preStartError…` messages and the picture captions (`preStartPic…`). New
helpers: `localizedPreStartAnswer`, `localizedPreStartVisual` (captions
are still chosen in English and drawn in the user's language),
`localizedPreStartMessage` and `localizedPreStartError`. In Kiswahili the
Pre-Start errors never show the service's English text: known messages
are translated, and anything else becomes "Ukaguzi wako haukuweza
kutumwa. Tafadhali jaribu tena." The worker card's load and "could not be
sent" errors use the same helpers. English shows every message word for
word, as before. On a narrow phone with large text the "So far" pill now
drops under the answered counter instead of overflowing; this also fixes
English ("So far: GO corrected" at 320px and 1.3× text).
The offline outbox adds `outbox…` keys (the status strip, the "Saved on
this phone" sheet, Try again / Remove / Keep, the remove confirmation and
failure reasons) and `outboxLabel…` (how each stored entry label is
shown). New helpers: `localizedOutboxLabel` and `localizedOutboxError`.
The shared `ChoiceList` / `MultiChoiceList` add `choice…` keys: the
default search hint, "nothing matches" and the "tap again to unselect"
guidance. A hint a screen passes in itself is used unchanged. On a narrow
phone with large text the outbox's Try again / Remove buttons now wrap
instead of overflowing; wider screens are unchanged.
Notifications add `notif…` keys (the inbox heading counts, filters, Mark
all read, empty states, "New", the day headings and `notifType…`) and the
camera adds `cam…` (camera errors, Switch camera, Choose a photo instead
and the shutter's label). New helpers: `localizedNotificationType`,
`localizedNotificationError`, `localizedNotificationDayLabel` and
`localizedNotificationTime`. The inbox is still grouped by the English day
label; only the heading is shown in the user's language. Kiswahili
weekday and month names come from intl (as in man-hours), and times stay
24-hour. In Kiswahili a "could not mark as read" failure the app does not
know shows a general message, never the service's English text. The web
camera's shutter button now has a screen-reader label ("Take photo"), and
on a narrow phone with large text a long day heading wraps instead of
overflowing.
Analytics and Reports add `an…` (Analytics: filters, metric and section
names, chart titles, empty states and the shared date-range words) and
`rep…` (Reports: the report chooser, Generate Report and each row's
wording). They reuse the existing project/site filter words
(`dsmProject`, `dsmAllProjects`, `dsmSearchProjects`, `commonSite`,
`smAllSites`, `siteSelectSearch`), the menu names for the report types and
sections, and the status, severity and category helpers. New helpers:
`localizedReportCategory` and `localizedReportError`; in Kiswahili an
unknown load failure shows "Imeshindwa kupakia. Tafadhali jaribu tena."
rather than the service's English text. Metric and summary card colours
are still chosen from the English metric name, so they do not change with
the language. On a narrow phone with large text the Analytics chart titles
now wrap instead of overflowing; this also fixes English.
Final consistency fixes add `session…` (profile-load failure, sign-out
failure and "sign in to choose your language", translated by
`localizedAccountError` wherever a session error is shown) and
`raSearchAhas` (the Risk Assessments search hint). The Site Manager
dashboard's load failure now goes through `localizedReportError`
(`localizedError` plus a general Kiswahili message for anything else), so
it never shows raw English service text in Kiswahili.

## Adding a string

1. Add the key, the English text and a `@key` description to `app_en.arb`.
2. Add the Kiswahili text under the same key in `app_sw.arb`.
3. Use it as `context.l10n.yourKey`.

`test/l10n/l10n_test.dart` fails if the two files' keys differ.

## Fallback

- A key missing from `app_sw.arb` is generated with its English text and
  listed in `build/l10n_untranslated.json`. A raw key is never shown.
- `context.l10n` returns the English strings when no localisation is in
  scope, which covers bare widgets under test.
- Menu labels are constant English names that also identify entries in
  tests. `localizedNavLabel` translates them where they're drawn, and any
  label it doesn't know stays in English.

## Language preference

- A person's choice is stored in `preferredLanguage` on their own profile
  (`en`/`sw`, self-editable under `firestore.rules`), so it follows them to
  every device.
- With no choice saved, the app shows English.
- The device remembers the last language used only for the sign-in
  screen. That copy is never written back to a profile.
- See `LanguageController` and Settings → Language.

## Not translated, by design

Operational records (incidents, hazards, safety instructions, meeting
records, plans and evidence) stay in the language they were written in.

The domain enums keep their English `label` (exports, PDFs and server
payloads use it). Screens show the `localized…` helper instead, and in
English that helper returns the same words.

Phase 3c exceptions, all still in English:

- **The incident PDF** (`incident_pdf.dart`). It is the official record
  sent to the COR, so it stays in English whatever language the screen
  is in.
- **Service error messages.** `localizedError` translates the common
  failures: permission, network, sign-in and update required. Any other
  error keeps the server's English message rather than guessing (the
  Daily Pre-Start Check shows a general Kiswahili message instead). In
  English the message is always shown word for word.
- **Incident reporting steps the app does not know.** The six steps the
  server defines (`notifyCor`, `immediatePhone`, `sealSite`, `notify24h`,
  `email24h` and `form3394`) are translated by id. A step with any other
  id shows the label stored on the incident.
- **The inspection and Deficiency Log PDFs** (`inspection_pdf.dart`,
  `deficiency_log_pdf.dart`) and their file names are official printed
  records, so they stay in English like the incident PDF.
- **Inspection checklist wording.** Template names, section titles and
  item text come from the adopted Safety Plan's controls (safety
  instructions), so they are shown as written. The same applies to
  inspectors' notes, sign-off comments and deficiency descriptions.
- **Screens not yet covered.** The site emergency-contacts editor and the
  worker type labels in the person picker.
- **The retired checklist editor** (`inspection_templates_screen.dart`).
  No route or screen opens it since 2026-12-02, when inspections switched
  to derive from the Safety Plan, so it is not translated.
- **The meeting PDFs** (`daily_meeting_pdf.dart`, `safety_meeting_pdf.dart`)
  and their file names, including the PDF's "Foreman" fallback name. They
  are printed records, like the incident PDF.
- **Recorded meeting content.** Activity, AHA and meeting-point titles,
  summaries, topics, concerns, notes, attendance notes, briefings,
  reviewers' return reasons and evidence descriptions are shown as written.
- **Weekly and monthly checklist subjects.** The record form shows the
  Safety Plan's subjects in the reader's language but still stores the
  canonical English text, so records and reports match. A meeting already
  recorded shows its subjects exactly as stored.
- **Unused meeting widgets.** `ScheduledFieldDayBanner` and
  `EarlierOpenItemsPanel` are not opened by any screen, so they are not
  translated.
- **Unused worker detail page.** `WorkerDetailScreen`
  (`workers/presentation/worker_detail_screen.dart`, "Assigned Sites",
  "No sites assigned.") is not opened by any screen, so it is not
  translated. Translate it if a screen starts opening it.
- **Safety Plan content.** Plan, project and document titles, file names,
  transcribed items (names, descriptions, hazards, controls, PPE), verbatim
  source text, citation sections, issue descriptions, resolution notes,
  dispute and return reasons are shown as written. So are AI proposals'
  fields, source text and flag notes, and Gantt activity names and dates.
  Stored document titles created by the plan intake stay English.
- **Server-computed text in Safety Plans and schedules.** Review and
  publish blockers (`getSafetyPlanVersionSummary`), the reason a bulk
  verify or adopt skipped an item, the AI gate message, run errors,
  discarded-answer examples, unknown run warnings, schedule block messages
  and clearance reasons come from the server in English and are shown as
  given.
- **Stored ids shown in English as before.** On the version workspace and
  AI panel an item's field names (`name: …`), its verification badge
  (`verified`, `unverified`, …), an issue's type (`gap`) and resolution
  (`clarifiedFromSource`) and the control types (`ppe`, `procedure`, …)
  were shown as raw ids. English keeps them exactly; Kiswahili shows a
  translated label. Make-safe review outcomes (`Reviewed (…)`) and a
  cancelled entry's status are still shown as stored ids in both languages.
- **Dates in schedules.** Week and work dates stay in ISO form
  (`2026-12-07`), as in English.
- **Man-hours and AHA PDFs.** The monthly man-hours PDF and the AHA PDF,
  and their file names (`Man-hours - …`, `AHA - … - rev …`), stay English
  like the other printed records.
- **The manual AHA editor.** `manualAhaEnabled` is `false`: Prepare AHA,
  the start chooser (blank form, copy, library drafts), the AHA editor and
  the Accept, Edit, Discard and Revise actions and dialogs cannot be
  opened, so they are not translated. Translate them if the switch is
  turned on. Standard AHA library drafts are content and stay English.
- **Recorded alert, man-hours and AHA content.** Alert titles and
  descriptions, man-hours notes, people's and site names, AHA titles,
  steps, hazards, controls, equipment, inspection and training lines,
  locations, contract numbers, estimated start dates, COR names,
  acceptance notes and published plan hazards and risk ratings (`High`)
  are shown as written. AHA dates stay in ISO form.
- **Alert push notifications.** The notification a new alert sends is
  written by the server in English.
- **Signed-out screens follow the device's last language.** Sign in,
  Create account and the waiting and access-denied screens open in the
  language last chosen on that device (English on a new device). There is
  no language switch on the sign-in screen.
- **Server-written approval messages.** When the approval service refuses
  a request with its own explanation (`invalid-argument`), that text is
  shown as the server wrote it, in English.
- **Browser and Windows menu names.** In the "alerts on this computer"
  how-to, menu paths and setting names (`⋯ menu → Apps → Install this site
  as an app`, "Continue running background apps…", "Do not disturb",
  Share → Add to Home Screen on iPhone) stay in English, as the browser
  and Windows show them in English on most site computers.
- **Account details as entered.** Names, emails, phone numbers, trades,
  organization names and site names are shown as registered. The company
  name "JV ALMA CIS" and "ALMASAFETY" are never translated.
- **Diagnostic logs.** `debugPrint` lines (e.g. when a password email
  fails) stay English; nobody sees them in the app.
- **Dates on Pending Approvals.** The submitted date stays in ISO form
  (`2026-05-04`).
- **Daily briefing content.** The English and Kiswahili briefing text is
  generated from the adopted AHA and reviewed by the Safety Officer; it is
  shown exactly as stored and is never machine-translated by the app. So
  are activity names, the control text under each illustration, review
  notes and crew members' names. A briefing's day stays in ISO form.
- **Model fallbacks.** When the server sends no activity or recipient
  name, the model's fallbacks "Scheduled activity" and "Crew member" are
  shown in English.
- **Briefing status in English.** English still shows the stored status
  (`proposed`, `returned`, `published`) as before; Kiswahili shows a label.
- **The emergency contacts editor.** `SiteEmergencyEditorScreen` is not
  opened anywhere (emergency contacts now come from the approved Safety
  Plan), so it is not translated.
- **Entered emergency details.** Clinic names and addresses, numbers,
  other numbers' labels (including a stored "Emergency" label), assembly
  points, first-aid kit locations, first-aiders and notes are shown as
  entered. Only the built-in "Ambulance" label, and "Clinic" when the
  clinic has no name, are translated.
- **Retired site and project tools.** Sites come only from a published
  Safety Plan (R2), so the site create/edit form (`_SiteFormDialog`) and
  the Sites list's Edit and Emergency buttons are never shown and are not
  translated. `AppRoutes.sites` opens only a "Coming soon" placeholder that
  no menu links to.
- **Names and codes as entered.** Organization, project and site names,
  codes, locations and descriptions, people's names, emails and trades are
  shown as entered. The fixed company name "JV ALMA CIS" / "JV-ALMA-CIS"
  is never translated. Time-zone names stay IANA ids (`Africa/Nairobi`).
- **Video content.** Video titles, descriptions, learning objectives,
  file names, YouTube links, archive and withdrawal reasons, rejection
  reasons, reviewer names, and the activity, hazard and control text of a
  video's brief (from the approved plan) are shown as written. So are
  work-type keys (`roofing`), the scheduled day (`2026-12-14`) and the
  decision time, which stay in ISO form.
- **Video history and raw ids.** The video page's history list shows the
  stored event kind and time as before. In English the library card badge
  still shows the stored status id (`archived`, `published`, `inReview`);
  Kiswahili shows a label.
- **Questions and concerns content.** The worker's question, the Safety
  Officer's answer and the video or activity they are about are shown as
  written. When the server sends no subject name, the model's fallback
  "A video" / "A briefing" stays English.
- **Learning-content issue text.** The issue text and the Admin's response
  are shown as written.
- **The unused learning player and compliance panel.**
  `LearningPlayerScreen` and `LearningCompliancePanel` are not opened by
  any route or screen, so they are not translated.
- **Pre-Start content.** The questions come from the server and are shown
  as stored, so a requirement question ("Roofing: the controls for …")
  stays in the language the plan was written in. Scheduled activity names
  and their PPE items come from the plan and are shown as written. The
  worker's own notes are sent and shown exactly as typed. The model's
  fallback activity name "Scheduled activity" stays English.
- **Pre-Start pictures.** Hazard pictures are still matched against the
  English words in the question ("height", "weld", …). Only the caption
  under the picture is translated.
- **Pre-Start signal words and records.** GO / STOP stay as they are (see
  the Review table). The offline queue's stored label "Daily Pre-Start
  Check" is a record label and is not changed.
- **Outbox records.** Every entry keeps the English label and failure
  reason it was saved with; only how they are shown changes. A label the
  app does not know, and the free text in a label (a supplementary
  briefing topic, a meeting point title), is shown as stored. In Kiswahili
  a server reason the app does not know is shown as "Huduma ya usalama
  imekataa ingizo hili." (the safety service refused this entry), not in
  English. The entry time keeps the `day/month 24h` form.
- **Notification content.** Notification titles and messages are written
  by the server and shown as written. The stored type id, read state and
  the page a notification opens are unchanged.
- **The phone's own camera.** On the installed Android/iOS app, "Take
  photo" opens the phone's camera app, which uses the phone's language.
  Browser permission prompts are the browser's own.
- **The switched-off "Prepare an AHA" page.** Manual AHA preparation is
  off (`manualAhaEnabled = false`), so this page is not reachable. Its
  search hint is translated (`raSearchAhas`); the rest of the page (title,
  option text, "Prepare AHA") is still English and would need translating
  if the page is switched back on. The same switch also turns off, and
  leaves in English: the AHA detail page's Accept, Edit, Discard and
  revision actions; the accept and discard dialogs; and the AHA editor
  (`RiskAssessmentEditorScreen`). See "The manual AHA editor" above.
- **Report and dashboard data.** Project, site and person names, action
  titles, the Foreman's user id on meeting rows, and the dates in reports
  and charts are shown as stored. Dates stay in ISO form (`2026-11-03`),
  as in the records; the date-range picker itself is Flutter's own and
  follows the app language.
- **The unused crew outcome dialog.** `crew_outcome_dialog.dart` ("Today's
  crew result", "Complete Meeting") is not opened by any screen, so it is
  not translated.
- **Video sources.** "MP4", "WebM", "YouTube" and "YouTube Shorts" are
  product names and stay as they are. Localising the video upload labels
  does not change what can be uploaded.

## Review

Every Kiswahili string here is an initial translation and needs review by
a native speaker familiar with site safety terms before field use.

Terms to check first (Phase 3b, the Phase 3c dashboards, Phase 3c
hazards, incidents and corrective actions, inspections, meetings,
Safety Plans and schedules, man-hours, alerts and risk assessments,
sign-in, registration, account approval and settings, daily briefings
and emergency contacts, organizations, sites and the video library, and
the Daily Pre-Start Check, the offline outbox and choice lists,
notifications and the camera, and Analytics and Reports):

| English | Kiswahili used | Why it needs a check |
| --- | --- | --- |
| Foreman | Fomeni | Loanword; sites may say "msimamizi" instead |
| GO / STOP (Pre-Start outcome) | GO / STOP, kept | Kept as signal words crews already know |
| Near miss | karibu-ajali | Coined compound |
| Pre-Start Check | Ukaguzi wa kabla ya kazi | Long; check it reads naturally |
| Corrective Actions | Hatua za marekebisho | Common term, but confirm |
| Deficiency / deficiencies | upungufu / mapungufu | Formal register |
| Safety Office | Ofisi ya Usalama | Is this the name crews use? |
| Sign off (inspections) | kuidhinisha | "Approve"; may lose "sign" |
| AHA (Activity Hazard Analysis) | AHA, kept | Acronym kept; confirm |
| Make-safe | kuweka salama | Must read as the site practice, not a general phrase |
| Briefings | Maelekezo | Could be confused with "instructions" |
| Acknowledge / Acknowledged (hazard) | Pokea / Imepokelewa | "Received"; confirm it reads as "a supervisor has seen it" |
| Root cause | Chanzo cha msingi | Investigation term; confirm the usual phrase |
| Severity: Minor / Moderate / Serious | Dogo / Wastani / Kubwa | "Kubwa" means "big"; "Serious" may need a stronger word |
| Dangerous event | Tukio la hatari | "hatari" is also "hazard"; could be confused with a hazard report |
| Working at Height | Kazi za juu | Short; may need "kazi za kwenye urefu" |
| Housekeeping | Usafi na mpangilio | Literal "cleanliness and order"; confirm the site term |
| PPE | Vifaa vya kujikinga (PPE) | Acronym kept beside the term |
| COR / ENG Form 3394 | COR / ENG Form 3394, kept | Official names and form numbers; never translated |
| Lost time (reporting level) | Siku za kazi kupotea | Literal; confirm the term the contractor uses |
| Send back (review) | Rudisha | Short; confirm it reads as "return for more work" |
| Approve & complete | Idhinisha na ukamilishe | Long on a button; check on a narrow phone |
| Written confirmation (evidence) | Uthibitisho wa maandishi | Confirm |
| Inspection / inspections | Ukaguzi / kaguzi | "Ukaguzi" is also used for "review" in corrective actions ("Inasubiri ukaguzi"). Consider "mapitio" for review |
| OK / Not OK / N/A (answers) | Sawa / Si sawa / Haihusiki | Short on buttons; confirm "Haihusiki" for not applicable |
| Walk-down (weekly HSE) | Ukaguzi wa kuzunguka | Descriptive; confirm the site term |
| Welfare check | Ukaguzi wa huduma za ustawi | Means toilets, water and rest areas; confirm it reads that way |
| Sign off / signed off (inspection) | Idhinisha / Umeidhinishwa | "Approve"; matches the "Sign off" row above |
| Deficiency Log | Daftari la Mapungufu | Confirm "daftari" (register) is the usual word |
| Responsible (person) | Mhusika | Confirm |
| Target date | Tarehe lengwa | Formal; may read better as "Tarehe ya mwisho" |
| Tied off (fall protection, form hint) | kufunga kamba ya usalama | Example text only; confirm the trade phrase |
| Concern / concerns (meetings) | Hoja | "Hoja" also means "point/argument"; safety meeting points are also "Hoja za mikutano ya usalama". Consider "Wasiwasi" or "Tatizo lililoibuliwa" |
| Safety meeting point | Hoja ya mkutano wa usalama | Clashes with "Concern" above; needs one clear word for each |
| Topic / subject (meetings) | Mada | Confirm |
| Crew | Kikosi | Confirm the site word ("timu", "wafanyakazi") |
| Present / Late / Absent | Yupo / Alichelewa / Hayupo | Mixed tense ("Alichelewa" is past); confirm on the attendance list |
| Briefed / Briefing outstanding | Amepewa maelekezo / Maelekezo bado hayajatolewa | Long on crew rows; see the "Briefings" row above |
| Supplementary briefing | Maelekezo ya ziada | Confirm |
| Returned for correction | Umerudishwa kwa marekebisho | "marekebisho" is also "corrective" in Corrective Actions |
| Accept (meeting review) | Kubali | Short; confirm it reads as a supervisor's approval |
| Expected meetings / missing / overdue | Mikutano inayotarajiwa / haupo / umechelewa | Short state chips; confirm they read naturally after a number ("2 haupo") |
| Submission (resubmitted) | Uwasilishaji | Formal |
| Sign-in sheet (evidence) | Fomu ya mahudhurio | "Attendance form"; confirm |
| Weekly / monthly safety meeting | Mkutano wa usalama wa kila wiki / wa mradi wa kila mwezi | Long titles on cards |
| Thursday 08:00 (schedule) | Alhamisi, 08:00 | 24-hour clock kept; Swahili time ("saa mbili asubuhi") is not used. Confirm |
| QA/QC, SSHO | kept | Acronyms kept |
| Activate / Deactivate (meeting points) | Washa / Zima | "Switch on/off"; confirm for records |
| Safety Plan | Mpango wa usalama | Confirm it reads as the contract document, not a general plan |
| Version / revision | Toleo | Used for both plan versions and document revisions; confirm one word is enough |
| Amendment (plan) | Mabadiliko | "Changes"; "Marekebisho" is taken by corrective actions. Confirm |
| Original (version) | Asili | Confirm |
| Baseline (published plan) | Msingi (uliochapishwa) | "Foundation"; confirm it reads as "the plan in force" |
| Draft | Rasimu | Confirm |
| Publish | Chapisha | "Print/publish"; may read as printing |
| Verify / verified | Thibitisha / imethibitishwa | Confirm it reads as a Safety Officer's check |
| Dispute / disputed | Pinga / inapingwa | "Oppose"; confirm for a reviewer flagging an item |
| Issue / finding (plans, reviews) | Suala / Tokeo (matokeo) | "Matokeo" also means "results/outcome"; may need a clearer word for a review finding |
| Gap / ambiguity / conflict | Pengo / Utata / Mgongano | Confirm |
| Extract (AI, Gantt) | Toa maudhui | Descriptive "take out the content"; confirm |
| Transcribe / transcribed items | Nakili / vipengele vilivyonakiliwa | Confirm |
| Adopt / reject / defer (AI proposals) | Kubali / Kataa / Ahirisha | Confirm "Kubali" reads as "take into the plan", not just "agree" |
| Advisory note | Dokezo la ushauri | Confirm |
| Citation / cited page | Rejea / ukurasa uliorejewa | Confirm |
| Parent (item hierarchy) | Mzazi | Literal "parent"; may confuse; consider "kipengele cha juu" |
| Work package | Kifurushi cha kazi | Literal; confirm the contractor's word |
| Activity (plan item, schedule) | Kazi | Same word as "work"; check sentences like "Panga kazi" |
| Control (hazard control) | Kinga | "Protection"; confirm it covers procedures and training too |
| Trade | Fani | Confirm the site word |
| Schedule / Work Schedule | Ratiba / Ratiba ya kazi | Confirm |
| Issue the week | Toa wiki | Short; confirm it reads as "release the week to the crew" |
| Cleared / not cleared for work | Imeruhusiwa / Haijaruhusiwa | Confirm |
| Switch-over (baseline) | Uhamishaji | "Transfer"; confirm |
| Blocking / advisory (findings) | Linazuia / La ushauri | Confirm |
| In-person briefing route | Njia ya maelekezo ana kwa ana | Confirm; see "Briefings" above |
| Today's activity (briefing cards) | Kazi ya leo | "Kazi" is also "work"; confirm it reads as the scheduled activity |
| Safety controls (briefing cards) | Kinga za usalama | "Kinga" is used for controls elsewhere; confirm the heading reads naturally |
| Today's briefing (briefing cards) | Maelekezo ya leo | See "Briefings" above |
| +{count} more (grouped alerts) | +{count} zaidi | Confirm "zaidi" reads as "more items" |
| Contract (plans grouped by contract) | Mkataba | Confirm |
| Workspace | Sehemu ya kazi | Confirm |
| Material (amendment impact) | athari kubwa | "Big effect"; confirm the legal sense of "material" |
| Safety Alerts | Tahadhari za usalama | Confirm; "tahadhari" is "caution/warning" |
| Alert severity: Low / Medium / High / Critical | Chini / Wastani / Juu / Hatari kubwa | "Hatari" is also "hazard"; "Critical" may need another word |
| Active (alert) | Inaendelea | "Ongoing"; confirm |
| Acknowledge (alert) | Pokea | Same as hazards; confirm |
| Resolve / resolved | Tatua / Imetatuliwa | Confirm |
| Weather (alert type) | Hali ya hewa | Confirm |
| Man-hours | Saa za kazi | "Work hours"; confirm it reads as the reported total |
| Worker-days | Siku-za-mfanyakazi | Coined compound |
| Lost-time / recordable (incidents) | ya kupoteza siku za kazi / yanayorekodiwa | Long; confirm the contractor's terms |
| Overdue (man-hours) | IMECHELEWA | Capitals kept as in English |
| Mark reported | Weka imeripotiwa | Confirm it reads as "record that it was sent" |
| Risk Assessment | Tathmini ya hatari | Confirm |
| Activity Hazard Analysis | Uchambuzi wa hatari za kazi | Same as plan documents; confirm |
| Accepted — in use (AHA) | Imekubaliwa — inatumika | Confirm |
| Archived standalone AHAs | AHA za zamani zilizojitegemea | Long; confirm "zilizojitegemea" for "not part of a plan" |
| Principal steps | Hatua kuu | Confirm |
| Reviewed by COR | Imekaguliwa na COR | Confirm |
| Sign in / Sign out | Ingia / Toka | Short; confirm "Toka" reads as signing out, not "leave" |
| Password | Nenosiri | Standard; confirm crews know it |
| Create account / register | Fungua akaunti / usajili | Confirm |
| Approve / approved (account) | Idhinisha / ameidhinishwa | Same word as inspection sign-off; confirm |
| Reject (account) | Kataa / imekataliwa | Confirm |
| Suspend / suspended | Sitisha / imesitishwa | Follows the existing "Watumiaji waliositishwa"; confirm it reads as "access withdrawn for now" |
| Reinstate | Rejesha | Confirm |
| Active (account) | Hai | Follows "Watumiaji hai"; "Inatumika" may read better for an account |
| Assignment (membership in an organization) | Upangaji | Coined for "being placed in this organization"; needs a clearer word |
| Role | Jukumu | Also means "duty"; confirm it reads as the app role |
| Worker type: JVA Employee / Contractor / Subcontractor | Mfanyakazi wa JVA / Mkandarasi / Mkandarasi mdogo | Confirm the contractor's terms |
| Profile | Wasifu | Confirm |
| Access (to sites) | Ruhusa | "Permission"; confirm |
| Audit log | Kumbukumbu ya ukaguzi | "ukaguzi" is also "inspection"; confirm |
| Administration | Utawala | Existing nav term; may read as "government"; consider "Usimamizi" |
| Organization | Shirika | Confirm for a company / contractor |
| Operations (menu) | Shughuli (Operations) | Existing nav term kept with the English in brackets |
| Notifications | Arifa | Existing term |
| Saved on this phone / entries | Kumbukumbu | "Records"; confirm for queued reports |
| Link (password email) | Kiungo | Confirm |
| Inbox / spam | Kikasha / barua taka | Confirm |
| Install as an app (computer how-to) | Sakinisha kama programu | Confirm |
| Running in the background | Kufanya kazi chinichini | Confirm |
| Acknowledge (briefing) / acknowledged by a person | Pokea / Amepokea | Matches hazards; confirm it reads as "I have read and understood" |
| Acknowledgements (count) | Mapokezi | Confirm |
| Pending (crew member not yet acknowledged) | Bado hajapokea | Confirm |
| Publish / published (briefing) | Chapisha / Imechapishwa | "Chapisha" also means print; see "Publish" above |
| Proposed (briefing draft awaiting review) | Rasimu — inasubiri ukaguzi | Long chip; confirm |
| Return for revision | Rudisha yarekebishwe | Confirm |
| Review note | Maoni ya ukaguzi | Confirm |
| Independent review | Ukaguzi huru | Confirm |
| Illustration / visual | Mchoro / michoro | Confirm |
| Fall protection / Edge protection | Kinga dhidi ya kuanguka / Kinga ya ukingo | Confirm the site terms |
| Manual handling | Kubeba kwa mikono | Confirm |
| Tool safety | Usalama wa zana | Confirm |
| English (inside a Kiswahili sentence) | Kiingereza | The language picker keeps the name "English"; sentences use "Kiingereza" |
| Ambulance / Clinic | Ambulensi / Kliniki | Confirm |
| Emergency contacts | Mawasiliano ya dharura | Existing term |
| Project site | Eneo la mradi | Confirm |
| Questions and concerns | Maswali na hoja | See "Concern" above |
| Project / projects | Mradi / miradi | Existing nav term |
| Site / sites | Eneo la kazi / maeneo ya kazi | Existing nav term; "eneo" alone also means "area" |
| Inactive (project, site) | Haitumiki | "Not in use"; confirm |
| Active (project, site) | Hai | Same as accounts; "Inatumika" may read better for a project |
| Code (project, site) | Msimbo | Confirm |
| Time zone | Saa za eneo | Descriptive; confirm the usual phrase |
| Default (setting) | Chaguo-msingi | Common in software; confirm crews know it |
| Workforce | Nguvu kazi | Confirm the site word |
| Assign to this site | Mpangie eneo hili | Confirm |
| Crew member | Mwanakikosi | Coined from "kikosi"; confirm |
| Folder (video library) | Folda | Loanword |
| Archive / archived (video) | Hifadhi kwenye kumbukumbu / imehifadhiwa kwenye kumbukumbu | Long; "hifadhi" alone is "save" |
| Withdraw / withdrawn (video version) | Ondoa / imeondolewa | "Remove"; confirm it reads as "taken out of use" |
| Superseded | Imebadilishwa na toleo jipya | Long chip; confirm |
| Cross-project (reuse, coverage) | Miradi mingine / matumizi kwa miradi mingine | Descriptive; confirm |
| Work type | Aina ya kazi | Confirm |
| In-person review | Ukaguzi wa ana kwa ana | Confirm |
| CEO / Project Manager, Quality Analyst | Mkurugenzi Mtendaji / Meneja wa mradi, Mchambuzi wa ubora | Job titles; the company may keep the English titles |
| Learning objectives | Malengo ya mafunzo | Confirm |
| Brief (built from the plan) | Muhtasari | "Summary"; confirm |
| Source citations | Marejeo ya vyanzo | Confirm |
| Learning (prepare learning) | Mafunzo | "Training"; confirm |
| Plan gap | Pengo la mpango | Same as Safety Plans; confirm |
| Playing time | Muda wa kucheza | Confirm |
| Upload | Pakia | Also "load"; confirm |
| YouTube link | Kiungo cha YouTube | Confirm |
| Licence / terms (YouTube use) | Leseni / masharti | Confirm |
| Learning Concerns | Hoja za mafunzo | Existing nav term; see "Concern" above |
| Answered / open (concern) | Imejibiwa / Wazi | Confirm |
| Learning-content issue | Suala la maudhui ya mafunzo | Confirm |
| Daily Pre-Start Check | Ukaguzi wa kila siku wa kabla ya kazi | Long for a page title; see the "Pre-Start Check" row above |
| HIGH RISK (question badge) | HATARI KUBWA | "Big hazard"; confirm it reads as "high-risk question" |
| Yes / No | Ndiyo / Hapana | Confirm on the large answer buttons |
| No — I fixed it / No — I can't fix it | Hapana — nimekirekebisha / Hapana — siwezi kukirekebisha | "-ki-" agrees with "kitu" (thing); confirm it reads for any problem |
| So far (live result) | Kwa sasa | Confirm it reads as a preview, not the final result |
| Submit Check | Tuma ukaguzi | "Send"; confirm |
| Foreman has NOT been told (offline STOP) | Fomeni wako HAJAAMBIWA bado | Safety-critical. Confirm the capitals and that "ana kwa ana" (in person) is clear |
| STOP WORK — do not start | KAZI IMESIMAMISHWA — usianze | Confirm it matches the Stop Work wording crews are taught |
| Helmet | Kofia ngumu | "Hard hat"; confirm |
| Hi-vis vest | Jaketi linaloakisi | Coined; "reflective jacket". Confirm the site word |
| Gloves | Glavu | Loanword; confirm |
| Cords & plugs | Nyaya na plagi | Confirm |
| Barriers | Vizuizi | Confirm |
| Exit route / Assembly point | Njia ya kutokea / Mahali pa kukusanyika | Confirm |
| Extinguisher | Kizima moto | Confirm |
| Rested / Not unwell | Umepumzika / Si mgonjwa | "Si mgonjwa" is "not sick"; confirm |
| No alcohol / drugs | Hakuna pombe / dawa za kulevya | Confirm |
| Controls in place | Kinga zipo | Uses "Kinga" for controls, as elsewhere |
| Confined space | Nafasi finyu | Confirm the site term |
| Lifting | Kuinua mizigo | "Lifting loads"; confirm |
| Hazardous substances | Vitu hatari | Short; may need "Kemikali hatari" |
| Vehicles & plant | Magari na mitambo | "Plant" as heavy machinery; confirm |
| Entry / entries (outbox) | Ingizo / maingizo | "Record entered"; confirm it reads as "something you sent" |
| Saved on this phone | Vilivyohifadhiwa kwenye simu hii | Existing settings term reused as the sheet title |
| Keep (remove dialog) | Usiondoe | "Do not remove"; confirm it is clear beside "Ondoa" |
| The safety service refused this entry | Huduma ya usalama imekataa ingizo hili | Replaces any untranslated server reason; confirm |
| Video watched (declared) | Video imetazamwa (kwa kauli yako) | "By your word"; confirm |
| Briefing / video acknowledgement | Kupokea maelekezo / Kupokea video | Uses "Pokea" for acknowledge |
| Near-miss report | Ripoti ya karibu-ajali | See "Near miss" above |
| Search / Nothing matches your search | Tafuta / Hakuna kinacholingana na utafutaji wako | Confirm |
| Tap the chosen one again to unselect it | Gusa chaguo lako tena ili kuliondoa | Confirm "kuliondoa" reads as "unselect", not "delete" |
| Notifications | Arifa | Existing menu term |
| {n} unread / Unread | Ambazo hazijasomwa: {n} / Hazijasomwa | Confirm |
| All caught up | Umesoma zote | "You have read them all"; confirm the tone |
| Mark all read | Weka zote kuwa zimesomwa | Long on a button; confirm |
| New (badge) | Mpya | Confirm |
| Safety Briefing (notification type) | Maelekezo ya usalama | See "Briefings" above |
| Stop Work (notification type) | Kusimamisha kazi | Matches the Stop Work badge |
| System (notification type) | Mfumo | Confirm |
| Weekday / short date headings | intl: "Jumatatu", "Jumatatu 9 Nov" | intl's Kiswahili short weekday is the full name; confirm the date reads naturally |
| now (time not yet stamped) | sasa | Confirm |
| Switch camera | Badilisha kamera | Confirm |
| Choose a photo instead | Chagua picha badala yake | Confirm |
| Take photo / Taking photo | Piga picha / Inapiga picha | Screen-reader label for the shutter |
| Allow camera access … in your browser | Ruhusu tovuti hii kutumia kamera kwenye kivinjari chako | Confirm "kivinjari" (browser) is understood |
| Analytics | Takwimu | Existing menu term ("statistics") |
| Date range / All dates | Kipindi cha tarehe / Tarehe zote | Confirm |
| Filters (empty states) | Vichujio | Technical; confirm it is understood |
| Dashboard | Dashibodi | Loanword, as on the home screen |
| Present / Absent (metric counts) | Waliohudhuria / Hawakuhudhuria | People counts; "Yupo/Hayupo" is used on the attendance list |
| Active / Acknowledged / Resolved (alert counts) | Zinaendelea / Zimepokelewa / Zimetatuliwa | Plural agreement with "tahadhari"; confirm |
| Completion Rate | Kiwango cha ukamilishaji | Confirm |
| Alerts by severity | Tahadhari kwa uzito | Confirm "uzito" for severity |
| Report (chooser label) | Aina ya ripoti | "Report type"; avoids repeating the page title |
| Generate Report | Tengeneza ripoti | Confirm |
| Due {date} | Mwisho {date} | Aligned with Corrective Actions ("Mwisho {date}"); confirm both together |
| Assigned: {name} | Amepewa: {name} | Confirm |
| Created / Resolved {date} | Iliundwa / Ilitatuliwa {date} | Confirm |
| Admins and Site Managers (access message) | Wasimamizi wa mfumo na Mameneja wa eneo | Plural of the role names |
| Could not prepare the PDF (print failure) | Imeshindwa kuandaa PDF | Confirm "kuandaa" for "prepare" |
| Weekly Planner | Mpango wa Wiki | Upgrade Phase 1; "mpango" is also "plan" in Mpango wa Usalama (Safety Plan) |
| Publish week | Chapisha wiki | Confirm "chapisha" (print/publish) reads as "send to the crews" |
| Assign Foreman / primary Foreman | Mpangie Fomeni / Fomeni mkuu | Uses "Fomeni" as elsewhere; "mkuu" means "main" |
| Crew / Crews | Kikundi / Vikundi | Confirm the site word for a Foreman's crew |
| This Week on Site | Wiki Hii Kazini | "At work"; confirm it reads as "on site" |
| Safety Officer (SSHO) / (Site Engineer) | see `officerSsho`, `officerSiteEngineer` | Confirm with the two officers |
| Advisory notes / Your decision | Madokezo ya ushauri / Uamuzi wako | New 2026-12-17; confirm |
| Record the meeting | Rekodi mkutano | New 2026-12-17; confirm |
| Reviews (inbox) | Ukaguzi | Same word as "Inspection"; see the "Inspection" row |
| Plan Reviews | Ukaguzi wa Mipango | See above |

Safety instructions are never translated automatically. A record's own
wording, people's and site names, descriptions, notes, root causes,
reviewer feedback and evidence instructions stay exactly as written. Only
the six server-defined reporting step names are translated, by their id.
