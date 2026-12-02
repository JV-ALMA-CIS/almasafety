# JVA Safety — P15 Gemini Extraction IAM: Staging Implementation Package

> **STATUS: PROPOSED — NOT APPROVED — NOT EXECUTED.**
> Prepared 2026-12-01 for review by JV ALMA. **STAGING ONLY.** Nothing in this
> document has been run. No service account, role, binding, policy, API or
> deployment exists because of it. The Gemini extraction gate
> (`AI_EXTRACTION_ENABLED`) stays **off** throughout this package; it is
> not part of it. Production is out of scope.

> **Validated 2026-12-01 (local CLI help, SDK source, repository):** see §11.
> Corrections made then: deny-policy attachment point, rollback condition
> handling, the Cloud Run identity check, the deploy step, a production
> guard, and moving every test that sends content to Gemini into a
> separately approved window (A8). No permission was broadened.
>
> **Reconciled 2026-12-01 (second pass):** the documentation the request
> referred to was not attached, and fetching Google Cloud documentation was
> unavailable in this session. Items were therefore resolved only from
> (a) pages fetched in the first P15 documentation check and (b) the Google
> API schemas and gcloud source shipped with the local Cloud SDK 518.0.0.
> See §12. Documentation evidence is not evidence of live enforcement.

Related records: `JVA_SAFETY_PLATFORM_RESTRUCTURING_PROPOSAL_v2.md` §S.5.4
(P6), `FIRESTORE_DATA_MODEL.md` §1B-AI (runtime parameters and
prerequisites), the D2 Storage decision record (P15, U17, G2).

---

## 0. How to read this document

Every permission and assumption carries one of these marks:

| Mark | Meaning |
|---|---|
| **[VERIFIED-DOC]** | Confirmed against Google Cloud documentation during the P15 verification (2026-12-01) |
| **[VERIFIED-CODE]** | Confirmed by reading this repository |
| **[VERIFIED-SDK]** | Confirmed from the Google API schema descriptions or gcloud source shipped with Cloud SDK 518.0.0 (local; equivalent to the public API reference, which could not be fetched) |
| **[UNVERIFIED]** | Not confirmed against documentation in this review. **Must be verified before approval.** Never silently included |
| **[PROJECT]** | A fact about the staging project that must be checked there (read-only) before any change |

A second documentation pass to verify the additional Vertex AI permissions
could not be completed (documentation fetches were unavailable). Those
permissions are therefore listed in §5.3 as **[UNVERIFIED] — EXCLUDED**,
not included.

Placeholders (never fill with the production project):

| Placeholder | Meaning |
|---|---|
| `STAGING_PROJECT_ID` | The authorised staging project (G1). **Must not be `jva-safety`.** |
| `STAGING_BUCKET` | The staging default Storage bucket |
| `ORG_ID` | Each JV ALMA organisation id whose plans may be read |
| `DEPLOYER` | The deploy identity, e.g. `user:…` or `serviceAccount:…` |
| `APPROVED_REGION` | The formally approved Gemini region (us-central1, europe-west1 or europe-west4) |

---

## 1. What the extraction callable needs **[VERIFIED-CODE]**

`runSafetyPlanAiExtraction` (only this function) uses Application Default
Credentials of its runtime identity for:

- **Firestore (Admin SDK):** transactions; reads of `users/{uid}` and the
  plan version; a query on `ai_extraction_runs`; listing plan `documents`
  and `revisions`; `create`/`update`/`set` of run, proposal and
  `audit_logs` documents. **No delete.**
- **Storage:** `file(storagePath).download()` of revisions of permitted
  roles under `organizations/{org}/safety_plans/{plan}/documents/…`. No
  write, no listing.
- **Vertex AI:** an OAuth token, then one regional `generateContent` POST.
- **Logging:** `logger.error`.

No signed URLs, custom tokens, `signBlob` or key files exist in
`functions/src`. The other 188 functions are untouched by this package.

---

## 2. Service account (no keys)

Production guard — run first in every shell session; every command below
names `--project` explicitly and none relies on the active gcloud config:

```sh
PROJECT=STAGING_PROJECT_ID
case "$PROJECT" in
  jva-safety|STAGING_PROJECT_ID|"") echo "STOP: not the authorised staging project" ;;
  *) echo "Staging project: $PROJECT" ;;
esac
SA_EMAIL="ai-extraction-runtime@${PROJECT}.iam.gserviceaccount.com"
SA="serviceAccount:${SA_EMAIL}"
```

```sh
gcloud iam service-accounts create ai-extraction-runtime \
  --project=STAGING_PROJECT_ID \
  --display-name="JVA Safety Gemini extraction runtime (staging)" \
  --description="Runtime identity of runSafetyPlanAiExtraction ONLY. No keys."
```

- **Never** run `gcloud iam service-accounts keys create` for this account.
- *Optional, separate approval:* org policy
  `constraints/iam.disableServiceAccountKeyCreation` **[UNVERIFIED]** that
  it can be scoped to the staging project without side effects.

Email: `ai-extraction-runtime@STAGING_PROJECT_ID.iam.gserviceaccount.com`
(referred to below as `SA_EMAIL`).

---

## 3. Custom roles

