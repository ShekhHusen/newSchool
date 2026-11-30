#!/usr/bin/env node
// T7.1 nightly backup (D-139, SECURITY §8).
//   node scripts/backup/backup.mjs                # upload to the S3-compatible bucket
//   node scripts/backup/backup.mjs --out-dir DIR  # write to a local folder instead (drills, tests)
// Env: BACKUP_DATABASE_URL (direct / session connection), BACKUP_AGE_RECIPIENT (age1… public
// key; only the owner's private key can decrypt), and for S3: BACKUP_S3_BUCKET, optional
// BACKUP_S3_PREFIX (default "schoolflow"), BACKUP_S3_ENDPOINT (R2 / B2 / MinIO), AWS_REGION,
// AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY.
// pg_dump and the fingerprint run in ONE repeatable-read snapshot (pg_export_snapshot), so
// the fingerprint describes exactly the dumped data. Nothing readable is kept: the plain
// dump and fingerprint are encrypted with age and deleted. Needs pg_dump, psql, age (and the
// aws CLI for S3) on the PATH. Never prints the connection string.
import { spawn } from "node:child_process";
import { chmod, copyFile, mkdir, mkdtemp, readdir, rm, stat, unlink, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { backupBaseName, checkBackupEnv, planRetention, redactUrl } from "./lib.mjs";

const HERE = dirname(fileURLToPath(import.meta.url));
const FINGERPRINT_SQL = resolve(HERE, "../../supabase/backup/fingerprint.sql");

function run(command, args, options = {}) {
  return new Promise((done, fail) => {
    const child = spawn(command, args, { stdio: ["ignore", "pipe", "pipe"], ...options });
    let out = "";
    let err = "";
    child.stdout.on("data", (chunk) => (out += chunk));
    child.stderr.on("data", (chunk) => (err += chunk));
    child.on("error", (cause) => fail(new Error(`${command}: ${cause.message}`)));
    child.on("close", (code) =>
      code === 0 ? done(out) : fail(new Error(`${command} failed (${code}): ${redactUrl(err).trim().slice(0, 500)}`)),
    );
  });
}

/** A psql session that answers one line per command (snapshot holder). */
function openSession(url) {
  const child = spawn("psql", [url, "-X", "-q", "-A", "-t", "-v", "ON_ERROR_STOP=1"], { stdio: ["pipe", "pipe", "pipe"] });
  const lines = [];
  const waiting = [];
  let buffer = "";
  let err = "";
  child.stdout.on("data", (chunk) => {
    buffer += chunk;
    let index;
    while ((index = buffer.indexOf("\n")) >= 0) {
      const line = buffer.slice(0, index);
      buffer = buffer.slice(index + 1);
      if (line === "") continue;
      const next = waiting.shift();
      if (next) next.done(line);
      else lines.push(line);
    }
  });
  child.stderr.on("data", (chunk) => (err += chunk));
  child.on("close", (code) => {
    for (const next of waiting.splice(0)) next.fail(new Error(`psql ended (${code}): ${redactUrl(err).trim().slice(0, 500)}`));
  });
  return {
    ask(sql) {
      child.stdin.write(`${sql}\n`);
      return new Promise((done, fail) => {
        const ready = lines.shift();
        if (ready !== undefined) done(ready);
        else waiting.push({ done, fail });
      });
    },
    async close() {
      child.stdin.end("commit;\n\\q\n");
      await new Promise((done) => child.on("close", done));
    },
  };
}

async function encrypt(recipient, source, target) {
  await run("age", ["-r", recipient, "-o", target, source]);
  await unlink(source);
}

/** Dump + fingerprint in one snapshot, both encrypted. Returns the two file paths. */
async function makeBackup(env, work, base) {
  const session = openSession(env.BACKUP_DATABASE_URL);
  try {
    await session.ask("begin transaction isolation level repeatable read read only; select 'ok';");
    const snapshot = await session.ask("select pg_export_snapshot();");
    const dump = join(work, `${base}.dump`);
    await run("pg_dump", ["--format=custom", "--no-owner", `--snapshot=${snapshot}`, `--file=${dump}`, env.BACKUP_DATABASE_URL]);
    const fingerprint = await session.ask(`\\i ${FINGERPRINT_SQL}`);
    JSON.parse(fingerprint); // must be the JSON line
    const print = join(work, `${base}.fingerprint.json`);
    await writeFile(print, `${fingerprint}\n`, { mode: 0o600 });
    await encrypt(env.BACKUP_AGE_RECIPIENT, dump, `${dump}.age`);
    await encrypt(env.BACKUP_AGE_RECIPIENT, print, `${print}.age`);
    return { dump: `${dump}.age`, fingerprint: `${print}.age`, tables: Object.keys(JSON.parse(fingerprint).tables).length };
  } finally {
    await session.close();
  }
}

// Storage: a local folder or the S3-compatible bucket (aws CLI), same layout daily/ monthly/.
function localStore(root) {
  return {
    label: root,
    async list(folder) {
      await mkdir(join(root, folder), { recursive: true });
      return readdir(join(root, folder));
    },
    async put(file, folder, name) {
      await mkdir(join(root, folder), { recursive: true, mode: 0o700 });
      await copyFile(file, join(root, folder, name));
      await chmod(join(root, folder, name), 0o600);
    },
    remove: (folder, name) => rm(join(root, folder, name), { force: true }),
  };
}

function s3Store(env) {
  const base = `s3://${env.BACKUP_S3_BUCKET}/${(env.BACKUP_S3_PREFIX || "schoolflow").replace(/\/+$/, "")}`;
  const extra = env.BACKUP_S3_ENDPOINT ? ["--endpoint-url", env.BACKUP_S3_ENDPOINT] : [];
  return {
    label: base,
    async list(folder) {
      const out = await run("aws", ["s3", "ls", `${base}/${folder}/`, ...extra]).catch(() => "");
      return out.split("\n").map((line) => line.trim().split(/\s+/).pop()).filter(Boolean);
    },
    put: (file, folder, name) => run("aws", ["s3", "cp", file, `${base}/${folder}/${name}`, "--only-show-errors", ...extra]),
    remove: (folder, name) => run("aws", ["s3", "rm", `${base}/${folder}/${name}`, "--only-show-errors", ...extra]),
  };
}

async function main() {
  const args = process.argv.slice(2);
  const outIndex = args.indexOf("--out-dir");
  const outDir = outIndex >= 0 ? args[outIndex + 1] : null;
  const env = process.env;
  const problems = checkBackupEnv(env, { local: Boolean(outDir) });
  if (problems.length) {
    console.error(`Backup not configured:\n- ${problems.join("\n- ")}`);
    process.exit(2);
  }
  const store = outDir ? localStore(resolve(outDir)) : s3Store(env);
  const started = Date.now();
  const base = backupBaseName(new Date());
  const work = await mkdtemp(join(tmpdir(), "sf-backup-"));
  try {
    const files = await makeBackup(env, work, base);
    const dumpName = `${base}.dump.age`;
    const printName = `${base}.fingerprint.json.age`;
    const plan = planRetention({ daily: await store.list("daily"), monthly: await store.list("monthly"), today: dumpName });
    for (const folder of ["daily", ...(plan.monthlyNeeded ? ["monthly"] : [])]) {
      await store.put(files.dump, folder, dumpName);
      await store.put(files.fingerprint, folder, printName);
    }
    for (const name of plan.deleteDaily) await store.remove("daily", name);
    for (const name of plan.deleteMonthly) await store.remove("monthly", name);
    const size = (await stat(files.dump)).size;
    console.info(
      `Backup ${dumpName}: ${(size / 1024 / 1024).toFixed(2)} MB encrypted, ${files.tables} tables fingerprinted, ` +
        `stored in ${store.label}/daily${plan.monthlyNeeded ? " and monthly" : ""}; ` +
        `removed ${plan.deleteDaily.length / 2} old daily and ${plan.deleteMonthly.length / 2} old monthly; ` +
        `${Math.round((Date.now() - started) / 1000)} s.`,
    );
  } finally {
    await rm(work, { recursive: true, force: true });
  }
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main().catch((cause) => {
    console.error(`Backup failed: ${redactUrl(cause.message)}`);
    process.exit(1);
  });
}

