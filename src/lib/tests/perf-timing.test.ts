import { NextRequest } from "next/server";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { currentTimings, timed, withRequestTimings } from "@/lib/perf/request-timing";
import {
  formatServerTiming,
  mergeServerTiming,
  metricName,
  perfTimingOn,
  supabaseStep,
} from "@/lib/perf/server-timing";

/*
 * Speed measuring (PERF_TIMING=1, default off): the Server-Timing header carries step
 * names and milliseconds only; with the switch off nothing is measured or added; the
 * middleware's decision is the same either way and nothing travels from the middleware
 * to the route as a request header.
 */
const SUPABASE = "https://demo-ref.supabase.co";
const USER_ID = "6f1f6c3e-0000-4000-8000-0000000000f1";

describe("switch", () => {
  it("is on only for PERF_TIMING=1", () => {
    expect(perfTimingOn({})).toBe(false);
    expect(perfTimingOn({ PERF_TIMING: "0" })).toBe(false);
    expect(perfTimingOn({ PERF_TIMING: "true" })).toBe(false);
    expect(perfTimingOn({ PERF_TIMING: "1" })).toBe(true);
  });
});

describe("header text", () => {
  it("keeps names to safe characters and rounds to 0.1 ms", () => {
    expect(metricName("db.get_me")).toBe("db.get_me");
    expect(metricName('a b;c="x"')).toBe("a_b_c__x_");
    expect(metricName("")).toBe("step");
    expect(formatServerTiming([])).toBeNull();
    expect(formatServerTiming([{ name: "db.get_me", dur: 12.345 }, { name: "total", dur: -1 }])).toBe(
      "db.get_me;dur=12.3, total;dur=0",
    );
  });

  it("caps the number of entries", () => {
    const many = Array.from({ length: 45 }, (_, i) => ({ name: `s${i}`, dur: 1 }));
    const header = formatServerTiming(many, 40)!;
    expect(header.split(", ")).toHaveLength(41);
    expect(header).toContain('more;desc="5 steps"');
  });

  it("names a Supabase call by its function or table only: no id, filter or token", () => {
    expect(supabaseStep(`${SUPABASE}/rest/v1/rpc/get_me`, SUPABASE)).toBe("db.get_me");
    expect(supabaseStep(`${SUPABASE}/rest/v1/rpc/list_students?select=*&q=Asha`, SUPABASE)).toBe("db.list_students");
    expect(supabaseStep(`${SUPABASE}/rest/v1/profiles?user_id=eq.${USER_ID}`, SUPABASE)).toBe("db.table.profiles");
    expect(supabaseStep(`${SUPABASE}/auth/v1/user`, SUPABASE)).toBe("auth.user");
    expect(supabaseStep(`${SUPABASE}/auth/v1/admin/users/${USER_ID}`, SUPABASE)).toBe("auth.admin");
    expect(supabaseStep(`${SUPABASE}/storage/v1/object/x`, SUPABASE)).toBe("supabase.other");
    expect(supabaseStep("https://other.example/rest/v1/rpc/get_me", SUPABASE)).toBeNull();
    expect(supabaseStep(`${SUPABASE}/rest/v1/rpc/get_me`, "")).toBeNull();
  });

  it("joins the middleware's part and the server's part", () => {
    expect(mergeServerTiming("mw.total;dur=3", "total;dur=9")).toBe("mw.total;dur=3, total;dur=9");
    expect(mergeServerTiming(undefined, "total;dur=9")).toBe("total;dur=9");
    expect(mergeServerTiming(" ", null)).toBeNull();
  });
});

