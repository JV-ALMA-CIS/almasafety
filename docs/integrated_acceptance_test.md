# JVA Safety integrated acceptance test

Run this workflow against the Firebase emulators using synthetic project,
Safety Plan, AHA and Gantt data. Keep the production project and production
records out of the test.

## Gantt to issued schedule

1. Sign in as Admin and upload a `.xlsx` Gantt revision for an existing site
   with a published Safety Plan. Include a second revision that adds an
   activity, changes dates and sequence for another activity, and removes a
   row. Include a formula cell and a row with an ambiguous activity name.
2. Extract each revision. Confirm sheet, row and source values are visible;
   formula values are excluded; the change set identifies additions,
   removals, changed dates and changed sequence. Confirm revision two links
   to revision one and does not change the published Safety Plan or AHA.
3. As Site Manager, populate the current Gantt extraction. Confirm only exact
   activity matches with verified adopted AHA, hazards and controls create
   draft entries. Confirm dates, duration, sequence and source references are
   retained, unresolved rows are surfaced, and a replay creates no duplicates.
4. Seed an existing active schedule record for one proposed activity and
   repeat with a new Gantt revision. Confirm the existing record is not
   overwritten or deleted and the new comparison is reviewable.
5. Assign the Foreman and crew, complete the current Safety Officer review,
   and issue the schedule through the ordinary Site Manager workflow.
   Confirm Admin cannot schedule, assign, review safety or issue work.

## Reviewed bilingual briefings and notifications

6. With an issued week, run the Sunday preparation function. Confirm one
   proposed briefing is created for each upcoming scheduled workday and each
   assigned Foreman/Worker is a recipient. Confirm no briefing is prepared
   for an activity without verified adopted AHA, hazard and control coverage.
7. Confirm a crew member cannot read the proposal. As Safety Officer, check
   the English and Kiswahili instructions and each visual-to-control match.
   Edit wording or return it for revision, then publish it after review.
8. Confirm only the assigned crew can read and individually acknowledge the
   published briefing. Confirm each supervisor can see named acknowledgement
   status. Confirm this record does not satisfy video acknowledgement, Daily
   Safety Meeting attendance, an existing learning requirement or a work
   clearance check.
9. Invoke the 7:00 AM delivery function in the emulator for a scheduled
   workday. Confirm one deterministic in-app notification is created for each
   currently eligible assigned recipient and repeated invocation creates no
   duplicate. Do not interpret emulator records as evidence of device push
   delivery.
10. Change dates or assignments before delivery. Confirm the old preparation
    becomes stale, a new reviewable proposal is prepared, and the old
    recipient list receives no notification. Confirm a changed active
    baseline also blocks stale briefing delivery.

## Roles, site isolation and screens

11. Repeat reads and attempted writes as Admin, Site Manager, Safety Officer,
    Foreman and Worker. Confirm the existing five roles and their boundaries
    remain intact, including site membership checks for Foreman and Worker.
12. Open the relevant pages at 360px mobile, 800px tablet and 1600px desktop.
    Confirm navigation, back paths, schedule dates, change-set review and
    briefing acknowledgements remain visible and operable without horizontal
    overflow. Use keyboard navigation and screen-reader labels for review,
    language and acknowledgement controls.
