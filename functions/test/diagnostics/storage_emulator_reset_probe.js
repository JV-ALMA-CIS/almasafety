/**
 * DIAGNOSTIC (not part of any jest suite): probes the Storage emulator for
 * the intermittent `read ECONNRESET` seen in a long callable-suite run.
 *
 * Run inside the emulators:
 *   npx firebase emulators:exec --only storage \
 *     --project jva-safety-rules-test --config ../firebase.emulators.json \
 *     "node test/diagnostics/storage_emulator_reset_probe.js"
 *
 * It writes small create-only objects (`ifGenerationMatch: 0`, exactly as
 * the upload callables do) with idle gaps around Node's default HTTP
 * keep-alive timeout (5 s), and records, per write: every error the
 * client saw (including ones it retried) and the final outcome.
 */

const {initializeApp} = require("firebase-admin/app");
const {getStorage} = require("firebase-admin/storage");

const PROJECT_ID = "jva-safety-rules-test";
const BUCKET = `${PROJECT_ID}.appspot.com`;
const ROUNDS = Number(process.env.ROUNDS ?? 40);
const GAPS_MS = (process.env.GAPS ?? "0,4900,5000,5100")
  .split(",").map(Number);

process.env.GCLOUD_PROJECT = PROJECT_ID;
const app = initializeApp({projectId: PROJECT_ID, storageBucket: BUCKET});
const bucket = getStorage(app).bucket(BUCKET);
const storage = bucket.storage;

const seen = [];
const original = storage.retryOptions.retryableErrorFn;
storage.retryOptions.retryableErrorFn = (err) => {
  const retryable = original(err);
  seen.push({code: err?.code, message: String(err?.message).slice(0, 120),
    retryable});
  return retryable;
};

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

(async () => {
  const results = [];
  for (let round = 0; round < ROUNDS; round++) {
    for (const gap of GAPS_MS) {
      await sleep(gap);
      seen.length = 0;
      const name = `probe/${Date.now()}-${round}-${gap}`;
      let outcome = "ok";
      try {
        await bucket.file(name).save(Buffer.alloc(64 * 1024, 1), {
          resumable: false,
          preconditionOpts: {ifGenerationMatch: 0},
          metadata: {contentType: "application/octet-stream"},
        });
      } catch (e) {
        outcome = `FAILED ${e.code ?? ""} ${String(e.message).slice(0, 100)}`;
      }
      results.push({round, gap, outcome, retriedErrors: [...seen]});
      if (outcome !== "ok" || seen.length > 0) {
        console.log(JSON.stringify(results[results.length - 1]));
      }
    }
  }
  const byGap = {};
  for (const r of results) {
    const g = (byGap[r.gap] ??= {writes: 0, failed: 0, sawErrors: 0});
    g.writes++;
    if (r.outcome !== "ok") g.failed++;
    if (r.retriedErrors.length > 0) g.sawErrors++;
  }
  console.log("SUMMARY", JSON.stringify(byGap));
  process.exit(0);
})();
