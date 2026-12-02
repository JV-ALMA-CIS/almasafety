/**
 * CREATE-ONLY Storage writes that are safe to retry.
 *
 * Upload chunks and final objects are written with `ifGenerationMatch: 0`
 * (D2: never overwritten). If a write reaches Storage but its reply is
 * lost — e.g. the connection is reset (`ECONNRESET`) — the client library
 * retries it, and the retry is refused with HTTP 412 because the object
 * now exists. Without this helper that chunk could never be written, and
 * the upload would be stuck.
 *
 * [saveCreateOnly] therefore treats a 412 as success ONLY when the
 * existing object holds exactly the same bytes (same SHA-256); different
 * bytes remain a conflict and are refused. Nothing is ever overwritten.
 */

import {createHash} from "crypto";
import {File, SaveOptions} from "@google-cloud/storage";

/**
 * Whether [error] is Storage's "precondition failed" (the object exists).
 *
 * @param {unknown} error the error.
 * @return {boolean} true for HTTP 412.
 */
function isPreconditionFailed(error: unknown): boolean {
  const code = (error as {code?: unknown})?.code;
  return code === 412 || code === "412";
}

/**
 * Writes [bytes] to [file] only if it does not exist yet; an existing
 * object with identical bytes (a write whose reply was lost) counts as
 * written.
 *
 * @param {File} file the object.
 * @param {Buffer} bytes the content.
 * @param {SaveOptions} options other save options (metadata).
 * @return {Promise<"written" | "alreadyWritten">} what happened.
 */
export async function saveCreateOnly(
  file: File,
  bytes: Buffer,
  options: SaveOptions = {}
): Promise<"written" | "alreadyWritten"> {
  try {
    await file.save(bytes, {
      ...options,
      resumable: false,
      preconditionOpts: {ifGenerationMatch: 0},
    });
    return "written";
  } catch (error) {
    if (!isPreconditionFailed(error)) throw error;
    const [existing] = await file.download();
    const sha = (b: Buffer) => createHash("sha256").update(b).digest("hex");
    if (sha(existing) === sha(bytes)) return "alreadyWritten";
    throw error;
  }
}
