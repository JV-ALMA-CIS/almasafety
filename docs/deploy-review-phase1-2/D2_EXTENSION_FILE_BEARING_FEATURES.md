# D2 extension needed before any new file-bearing feature (2026-12-09)

Status: **documentation only.** Nothing here is implemented or approved.
D2 Revision 25 is not reopened. Every item below waits for a separate
approval.

## Deferred features

| Feature | Files it would add | Sensitivity |
|---|---|---|
| Meeting audio (requirement 2) | voice recordings of toolbox talks | personal (voice), possibly health or incident detail |
| Signatures (requirement 3) | signature images or strokes | identity, legal evidence |
| Signed forms (requirements 3, 7) | rendered PDFs and photos of paper forms | legal evidence, personal data |
| Training certificates (requirement 4) | scans and photos of certificates | personal data, ID numbers |
| Inspection photo evidence (requirement 7) | photos | site-sensitive, may show people |

None of these fall into D2's five Storage categories, and section 6.3 is
already stale for hazard and corrective-action evidence after Phase 2.

## What D2 would need to add

1. **A category per file type.** Each needs its own path, owner, readers,
   size and MIME limits, and retention. Signatures and signed forms need
   immutable, append-only storage: no overwrite or delete by any client.
2. **Server-mediated upload only.** Use a callable-issued session plus
   server-side validation. **Do not** assume the existing pattern is
   secure while **P15** stays open: the default Compute service account
   holds project Editor, so any function on it can write anywhere.
3. **A dedicated runtime identity** for the upload and read functions,
   with bucket- or prefix-scoped IAM. This depends on P15 and P16, and on
   the U1 staging project to prove it.
4. **Storage rules.** Deny every direct client read, list, write and
   delete for these prefixes, and serve reads through short-lived signed
   access after a server re-check (role, site, project). This depends on
   **M1a** being deployed first; production ruleset `787f3d27` still
   allows any signed-in user.
5. **Site and project scoping** to match Phase 3: a Foreman or Worker
   reads only files tied to their own sites, and Site Managers and Safety
   Officers read across the whole organization.
6. **Integrity for signatures and forms.** Keep a content hash in
   Firestore, record signer uid and time server-side, and write an audit
   entry to top-level `audit_logs`.
7. **Retention and deletion** per category. Health and voice data need a
   lawful basis and a retention period. This is the P1 and P14 decision
   area.
8. **Android baseline (U8).** Find out which release APKs are installed
   before relying on client-side upload changes.

## Dependency order

U1 (staging) → P15/P16 (runtime identity) → M1a deployed → M2 (evidence
path) → per-category D2 extension (this note) → feature upload work.

## Can proceed now (Firestore-only, no files)

- Meeting records, attendance and agenda as structured fields.
- Training and induction records: course, date, expiry and trainer, with
  no certificate file.
- Inspection checklists, results, deficiencies and corrective actions.
- Signature *intent* captured as a server-stamped acknowledgement (uid
  and time), not an image.
