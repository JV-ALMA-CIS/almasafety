/**
 * DIAGNOSTIC: records every error the Cloud Storage client evaluates for a
 * retry (retried or not) during a test run, so an intermittent emulator
 * connection failure can be traced instead of guessed at.
 *
 * No-op unless STORAGE_TRACE_FILE is set. Each line is JSON:
 * {at, suite, code, message, retryable}.
 */

const fs = require("fs");

/**
 * Wraps [storage]'s retryable-error check to log what it sees.
 *
 * @param {object} storage a @google-cloud/storage Storage instance.
 * @param {string} suite the test file, for the log.
 */
function traceStorageRetries(storage, suite) {
  const file = process.env.STORAGE_TRACE_FILE;
  if (!file || !storage?.retryOptions) return;
  const original = storage.retryOptions.retryableErrorFn;
  storage.retryOptions.retryableErrorFn = (err) => {
    const retryable = original(err);
    fs.appendFileSync(file, JSON.stringify({
      at: new Date().toISOString(), suite,
      code: err?.code ?? null,
      message: String(err?.message ?? "").slice(0, 200),
      retryable,
      autoRetry: storage.retryOptions.autoRetry,
    }) + "\n");
    return retryable;
  };
}

module.exports = {traceStorageRetries};