### 3.1 Vertex AI — `jvaGeminiPredict`

| Permission | Status |
|---|---|
| `aiplatform.endpoints.predict` | **[VERIFIED-DOC]** "Make prompt requests" requires it. That `generateContent` on Google publisher models maps to it is an inference — **proved by negative-test N1** |

```sh
gcloud iam roles create jvaGeminiPredict --project=STAGING_PROJECT_ID \
  --title="JVA Gemini predict (extraction only)" \
  --description="Prompt requests only. No endpoint, job or model management." \
  --permissions=aiplatform.endpoints.predict --stage=GA
```

**Region:** IAM Conditions do **not** support Vertex AI resources
**[VERIFIED-DOC]**, so this role **cannot be limited to a region**. The
region is enforced in code only (allowlist + approval reference). Residual
risk, accepted by approval point A3.

### 3.2 Firestore — `jvaExtractionFirestore`

| Permission | Status |
|---|---|
| `datastore.databases.get` | **[VERIFIED-DOC]** required by transactions (`beginTransaction`); the callable uses transactions **[VERIFIED-CODE]** |
| `datastore.entities.get` | **[VERIFIED-DOC]** |
| `datastore.entities.list` | **[VERIFIED-DOC]** (queries, listing documents/revisions) |
| `datastore.entities.create` | **[VERIFIED-DOC]** |
| `datastore.entities.update` | **[VERIFIED-DOC]** |
| `datastore.entities.delete` | **EXCLUDED** — the callable never deletes **[VERIFIED-CODE]** |
| `datastore.databases.getMetadata` | **EXCLUDED** — not documented as needed by the Admin SDK **[UNVERIFIED]**. Add only if test N1 fails for this reason, with a recorded change |

**[UNVERIFIED]:** that a `set` on a new document needs exactly
`create` + `update` (both included). Proved by N1.

```sh
gcloud iam roles create jvaExtractionFirestore --project=STAGING_PROJECT_ID \
  --title="JVA extraction Firestore (no delete)" \
  --description="Read, query, create and update. No delete." \
  --permissions=datastore.databases.get,datastore.entities.get,datastore.entities.list,datastore.entities.create,datastore.entities.update \
  --stage=GA
```

**Scope:** Firestore IAM Conditions work **at database level only**
**[VERIFIED-DOC]**; document paths cannot be scoped. This role therefore
reaches **the whole (default) database** — every organisation's records —
for read, create and update. **Approval point A2.**

### 3.3 Storage — `jvaPlanDocumentReader`

| Permission | Status |
|---|---|
| `storage.objects.get` | **[VERIFIED-CODE]** only `download()` is used; permission name per the Storage IAM documentation |
| `storage.objects.list` | **EXCLUDED** — not needed; conditions cannot restrict listing **[VERIFIED-DOC]** |

```sh
gcloud iam roles create jvaPlanDocumentReader --project=STAGING_PROJECT_ID \
  --title="JVA Safety Plan document reader" \
  --description="Object read only; bound with a path condition." \
  --permissions=storage.objects.get --stage=GA
```

---

## 4. Bindings

(`$SA` and `SA_EMAIL` as defined in §2.)

### 4.1 Vertex and logging (project)

```sh
gcloud projects add-iam-policy-binding STAGING_PROJECT_ID --member="$SA" \
  --role="projects/STAGING_PROJECT_ID/roles/jvaGeminiPredict" --condition=None

gcloud projects add-iam-policy-binding STAGING_PROJECT_ID --member="$SA" \
  --role="roles/logging.logWriter" --condition=None
```

`roles/logging.logWriter`: the standard runtime log role — **[UNVERIFIED]**
in this review that nothing narrower suffices; verify with N1.

### 4.2 Firestore (database-level condition)

```sh
gcloud projects add-iam-policy-binding STAGING_PROJECT_ID --member="$SA" \
  --role="projects/STAGING_PROJECT_ID/roles/jvaExtractionFirestore" \
  --condition='expression=resource.type == "firestore.googleapis.com/Database" && resource.name == "projects/STAGING_PROJECT_ID/databases/(default)",title=extraction-default-db-only'
```

- Firestore supports database-level IAM Conditions; the condition resource
  type is `firestore.googleapis.com/Database` **[VERIFIED-DOC]**.
- The database resource name is `projects/{project_id}/databases/{database_id}`
  and `(default)` is a valid database id **[VERIFIED-SDK]** (Firestore v1
  schema).
- That `resource.name` in the IAM condition takes exactly that form
  **[UNVERIFIED]** — an incorrect name would make the condition false and
  DENY access (fail closed), which test step 10/N1 would reveal.
- **The binding remains DATABASE-WIDE**: the condition limits it to the
  `(default)` database, not to any collection or document. No
  document-level isolation is claimed (approval point A2).

### 4.3 Storage (conditional, path-restricted)

**PREREQUISITE — uniform bucket-level access (UBLA) [VERIFIED-DOC]:**
conditions at bucket level require UBLA. Check first (read-only):

```sh
gcloud storage buckets describe gs://STAGING_BUCKET \
  --format="value(uniform_bucket_level_access)"   # [PROJECT]
```

