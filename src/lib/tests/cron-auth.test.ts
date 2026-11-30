import { NextRequest } from "next/server";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { bearerToken, cronRequestAuthorized, sameSecret } from "../cron-auth";

const VERCEL = "v".repeat(40);
const SMS = "s".repeat(40);
const MAINT = "m".repeat(40);
const env = { CRON_SECRET: VERCEL, SMS_CRON_SECRET: SMS, MAINTENANCE_CRON_SECRET: MAINT };
const req = (method: string, headers: Record<string, string> = {}) => ({
  method,
  headers: new Headers(headers),
});

describe("cronRequestAuthorized (D-158)", () => {
  it("GET with Vercel's Bearer CRON_SECRET", () => {
    expect(
      cronRequestAuthorized(
        req("GET", { authorization: `Bearer ${VERCEL}` }),
        "SMS_CRON_SECRET",
        env,
      ),
    ).toBe(true);
    expect(
      cronRequestAuthorized(
        req("GET", { authorization: `Bearer ${VERCEL}` }),
        "MAINTENANCE_CRON_SECRET",
        env,
      ),
    ).toBe(true);
  });

  it("POST with the job's own X-Cron-Secret", () => {
    expect(
      cronRequestAuthorized(req("POST", { "x-cron-secret": SMS }), "SMS_CRON_SECRET", env),
    ).toBe(true);
    expect(
      cronRequestAuthorized(
        req("POST", { "x-cron-secret": MAINT }),
        "MAINTENANCE_CRON_SECRET",
        env,
      ),
    ).toBe(true);
  });

  it("refuses the wrong secret, the other job's secret and swapped headers", () => {
    expect(
      cronRequestAuthorized(req("GET", { authorization: "Bearer wrong" }), "SMS_CRON_SECRET", env),
    ).toBe(false);
    expect(
      cronRequestAuthorized(req("POST", { "x-cron-secret": MAINT }), "SMS_CRON_SECRET", env),
    ).toBe(false);
    expect(
      cronRequestAuthorized(req("GET", { "x-cron-secret": SMS }), "SMS_CRON_SECRET", env),
    ).toBe(false);
    expect(
      cronRequestAuthorized(
        req("POST", { authorization: `Bearer ${VERCEL}` }),
        "SMS_CRON_SECRET",
        env,
      ),
    ).toBe(false);
    expect(
      cronRequestAuthorized(req("GET", { authorization: VERCEL }), "SMS_CRON_SECRET", env),
    ).toBe(false);
    expect(cronRequestAuthorized(req("GET"), "SMS_CRON_SECRET", env)).toBe(false);
    expect(cronRequestAuthorized(req("POST"), "SMS_CRON_SECRET", env)).toBe(false);
  });

  it("refuses other methods", () => {
    for (const method of ["PUT", "PATCH", "DELETE", "HEAD"]) {
      expect(
        cronRequestAuthorized(
          req(method, { authorization: `Bearer ${VERCEL}`, "x-cron-secret": SMS }),
          "SMS_CRON_SECRET",
          env,
        ),
      ).toBe(false);
    }
  });

  it("a secret under 32 characters never matches, nor a missing one", () => {
    const short = { CRON_SECRET: "short", SMS_CRON_SECRET: "short" };
    expect(
      cronRequestAuthorized(
        req("GET", { authorization: "Bearer short" }),
        "SMS_CRON_SECRET",
        short,
      ),
    ).toBe(false);
    expect(
      cronRequestAuthorized(req("POST", { "x-cron-secret": "short" }), "SMS_CRON_SECRET", short),
    ).toBe(false);
    expect(
      cronRequestAuthorized(req("GET", { authorization: "Bearer " }), "SMS_CRON_SECRET", {}),
    ).toBe(false);
    expect(cronRequestAuthorized(req("POST", { "x-cron-secret": "" }), "SMS_CRON_SECRET", {})).toBe(
      false,
    );
  });

  it("bearerToken and sameSecret", () => {
    expect(bearerToken(`Bearer ${VERCEL}`)).toBe(VERCEL);
    expect(bearerToken("Basic abc")).toBeNull();
    expect(bearerToken(null)).toBeNull();
    expect(sameSecret("a", "a")).toBe(true);
    expect(sameSecret("a", "ab")).toBe(false);
    expect(sameSecret(null, "a")).toBe(false);
  });
});

const run = vi.fn();
vi.mock("@/modules/sms/server/worker", () => ({
  runSmsWorker: (...args: unknown[]) => run(...args),
}));
vi.mock("@/modules/maintenance/server/daily", () => ({ runDailyMaintenance: () => run() }));
const sms = await import("@/app/api/v1/sms/worker/route");
const daily = await import("@/app/api/v1/maintenance/daily/route");

describe("cron routes answer both ways (D-158)", () => {
  beforeEach(() => {
    run.mockReset();
    run.mockResolvedValue({ claimed: 0 });
    for (const [key, value] of Object.entries(env)) vi.stubEnv(key, value);
    vi.spyOn(console, "info").mockImplementation(() => {});
    vi.spyOn(console, "error").mockImplementation(() => {});
  });
  afterEach(() => {
    vi.unstubAllEnvs();
    vi.restoreAllMocks();
  });
  const call = (
    handler: (r: NextRequest) => Promise<Response>,
    method: string,
    headers: Record<string, string>,
  ) => handler(new NextRequest("http://localhost/api/x", { method, headers }));

  it("SMS worker: GET + Bearer and POST + X-Cron-Secret run; anything else is 401 and runs nothing", async () => {
    expect((await call(sms.GET, "GET", { authorization: `Bearer ${VERCEL}` })).status).toBe(200);
    expect((await call(sms.POST, "POST", { "x-cron-secret": SMS })).status).toBe(200);
    expect(run).toHaveBeenCalledTimes(2);
    run.mockClear();
    expect((await call(sms.GET, "GET", { authorization: "Bearer nope" })).status).toBe(401);
    expect((await call(sms.POST, "POST", { "x-cron-secret": MAINT })).status).toBe(401);
    expect((await call(sms.GET, "GET", {})).status).toBe(401);
    expect(run).not.toHaveBeenCalled();
  });

  it("daily maintenance: the same two ways", async () => {
    expect((await call(daily.GET, "GET", { authorization: `Bearer ${VERCEL}` })).status).toBe(200);
    expect((await call(daily.POST, "POST", { "x-cron-secret": MAINT })).status).toBe(200);
    expect((await call(daily.POST, "POST", { "x-cron-secret": SMS })).status).toBe(401);
    expect(run).toHaveBeenCalledTimes(2);
  });
});
