#!/usr/bin/env node
// Speed measuring (owner's perf request 2026-11-29): the SERVER part of the ten slowest
// screens, from the app started with `PERF_TIMING=1 pnpm start` (after `pnpm build`).
// Signs in as the demo Accountant, Teacher and Manager through the real login, opens each
// screen's page PERF_RUNS times (the first run warms up and is not counted) and prints a
// table: time to first byte, time to the last byte, and from the Server-Timing header the
// middleware time, the layout time, how many get_me and database calls ran.
// The browser part (API calls after the page loads, JavaScript, CPU 4x, Slow 3G) is
// measured by hand in DevTools: docs/PERF.md.
//
//   PERF_TIMING=1 pnpm start            # in one window (after pnpm build)
//   pnpm perf:report                    # in another window
//
// Settings (environment): PERF_BASE_URL (default http://localhost:3000), PERF_RUNS
// (default 6), PERF_PASSWORD (default: SEED_DEMO_PASSWORD from the environment or
// .env.local). Never prints the password or any cookie. Demo accounts only.
import { existsSync, readFileSync } from "node:fs";

export const SCREENS = [
  ["Dashboard", "accountant", "/"],
  ["Students list", "accountant", "/people/students"],
  ["Fee collect + receipt register", "accountant", "/money-in/fees"],
  ["Attendance", "teacher", "/attendance"],
  ["Marks entry", "teacher", "/academics/marks"],
  ["Reports", "accountant", "/reports"],
  ["Day Book", "accountant", "/reports/day-book"],
  ["Journal receipts list", "accountant", "/money-in/journal-receipts"],
  ["Outpass", "manager", "/boarding/outpass"],
  ["Night roll call", "teacher", "/boarding/hostel?tab=night"],
];

/** The steps of one Server-Timing header: [{ name, dur }]. */
export function parseServerTiming(header) {
  if (!header) return [];
  return header
    .split(",")
    .map((part) => part.trim())
    .filter(Boolean)
    .map((part) => {
      const [name, ...params] = part.split(";").map((piece) => piece.trim());
      const dur = params.find((param) => param.startsWith("dur="));
      return { name, dur: dur ? Number(dur.slice(4)) : 0 };
    });
}

/** Middleware ms, layout ms (sum of layout.*), get_me count, database call count, server total. */
export function summarizeSteps(steps) {
  const sum = (filter) => steps.filter(filter).reduce((total, step) => total + step.dur, 0);
  return {
    middleware: sum((step) => step.name === "mw.total"),
    layout: sum((step) => step.name.startsWith("layout.")),
    getMe: steps.filter((step) => step.name === "mw.get_me" || step.name === "db.get_me").length,
    dbCalls: steps.filter((step) => step.name.startsWith("db.")).length,
    server: sum((step) => step.name === "total"),
  };
}

export const median = (values) => {
  const sorted = [...values].sort((a, b) => a - b);
  return sorted.length ? sorted[Math.floor(sorted.length / 2)] : 0;
};

function passwordFromEnv() {
  if (process.env.PERF_PASSWORD) return process.env.PERF_PASSWORD;
  if (process.env.SEED_DEMO_PASSWORD) return process.env.SEED_DEMO_PASSWORD;
  if (existsSync(".env.local")) {
    const line = readFileSync(".env.local", "utf8")
      .split(/\r?\n/)
      .find((text) => text.startsWith("SEED_DEMO_PASSWORD="));
    if (line) return line.slice("SEED_DEMO_PASSWORD=".length).trim().replace(/^["']|["']$/g, "");
  }
  return null;
}

async function signIn(base, username, password) {
  const response = await fetch(`${base}/api/v1/auth/login`, {
    method: "POST",
    headers: { "content-type": "application/json", origin: base },
    body: JSON.stringify({ identifier: username, password }),
    redirect: "manual",
  });
  if (response.status !== 200) throw new Error(`Sign-in as ${username} failed (HTTP ${response.status}).`);
  return response.headers
    .getSetCookie()
    .map((cookie) => cookie.split(";")[0])
    .join("; ");
}

async function openOnce(base, path, cookie) {
  const start = performance.now();
  const response = await fetch(`${base}${path}`, { headers: { cookie }, redirect: "manual" });
  const ttfb = performance.now() - start;
  const body = await response.arrayBuffer();
  return {
    status: response.status,
    ttfb,
    total: performance.now() - start,
    bytes: body.byteLength,
    steps: parseServerTiming(response.headers.get("server-timing")),
  };
}

async function main() {
  const base = (process.env.PERF_BASE_URL ?? "http://localhost:3000").replace(/\/$/, "");
  const runs = Math.max(2, Number(process.env.PERF_RUNS ?? 6));
  const password = passwordFromEnv();
  if (!password) throw new Error("Set PERF_PASSWORD (or SEED_DEMO_PASSWORD in .env.local).");
  const cookies = new Map();
  const rows = [];
  let timing = false;
  for (const [screen, user, path] of SCREENS) {
    if (!cookies.has(user)) cookies.set(user, await signIn(base, user, password));
    const results = [];
    for (let run = 0; run < runs; run += 1) results.push(await openOnce(base, path, cookies.get(user)));
    const counted = results.slice(1);
    const steps = counted.map((result) => summarizeSteps(result.steps));
    timing ||= counted.some((result) => result.steps.length > 0);
    rows.push({
      screen,
      user,
      status: counted[counted.length - 1].status,
      ttfb: median(counted.map((result) => result.ttfb)),
      total: median(counted.map((result) => result.total)),
      kb: median(counted.map((result) => result.bytes)) / 1024,
      middleware: median(steps.map((step) => step.middleware)),
      layout: median(steps.map((step) => step.layout)),
      server: median(steps.map((step) => step.server)),
      getMe: median(steps.map((step) => step.getMe)),
      dbCalls: median(steps.map((step) => step.dbCalls)),
    });
  }
  const ms = (value) => Math.round(value);
  console.log(`Server part of each page at ${base}, median of ${runs - 1} runs (the page only; API calls the page makes later are in DevTools).`);
  console.log("| Screen | Login | HTTP | TTFB ms | Last byte ms | HTML KB | Middleware ms | Layout ms | Server total ms | get_me | DB calls |");
  console.log("|---|---|---|---|---|---|---|---|---|---|---|");
  for (const row of rows) {
    console.log(
      `| ${row.screen} | ${row.user} | ${row.status} | ${ms(row.ttfb)} | ${ms(row.total)} | ${row.kb.toFixed(1)} | ${ms(row.middleware)} | ${ms(row.layout)} | ${ms(row.server)} | ${row.getMe} | ${row.dbCalls} |`,
    );
  }
  if (!timing) console.log("\nNo Server-Timing header: start the app with PERF_TIMING=1 pnpm start to fill the last six columns.");
  for (const cookie of cookies.values()) {
    await fetch(`${base}/api/v1/auth/logout`, { method: "POST", headers: { cookie, origin: base } }).catch(() => undefined);
  }
}

if (import.meta.url === `file://${process.argv[1]}` || process.argv[1]?.endsWith("perf-report.mjs")) {
  main().catch((cause) => {
    console.error(`perf:report failed: ${cause instanceof Error ? cause.message : String(cause)}`);
    process.exit(1);
  });
}