If UBLA is **off**, enabling it removes object ACLs and is a **D2/G2
change requiring separate approval (A4) AND a prior impact assessment**
(every client and function that relies on object ACLs, download tokens or
current Storage rules behaviour, under the accepted D2 baseline). This
package does not enable it and does not assume it is on. Do **not**
proceed with §4.3 until approved; without UBLA there is no safe
path-scoped alternative.

```sh
gcloud storage buckets add-iam-policy-binding gs://STAGING_BUCKET \
  --member="$SA" \
  --role="projects/STAGING_PROJECT_ID/roles/jvaPlanDocumentReader" \
  --condition='expression=resource.name.startsWith("projects/_/buckets/STAGING_BUCKET/objects/organizations/ORG_ID/safety_plans/"),title=safety-plan-documents-only'
```

- Prefix form **[VERIFIED-DOC]**. One clause per organisation (`||`) —
  the organisation id sits in the middle of the path.
- `safety_plans/` (with the slash) excludes the upload staging prefix
  `safety_plan_upload_staging/` **[VERIFIED-CODE]**.
- **Limit:** the condition admits every file under the plan path,
  including `approvalEvidence` revisions; excluding roles is enforced in
  code only (document scope) **[VERIFIED-CODE]**.

### 4.4 Service Account User — deploy identity only

```sh
gcloud iam service-accounts add-iam-policy-binding SA_EMAIL \
  --project=STAGING_PROJECT_ID --member="DEPLOYER" \
  --role="roles/iam.serviceAccountUser"
```

- `iam.serviceAccounts.actAs` via this role is required to attach the
  account **[VERIFIED-DOC]** (Cloud Run service identity; Cloud Functions
  2nd gen by cross-reference).
- Bound **on the account**, never at project level. Grant **no**
  `roles/iam.serviceAccountTokenCreator` to anyone.
- **[UNVERIFIED]** whether project Editor already confers `actAs` /
  `getAccessToken` on this account — measured by N3 (Policy Analyzer).
- The deploy identity ALSO needs its normal Cloud Functions / Cloud Run /
  Cloud Build deploy roles in staging — **[PROJECT]**, not granted by this
  package (record what it already holds).
- The function attaches the account through its `serviceAccount`
  parameter (`AI_EXTRACTION_SERVICE_ACCOUNT`) — **[VERIFIED-CODE]**: only
  `runSafetyPlanAiExtraction` carries it (manifest-tested).

---

## 5. Proposed Vertex AI deny policy

Purpose: stop **every other identity** (including the default Compute
account with project Editor) from submitting content to Vertex AI, while
`ai-extraction-runtime` keeps access. Basic roles cannot carry IAM
Conditions **[VERIFIED-DOC]**, so a deny policy is the practical control
until P15 options 1–2 remove Editor.

### 5.1 Denied permissions — verified only

| Deny permission | Status |
|---|---|
| `aiplatform.googleapis.com/endpoints.predict` | **[VERIFIED-DOC]** present in the deny-supported list; deny format `SERVICE_FQDN/RESOURCE.VERB` documented |

### 5.2 Policy file (`deny-vertex-content.json`)

```json
{
  "displayName": "JVA Safety staging: Vertex prompts only from ai-extraction-runtime",
  "rules": [
    {
      "denyRule": {
        "deniedPrincipals": ["principalSet://goog/public:all"],
        "exceptionPrincipals": [
          "principal://iam.googleapis.com/projects/-/serviceAccounts/SA_EMAIL"
        ],
        "deniedPermissions": ["aiplatform.googleapis.com/endpoints.predict"]
      }
    }
  ]
}
```

```sh
gcloud iam policies create jva-deny-vertex-content \
  --attachment-point="cloudresourcemanager.googleapis.com/projects/STAGING_PROJECT_ID" \
  --kind=denypolicies --policy-file=deny-vertex-content.json
```

- **Principals [VERIFIED-SDK]** (IAM v2 `DenyRule` schema):
  `principalSet://goog/public:all` "represents any principal that is on the
  internet" and is valid in `deniedPrincipals`; a service account is
  `principal://iam.googleapis.com/projects/-/serviceAccounts/{service_account_id}`;
  `exceptionPrincipals` "can contain the same values as the
  `denied_principals` field, excluding `principalSet://goog/public:all`" —
  the service-account exception used here is therefore a permitted value.
- **Attachment point [VERIFIED-SDK]:** gcloud converts `/` to `%2F`
  itself (`surface/iam/policies/create.py` and `delete.py`), and the API
  accepts "the alphanumeric or the numeric ID" for projects. The project ID
  is used, so the production guard in §2 still applies.

**[UNVERIFIED] — verify before approval:**
- the principal-set identifier `principalSet://goog/public:all` and the
  service-account principal format in `exceptionPrincipals`;
- the role needed to create, update and delete deny policies — expected
  to be `roles/iam.denyAdmin`; its permissions and the lowest resource it
  can be granted on are **[UNVERIFIED]** (no documentation was available in
  this pass). This package does **not** grant it and does not assume
  JV ALMA has approved it (approval point A5);
- that a deny rule overrides Editor grants for the default Compute
  account (proved by N5).

