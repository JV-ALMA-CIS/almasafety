/**
 * P15 — the dedicated RUNTIME IDENTITY and REGION of
 * `runSafetyPlanAiExtraction` (and of no other function).
 *
 * Two Firebase deploy parameters (firebase-functions `defineString`; the
 * installed SDK, 7.3.2, accepts parameter expressions for a callable's
 * `serviceAccount` and `region`):
 *
 *   AI_EXTRACTION_SERVICE_ACCOUNT  the dedicated service account email
 *   AI_EXTRACTION_FUNCTION_REGION  the Cloud Functions region to run in
 *
 * FAIL SAFE — never a silent default:
 *  - Neither parameter has a default. A deploy without a value prompts
 *    (interactive) or stops (non-interactive); it never falls back to the
 *    default Compute service account or us-central1.
 *  - The deploy prompt validates the format (service account regex;
 *    region chosen from a fixed list).
 *  - Values supplied in a `.env.<project>` file bypass the prompt, so the
 *    callable ALSO re-validates both at runtime ([runtimeConfigProblem])
 *    and refuses before reading anything when either is missing, a
 *    placeholder, `default` (which the SDK maps to the DEFAULT service
 *    account), a default/Firebase Admin SDK account, malformed, or a
 *    region outside the list.
 *
 * Only `runSafetyPlanAiExtraction` uses these. `getSafetyPlanAiExtraction`,
 * `adoptSafetyPlanAiProposal`, `rejectSafetyPlanAiProposal` and every other
 * function keep their existing identity and region.
 *
 * This file does not create the account or any IAM binding; see
 * `FIRESTORE_DATA_MODEL.md` §1B-AI for the deployment prerequisites.
 */

import {defineString, select} from "firebase-functions/params";

export const AI_EXTRACTION_SERVICE_ACCOUNT_PARAM =
  "AI_EXTRACTION_SERVICE_ACCOUNT";
export const AI_EXTRACTION_FUNCTION_REGION_PARAM =
  "AI_EXTRACTION_FUNCTION_REGION";

/**
 * Cloud Functions regions the extraction callable may be pinned to —
 * matching the eligible Vertex AI regions (co-locating the function with
 * the model keeps documents in one region). Eligible is not approved.
 */
export const ELIGIBLE_FUNCTION_REGIONS: readonly string[] = [
  "us-central1",
  "europe-west1",
  "europe-west4",
];

/**
 * A user-managed service account email:
 * `{6–30 char id}@{project id}.iam.gserviceaccount.com`. This excludes the
 * default Compute (`…-compute@developer.gserviceaccount.com`) and App
 * Engine (`…@appspot.gserviceaccount.com`) accounts by their domains.
 */
export const SERVICE_ACCOUNT_PATTERN =
  "^[a-z][a-z0-9-]{4,28}[a-z0-9]@[a-z][a-z0-9-]{4,28}[a-z0-9]" +
  "\\.iam\\.gserviceaccount\\.com$";
const SERVICE_ACCOUNT_RE = new RegExp(SERVICE_ACCOUNT_PATTERN);

/** Account ids that are placeholders or broad, shared identities. */
const FORBIDDEN_ACCOUNT_ID = new RegExp(
  "^(firebase-adminsdk|default)|change-?me|placeholder|example|replace|" +
  "todo|xxx|your-");

/**
 * The DEPLOY SWITCH (owner-approved 2026-12-02). The extraction callable —
 * and with it its two deploy parameters — exists in the deployed code ONLY
 * when the deploy environment sets `AI_EXTRACTION_DEPLOY=enabled`
 * (exactly; e.g. in `functions/.env.<project>`). Otherwise it is not
 * exported and the parameters are never declared, so a deploy neither
 * prompts for them nor creates the function: Gemini is absent, not just
 * gated. Enabling it changes nothing about its safeguards — the
 * parameters still have no default, the prompts still validate, the
 * runtime still re-validates, and G6/G7 and the transmission gate still
 * apply.
 */
