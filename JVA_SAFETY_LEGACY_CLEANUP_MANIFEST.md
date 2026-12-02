# JVA Safety — legacy retirement and production cleanup manifest

**Status: PROPOSED — nothing has been deleted.** Production cleanup is a
separate operation that needs the owner's explicit approval of this exact
list. Prepared 2026-12-02 from read-only inspection of `jva-safety`
(paths and link fields only; no personal data was read).

## 1. Recoverable export (done, verified)

| Item | Evidence |
|---|---|
| Managed Firestore export (whole database) | `gs://jva-safety-archive-585202248724/2026-12-02-pre-cleanup/firestore` — operation `SUCCESSFUL`, 250 documents, finished 2026-12-02T10:44:02Z; `overall_export_metadata` and outputs present |
| Storage copy (every object of the organisation) | `gs://jva-safety-archive-585202248724/2026-12-02-pre-cleanup/storage/` — 8/8 objects, MD5 identical to the source |
| Archive bucket | `jva-safety-archive-585202248724`, us-central1, uniform access, public access prevention enforced (created 2026-12-02 for this export: the Firebase bucket is in us-east1, which a `nam5` database cannot export to) |
| Additional protection | Firestore PITR (7 days), daily backups (7 days), delete protection — enabled 2026-12-02 |

Restore: `gcloud firestore import gs://jva-safety-archive-585202248724/2026-12-02-pre-cleanup/firestore`
(whole database or `--collection-ids`), and `gcloud storage cp` back from
the archive folder. A trial restore into a separate database has NOT been
run (it would create another production resource); it can be done on request.

## 2. Proposed for deletion — 147 documents

### Learning items (non-YouTube; placeholders/test) (7)

- `safety_learning/2xXVVkl03qM1dJHGzO9D`
- `safety_learning/CzDQC1ztGrv6RtEZJsia`
- `safety_learning/DIe0CEgXtPsvwpqf7HVN`
- `safety_learning/GCMcwxSO8R8qJzmnh2K2`
- `safety_learning/Jv4a561wIOwTutDi2cAc`
- `safety_learning/KOyFa5KSqC8M0xMAUstM`
- `safety_learning/mFjl8xuFuYFjLVP9eefU`

### Knowledge-check questions of those items (8)

- `safety_learning/2xXVVkl03qM1dJHGzO9D/knowledge_check_questions/1KmghqGWwAJCJAAsxvMQ`
- `safety_learning/2xXVVkl03qM1dJHGzO9D/knowledge_check_questions/sguY0lx1DCGspdDuyU6x`
- `safety_learning/DIe0CEgXtPsvwpqf7HVN/knowledge_check_questions/3wIaWBB9coc3VSE2idoP`
- `safety_learning/DIe0CEgXtPsvwpqf7HVN/knowledge_check_questions/JHpOXtzLe5sWGPvgtvDx`
- `safety_learning/DIe0CEgXtPsvwpqf7HVN/knowledge_check_questions/UAyi5AFh8SD4YNGvSPE8`
- `safety_learning/GCMcwxSO8R8qJzmnh2K2/knowledge_check_questions/DWO6sZFBFBTpjJouxjkY`
- `safety_learning/GCMcwxSO8R8qJzmnh2K2/knowledge_check_questions/eln4juT1zoYb770p2xGr`
- `safety_learning/GCMcwxSO8R8qJzmnh2K2/knowledge_check_questions/xzsC9tIULPCL1PUxZCt8`

### Worker learning records (14)

- `worker_learning_records/yzTU3X6IQQaHsXctDfGCaDrh6I12_2xXVVkl03qM1dJHGzO9D`
- `worker_learning_records/yzTU3X6IQQaHsXctDfGCaDrh6I12_CzDQC1ztGrv6RtEZJsia`
- `worker_learning_records/yzTU3X6IQQaHsXctDfGCaDrh6I12_GCMcwxSO8R8qJzmnh2K2`
- `worker_learning_records/yzTU3X6IQQaHsXctDfGCaDrh6I12_IFVAzeoDVsSrLBHf01Ms`
- `worker_learning_records/yzTU3X6IQQaHsXctDfGCaDrh6I12_Jv4a561wIOwTutDi2cAc`
- `worker_learning_records/yzTU3X6IQQaHsXctDfGCaDrh6I12_KOyFa5KSqC8M0xMAUstM`
- `worker_learning_records/yzTU3X6IQQaHsXctDfGCaDrh6I12_mFjl8xuFuYFjLVP9eefU`
- `worker_learning_records/z7XQCwrzByVtrtyekHHeb1x9UCe2_2xXVVkl03qM1dJHGzO9D`
- `worker_learning_records/z7XQCwrzByVtrtyekHHeb1x9UCe2_CzDQC1ztGrv6RtEZJsia`
- `worker_learning_records/z7XQCwrzByVtrtyekHHeb1x9UCe2_GCMcwxSO8R8qJzmnh2K2`
- `worker_learning_records/z7XQCwrzByVtrtyekHHeb1x9UCe2_IFVAzeoDVsSrLBHf01Ms`
- `worker_learning_records/z7XQCwrzByVtrtyekHHeb1x9UCe2_Jv4a561wIOwTutDi2cAc`
- `worker_learning_records/z7XQCwrzByVtrtyekHHeb1x9UCe2_KOyFa5KSqC8M0xMAUstM`
- `worker_learning_records/z7XQCwrzByVtrtyekHHeb1x9UCe2_mFjl8xuFuYFjLVP9eefU`

