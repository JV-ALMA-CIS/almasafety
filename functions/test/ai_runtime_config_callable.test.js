/**
 * P15 — the dedicated runtime identity and pinned region of
 * `runSafetyPlanAiExtraction` (`ai_runtime_config.ts`). Inspects the
 * deployment manifest the Functions SDK builds (`__endpoint`) — nothing is
 * deployed, no account exists, nothing is sent. No emulator needed.
 */

let index;
let config;
let params;
let RESET_VALUE;

beforeAll(() => {
  process.env.GCLOUD_PROJECT = "jva-safety-rules-test";
  index = require("../lib/index");
  config = require("../lib/ai_runtime_config");
  params = require("firebase-functions/params");
  ({RESET_VALUE} = require("firebase-functions/v2/options"));
});

const functions = () => Object.entries(index)
  .filter(([, v]) => v && v.__endpoint);

describe("only the extraction callable gets the dedicated configuration",
  () => {
    test("runSafetyPlanAiExtraction runs as the " +
      "AI_EXTRACTION_SERVICE_ACCOUNT parameter in the " +
      "AI_EXTRACTION_FUNCTION_REGION parameter", () => {
      const e = index.runSafetyPlanAiExtraction.__endpoint;
      expect(e.serviceAccountEmail).toBeInstanceOf(params.Expression);
      expect(e.serviceAccountEmail.toCEL())
        .toBe("{{ params.AI_EXTRACTION_SERVICE_ACCOUNT }}");
      expect(e.region).toBeInstanceOf(params.Expression);
      expect(e.region.toCEL())
        .toBe("{{ params.AI_EXTRACTION_FUNCTION_REGION }}");
      expect(e.availableMemoryMb).toBe(1024);
      expect(e.timeoutSeconds).toBe(540);
    });

    test("get, adopt and reject keep the existing identity and region",
      () => {
        for (const name of ["getSafetyPlanAiExtraction",
          "adoptSafetyPlanAiProposal", "rejectSafetyPlanAiProposal"]) {
          const e = index[name].__endpoint;
          // The SDK's "reset to the default identity" marker: unchanged.
          expect(e.serviceAccountEmail).toBe(RESET_VALUE);
          expect(e.region).toBeUndefined();
        }
      });

    test("every other function keeps the existing identity and region",
      () => {
        const all = functions();
        expect(all.length).toBeGreaterThan(100);
        const custom = all.filter(([, v]) =>
          v.__endpoint.serviceAccountEmail !== RESET_VALUE ||
        v.__endpoint.region !== undefined);
        expect(custom.map(([k]) => k)).toEqual(["runSafetyPlanAiExtraction"]);
      });

    test("no global option sets an identity or a region", () => {
      const {getGlobalOptions} = require("firebase-functions/v2/options");
      const g = getGlobalOptions();
      expect(g.serviceAccount).toBeUndefined();
      expect(g.region).toBeUndefined();
    });
  });

describe("the parameters have no default and validate their input", () => {
  const declared = (name) =>
    params.declaredParams.find((p) => p.name === name);

  test("both are declared, with no default", () => {
    for (const name of ["AI_EXTRACTION_SERVICE_ACCOUNT",
      "AI_EXTRACTION_FUNCTION_REGION"]) {
      const p = declared(name);
      expect(p).toBeDefined();
      expect(p.options.default).toBeUndefined();
    }
  });

  test("the service account prompt rejects default and malformed " +
    "accounts", () => {
    const regex = new RegExp(declared("AI_EXTRACTION_SERVICE_ACCOUNT")
      .options.input.text.validationRegex);
    expect(regex.source).toBe(config.SERVICE_ACCOUNT_PATTERN);
    expect(regex.test("ai-extraction-runtime@jva-safety.iam." +
      "gserviceaccount.com")).toBe(true);
    for (const v of ["", "default",
      "585202248724-compute@developer.gserviceaccount.com",
      "jva-safety@appspot.gserviceaccount.com", "ai-extraction-runtime@",
      "AI-Extraction@jva-safety.iam.gserviceaccount.com"]) {
      expect(regex.test(v)).toBe(false);
    }
  });

  test("the region prompt offers exactly the eligible regions", () => {
    const options = declared("AI_EXTRACTION_FUNCTION_REGION")
      .options.input.select.options.map((o) => o.value);
    expect(options).toEqual(["us-central1", "europe-west1", "europe-west4"]);
    expect(options).not.toContain("global");
  });
});

describe("runtime re-validation fails closed", () => {
  const good = "ai-extraction-runtime@jva-safety.iam.gserviceaccount.com";

  test("service account: missing, default, default accounts, Admin SDK, " +
    "placeholders and malformed values are refused", () => {
    expect(config.serviceAccountProblem(good)).toBeNull();
    for (const v of [undefined, null, "", "default", "  ",
      "585202248724-compute@developer.gserviceaccount.com",
      "jva-safety@appspot.gserviceaccount.com",
      "firebase-adminsdk-abc12@jva-safety.iam.gserviceaccount.com",
      "change-me@jva-safety.iam.gserviceaccount.com",
      "changeme-sa@jva-safety.iam.gserviceaccount.com",
      "placeholder-sa@jva-safety.iam.gserviceaccount.com",
      "example-sa@jva-safety.iam.gserviceaccount.com",
      "your-account@jva-safety.iam.gserviceaccount.com",
      "default-sa@jva-safety.iam.gserviceaccount.com",
      `${good} `, ` ${good}`, good.toUpperCase(),
      "ai-extraction-runtime@jva-safety.iam.gserviceaccount.com.evil",
      "ai-extraction-runtime"]) {
      expect(config.serviceAccountProblem(v)).not.toBeNull();
    }
  });

  test("region: missing, global and unlisted values are refused", () => {
    for (const v of ["us-central1", "europe-west1", "europe-west4"]) {
      expect(config.functionRegionProblem(v)).toBeNull();
    }
    for (const v of [undefined, "", "global", "us-central", "US-CENTRAL1",
      " europe-west1", "europe-west99", "africa-south1"]) {
      expect(config.functionRegionProblem(v)).not.toBeNull();
    }
  });

  test("both must be valid", () => {
    const env = {AI_EXTRACTION_SERVICE_ACCOUNT: good,
      AI_EXTRACTION_FUNCTION_REGION: "europe-west4"};
    expect(config.runtimeConfigProblem(env)).toBeNull();
    expect(config.runtimeConfigProblem({...env,
      AI_EXTRACTION_SERVICE_ACCOUNT: undefined})).toMatch(/service account/);
    expect(config.runtimeConfigProblem({...env,
      AI_EXTRACTION_FUNCTION_REGION: "global"})).toMatch(/region/);
    expect(config.runtimeConfigProblem({})).not.toBeNull();
  });
});