### 5.3 Other content-submitting routes — **[UNVERIFIED] — EXCLUDED**

**Coverage risk (unresolved):** denying `endpoints.predict` is NOT shown to
cover every way content can be submitted to Vertex AI. Until each route
below is verified and added, other identities may still be able to submit
content by those routes.

Each must be individually confirmed (a) to submit content to a model, (b)
to be in the deny-supported list, before it is added to §5.1. Until then
**this policy does not cover them** — a residual risk recorded under A5.

| Candidate | Why it matters |
|---|---|
| `aiplatform.googleapis.com/batchPredictionJobs.create` | Batch Gemini prompts |
| `aiplatform.googleapis.com/cachedContents.create` | Context caching uploads content |
| `aiplatform.googleapis.com/endpoints.explain` / raw/stream predict variants | Alternative inference routes |
| `aiplatform.googleapis.com/tuningJobs.create` | Uploads training content |
| `aiplatform.googleapis.com/reasoningEngines.*`, `ragCorpora.*` | Agent / RAG routes that can send content |
| Permission behind `streamGenerateContent`, `countTokens`, `computeTokens` | Assumed `endpoints.predict` — **[UNVERIFIED]** |

---

## 6. Ordered staging procedure (after approval of §8)

| # | Step | Kind |
|---|---|---|
| 0 | Confirm `STAGING_PROJECT_ID` is the authorised staging project, **not** `jva-safety` | Check |
| 1 | Read-only checks: UBLA on `STAGING_BUCKET`; `gcloud iam roles describe roles/editor` (record `aiplatform.*`, `iam.serviceAccounts.*`); deny-supported list for §5.3; Firestore database name | **[PROJECT]** |
| 2 | Enable `aiplatform.googleapis.com` in staging only (approval A6) | Change |
| 3 | §2 service account | Change |
| 4 | §3 custom roles | Change |
| 5 | §4.1, §4.2 bindings | Change |
| 6 | §4.3 Storage binding — **only if UBLA is on or A4 approved and done** | Change |
| 7 | §4.4 Service Account User for `DEPLOYER` | Change |
| 8 | Enable Data Access audit logs for `aiplatform.googleapis.com`; log-based alert on any `generateContent` principal ≠ `SA_EMAIL` | Change |
| 9 | `functions/.env.STAGING_PROJECT_ID`: `AI_EXTRACTION_SERVICE_ACCOUNT=SA_EMAIL`, `AI_EXTRACTION_FUNCTION_REGION=APPROVED_REGION`, `GEMINI_MODEL`, `GEMINI_LOCATION=APPROVED_REGION`, `GEMINI_REGION_APPROVAL_REF`. **`AI_EXTRACTION_ENABLED` NOT set** | Config |
| 10 | Deploy only this function (approval A7): `firebase deploy --only functions:runSafetyPlanAiExtraction --project STAGING_PROJECT_ID`. Verify the identity: `gcloud run services describe runsafetyplanaiextraction --region=APPROVED_REGION --project=STAGING_PROJECT_ID --format="value(spec.template.spec.serviceAccountName)"` (path from the Cloud Run v1 schema **[VERIFIED-SDK]**; the printed value REQUIRES STAGING CONFIRMATION) and that other services are unchanged | Change |
| 11 | Negative tests that send NOTHING to Gemini: N2, N3, N4, N7 | Test |
| 12 | §5 deny policy (approval A5) | Change |
| 13 | — (N5 is an attempted Gemini call; if the deny failed it would reach Gemini, so it runs only in the A8 window) | — |
| 14 | Record results against P15, U17, G6; **gate still off** | Record |
| 15 | ONLY with separate approval A8 (synthetic window, G6/G7 review): N1, N5, N6, N8 | Test |

---

## 7. Negative-test checklist

Synthetic documents only. **N1, N5, N6 and N8 call Gemini (N5 deliberately,
expecting a denial that might fail) and therefore need explicit approval and,
for N1/N6/N8, the gate opened** — they run
only in a separately approved, time-boxed window (A8), never as part of
this package. Every other test sends nothing.

| # | Test | Expected |
|---|---|---|
| N1 *(A8 window)* | `SA_EMAIL` (custom roles only) performs a synthetic extraction call | **Succeeds** — proves `endpoints.predict` suffices and the Firestore role suffices (no `getMetadata`) |
| N2 | `SA_EMAIL`: delete a Firestore document; read Storage outside `…/safety_plans/` (hazard photos, videos, upload staging); write Storage; Secret Manager / IAM APIs; create Vertex endpoints/jobs | **Denied** |
| N3 | Default Compute identity and a test user: `getAccessToken` / `actAs` on `SA_EMAIL` (Policy Analyzer + attempt) | **Denied**; record what Editor allows |
| N4 | Identity without Service Account User on `SA_EMAIL` deploys a function using it | **Fails** |
| N5 *(A8 window)* | After §5: default Compute identity, a human Owner/Editor, another service account call `generateContent` with a trivial synthetic prompt (no project data) | **Denied**; `SA_EMAIL` still succeeds |
| N6 *(A8 window)* | Call to a non-allowlisted Vertex region | Refused **by code** (already proved by local tests); IAM allows it (documents the residual) |
| N7 | Every other Cloud Run service still runs as its previous identity | Unchanged |
| N8 *(A8 window)* | Logs of a synthetic run contain no document content | None |

