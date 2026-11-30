#!/usr/bin/env node
// T7.1 restore drill (D-139, SECURITY §8): restore a backup into a FRESH, EMPTY database and
// prove it matches: trial balance of every school, ledger totals and account balances, row
// counts of every table, functions, policies, triggers and the EXECUTE grants.
//   node scripts/backup/restore-drill.mjs --dump F.dump.age --identity KEY.txt --target URL
//   (the fingerprint file next to the dump is found by its name)
// Run it on the owner's PC (the age PRIVATE key never goes to GitHub). The target must be a
// new empty database on a PostgreSQL of the same major version or newer. Roles the grants
// need (anon, authenticated, service_role) are created there when missing (no login).
// Exit 0 = the restore matches; 1 = it does not (the report says what differs).
import { spawn } from "node:child_process";
import { mkdtemp, readFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { compareFingerprints, redactUrl, trialBalanceSummary } from "./lib.mjs";

const HERE = dirname(fileURLToPath(import.meta.url));
const FINGERPRINT_SQL = resolve(HERE, "../../supabase/backup/fingerprint.sql");
const ROLES = ["anon", "authenticated", "service_role"];

function run(command, args) {
  return new Promise((done, fail) => {
    const child = spawn(command, args, { stdio: ["ignore", "pipe", "pipe"] });
    let out = "";
    let err = "";
    child.stdout.on("data", (chunk) => (out += chunk));
    child.stderr.on("data", (chunk) => (err += chunk));
    child.on("error", (cause) => fail(new Error(`${command}: ${cause.message}`)));
    child.on("close", (code) =>
      code === 0 ? done(out) : fail(new Error(`${command} failed (${code}): ${redactUrl(err).trim().slice(0, 800)}`)),
    );
  });
}

const psql = (url, sql) => run("psql", [url, "-X", "-q", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-c", sql]);

function option(args, name) {
  const index = args.indexOf(name);
  return index >= 0 ? args[index + 1] : undefined;
}

async function main() {
  const args = process.argv.slice(2);
  const dump = option(args, "--dump");
  const identity = option(args, "--identity");
  const target = option(args, "--target");
  if (!dump || !identity || !target) {
    console.error("Usage: restore-drill.mjs --dump F.dump.age --identity KEY.txt --target postgres://…/empty_db");
    process.exit(2);
  }
  const fingerprintFile = dump.replace(/\.dump\.age$/, ".fingerprint.json.age");
  const started = Date.now();
  const work = await mkdtemp(join(tmpdir(), "sf-restore-"));
  try {
    const tables = Number((await psql(target, "select count(*) from pg_tables where schemaname in ('public', 'auth')")).trim());
    if (tables > 0) throw new Error("the target database is not empty; create a new database for the drill");
    const plainDump = join(work, "backup.dump");
    const plainPrint = join(work, "fingerprint.json");
    await run("age", ["-d", "-i", identity, "-o", plainDump, dump]);
    await run("age", ["-d", "-i", identity, "-o", plainPrint, fingerprintFile]);
    const source = JSON.parse(await readFile(plainPrint, "utf8"));
    for (const role of ROLES) {
      await psql(target, `do $$ begin if not exists (select 1 from pg_roles where rolname = '${role}') then create role ${role} nologin noinherit; end if; end $$;`);
    }
    const decrypted = Date.now();
    await run("pg_restore", ["--no-owner", "--exit-on-error", "--single-transaction", `--dbname=${target}`, plainDump]);
    const restored = Date.now();
    const copy = JSON.parse((await run("psql", [target, "-X", "-q", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-f", FINGERPRINT_SQL])).trim());
    const problems = compareFingerprints(source, copy);
    const before = trialBalanceSummary(source);
    const after = trialBalanceSummary(copy);
    const seconds = (ms) => `${Math.round(ms / 100) / 10} s`;
    console.info(
      [
        `Restore drill of ${dump.split("/").pop()}`,
        `  trial balance  source: ${before.schools} schools, debit ${before.debitPaisa} = credit ${before.creditPaisa} paisa (${before.balanced ? "balanced" : "NOT balanced"})`,
        `                 restore: ${after.schools} schools, debit ${after.debitPaisa} = credit ${after.creditPaisa} paisa (${after.balanced ? "balanced" : "NOT balanced"})`,
        `  tables         ${Object.keys(copy.tables).length} compared, functions ${copy.objects.functions}, policies ${copy.objects.policies}, triggers ${copy.objects.triggers}`,
        `  time           decrypt ${seconds(decrypted - started)}, restore ${seconds(restored - decrypted)}, total ${seconds(Date.now() - started)} (target: under 4 hours)`,
        problems.length ? `  RESULT         DOES NOT MATCH:\n    - ${problems.join("\n    - ")}` : "  RESULT         MATCHES: the trial balance and every check are the same as at backup time",
      ].join("\n"),
    );
    process.exitCode = problems.length ? 1 : 0;
  } finally {
    await rm(work, { recursive: true, force: true });
  }
}

main().catch((cause) => {
  console.error(`Restore drill failed: ${redactUrl(cause.message)}`);
  process.exit(1);
});
