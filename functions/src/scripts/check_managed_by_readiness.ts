/**
 * READ-ONLY readiness check for removing the legacy `managedBy` fallback
 * (R1). Lists every `organizations/{orgId}.managedBy` entry whose uid has
 * no ACTIVE `siteManager` membership in that organization. It never
 * writes anything.
 *
 * Removal of `managedBy` is safe only when this reports NO gaps against
 * the real data AND production logs show no `LEGACY_MANAGED_BY_FALLBACK`
 * entries — see `legacy_managed_by.ts`.
 *
 * TARGET GUARD: by default it refuses to run unless
 * `FIRESTORE_EMULATOR_HOST` is set (local emulator). Running it against a
 * real project requires the owner's explicit approval, recorded by passing
 * `--production-read-approved`.
 *
 * Usage (from functions/, after `npm run build`):
 *   FIRESTORE_EMULATOR_HOST=127.0.0.1:8085 \
 *     node lib/scripts/check_managed_by_readiness.js
 */

import {initializeApp} from "firebase-admin/app";
import {findManagedByWithoutActiveMembership} from "../legacy_managed_by";

/**
 * Runs the check and prints the report. Exit code 0 = no gaps, 1 = gaps
 * found, 2 = refused to run.
 */
async function main(): Promise<void> {
  const emulator = process.env.FIRESTORE_EMULATOR_HOST;
  const approved = process.argv.includes("--production-read-approved");
  if (!emulator && !approved) {
    process.stderr.write(
      "Refusing to run: FIRESTORE_EMULATOR_HOST is not set. Reading a real " +
        "project needs the owner's approval (--production-read-approved).\n"
    );
    process.exitCode = 2;
    return;
  }

  initializeApp();
  const gaps = await findManagedByWithoutActiveMembership();
  if (gaps.length === 0) {
    process.stdout.write(
      "READY: every managedBy entry has an active siteManager membership.\n"
    );
    return;
  }
  process.stdout.write(
    `NOT READY: ${gaps.length} managedBy entr` +
      `${gaps.length === 1 ? "y lacks" : "ies lack"} an active ` +
      "siteManager membership:\n"
  );
  for (const gap of gaps) {
    process.stdout.write(
      `  org=${gap.organizationId} uid=${gap.uid} ` +
        `membershipRole=${gap.membershipRole ?? "none"} ` +
        `membershipStatus=${gap.membershipStatus ?? "none"}\n`
    );
  }
  process.exitCode = 1;
}

main().catch((error) => {
  process.stderr.write(`${error}\n`);
  process.exitCode = 2;
});
