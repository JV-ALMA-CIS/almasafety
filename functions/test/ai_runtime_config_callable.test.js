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
  // The suites below inspect the callable as deployed when the deploy
  // switch is deliberately on; "the deploy switch" covers it off.
  process.env.AI_EXTRACTION_DEPLOY = "enabled";
  index = require("../lib/index");
  config = require("../lib/ai_runtime_config");
  params = require("firebase-functions/params");
  ({RESET_VALUE} = require("firebase-functions/v2/options"));
});

afterAll(() => {
  delete process.env.AI_EXTRACTION_DEPLOY;
});

/**
 * The deployment manifest and declared parameters of a fresh load of the
 * functions with the switch set to [value] (unset when undefined).
 */
function loadWith(value) {
  const saved = process.env.AI_EXTRACTION_DEPLOY;
  // firebase-functions keeps declared parameters in ONE process-wide list
  // (a globalThis symbol), which jest.isolateModules does not reset: start
  // each load from an empty list, then put the previous one back.
  const registry = params.declaredParams;
  const before = registry.splice(0, registry.length);
  if (value === undefined) delete process.env.AI_EXTRACTION_DEPLOY;
  else process.env.AI_EXTRACTION_DEPLOY = value;
  let loaded;
  try {
    jest.isolateModules(() => {
      loaded = {index: require("../lib/index")};
    });
    loaded.params = {declaredParams: registry.slice()};
  } finally {
    registry.splice(0, registry.length, ...before);
    if (saved === undefined) delete process.env.AI_EXTRACTION_DEPLOY;
    else process.env.AI_EXTRACTION_DEPLOY = saved;
  }
  return loaded;
}

describe("the deploy switch (Gemini absent unless deliberately enabled)",
  () => {
    const names = (p) => p.declaredParams.map((x) => x.name);

    test("off by default: the callable is not exported and its " +
      "parameters are not declared", () => {
      const off = loadWith(undefined);
      expect(off.index.runSafetyPlanAiExtraction).toBeUndefined();
      expect(names(off.params)).not.toContain(
        "AI_EXTRACTION_SERVICE_ACCOUNT");
      expect(names(off.params)).not.toContain(
        "AI_EXTRACTION_FUNCTION_REGION");
      // Every other function is still deployed, including the reviewed
      // get/adopt/reject/defer of earlier proposals.
      for (const name of ["getSafetyPlanAiExtraction",
        "adoptSafetyPlanAiProposal", "rejectSafetyPlanAiProposal",
        "deferSafetyPlanAiProposal", "createVideo",
        "onBriefingRequirementCreated", "sendDailyReminders"]) {
        expect(off.index[name].__endpoint).toBeDefined();
      }
      const endpoints = Object.values(off.index)
        .filter((v) => v && v.__endpoint);
      expect(endpoints.every((v) => v.__endpoint.region === undefined))
        .toBe(true);
    });

    test("only the exact value \"enabled\" includes it", () => {
      for (const v of ["", "true", "1", "yes", "Enabled", "ENABLED",
        " enabled", "enabled ", "disabled"]) {
        const l = loadWith(v);
        expect(l.index.runSafetyPlanAiExtraction).toBeUndefined();
        expect(names(l.params)).toEqual([]);
      }
    });

    test("enabled: included with both parameters, still with no default",
      () => {
        const on = loadWith("enabled");
        expect(on.index.runSafetyPlanAiExtraction.__endpoint).toBeDefined();
        for (const name of ["AI_EXTRACTION_SERVICE_ACCOUNT",
          "AI_EXTRACTION_FUNCTION_REGION"]) {
          const p = on.params.declaredParams.find((x) => x.name === name);
          expect(p).toBeDefined();
          expect(p.options.default).toBeUndefined();
        }
      });
  });

const functions = () => Object.entries(index)
  .filter(([, v]) => v && v.__endpoint);

describe("only the named callables run with their own configuration",
  () => {
    test("proposal extractors reuse the same dedicated identity and " +
      "pinned region", () => {
      for (const name of ["runSafetyPlanAiExtraction",
        "runProjectGanttExtraction"]) {
        const e = index[name].__endpoint;
        expect(e.serviceAccountEmail).toBeInstanceOf(params.Expression);
        expect(e.serviceAccountEmail.toCEL())
          .toBe("{{ params.AI_EXTRACTION_SERVICE_ACCOUNT }}");
        expect(e.region).toBeInstanceOf(params.Expression);
        expect(e.region.toCEL())
          .toBe("{{ params.AI_EXTRACTION_FUNCTION_REGION }}");
        expect(e.availableMemoryMb).toBe(1024);
        expect(e.timeoutSeconds).toBe(540);
      }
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
        expect(custom.map(([k]) => k).sort()).toEqual([
          "runProjectGanttExtraction", "runSafetyPlanAiExtraction",
          // Signs Firebase sign-in tokens; see the next test.
          "signInWithPin",
        ]);
      });

    test("PIN sign-in alone runs as the Firebase Admin account, in the " +
      "usual region", () => {
      const e = index.signInWithPin.__endpoint;
      expect(e.serviceAccountEmail).toBe("firebase-adminsdk-fbsvc@");
      expect(e.region).toBeUndefined();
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