export const AI_EXTRACTION_DEPLOY_SWITCH = "AI_EXTRACTION_DEPLOY";

/**
 * Whether this deploy deliberately includes the extraction callable.
 *
 * @param {NodeJS.ProcessEnv} [env] the environment (tests).
 * @return {boolean} only for the exact value `enabled`.
 */
export function aiExtractionDeployEnabled(
  env: NodeJS.ProcessEnv = process.env
): boolean {
  return env[AI_EXTRACTION_DEPLOY_SWITCH] === "enabled";
}

/** The extraction callable's two deploy parameters. */
interface AiExtractionParams {
  serviceAccount: ReturnType<typeof defineString>;
  region: ReturnType<typeof defineString>;
}

let declared: AiExtractionParams | null = null;

/**
 * The two deploy parameters, declared on first use only (no default).
 * Called only when [aiExtractionDeployEnabled].
 *
 * @return {object} the service account and region parameters.
 */
export function aiExtractionParams(): AiExtractionParams {
  if (declared) return declared;
  declared = {
    // The dedicated runtime identity (deploy parameter; no default).
    serviceAccount: defineString(AI_EXTRACTION_SERVICE_ACCOUNT_PARAM, {
      label: "Gemini extraction runtime service account",
      description: "The DEDICATED service account that only " +
        "runSafetyPlanAiExtraction runs as (e.g. ai-extraction-runtime@" +
        "<project>.iam.gserviceaccount.com). Never the default Compute " +
        "account. It must already exist with its least-privilege roles.",
      input: {text: {
        example: "ai-extraction-runtime@<project>.iam.gserviceaccount.com",
        validationRegex: SERVICE_ACCOUNT_PATTERN,
        validationErrorMessage: "Enter a user-managed service account " +
          "email (…@<project>.iam.gserviceaccount.com), not a default " +
          "account.",
      }},
    }),
    // The pinned Cloud Functions region (deploy parameter; no default).
    region: defineString(AI_EXTRACTION_FUNCTION_REGION_PARAM, {
      label: "Gemini extraction function region",
      description: "The Cloud Functions region runSafetyPlanAiExtraction " +
        "is deployed to. Use the approved Gemini (Vertex AI) region.",
      input: select(ELIGIBLE_FUNCTION_REGIONS as string[]),
    }),
  };
  return declared;
}

/**
 * Why [value] is not an acceptable dedicated service account, or null.
 *
 * @param {unknown} value the configured value.
 * @return {string | null} the problem.
 */
export function serviceAccountProblem(value: unknown): string | null {
  if (typeof value !== "string" || !value) {
    return "The extraction runtime service account is not configured.";
  }
  if (!SERVICE_ACCOUNT_RE.test(value)) {
    return "The extraction runtime service account is not a user-managed " +
      "service account email (default accounts are not allowed).";
  }
  if (FORBIDDEN_ACCOUNT_ID.test(value.split("@")[0])) {
    return "The extraction runtime service account is a placeholder or a " +
      "shared administrative account.";
  }
  return null;
}

/**
 * Why [value] is not an acceptable function region, or null.
 *
 * @param {unknown} value the configured value.
 * @return {string | null} the problem.
 */
export function functionRegionProblem(value: unknown): string | null {
  if (typeof value !== "string" || !value) {
    return "The extraction function region is not configured.";
  }
  if (!ELIGIBLE_FUNCTION_REGIONS.includes(value)) {
    return "The extraction function region is not an eligible region.";
  }
  return null;
}

/**
 * Why the extraction callable's runtime configuration is unacceptable, or
 * null. Parameters are environment variables at runtime.
 *
 * @param {NodeJS.ProcessEnv} [env] the environment (tests).
 * @return {string | null} the problem.
 */
export function runtimeConfigProblem(
  env: NodeJS.ProcessEnv = process.env
): string | null {
  return serviceAccountProblem(env[AI_EXTRACTION_SERVICE_ACCOUNT_PARAM]) ??
    functionRegionProblem(env[AI_EXTRACTION_FUNCTION_REGION_PARAM]);
}