---

## 8. Approval points for JV ALMA

Approver designations follow §13.0. **Status of every point: NOT
GRANTED.** A designated approver does not mean approval has been given.

| # | Decision | Recommendation | Approver | Status |
|---|---|---|---|---|
| A1 | Authorise staging (G1) and this package's execution there | Required first | Admin (GIO) — staging use only | Not granted |
| A2 | Accept **database-wide** Firestore read/create/update (no delete) for `ai-extraction-runtime` — it cannot be path-scoped | Accept, with N2 proving no delete | Admin (GIO) | Not granted |
| A3 | Accept **code-only region enforcement** for Vertex (IAM cannot restrict region) | Accept, with N6 and the audit alert | Admin (GIO) | Not granted |
| A4 | Uniform bucket-level access on the staging bucket if off (D2/G2 change; removes object ACLs) | Decide after the D2 impact assessment; §4.3 waits on it | Admin (GIO), after the impact assessment | Not granted |
| A5 | Attach the **Vertex deny policy** (§5) — covering `endpoints.predict` only until §5.3 routes are verified | Approve; verify §5.3 before production | Admin (GIO) | Not granted |
| A6 | Enable the Vertex AI API in staging | Separate approval, after A1 | Admin (GIO) | Not granted |
| A7 | Deploy `runSafetyPlanAiExtraction` to staging with the dedicated identity | Separate approval, after steps 1–9 | Admin (GIO) | Not granted |
| A8 | Gemini test execution (synthetic window: N1, N5, N6, N8); any real document later | Only after G6 and G7 have **passed** with evidence | Admin (GIO), for execution | Not granted |

---

## 9. Rollback (reverse order; staging only)

| Undo | Command |
|---|---|
| Deny policy | `gcloud iam policies delete jva-deny-vertex-content --attachment-point="cloudresourcemanager.googleapis.com/projects/STAGING_PROJECT_ID" --kind=denypolicies` (removes only this policy) |
| Function | `firebase functions:delete runSafetyPlanAiExtraction --region APPROVED_REGION --project STAGING_PROJECT_ID` — **always with `--region`** (without it the CLI deletes matching functions in all regions). If a pre-P15 version existed in staging, redeploy it instead of deleting |
| Audit alert / logs | Remove the alert; restore previous audit configuration |
| Service Account User | `gcloud iam service-accounts remove-iam-policy-binding SA_EMAIL --project=STAGING_PROJECT_ID --member="DEPLOYER" --role="roles/iam.serviceAccountUser"` |
| Storage binding | `gcloud storage buckets remove-iam-policy-binding gs://STAGING_BUCKET --member="$SA" --role="projects/STAGING_PROJECT_ID/roles/jvaPlanDocumentReader" --condition='expression=…EXACTLY as in §4.3…,title=safety-plan-documents-only'` — a conditional binding is removed only by an exact match |
| Firestore binding | `gcloud projects remove-iam-policy-binding STAGING_PROJECT_ID --member="$SA" --role="projects/STAGING_PROJECT_ID/roles/jvaExtractionFirestore" --condition='expression=…EXACTLY as in §4.2…,title=extraction-default-db-only'` |
| Vertex / logging bindings | `gcloud projects remove-iam-policy-binding STAGING_PROJECT_ID --member="$SA" --role=<role> --condition=None` — `None` removes only the unconditional binding |
| — | **Never use `--all`**, and only ever remove bindings whose member is `$SA` or (for Service Account User) `DEPLOYER` on `SA_EMAIL`: nothing granted before this package is touched |
| Custom roles | `gcloud iam roles delete jvaGeminiPredict / jvaExtractionFirestore / jvaPlanDocumentReader --project=STAGING_PROJECT_ID` — **[UNVERIFIED]** role ids may stay reserved for a period after deletion |
| Service account | `gcloud iam service-accounts disable SA_EMAIL --project=STAGING_PROJECT_ID`, then `… delete …` after review |
| Vertex API | `gcloud services disable aiplatform.googleapis.com --project=STAGING_PROJECT_ID` (only if nothing else needs it) |

The gate is never enabled by this package, so rollback never needs to
stop live extraction.

---

## 10. Residual risks (after this package)

1. Project Editor on the default Compute account remains (P15 options 1–2
   outstanding); the deny policy closes only the verified Vertex route.
2. Firestore access is database-wide (A2).
3. Vertex region is enforced in code only (A3).
4. §5.3 routes are not denied until verified.
5. Storage path scope depends on UBLA (A4); approval evidence under the
   plan path is excluded in code, not IAM.
6. Documents still pass through the function's region; co-locate it with
   the approved Gemini region (`AI_EXTRACTION_FUNCTION_REGION`).

## 11. Validation record (2026-12-01)

Local checks only: `gcloud` 518.0.0 `--help` (offline), the SDK source,
Firebase CLI 15.35.0 help, and this repository. No cloud access.