### Learning requirements (4)

- `safety_requirements/9HfovcFtkgN0bKMZw5aw`
- `safety_requirements/9bfSG9RVVPwsvhe10srW`
- `safety_requirements/ExcbpK09nsRzMr9e8TdD`
- `safety_requirements/mYwXztnt5IIirtEbqoKp`

### "Needed today" daily learning plans (52)

- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-10-08`
- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-10-09`
- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-10-10`
- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-10-12`
- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-10-13`
- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-10-14`
- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-10-15`
- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-10-16`
- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-10-17`
- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-10-19`
- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-10-20`
- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-10-22`
- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-10-23`
- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-10-24`
- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-10-25`
- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-10-26`
- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-10-27`
- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-10-28`
- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-10-29`
- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-10-30`
- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-10-31`
- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-11-01`
- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-11-05`
- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-11-06`
- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-12-02`
- `daily_learning_plans/yzTU3X6IQQaHsXctDfGCaDrh6I12_2026-12-03`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-10-08`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-10-09`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-10-10`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-10-12`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-10-13`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-10-14`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-10-15`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-10-16`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-10-17`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-10-18`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-10-19`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-10-22`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-10-23`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-10-24`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-10-27`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-10-28`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-10-29`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-10-30`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-10-31`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-11-01`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-11-02`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-11-03`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-11-05`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-11-06`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-11-30`
- `daily_learning_plans/z7XQCwrzByVtrtyekHHeb1x9UCe2_2026-12-01`

### Manual activities (Rosslyn) (2)

- `activities/df7X29eHcTmSvbgMRlSX`
- `activities/uF8r30zHuVTCd6DhUeP9`

### Activity assignments (2)

- `activities/df7X29eHcTmSvbgMRlSX/assignments/yzTU3X6IQQaHsXctDfGCaDrh6I12`
- `activities/df7X29eHcTmSvbgMRlSX/assignments/z7XQCwrzByVtrtyekHHeb1x9UCe2`

### Daily safety meetings (Rosslyn, legacy) (3)

- `daily_safety_meetings/4KBs4MrdZDzzmSi2Zjsr`
- `daily_safety_meetings/PHy86vZXOM41RFOQWDPs`
- `daily_safety_meetings/noreS87hj7W58QEImsrk`

### Meeting evidence metadata (1)

- `daily_safety_meetings/PHy86vZXOM41RFOQWDPs/evidence/FRYqEyCTL2KQOoqCiitQ`

### Meeting point notes (1)

- `daily_safety_meetings/PHy86vZXOM41RFOQWDPs/point_notes/DLyqhgKOaLLuGU8v6hdO`

### Hazard (near miss, closed) (1)

- `hazards/61ANTq03nT1oJxuf4Z7r`

### Corrective action linked to that hazard (1)

- `corrective_actions/BdhX3rL81FguFgg2Gt5u`

### Incident (property damage, "reported") (1)

- `incidents/p27WKRDmvBTy2GZz7wlr`

### Notifications about the property-damage incident (49)

- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-10-15-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-10-16-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-10-17-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-10-18-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-10-19-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-10-20-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-10-21-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-10-22-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-10-23-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-10-24-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-10-25-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-10-26-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-10-27-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-10-28-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-10-29-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-10-30-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-10-31-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-01-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-02-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-03-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-04-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-05-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-06-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-07-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-08-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-09-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-10-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-11-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-12-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-13-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-14-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-15-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-16-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-17-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-18-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-19-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-20-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-21-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-22-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-23-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-24-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-25-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-26-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-27-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-28-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-29-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-11-30-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-12-01-6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `notifications/report-p27WKRDmvBTy2GZz7wlr-2026-12-02-6tmwniD5obgbKaKFsvP4vFBYdfu1`

### Inspection (in progress) (1)

- `inspections/H02RSH0LcAlleEenNNH6`

### Storage objects (under `organizations/WuRNtRXLWKSFrYVwLt4l/`)

- `safety_learning/1789373976963000/JVA_Safety_Working_at_Height_Test_Course.pdf`
- `safety_learning/1789808958499000/JVA_Safety_Working_at_Height_Test_Course (2).pdf`
- `safety_learning/1789809738988000/JVA_Safety_Working_at_Height_Test_Course (2).pdf`
- `daily_safety_meetings/PHy86vZXOM41RFOQWDPs/ (3 files: 1 with metadata, 2 orphaned uploads)`
- `corrective_actions/BdhX3rL81FguFgg2Gt5u/1791795184123_scaled_corrective action.png`

