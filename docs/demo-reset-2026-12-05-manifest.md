# JVA Safety demonstration reset manifest — 2026-12-05

Status: executed after a successful dry-run and fresh backup verification. Project is explicitly pinned to `jva-safety`. The script is idempotent and defaults to dry-run; `-Apply` is required to mutate production.

## Verified target

- Organization: `WuRNtRXLWKSFrYVwLt4l`
- Project: `MIYxN0Vqj7rc9RQs9dJV` — “Construction Services - Roof Replacement at Rosslyn Lonetree Compound House Number 514”; created 2026-12-03 by `NSiK8X3eT3bZC2PoXj3PJEGwXXf1`.
- Site: `Yk7cYaOFg0W3e6fhFusB` — “Rosslyn Lonetree Compound House Number 514”; belongs to that project.
- Safety Plan: `80PtX7QxsPTmbbJEsFEz`, linked to the project/site. It has 4 versions: published `DOepWGsEjlgijr1DG8HG`, superseded `LlnqH4TpAbhIvp89fdrd`, draft `M6jzCbDTlvbmZ4JQa8GI`, and withdrawn `vnNpUUhFkVWNhBN0Lgw7`. Each version contains `ai_extraction_runs`, `ai_proposals`, and `items`; recursive deletion removes this plan-owned tree.
- Source documents: 3 uploaded PDFs under the plan: two AHA documents and one Safety Plan. No Gantt document is present in Storage, `activeGantt` is empty, and the site has no Gantt import subcollections.
- Schedule: `Yk7cYaOFg0W3e6fhFusB_2026-11-30`, with 1 entry (activity `4nCCwP05Xw58anpsh57f`) and 4 history records; the entry is dated 2026-12-06 and has no assigned crew.
- Derived briefing requirements: `DOepWGsEjlgijr1DG8HG_4nCCwP05Xw58anpsh57f_yzTU3X6IQQaHsXctDfGCaDrh6I12` and `LlnqH4TpAbhIvp89fdrd_4nCCwP05Xw58anpsh57f_yzTU3X6IQQaHsXctDfGCaDrh6I12`.
- Upload sessions: `FqMPubPKBcCBngSNFuCE`, `Oo9wZLYanAeh2CDRWFWv`, `yJ90CwXXRqVzuAFxK643`.
- Five unread notifications directly tied to the plan/site, addressed to the demo Foreman, are listed as exact IDs in the cleanup script.
- Site membership links: Foreman `yzTU3X6IQQaHsXctDfGCaDrh6I12` and Worker `z7XQCwrzByVtrtyekHHeb1x9UCe2` reference this site and the separate legacy site `Bsoyefbl9hWgBZD5iGdq`. Remove only the demo site ID; keep their roles, active status, and legacy site membership.

## Exact deletion scope

The script recursively deletes only the exact project, site, schedule, plan and plan descendants above, the two briefing requirements, three upload sessions, and five verified unread demo notifications. It deletes only the three Storage objects beneath the plan's exact ID. It patches only `siteIds` on the two memberships above.

Firestore `audit_logs`, notification events/deliveries, other notifications, the legacy Rosslyn project/site, all other Firestore records, and all Firebase Authentication accounts/user profiles are preserved. The separate legacy site remains linked to the Foreman and Worker.

## Backup and verification

- Fresh complete Firestore export: `gs://jva-safety-archive-585202248724/2026-12-05-pre-demo-reset/firestore`
- Fresh Storage copy of all 14 source objects: `gs://jva-safety-archive-585202248724/2026-12-05-pre-demo-reset/storage/`
- Firestore export objects and Storage copy were listed; a non-writing `gcloud storage rsync -r -n` comparison completed without object differences.
- The three original PDFs are present in the archive. The source plan prefix was listed after deletion and returned no objects.
- Authentication export before and after cleanup counted 7 accounts; the seven Firestore profile IDs are unchanged. No Authentication or user profile documents were deleted.

## Execution result

- Project, site, schedule (1 entry + 4 history records), all four plan versions and recursive version descendants, 2 briefing requirements, 3 upload sessions, and 5 unread demo-linked notifications were deleted.
- All 3 plan PDFs were deleted from the source Storage prefix; archive copies remain.
- Only `siteIds` was changed on the Foreman and Worker memberships. Both retain the separate legacy site, their active status and roles.
- Firestore `audit_logs` and notification event/delivery history were deliberately retained.
- The exact execution log is `docs/demo-reset-2026-12-05-deletion.log`.

## Deliberately preserved / blockers

- The prior cleanup manifest's proposed unrelated legacy records were not applied.
- No Gantt source file was supplied in the repository's `demo_documents` folder (none exists), user attachments, or the current plan's Storage records. No Gantt revision or import run is linked to this site. The new workflow therefore awaits the Admin's upload of the supplied Gantt sample.
- Audit and notification delivery/event history are retained as historical evidence.
