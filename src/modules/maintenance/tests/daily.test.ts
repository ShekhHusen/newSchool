import { NextRequest } from "next/server";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const calls: { fn: string; args: Record<string, unknown> }[] = [];
let replies: Record<string, { data: unknown; error: { message: string } | null }> = {};

vi.mock("@/lib/supabase/admin", () => ({
  createAdminSupabase: () => ({
    rpc: async (fn: string, args: Record<string, unknown>) => {
      calls.push({ fn, args });
      return replies[fn] ?? { data: {}, error: null };
    },
  }),
}));

const { POST } = await import("@/app/api/v1/maintenance/daily/route");
const { RETENTION } = await import("../server/daily");

const SECRET = "m".repeat(40);
const post = (header?: string) =>
  POST(
    new NextRequest("http://localhost/api/v1/maintenance/daily", {
      method: "POST",
      headers: header ? { "x-cron-secret": header } : {},
    }),
  );

beforeEach(() => {
  calls.length = 0;
  replies = {
    login_housekeeping: { data: { attemptsDeleted: 3, locksDeleted: 2 }, error: null },
    audit_retention_purge: { data: { auditDeleted: 7 }, error: null },
    portal_housekeeping: {
      data: { otpsDeleted: 4, sessionsDeleted: 1, attemptsDeleted: 5 },
      error: null,
    },
  };
  vi.stubEnv("MAINTENANCE_CRON_SECRET", SECRET);
  vi.spyOn(console, "info").mockImplementation(() => {});
  vi.spyOn(console, "error").mockImplementation(() => {});
});
afterEach(() => {
  vi.unstubAllEnvs();
  vi.restoreAllMocks();
});

describe("daily maintenance (D-154)", () => {
  it("retention values: login 90 days (>= 30), audit sign-in 2 and health reads 3 years (>= 2)", () => {
    expect(RETENTION.loginAttemptDays).toBe(90);
    expect(RETENTION.loginAttemptDays).toBeGreaterThanOrEqual(30);
    expect(RETENTION.loginLockKeepHours).toBeGreaterThanOrEqual(24);
    expect(RETENTION.auditSignInYears).toBe(2);
    expect(RETENTION.auditHealthReadYears).toBe(3);
    expect(RETENTION.portalAttemptDays).toBe(90);
  });

  it("refuses a missing, wrong or short secret and touches nothing", async () => {
    expect((await post()).status).toBe(401);
    expect((await post("wrong")).status).toBe(401);
    vi.stubEnv("MAINTENANCE_CRON_SECRET", "short");
    expect((await post("short")).status).toBe(401);
    expect(calls).toHaveLength(0);
  });

  it("runs the three clean-ups for every school with the retention values", async () => {
    const response = await post(SECRET);
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({
      data: {
        login: { attemptsDeleted: 3, locksDeleted: 2 },
        audit: { auditDeleted: 7 },
        portal: { otpsDeleted: 4, sessionsDeleted: 1, attemptsDeleted: 5 },
      },
    });
    expect(calls).toEqual([
      {
        fn: "login_housekeeping",
        args: { p_school: null, p_attempt_days: 90, p_lock_keep_hours: 24 },
      },
      {
        fn: "audit_retention_purge",
        args: { p_school: null, p_sign_in_years: 2, p_health_read_years: 3 },
      },
      {
        fn: "portal_housekeeping",
        args: { p_school: null, p_attempt_days: 90, p_keep_hours: 24 },
      },
    ]);
  });

  it("answers 500 without the database message and stops at the failed step", async () => {
    replies.audit_retention_purge = { data: null, error: { message: "relation secret_table" } };
    const response = await post(SECRET);
    expect(response.status).toBe(500);
    expect(JSON.stringify(await response.json())).not.toContain("secret_table");
    expect(calls.map((item) => item.fn)).toEqual(["login_housekeeping", "audit_retention_purge"]);
  });
});