## 3. Retained — 103 documents

### Organisation (1)

- `organizations/WuRNtRXLWKSFrYVwLt4l`

### Users (accounts) (5)

- `users/6tmwniD5obgbKaKFsvP4vFBYdfu1`
- `users/EK2jEV8ZQRfyfSyKH9W134ThO7D3`
- `users/NSiK8X3eT3bZC2PoXj3PJEGwXXf1`
- `users/yzTU3X6IQQaHsXctDfGCaDrh6I12`
- `users/z7XQCwrzByVtrtyekHHeb1x9UCe2`

### Memberships (3)

- `users/6tmwniD5obgbKaKFsvP4vFBYdfu1/memberships/WuRNtRXLWKSFrYVwLt4l`
- `users/yzTU3X6IQQaHsXctDfGCaDrh6I12/memberships/WuRNtRXLWKSFrYVwLt4l`
- `users/z7XQCwrzByVtrtyekHHeb1x9UCe2/memberships/WuRNtRXLWKSFrYVwLt4l`

### Push tokens (device registrations) (25)

- 25 documents (all of the collection)

### Audit log entries (evidence) (5)

- `audit_logs/NPbIcfdfSJAa9oAPPoNU`
- `audit_logs/S3gYwo478EgPFie6IGTa`
- `audit_logs/lyaSIROeM8MRxPBBbttR`
- `audit_logs/vQ7TQW9v4RH5JzlHVidK`
- `audit_logs/zQy67Z03ftgtPrbFIVRN`

### INJURY incident under investigation (decision 8) (1)

- `incidents/OahMCF3uGE9aNja0UexK`

### Its corrective action (submitted for review) (1)

- `corrective_actions/f69FaZwKreYjOLBO5Fxi`

### Notifications about the injury incident (49)

- 49 documents (all of the collection)

### Rosslyn project and site (the injury record depends on them) (2)

- `projects/TfQff0CXuQ9mwrio4tLs`
- `sites/Bsoyefbl9hWgBZD5iGdq`

### Italian Ambassador's Residence project and site (decision 7) (2)

- `projects/hchfZY9ZnkQMU2JbtF75`
- `sites/MOzDWTe7XRrIsYTUE84X`

### Safety meeting-point library (decision 6) (3)

- `safety_meeting_points/DLyqhgKOaLLuGU8v6hdO`
- `safety_meeting_points/YSAx8OLvOKdirprLyTYe`
- `safety_meeting_points/aiXVOx5EQeOVITpWBbG3`

### YouTube learning references, archived (decision 4) (4)

- `safety_learning/IFVAzeoDVsSrLBHf01Ms`
- `safety_learning/NdtIL262006e2Bkri4vQ`
- `safety_learning/NdtIL262006e2Bkri4vQ/knowledge_check_questions/AmYhhKhHyxHDOnjfeT9k`
- `safety_learning/NdtIL262006e2Bkri4vQ/knowledge_check_questions/THeFhER043f50kWSFB24`

### Inspection templates (inspection configuration) (2)

- `inspection_templates/JrNbedJsKToTt2rrS9kH`
- `inspection_templates/rWGpjkH2t7OQ4UDHR7II`

### Storage objects retained

- `corrective_actions/f69FaZwKreYjOLBO5Fxi/1791804322896_scaled_corrective action.png  (injury incident's action evidence)`

### Archived YouTube references (kept, not re-used by the retired module)

- `IFVAzeoDVsSrLBHf01Ms` — "Fall Protection and Harness Safety" — https://www.youtube.com/watch?v=YOUR_TEST_VIDEO
- `NdtIL262006e2Bkri4vQ` — "Toolbox Talk — Fall Protection" — https://www.youtube.com/watch?v=Rx3NrrQFBJY&utm_source=chatgpt.com

## 4. Dependency notes

- The **injury incident** (`incidents/OahMCF3uGE9aNja0UexK`, "under
  investigation") references the Rosslyn site and project and corrective
  action `f69FaZwKreYjOLBO5Fxi` (submitted for review, with one evidence
  image). Deleting the site or project would orphan it, so **the Rosslyn
  project and site are retained** with it; nothing about it is reclassified.
- The property-damage incident `p27WKRDmvBTy2GZz7wlr` has no corrective
  action; its 49 notifications go with it. The injury incident's 49
  notifications are kept as part of its record.
- Hazard `61ANTq03nT1oJxuf4Z7r` is linked only to corrective action
  `BdhX3rL81FguFgg2Gt5u`; both go together.
- Legacy risk assessments: none exist in production (0 documents); the
  G5 archive process is unaffected.
- Users, memberships, push tokens and audit logs are untouched.

## 5. Execution (only after approval)

A one-off script deletes exactly the paths in section 2 (recursive for
documents with subcollections listed above), re-reads each path to confirm
deletion, confirms every retained path still exists, deletes the listed
Storage objects, and writes an `audit_logs` entry recording the operation,
the approver and this manifest. Firestore delete protection applies to the
database itself, not to documents, so it stays on.
