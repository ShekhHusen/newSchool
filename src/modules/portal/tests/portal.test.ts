import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { NextRequest } from "next/server";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { MESSAGES, PORTAL_COOKIE } from "../schemas";
import { newOtp, newSessionToken, otpHash, tokenHash } from "../server/crypto";

// Fake values only.
const APP_SECRET = Buffer.alloc(32, 5).toString("base64");

const state = vi.hoisted(() => ({
  calls: [] as { fn: string; args: Record<string, unknown> }[],
  answer: {} as Record<string, unknown>,
  error: null as { code: string; message: string } | null,
}));

vi.mock("@/lib/supabase/admin", () => ({
  createAdminSupabase: () => ({
    rpc: async (fn: string, args: Record<string, unknown>) => {
      state.calls.push({ fn, args });
      if (state.error) return { data: null, error: state.error };
      return { data: state.answer[fn] ?? null, error: null };
    },
  }),
}));
// Staff guard: no staff session in these requests.
vi.mock("@/modules/auth/server/me", () => ({ fetchMe: async () => null }));
vi.mock("@/lib/supabase/server", () => ({ createServerSupabase: async () => ({}) }));

const logged: string[] = [];
beforeEach(() => {
  vi.stubEnv("TRUSTED_PROXY", "nginx");
  vi.stubEnv("SMS_ENCRYPTION_KEY", APP_SECRET);
  state.calls = [];
  state.answer = {};
  state.error = null;
  logged.length = 0;
  for (const level of ["log", "info", "warn", "error"] as const) {
    vi.spyOn(console, level).mockImplementation((...parts: unknown[]) => {
      logged.push(parts.map(String).join(" "));
    });
  }
});
afterEach(() => {
  vi.restoreAllMocks();
  vi.unstubAllEnvs();
});

const post = (url: string, body: unknown, headers: Record<string, string> = {}) =>
  new NextRequest(`http://localhost${url}`, {
    method: "POST",
    body: JSON.stringify(body),
    headers: { "content-type": "application/json", "x-forwarded-for": "10.1.1.1", ...headers },
  });
const get = (url: string, cookie?: string) =>
  new NextRequest(`http://localhost${url}`, { headers: cookie ? { cookie } : {} });

describe("portal secrets", () => {
  it("6-digit codes; the stored HMAC depends on school, number and code and never holds the code", () => {
    for (let i = 0; i < 50; i += 1) expect(newOtp()).toMatch(/^\d{6}$/);
    const hash = otpHash("test-p", "9811111111", "123456");
    expect(hash).toMatch(/^[0-9a-f]{64}$/);
    expect(hash).not.toContain("123456");
    expect(otpHash("test-p", "9811111111", "123456")).toBe(hash);
    expect(otpHash("test-q", "9811111111", "123456")).not.toBe(hash);
    expect(otpHash("test-p", "9822222222", "123456")).not.toBe(hash);
    expect(otpHash("test-p", "9811111111", "123457")).not.toBe(hash);
  });
  it("session token: 32 random bytes, only the SHA-256 goes to the database", () => {
    const token = newSessionToken();
    expect(token).toMatch(/^[A-Za-z0-9_-]{43}$/);
    expect(tokenHash(token)).toMatch(/^[0-9a-f]{64}$/);
    expect(newSessionToken()).not.toBe(token);
  });
});