| Item | Result | Basis |
|---|---|---|
| `iam service-accounts create NAME --display-name --description --project` | VERIFIED | CLI synopsis |
| `iam roles create ROLE_ID --project --title --description --permissions --stage=GA` | VERIFIED | CLI synopsis; `GA` is a listed stage |
| Custom-role permission names (7) | VERIFIED (names) | P15 documentation check; sufficiency proved only by N1 (A8) |
| `projects add-iam-policy-binding … --condition='expression=…,title=…'` / `--condition=None` | VERIFIED | CLI help and example |
| Firestore database-level condition | Superseded by §12 | — |
| Storage prefix condition `resource.name.startsWith("projects/_/buckets/…/objects/…")` | VERIFIED (syntax) | Storage IAM documentation format |
| Storage bucket prerequisite: uniform bucket-level access | VERIFIED (requirement); state REQUIRES PROJECT CHECK | Documented; `uniform_bucket_level_access` field confirmed in the SDK source |
| Project-level custom role used in a bucket binding | REQUIRES AUTHORITATIVE CLOUD VERIFICATION | Not checked locally |
| `storage buckets add/remove-iam-policy-binding URL --member --role --condition` | VERIFIED | CLI synopsis |
| `iam service-accounts add/remove-iam-policy-binding SA --member --role` | VERIFIED | CLI synopsis |
| Service Account User (`actAs`) needed to attach the account | VERIFIED | P15 documentation check |
| Function-specific assignment (`serviceAccount` parameter on one callable) | VERIFIED | Repository; manifest tests |
| `iam policies create/delete POLICY_ID --attachment-point --kind=denypolicies [--policy-file]` | VERIFIED | CLI synopsis |
| Attachment point (first pass marked the `%2F` form INVALID) | **Record corrected in §12:** the encoded form was equivalent (gcloud encodes `/` itself); the plain-slash project-ID form is used | gcloud source |
| Deny principals | Superseded by §12 (VERIFIED-SDK) | — |
| Deny permission `aiplatform.googleapis.com/endpoints.predict` | VERIFIED | Deny-supported list (P15 documentation check) |
| Role needed to create deny policies | REQUIRES AUTHORITATIVE CLOUD VERIFICATION | Not checked |
| `run services describe SERVICE --region` (previous text omitted service and region) | **INVALID — corrected** | CLI synopsis; field path: see §12 |
| `firebase functions:delete NAME --region` | VERIFIED | Firebase CLI help (without `--region` it deletes in all regions) |
| Rollback removes only this package's bindings | VERIFIED (after correction) | `--condition=None` / exact-match semantics per CLI help; `--all` forbidden |
| Tests N1, N5, N6, N8 inside the "gate off" procedure (previous text) | **INVALID — corrected** | They call Gemini (N5 as an attempted call); moved to the A8 window |
| No command targets production | VERIFIED | Placeholders only; production guard; no `jva-safety` in any command |
| No command enables Gemini transmission | VERIFIED | `AI_EXTRACTION_ENABLED` is never set |

## 12. Sources and reconciliation status (second pass, 2026-12-01)

The request referred to supplied documentation that was **not attached**;
documentation fetching was unavailable in this session. Sources used:

- **[D] Fetched earlier** (first P15 documentation check, docs.cloud.google.com):
  - IAM Conditions resource attributes — https://cloud.google.com/iam/docs/conditions-resource-attributes
  - Cloud Storage IAM — https://cloud.google.com/storage/docs/access-control/iam
  - Deny-supported permissions — https://cloud.google.com/iam/docs/deny-permissions-support
  - Firestore IAM — https://cloud.google.com/firestore/docs/security/iam
  - Cloud Run service identity — https://cloud.google.com/run/docs/configuring/services/service-identity
