#!/usr/bin/env node
// T7.7 daily health check (D-145). Run by .github/workflows/daily-health.yml every morning
// (and on demand); a failure fails the job, so GitHub notifies the maintainer. No paid
// service. Checks, against the production site:
//   1. GET /api/health answers {"data":{"status":"ok","db":"ok"}} within 10 s;
//   2. the login page answers 200 with the security headers (CSP with a nonce, HSTS,
//      X-Frame-Options, nosniff) — T7.4;
//   3. if the backup bucket is configured: last night's encrypted backup exists (< 26 hours).
// Env: HEALTH_APP_URL (e.g. https://school.example), and optionally the BACKUP_S3_* / AWS_*
// variables of the backup job. Prints no secret.
import { spawn } from "node:child_process";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";

const NAME = /^schoolflow-(\d{4})-(\d{2})-(\d{2})T(\d{2})(\d{2})(\d{2})Z\.dump\.age$/;

/** The UTC time of a backup file name, or null. */
export function backupTime(name) {
  const m = NAME.exec(name);
  return m ? Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], +m[6]) : null;
}

/** Problems with the newest backup among `names` at `now` (ms). */
export function backupProblems(names, now, maxHours = 26) {
  const times = names.map(backupTime).filter((time) => time !== null);
  if (!times.length) return ["No backup found in daily/."];
  const newest = Math.max(...times);
  const hours = (now - newest) / 3_600_000;
  return hours > maxHours ? [`The newest backup is ${Math.floor(hours)} hours old (more than ${maxHours}).`] : [];
}

/** Problems with the /api/health answer. */
export function healthProblems(status, body, ms) {
  const problems = [];
  if (status !== 200) problems.push(`/api/health answered ${status}.`);
  else if (body?.data?.status !== "ok" || body?.data?.db !== "ok") problems.push("/api/health did not say status ok, db ok.");
  if (ms > 10_000) problems.push(`/api/health took ${Math.round(ms / 1000)} s.`);
  return problems;
}

/** Problems with the login page's headers (lower-case names). */
export function headerProblems(status, headers) {
  const problems = [];
  if (status !== 200) problems.push(`/login answered ${status}.`);
  const csp = headers["content-security-policy"] ?? "";
  if (!/script-src[^;]*'nonce-[A-Za-z0-9+/=]+'/.test(csp)) problems.push("No Content-Security-Policy with a nonce.");
  if (!/max-age=\d{7,}/.test(headers["strict-transport-security"] ?? "")) problems.push("No Strict-Transport-Security.");
  if (!headers["x-frame-options"]) problems.push("No X-Frame-Options.");
  if ((headers["x-content-type-options"] ?? "") !== "nosniff") problems.push("No X-Content-Type-Options: nosniff.");
  return problems;
}

export function appUrl(env) {
  const raw = (env.HEALTH_APP_URL ?? "").trim().replace(/\/+$/, "");
  if (!raw) return null;
  const url = new URL(raw);
  if (url.protocol !== "https:") throw new Error("HEALTH_APP_URL must be https.");
  return url.origin;
}

function run(command, args) {
  return new Promise((done, fail) => {
    const child = spawn(command, args, { stdio: ["ignore", "pipe", "pipe"] });
    let out = "";
    child.stdout.on("data", (chunk) => (out += chunk));
    child.on("error", fail);
    child.on("close", (code) => (code === 0 ? done(out) : fail(new Error(`${command} failed (${code})`))));
  });
}

async function main() {
  const env = process.env;
  const origin = appUrl(env);
  if (!origin) {
    console.warn("Health check not configured: set the HEALTH_APP_URL secret (docs/GO-LIVE.md).");
    return;
  }
  const problems = [];
  const started = Date.now();
  try {
    const response = await fetch(`${origin}/api/health`, { signal: AbortSignal.timeout(20_000) });
    const body = await response.json().catch(() => null);
    problems.push(...healthProblems(response.status, body, Date.now() - started));
  } catch (cause) {
    problems.push(`/api/health did not answer: ${cause instanceof Error ? cause.message : cause}`);
  }
  try {
    const response = await fetch(`${origin}/login`, { redirect: "manual", signal: AbortSignal.timeout(20_000) });
    problems.push(...headerProblems(response.status, Object.fromEntries(response.headers)));
  } catch (cause) {
    problems.push(`/login did not answer: ${cause instanceof Error ? cause.message : cause}`);
  }
  if (env.BACKUP_S3_BUCKET) {
    const base = `s3://${env.BACKUP_S3_BUCKET}/${(env.BACKUP_S3_PREFIX || "schoolflow").replace(/\/+$/, "")}/daily/`;
    const extra = env.BACKUP_S3_ENDPOINT ? ["--endpoint-url", env.BACKUP_S3_ENDPOINT] : [];
    try {
      const out = await run("aws", ["s3", "ls", base, ...extra]);
      const names = out.split("\n").map((line) => line.trim().split(/\s+/).pop()).filter(Boolean);
      problems.push(...backupProblems(names, Date.now()));
    } catch {
      problems.push("Could not list the backup bucket.");
    }
  }
  if (problems.length) {
    console.error(`Health check FAILED for ${origin}:\n- ${problems.join("\n- ")}`);
    process.exit(1);
  }
  console.info(`Health check OK for ${origin}: health, headers${env.BACKUP_S3_BUCKET ? ", last night's backup" : ""}.`);
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main().catch((cause) => {
    console.error(`Health check failed: ${cause instanceof Error ? cause.message : cause}`);
    process.exit(1);
  });
}