describe("OTP request: one answer, the code only in the SMS", () => {
  it("registered and unknown numbers get the same answer; the code is never in it or a log", async () => {
    const route = await import("@/app/api/v1/portal/otp/request/route");
    state.answer.portal_otp_request = "sent";
    const first = await route.POST(
      post("/api/v1/portal/otp/request", { school: "test-p", phone: "9811111111" }),
    );
    const second = await route.POST(
      post("/api/v1/portal/otp/request", { school: "test-p", phone: "9833333333" }),
    );
    const [a, b] = [await first.text(), await second.text()];
    expect(first.status).toBe(200);
    expect(a).toBe(b);
    expect(JSON.parse(a).data.message).toBe(MESSAGES.sent);
    const body = String(state.calls[0]?.args.p_sms_body);
    const code = /(\d{6})/.exec(body)?.[1] ?? "";
    expect(code).toMatch(/^\d{6}$/);
    expect(state.calls[0]?.args.p_code_hash).toBe(otpHash("test-p", "9811111111", code));
    expect(a).not.toContain(code);
    expect(logged.join("\n")).not.toContain(code);
    expect(state.calls[0]?.args.p_ip).toBe("10.1.1.1");
  });
  it("in production the MOCK provider may not serve portal logins (T5.4)", async () => {
    const request = await import("@/app/api/v1/portal/otp/request/route");
    const verify = await import("@/app/api/v1/portal/otp/verify/route");
    state.answer.portal_otp_request = "sent";
    state.answer.portal_otp_verify = { status: "invalid" };
    await request.POST(
      post("/api/v1/portal/otp/request", { school: "test-p", phone: "9811111111" }),
    );
    vi.stubEnv("NODE_ENV", "production");
    await request.POST(
      post("/api/v1/portal/otp/request", { school: "test-p", phone: "9811111111" }),
    );
    await verify.POST(
      post("/api/v1/portal/otp/verify", { school: "test-p", phone: "9811111111", code: "123456" }),
    );
    expect(state.calls.map((call) => call.args.p_allow_mock)).toEqual([true, false, false]);
  });

  it("rate limited → 429; portal or SMS off → 503 'Portal is not available'", async () => {
    const route = await import("@/app/api/v1/portal/otp/request/route");
    state.answer.portal_otp_request = "rate_limited";
    expect(
      (
        await route.POST(
          post("/api/v1/portal/otp/request", { school: "test-p", phone: "9811111111" }),
        )
      ).status,
    ).toBe(429);
    state.answer.portal_otp_request = "unavailable";
    const off = await route.POST(
      post("/api/v1/portal/otp/request", { school: "test-p", phone: "9811111111" }),
    );
    expect(off.status).toBe(503);
    expect(await off.text()).toContain(MESSAGES.unavailable);
  });
  it("no encryption key on the server → unavailable and nothing is sent to the database", async () => {
    vi.stubEnv("SMS_ENCRYPTION_KEY", "");
    const route = await import("@/app/api/v1/portal/otp/request/route");
    const off = await route.POST(
      post("/api/v1/portal/otp/request", { school: "test-p", phone: "9811111111" }),
    );
    expect(off.status).toBe(503);
    expect(state.calls).toHaveLength(0);
  });
  it("refuses a non-JSON post (cross-site form) and a bad number before the database", async () => {
    const route = await import("@/app/api/v1/portal/otp/request/route");
    const form = new NextRequest("http://localhost/api/v1/portal/otp/request", {
      method: "POST",
      body: "school=test-p&phone=9811111111",
      headers: { "content-type": "application/x-www-form-urlencoded" },
    });
    expect((await route.POST(form)).status).toBe(422);
    expect(
      (
        await route.POST(
          post("/api/v1/portal/otp/request", { school: "test-p", phone: "061-555555" }),
        )
      ).status,
    ).toBe(422);
    expect(state.calls).toHaveLength(0);
  });
});

describe("OTP verify and the portal cookie", () => {
  it("a right code sets an httpOnly, SameSite=Strict cookie; only the token hash reaches the database", async () => {
    const route = await import("@/app/api/v1/portal/otp/verify/route");
    state.answer.portal_otp_verify = { status: "ok", max_age_seconds: 1800 };
    const answer = await route.POST(
      post("/api/v1/portal/otp/verify", { school: "test-p", phone: "9811111111", code: "123456" }),
    );
    expect(answer.status).toBe(200);
    const cookie = answer.headers.get("set-cookie") ?? "";
    expect(cookie).toContain(`${PORTAL_COOKIE}=`);
    expect(cookie.toLowerCase()).toContain("httponly");
    expect(cookie.toLowerCase()).toContain("samesite=strict");
    expect(cookie).toContain("Max-Age=1800");
    const token = /sf_portal=([^;]+)/.exec(cookie)?.[1] ?? "";
    expect(state.calls[0]?.args.p_token_hash).toBe(tokenHash(token));
    expect(JSON.stringify(state.calls)).not.toContain(token);
    expect(JSON.stringify(state.calls)).not.toContain("123456");
    expect(await answer.text()).not.toContain(token);
  });
  it("wrong code → 401 with one message, no cookie", async () => {
    const route = await import("@/app/api/v1/portal/otp/verify/route");
    state.answer.portal_otp_verify = { status: "invalid" };
    const answer = await route.POST(
      post("/api/v1/portal/otp/verify", { school: "test-p", phone: "9811111111", code: "000000" }),
    );
    expect(answer.status).toBe(401);
    expect(await answer.text()).toContain(MESSAGES.invalid);
    expect(answer.headers.get("set-cookie")).toBeNull();
  });
});