- **[S] Local Cloud SDK 518.0.0** (shipped API schemas and gcloud source;
  the corresponding public references could not be fetched):
  - IAM v2 deny policy schema — `lib/googlecloudsdk/generated_clients/apis/iam/v2/iam_v2_messages.py`
    (public reference: https://cloud.google.com/iam/docs/reference/rest/v2/policies)
  - gcloud deny commands — `lib/surface/iam/policies/create.py`, `delete.py`
  - Cloud Run v1 schema — `lib/googlecloudsdk/generated_clients/apis/run/v1/run_v1_messages.py`
  - Firestore v1 schema — `lib/googlecloudsdk/generated_clients/apis/firestore/v1/firestore_v1_messages.py`
  - gcloud Storage resource fields — `lib/googlecloudsdk/command_lib/storage/resources/gcs_resource_reference.py`

| Item | Status | Evidence |
|---|---|---|
| Firestore condition resource type `firestore.googleapis.com/Database` | VERIFIED | [D] conditions-resource-attributes; Firestore IAM (database-level conditions) |
| Firestore database name `projects/{project_id}/databases/{database_id}`; `(default)` valid id | VERIFIED | [S] Firestore v1 schema |
| That IAM `resource.name` equals that string for the `(default)` database | REQUIRES AUTHORITATIVE CLOUD VERIFICATION | Not stated in any source available; a mismatch fails closed |
| Firestore access remains database-wide (no document-level isolation) | VERIFIED limitation | [D] Firestore IAM; conditions table lists only the Database type |
| `principalSet://goog/public:all` in `deniedPrincipals` | VERIFIED | [S] IAM v2 `DenyRule.deniedPrincipals` |
| Service-account principal `principal://iam.googleapis.com/projects/-/serviceAccounts/{id}`; allowed in `exceptionPrincipals` (public:all is not) | VERIFIED | [S] IAM v2 `DenyRule.exceptionPrincipals` |
| `roles/iam.denyAdmin` — name, permissions, scope | REQUIRES AUTHORITATIVE CLOUD VERIFICATION | No source available; not granted by this package |
| Attachment point: project ID accepted; gcloud encodes `/` | VERIFIED | [S] IAM v2 `Policy.name` ("alphanumeric or the numeric ID"); gcloud `create.py`/`delete.py` |
| Production guard still meaningful with the ID form | VERIFIED | §2 guard checks the project ID |
| Cloud Run `spec.template.spec.serviceAccountName` | SCHEMA VERIFIED; output REQUIRES STAGING CONFIRMATION | [S] v1 `Service.spec → ServiceSpec.template → RevisionTemplate.spec → RevisionSpec.serviceAccountName`; gcloud run uses API v1 |
| Storage prefix condition and UBLA requirement | VERIFIED | [D] Cloud Storage IAM |
| Enabling UBLA | REQUIRES SEPARATE APPROVAL (A4) AND IMPACT ASSESSMENT | D2/G2 |
| Deny `aiplatform.googleapis.com/endpoints.predict` supported | VERIFIED | [D] deny-supported permissions |
| That this covers every Vertex content route | **NOT ESTABLISHED — coverage risk open** | §5.3 |
| Any of the above as live enforcement | NOT CLAIMED | Documentation only; staging tests required |

## 13. Approval-readiness checklist (proposed, 2026-12-01)

**No gate is satisfied.** Documentation evidence does not satisfy any item
below, and updating this document grants nothing.

### 13.0 Approval authority (governance arrangement, recorded 2026-12-01)

- **Designated internal approver — "Admin (GIO)":** the designated JV ALMA
  developer acting as **Gemini Integration Owner**, responsible for
  developing and managing the company's Gemini-enabled platforms. This is
  an **organisational approval designation**. It does not refer to the
  JVA Safety platform Admin role, and it requires **no separate JVA Safety
  platform account or role**.
- **Scope — all internal P15 and Gemini staging approval points:** G1
  staging use (A1); P15 IAM configuration (S1–S3); A2 Firestore access;
  A3 acceptance of code-only region enforcement; A4 Storage configuration;
  A5 deny-policy configuration (including its coverage limits); A6 Vertex
  AI API enablement; A7 deployment of the extraction function to staging;
  A8 Gemini test execution.
- **Organisational authority is not a Google Cloud permission.** Being the
  approver grants no IAM role; each approved action is carried out by an
  identity that holds the necessary Google Cloud permissions, and the
  least-privilege design in §2–§5 is unchanged.
- **G6 security and G7 data protection remain mandatory prerequisites.**
  The Admin (GIO) is recorded as the internal approval owner for them; an
  approval records a decision, it is **not evidence that the checks have
  passed**. Each needs its own evidence of a passed check.
- **Independent reviews are preserved.** Any legal, regulatory,
  data-protection or security review required independently (for example
  under the Kenya Data Protection Act, or an external security review) is
  not replaced or overridden by an internal Admin (GIO) approval.
- **Unchanged:** the D15 decision-register entry and the D2 record's
  owner decisions (P15 framing/remediation, P16, P17) stay as recorded
  there; this designation governs the P15 staging IAM configuration and
  the Gemini staging workflow only. No CEO approval or CEO JVA Safety
  account is required. **No platform role is added or changed** — the
  five JVA Safety roles and their permissions (including the platform
  Admin's lack of operational safety access) are unaffected.
- **Separation of approvals:** each approval point is approved on its
  own. Approving one (for example staging use, G1) does not authorise any
  later one — IAM changes, API enablement, deployment and any Gemini
  transmission each keep their own approval and prerequisites (§13.3).
- **Status:** no approval has been granted for any item.
- The Gemini gate stays closed; `AI_EXTRACTION_ENABLED` stays unset.

### 13.1 Read-only staging checks (after G1; change nothing)

| # | Check | Prerequisite | Evidence required | Approver | Blocks next stage |
|---|---|---|---|---|---|
| R1 | Staging project identity (ID, number, not `jva-safety`) | G1 | Project ID/number recorded; §2 guard output | Admin (GIO), under the G1 approval | **Yes** — everything |
| R2 | Firestore databases and the `(default)` name; how IAM evaluates `resource.name` | R1 | Database list; condition test plan (fail-closed) | Admin (GIO), under the G1 approval | **Yes** — §4.2 |
| R3 | Storage bucket name and uniform bucket-level access state | R1 | `uniform_bucket_level_access` value recorded | Admin (GIO), under the G1 approval | **Yes** — §4.3 |
| R4 | Existing Cloud Run services and their identities | R1 | Service list with `serviceAccountName` (confirms the §6 field path) | Admin (GIO), under the G1 approval | **Yes** — step 10 baseline |
| R5 | Existing IAM: Editor holders, default Compute account roles, any deny policies, who can `actAs`/`getAccessToken` | R1 | Policy export; Policy Analyzer results | Admin (GIO), under the G1 approval | **Yes** — A5 and residual-risk record |
| R6 | API availability: Vertex AI in the approved region; model availability; whether `aiplatform.googleapis.com` is already enabled | R1 | Enabled-services list; region/model confirmation | Admin (GIO), under the G1 approval | **Yes** — A6, A8 |
| R7 | `roles/iam.denyAdmin` name, permissions, scope; who holds it | R1 | Role definition; holders | Admin (GIO), under the G1 approval | **Yes** — deny policy |

### 13.2 JV ALMA decisions

| # | Decision | Prerequisite | Evidence required | Approver | Blocks |
|---|---|---|---|---|---|
| J1 | Authorise staging (G1) | M0 prerequisites (D2 record) | Staging plan | Admin (GIO) | **Yes** — all staging |
| J2 | Accept database-wide Firestore read/create/update (no delete) (A2) | R2 | §3.2, §4.2; N2 plan | Admin (GIO) | **Yes** — §4.2 |
| J3 | Uniform bucket-level access (A4): keep off (no path-scoped read) or enable | R3; impact assessment against D2 | Impact assessment (ACL, token and rules dependencies) | Admin (GIO), after the D2 impact assessment (A4) | **Yes** — §4.3 |
| J4 | Deny-policy administration: who may hold `roles/iam.denyAdmin`; attach the policy (A5) | R5, R7 | Role facts; §5 policy | Admin (GIO) (A5 configuration); who may HOLD `roles/iam.denyAdmin` is also an A5 decision | **Yes** — deny policy |
| J5a | Accept deny-policy coverage limits: `endpoints.predict` only; §5.3 routes open | R6; §5.3 verification status | Residual-risk statement | Admin (GIO) (part of A5) | **Yes** — before A8 |
| J5b | Accept region enforced by code only (A3) | R6 | Residual-risk statement | Admin (GIO) (A3) | **Yes** — before A8 |
| J6 | P15 framing; P16/P17 sequencing | U17 / Configuration B evidence | D2 §17 sequence | **Owner** per the D2 record (unchanged); Admin (GIO) approves only the staging P15 IAM configuration (S1–S3) | No for staging IAM; **Yes** for production |
| J7 | D15 data-protection part; G6 security review; G7 data-protection approval | DPIA, transfer basis, retention | G6/G7 records | D15: **Owner** (decision register, unchanged). G6/G7: Admin (GIO) as internal approval owner; passing evidence still required; independent legal/regulatory/security reviews not overridden | **Yes** — any Gemini call (A8) |

### 13.3 Actions requiring separate approval (none authorised by this package; none approved yet)

| # | Action | Prerequisite | Evidence after | Approver | Blocks |
|---|---|---|---|---|---|
| S1 | Create `ai-extraction-runtime` (no keys) | J1, R1 | Account exists, no keys | Admin (GIO) (P15 IAM configuration) | Yes — S2–S6 |
| S2 | Create the three custom roles | S1 | Role definitions match §3 exactly | Admin (GIO) (P15 IAM configuration) | Yes — S3 |
| S3 | IAM bindings §4.1–§4.4 | S2; J2; J3 (for §4.3) | Policy export shows only these bindings | Admin (GIO) (P15 IAM configuration; §4.3 also needs A4) | Yes — S6 |
| S4 | Enable Vertex AI API in staging (A6) | J1, R6 | Service enabled | Admin (GIO) (A6) | Yes — S6, S7 |
| S5 | Attach the deny policy (A5) | J4, J5, R7 | Policy present; N5 in A8 | Admin (GIO) (A5) | No for N2–N4/N7; **Yes** for A8 |
| S6 | Deploy `runSafetyPlanAiExtraction` to staging (A7) | S1–S4; `.env` parameters; gate unset | R4 recheck: only this service uses the account | Admin (GIO) (A7) | Yes — tests N2–N4, N7 |
| S7 | Any Gemini transmission test (A8: N1, N5, N6, N8) | J7, S5, S6 | Test records; logs reviewed | Admin (GIO) (A8) — only after G6 and G7 have PASSED with evidence | **Yes** — any real document |

### 13.4 Unresolved technical risks

| # | Risk | Evidence required to close | Blocks |
|---|---|---|---|
| T1 | Exact Firestore condition evaluation (`resource.name` form) | R2 + a staging call that succeeds only for `(default)` | Yes — §4.2 as written (fails closed if wrong) |
| T2 | Deny-policy coverage across all Vertex content routes (§5.3) | Each route verified in docs and added, or explicitly accepted (J5) | Yes — A8 |
| T3 | Deny-policy effectiveness against Editor holders | N5 (A8 window) | Yes — A8 |
| T4 | Default Compute account keeps project Editor (P15) | P15 options 1–2 with U17 evidence | No for staging; **Yes** for production |
| T5 | Storage path scope without UBLA | J3 | Yes — §4.3 |
| T6 | Function region vs approved Gemini region | `AI_EXTRACTION_FUNCTION_REGION` = `GEMINI_LOCATION`, confirmed in R4/S6 | Yes — A8 |

*End of proposed package. Nothing has been executed.*
