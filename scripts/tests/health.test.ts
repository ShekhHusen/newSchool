import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { appUrl, backupProblems, backupTime, headerProblems, healthProblems } from "../health/check.mjs";

/* T7.7 (D-145): the daily production check (pure parts) and the scheduled workflows. */
const NOW = Date.UTC(2027, 3, 20, 3, 13); // 08:58 Nepal time
const GOOD_HEADERS = {
  "content-security-policy": "default-src 'self'; script-src 'self' 'nonce-Abc123+/==' 'strict-dynamic'",
  "strict-transport-security": "max-age=63072000; includeSubDomains",
  "x-frame-options": "SAMEORIGIN",
  "x-content-type-options": "nosniff",
};

describe("daily health check", () => {
  it("health: ok and db ok within 10 s", () => {
    expect(healthProblems(200, { data: { status: "ok", db: "ok" } }, 800)).toEqual([]);
    expect(healthProblems(503, null, 800)).toEqual(["/api/health answered 503."]);
    expect(healthProblems(200, { data: { status: "ok", db: "down" } }, 800)).toHaveLength(1);
    expect(healthProblems(200, { data: { status: "ok", db: "ok" } }, 12_000)).toEqual(["/api/health took 12 s."]);
  });
  it("headers: CSP with nonce, HSTS, framing, nosniff", () => {
    expect(headerProblems(200, GOOD_HEADERS)).toEqual([]);
    expect(headerProblems(200, { ...GOOD_HEADERS, "content-security-policy": "default-src *" })).toEqual([
      "No Content-Security-Policy with a nonce.",
    ]);
    expect(headerProblems(200, {})).toHaveLength(4);
  });
  it("backups: last night's (02:02 Nepal) is fine at 08:58; two nights old is not", () => {
    expect(backupTime("schoolflow-2027-04-19T201700Z.dump.age")).toBe(Date.UTC(2027, 3, 19, 20, 17));
    expect(backupTime("schoolflow-2027-04-19T201700Z.fingerprint.json.age")).toBeNull();
    expect(backupProblems(["schoolflow-2027-04-18T201700Z.dump.age", "schoolflow-2027-04-19T201700Z.dump.age"], NOW)).toEqual([]);
    expect(backupProblems(["schoolflow-2027-04-18T201700Z.dump.age"], NOW)[0]).toMatch(/30 hours old/);
    expect(backupProblems([], NOW)).toEqual(["No backup found in daily/."]);
  });
  it("the site must be https; not configured is allowed (warning only)", () => {
    expect(appUrl({ HEALTH_APP_URL: "https://school.example/" })).toBe("https://school.example");
    expect(appUrl({})).toBeNull();
    expect(() => appUrl({ HEALTH_APP_URL: "http://school.example" })).toThrow("https");
  });
  it("workflows: daily health and 5-minute SMS worker, secrets only from GitHub secrets", () => {
    // A Windows checkout has CRLF line ends; compare the text with LF on every OS.
    const health = readFileSync(".github/workflows/daily-health.yml", "utf8").replace(/\r\n/g, "\n");
    const sms = readFileSync(".github/workflows/sms-worker.yml", "utf8").replace(/\r\n/g, "\n");
    expect(health).toContain('cron: "13 3 * * *"');
    expect(sms).toContain('cron: "*/5 * * * *"');
    expect(sms).toContain('X-Cron-Secret: $SMS_CRON_SECRET');
    const daily = readFileSync(".github/workflows/daily-maintenance.yml", "utf8").replace(/\r\n/g, "\n");
    expect(daily).toContain('cron: "23 21 * * *"');
    expect(daily).toContain("X-Cron-Secret: $MAINTENANCE_CRON_SECRET");
    expect(daily).toContain("secrets.MAINTENANCE_CRON_SECRET");
    for (const text of [health, sms, daily]) {
      expect(text).toContain("permissions:\n  contents: read");
      expect(text).not.toMatch(/eyJ[A-Za-z0-9_-]{20,}|sk_live|AKIA[0-9A-Z]{16}/);
    }
  });
  it("vercel.json: SMS worker every minute and the daily job at 21:23 UTC, both GET handlers (D-158)", () => {
    const config = JSON.parse(readFileSync("vercel.json", "utf8")) as {
      crons: { path: string; schedule: string }[];
    };
    expect(config.crons).toEqual([
      { path: "/api/v1/sms/worker", schedule: "* * * * *" },
      { path: "/api/v1/maintenance/daily", schedule: "23 21 * * *" },
    ]);
    for (const cron of config.crons) {
      const route = readFileSync(`src/app${cron.path}/route.ts`, "utf8");
      expect(route).toMatch(/export const GET = run;/);
      expect(route).toContain("cronRequestAuthorized");
    }
    const sms = readFileSync(".github/workflows/sms-worker.yml", "utf8");
    expect(sms).toContain("FALLBACK only (D-158)");
  });
});