describe("timed()", () => {
  it("switch off (no request store): just runs the work, answer and error unchanged", async () => {
    expect(currentTimings()).toBeUndefined();
    expect(await timed("x", () => 7)).toBe(7);
    await expect(timed("x", async () => Promise.reject(new Error("boom")))).rejects.toThrow("boom");
    expect(currentTimings()).toBeUndefined();
  });

  it("inside a request: records each step, also a failed one, per request", async () => {
    const one = withRequestTimings(async () => {
      await timed("a", () => new Promise((r) => setTimeout(r, 5)));
      await timed("b", async () => Promise.reject(new Error("no"))).catch(() => undefined);
      return currentTimings()!.entries.map((entry) => entry.name);
    });
    const two = withRequestTimings(async () => {
      await timed("c", () => 1);
      return currentTimings()!.entries.map((entry) => entry.name);
    });
    expect(await one).toEqual(["a", "b"]);
    expect(await two).toEqual(["c"]);
  });
});

// ---------------------------------------------------------------------------
// The middleware with the switch off and on (Supabase and get_me are test doubles).
// ---------------------------------------------------------------------------
const me = {
  userId: USER_ID,
  username: "accountant",
  fullName: "Fake Accountant",
  email: null,
  mustChangePassword: false,
  twoFactor: "ok",
  roles: ["accountant"],
  school: { id: "6f1f6c3e-0000-4000-8000-0000000000f2", name: "Fake School" },
  settings: {},
  isWarden: false,
  isHealthStaff: false,
};
vi.mock("@supabase/ssr", () => ({
  createServerClient: () => ({
    auth: {
      getClaims: async () => ({ data: { claims: { sub: USER_ID } }, error: null }),
      signOut: async () => ({ error: null }),
    },
  }),
}));
vi.mock("@/modules/auth/server/me", () => ({ fetchMe: async () => me }));

describe("middleware", () => {
  const before = { ...process.env };
  beforeEach(() => {
    process.env.NEXT_PUBLIC_SUPABASE_URL = SUPABASE;
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY = "test-anon-key";
  });
  afterEach(() => {
    process.env = { ...before };
  });

  const request = (path: string) => {
    const now = String(Date.now());
    return new NextRequest(`http://localhost${path}`, {
      headers: { cookie: `sf_session_started=${now}; sf_session_seen=${now}` },
    });
  };

  it("off: no Server-Timing; on: only mw.* names and ms; the same decision; nothing sent on to the route", async () => {
    const { middleware } = await import("@/middleware");
    delete process.env.PERF_TIMING;
    const off = await middleware(request("/api/v1/students"));
    process.env.PERF_TIMING = "1";
    const on = await middleware(request("/api/v1/students"));

    expect(off.headers.get("server-timing")).toBeNull();
    const header = on.headers.get("server-timing")!;
    // D-161: on an API the middleware checks the sign-in only (the guard runs get_me).
    expect(header).toMatch(/^mw\.claims;dur=[\d.]+, mw\.total;dur=[\d.]+$/);
    expect(header).not.toContain(USER_ID);
    expect(on.status).toBe(off.status);
    // The route gets no timing (or any new) request header from the middleware.
    const sentOn = (on.headers.get("x-middleware-override-headers") ?? "").split(",");
    const sentOff = (off.headers.get("x-middleware-override-headers") ?? "").split(",");
    expect(sentOn).toEqual(sentOff);
    expect(sentOn).not.toContain("server-timing");
    expect(on.headers.get("x-middleware-request-server-timing")).toBeNull();
  });

  it("a page: mw.claims, mw.get_me and mw.total", async () => {
    const { middleware } = await import("@/middleware");
    process.env.PERF_TIMING = "1";
    const page = await middleware(request("/people/students"));
    expect(page.headers.get("server-timing")).toMatch(
      /^mw\.claims;dur=[\d.]+, mw\.get_me;dur=[\d.]+, mw\.total;dur=[\d.]+$/,
    );
  });

  it("a page of another role is 403 the same way with the switch on", async () => {
    const { middleware } = await import("@/middleware");
    delete process.env.PERF_TIMING;
    const off = await middleware(request("/admin/sms"));
    process.env.PERF_TIMING = "1";
    const on = await middleware(request("/admin/sms"));
    expect(off.status).toBe(403); // SMS Settings: Owner only
    expect(on.status).toBe(403);
    expect(on.headers.get("x-middleware-rewrite")).toBe(off.headers.get("x-middleware-rewrite"));
  });
});