describe("portal and staff sessions never cross", () => {
  const token = newSessionToken();
  it("portal reads need the portal cookie; a staff session cookie is not enough", async () => {
    const me = await import("@/app/api/v1/portal/me/route");
    const dues = await import("@/app/api/v1/portal/dues/route");
    const staffCookie = "sb-fake-auth-token=fake-staff-session";
    expect((await me.GET(get("/api/v1/portal/me"))).status).toBe(401);
    expect((await me.GET(get("/api/v1/portal/me", staffCookie))).status).toBe(401);
    expect((await dues.GET(get("/api/v1/portal/dues", staffCookie))).status).toBe(401);
    expect(state.calls).toHaveLength(0);
  });
  it("the portal cookie is passed as a hash; an ended session clears the cookie", async () => {
    const me = await import("@/app/api/v1/portal/me/route");
    state.answer.portal_me = { children: [] };
    expect((await me.GET(get("/api/v1/portal/me", `${PORTAL_COOKIE}=${token}`))).status).toBe(200);
    expect(state.calls[0]?.args).toEqual({ p_token_hash: tokenHash(token) });
    state.error = { code: "28000", message: "PORTAL_SESSION: ended" };
    const ended = await me.GET(get("/api/v1/portal/me", `${PORTAL_COOKIE}=${token}`));
    expect(ended.status).toBe(401);
    expect(ended.headers.get("set-cookie")).toContain("Max-Age=0");
  });
  it("another family's child → 404, a part switched off → 403", async () => {
    const dues = await import("@/app/api/v1/portal/dues/route");
    state.error = { code: "P0002", message: "this student was not found" };
    const other = "6f1f6c3e-0000-4000-8000-000000000099";
    expect(
      (await dues.GET(get(`/api/v1/portal/dues?studentId=${other}`, `${PORTAL_COOKIE}=${token}`)))
        .status,
    ).toBe(404);
    state.error = { code: "P0001", message: "PORTAL_SECTION_OFF: off" };
    expect((await dues.GET(get("/api/v1/portal/dues", `${PORTAL_COOKIE}=${token}`))).status).toBe(
      403,
    );
  });
  it("staff routes refuse a request that carries only the portal cookie", async () => {
    const sms = await import("@/app/api/v1/sms/status/route");
    const settings = await import("@/app/api/v1/portal-settings/route");
    const cookie = `${PORTAL_COOKIE}=${token}`;
    expect((await sms.GET(get("/api/v1/sms/status", cookie))).status).toBe(401);
    expect((await settings.GET(get("/api/v1/portal-settings", cookie))).status).toBe(401);
    expect(state.calls).toHaveLength(0);
  });
  it("only the portal code reads the portal cookie", () => {
    const readers: string[] = [];
    const walk = (dir: string) => {
      for (const name of readdirSync(dir)) {
        // Forward slashes on every OS (Windows gives backslashes), so the filters below hold there too.
        const path = join(dir, name).replace(/\\/g, "/");
        if (statSync(path).isDirectory()) walk(path);
        else if (/\.(ts|tsx)$/.test(name) && !path.includes("/tests/")) {
          if (/PORTAL_COOKIE|sf_portal/.test(readFileSync(path, "utf8"))) readers.push(path);
        }
      }
    };
    walk(join(process.cwd(), "src"));
    expect(readers.length).toBeGreaterThan(0);
    expect(
      readers.every((path) => path.includes("modules/portal/") || path.includes("api/v1/portal/")),
    ).toBe(true);
  });
});
