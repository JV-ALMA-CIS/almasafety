# JVA Safety — Gemini extraction: decisions, approval and production enablement

## 0. APPROVAL RECORD (2026-12-02) — G6 and G7 CLOSED

The owner (JV ALMA CIS, project owner of `jva-safety`) gave explicit
written approval on 2026-12-02 ("I approve the Gemini integration and the
infrastructure and configuration changes required to make genuine Gemini
extraction operational in JVA Safety") covering:

- Gemini through Google Vertex AI as the provider for Safety Plan and AHA
  extraction (D15 provider and data-protection arrangement: approved);
- sending uploaded Safety Plan, AHA and appendix PDFs to Vertex AI for
  this purpose, subject to the Google Cloud data-processing terms
  (**G7 — CLOSED, approved by the owner**);
- enabling the Vertex AI API; creating a dedicated extraction service
  account; granting the minimum required IAM permissions; configuring the
  model and region; enabling the production extraction function
  (**G6 — CLOSED, approved by the owner**; identity-based access, no API
  key or stored secret);
- synthetic-document testing before real project documents (A8);
- Vertex AI budget alerts, usage monitoring and quotas.

Not covered (unchanged): broad project IAM grants, unrelated IAM or
security-policy changes, Storage rules (D2), deletion or restoration of
production data, GitHub pushes, and real documents before the synthetic
production test passes. The execution record is in §5.

---


Status: 2026-12-02, after commit `ae0d401` and the intake/extraction work
that follows it. Prepared for the owner (JV ALMA CIS). Nothing here has
been executed in Google Cloud; no IAM, API or account change was made.

## 1. Why Gemini extraction is off in production (exact)

Genuine extraction needs ALL of the following. Verified in project
`jva-safety` (585202248724) on 2026-12-02:

| # | Requirement | State in production | Who/what clears it |
|---|---|---|---|
| 1 | Vertex AI API (`aiplatform.googleapis.com`) enabled | **DISABLED** | Owner approval to enable (P15 A6, now for production) |
| 2 | Dedicated runtime service account (e.g. `ai-extraction-runtime@jva-safety.iam.gserviceaccount.com`), no keys | **Does not exist** (only `firebase-adminsdk-fbsvc`, App Engine default, Compute default) | Owner approval to create (P15 §2) |
| 3 | Least-privilege IAM for it: Vertex `endpoints.predict` (custom role `jvaGeminiPredict`), Firestore read/create/update (`jvaExtractionFirestore`, database-wide — A2), plan-document Storage read (`jvaPlanDocumentReader`, path-conditional only with uniform bucket-level access — A4/D2) | **Not granted** | Owner approval of A2, A3 (region enforced in code only), A4 (or accept no Storage condition), A5 (Vertex deny policy) |
| 4 | Data-protection arrangement for sending Safety Plan / AHA PDFs to Google Vertex AI (D15 data part; **G7**) | **Open** | Owner/data-protection sign-off (see §3) |
| 5 | Provider configuration and secrets review (**G6**) | **Open** — note: Vertex AI uses the function's identity, so there is **no API key or secret** to store | Owner sign-off that the identity-based design (no key) is accepted |
| 6 | Model and region choice with a formal approval reference (`GEMINI_MODEL`, `GEMINI_LOCATION` ∈ {`us-central1`, `europe-west1`, `europe-west4`}, `GEMINI_REGION_APPROVAL_REF`) | **Not chosen** | Owner decision (one line, §3) |
| 7 | Deploy switch `AI_EXTRACTION_DEPLOY=enabled` and `AI_EXTRACTION_ENABLED=true`, with `AI_EXTRACTION_SERVICE_ACCOUNT` and `AI_EXTRACTION_FUNCTION_REGION` set (in `functions/.env.jva-safety`) | **Off** (by owner approval 2026-12-02) | Set after 1–6 |
| 8 | A first synthetic-document test window (A8: N1, N5, N6, N8) before any real document | **Not run** | Owner approval of the window |

The code refuses to transmit unless 6 and 7 hold (`extractionGate`), and
refuses to run as anything but the dedicated account in the pinned region
(P15 runtime re-validation). Nothing has ever been sent to Gemini.

## 2. What is already built and tested (no further approval needed)

- Upload and secure retention of the Safety Plan and AHA work with Gemini
  off (server-mediated, integrity-checked, create-only, revision history).
- One-step intake: the Admin uploads the Safety Plan PDF and its AHA PDF;
  no project or site is created by hand.
- Extraction of the whole structure from both documents read together:
  site and project identity (name, code, client, scope), emergency
  arrangements, work packages, activities (sequence, dependencies and
  equipment when stated), AHAs, hazards (rating only when stated),
  controls typed as PPE / inspection / permit / training (competency) /
  procedure / engineering, and gap / ambiguity / conflict findings —
  every proposal with document, page, section and verbatim source text;
  non-verbatim values and AI classifications flagged; Plan-versus-AHA
  disagreements reported as conflicts, never resolved by the model.
- A run warns when the AHA (or the Safety Plan) is missing.
- Failures (quota/rate limit, timeout, truncation, network, invalid
  answer, refused document) fail the run with a stable code; a new
  request retries; abandoned runs do not block.
- Human review unchanged: the Admin adopts (optionally correcting) or
  rejects each proposal; adopted items are UNVERIFIED; the Safety Officer
  verifies; the Admin records the external approval evidence and
  publishes. Gemini never verifies, approves, adopts or publishes.
- On first publication the project is established from the documents'
  project identity after the Admin confirms it (create, or link to an
  existing project with the same name/code — duplicates are refused); the
  site is created from the site item as before.
- Until Gemini is enabled the same review screens accept hand-entered
  items, which are never labelled AI (temporary fallback).

## 3. The smallest decisions that clear G6/G7

One written approval from the owner covering:

1. **G7 / D15 data protection:** "JV ALMA CIS approves sending its Safety
   Plan, AHA and appendix PDFs (no approval evidence, no personal contact
   lists beyond those printed in the plan) to Google Vertex AI Gemini in
   region ____ under Google Cloud's data-processing terms, for extraction
   into proposals only." Evidence: the Google Cloud Data Processing
   Addendum accepted for the billing account; confirmation that Vertex AI
   does not use the prompts for training; the chosen region.
2. **G6 provider configuration:** "Approved: identity-based Vertex AI
   access (no API key, no stored secret) through a dedicated service
   account with the P15 least-privilege roles." Evidence: P15 package §3–§5.
3. **Model and region:** model ____ (e.g. a current Gemini Pro or Flash
   model on Vertex AI) and region ____ (one of us-central1, europe-west1,
   europe-west4), approval reference ____.
4. **P15 for production:** approve A6 (enable Vertex AI API), service
   account creation, A2, A3, A5, and either A4 (uniform bucket-level
   access, after the D2 impact assessment) or acceptance of an
   unconditional read role on the plan-document bucket path for now.
5. **A8:** a synthetic-document test window before the first real plan.
6. **Cost control:** a monthly budget alert on the billing account for
   Vertex AI (e.g. USD 20) — Gemini calls are billed per token, so the
   cost per run depends on the model and the number of pages; the first
   synthetic runs (A8) will show the actual figure.

## 4. Steps after approval (about one hour)

1. Enable `aiplatform.googleapis.com` on `jva-safety`.
2. Create the service account (no keys) and the three custom roles;
   bind them as in P15 §4; attach the deny policy (A5).
3. Grant the deploy identity `iam.serviceAccountUser` on that account only.
4. Write `functions/.env.jva-safety`:
   `AI_EXTRACTION_DEPLOY=enabled`, `AI_EXTRACTION_ENABLED=true`,
   `AI_EXTRACTION_SERVICE_ACCOUNT=…`, `AI_EXTRACTION_FUNCTION_REGION=…`,
   `GEMINI_MODEL=…`, `GEMINI_LOCATION=…`, `GEMINI_REGION_APPROVAL_REF=…`.
5. Deploy only `runSafetyPlanAiExtraction`; verify its identity and region.
6. A8 synthetic window: N1 (synthetic extraction succeeds), N5 (other
   identities denied), N6, N8 (no document content in logs).
7. First real plan: upload, extract, review — with the Safety Officer.
