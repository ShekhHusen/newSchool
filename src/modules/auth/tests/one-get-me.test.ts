import { NextRequest } from "next/server";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { Role } from "@/lib/roles";
import { testSession } from "@/test/session";
import { decideApiGuard, type GuardOptions } from "../api-guard-decision";
import { AUTH_MESSAGES } from "../messages";
import { API_MUST_CHANGE_ALLOWED, API_TWO_FACTOR_ALLOWED, decideApiRoute, decideRoute, type TwoFactorState } from "../route-decision";
import type { SessionState } from "../session-limits";

/*
 * D-161 (Option A): one get_me() per API request. The guard now does what the middleware
 * and the guard did together; for every state the answer (status and message), the idle
 * clock and the end of the session must be exactly what they were.
 */

// ---------------------------------------------------------------------------
// The old path: the middleware's decideRoute(), then the old requireApiUser() rules.
// ---------------------------------------------------------------------------
type Me = { roles: Role[]; mustChangePassword: boolean; twoFactor: TwoFactorState };
type Outcome = { status: number; message: string | null; touch: boolean; endSession: boolean };
type OldOptions = { roles?: readonly Role[]; allowMustChangePassword?: boolean; allowTwoFactorPending?: boolean } | null;

function oldOutcome(path: string, me: Me | null, session: SessionState, prefetch: boolean, guard: OldOptions): Outcome {
  const decision = decideRoute({ path, signedIn: true, session, me, canOpen: true });
  if (decision.kind === "end-session") return { status: 401, message: AUTH_MESSAGES.sessionExpired, touch: false, endSession: true };
  if (decision.kind === "api-error") return { status: decision.status, message: decision.message, touch: false, endSession: false };
  if (decision.kind !== "next") throw new Error(`unexpected ${decision.kind} for an API`);
  const touch = decision.touch && !prefetch;
  if (!guard || !me) return { status: 200, message: null, touch, endSession: false };
  // The guard before D-161 (src/modules/auth/server/guard.ts at 2f82f37).
  const twoFactor = me.twoFactor ?? "ok";
  const passwordFirst = twoFactor === "enroll" && me.mustChangePassword && guard.allowMustChangePassword;
  if (twoFactor !== "ok" && !guard.allowTwoFactorPending && !passwordFirst) {
    return { status: 403, message: AUTH_MESSAGES.twoFactorFirst, touch, endSession: false };
  }
  if (me.mustChangePassword && !guard.allowMustChangePassword) {
    return { status: 403, message: AUTH_MESSAGES.passwordChangeFirst, touch, endSession: false };
  }
  if (guard.roles && !guard.roles.some((role) => me.roles.includes(role))) {
    return { status: 403, message: "You do not have permission for this.", touch, endSession: false };
  }
  return { status: 200, message: null, touch, endSession: false };
}

function newOutcome(me: Me | null, session: SessionState, prefetch: boolean, options: GuardOptions): Outcome {
  const decision = decideApiGuard({ me, session, options, prefetch });
  if (decision.kind === "ok") return { status: 200, message: null, touch: decision.touch, endSession: false };
  return { status: decision.status, message: decision.message, touch: decision.touch, endSession: decision.endSession };
}

const on = (path: string, list: readonly string[]) => list.some((entry) => path === entry || path.startsWith(`${entry}/`));
const openWhile = (path: string) => ({ twoFactor: on(path, API_TWO_FACTOR_ALLOWED), passwordChange: on(path, API_MUST_CHANGE_ALLOWED) });

/** The real guards: path, the guard before D-161 (null = none), and the guard now. */
const ROUTES: { path: string; before: OldOptions; now: GuardOptions }[] = [
  { path: "/api/v1/students", before: { roles: ["owner", "manager"] }, now: { roles: ["owner", "manager"] } },
  { path: "/api/v1/attendance/students", before: {}, now: {} },
  { path: "/api/v1/me", before: { allowMustChangePassword: true }, now: { allowMustChangePassword: true, openWhile: openWhile("/api/v1/me") } },
  { path: "/api/v1/me/offline-pack", before: {}, now: { openWhile: openWhile("/api/v1/me/offline-pack") } },
  { path: "/api/v1/auth/change-password", before: { allowMustChangePassword: true }, now: { allowMustChangePassword: true, openWhile: openWhile("/api/v1/auth/change-password") } },
  { path: "/api/v1/auth/heartbeat", before: null, now: { allowMustChangePassword: true, allowTwoFactorPending: true, openWhile: openWhile("/api/v1/auth/heartbeat") } },
  { path: "/api/v1/auth/two-factor", before: { allowTwoFactorPending: true, allowMustChangePassword: true }, now: { allowTwoFactorPending: true, allowMustChangePassword: true, openWhile: openWhile("/api/v1/auth/two-factor") } },
  { path: "/api/v1/auth/two-factor/enroll", before: { allowTwoFactorPending: true }, now: { allowTwoFactorPending: true, openWhile: openWhile("/api/v1/auth/two-factor/enroll") } },
];

const MES: (Me | null)[] = [null];
for (const roles of [["owner"], ["teacher"]] as Role[][]) {
  for (const mustChangePassword of [false, true]) {
    for (const twoFactor of ["ok", "enroll", "verify"] as TwoFactorState[]) MES.push({ roles, mustChangePassword, twoFactor });
  }
}
const SESSIONS: SessionState[] = ["ok", "idle", "expired", "missing"];

describe("D-161 parity: the guard alone = the middleware + the old guard", () => {
  it("same status, message, idle clock and end of session in every state of every kind of route", () => {
    let cases = 0;
    const different: string[] = [];
    for (const route of ROUTES) {
      for (const me of MES) {
        for (const session of SESSIONS) {
          for (const prefetch of [false, true]) {
            cases += 1;
            const before = oldOutcome(route.path, me, session, prefetch, route.before);
            const now = newOutcome(me, session, prefetch, route.now);
            if (JSON.stringify(before) !== JSON.stringify(now)) {
              different.push(`${route.path} ${JSON.stringify({ me, session, prefetch })}: was ${JSON.stringify(before)}, now ${JSON.stringify(now)}`);
            }
          }
        }
      }
    }
    expect(different).toEqual([]);
    expect(cases).toBe(ROUTES.length * MES.length * SESSIONS.length * 2);
  });

  it("the idle clock: every request that passes the session, two-factor and password checks moves it, as before", () => {
    const user: Me = { roles: ["teacher"], mustChangePassword: false, twoFactor: "ok" };
    expect(newOutcome(user, "ok", false, {}).touch).toBe(true);
    expect(newOutcome(user, "ok", false, { roles: ["owner"] })).toEqual({ status: 403, message: "You do not have permission for this.", touch: true, endSession: false });
    expect(newOutcome(user, "ok", true, {}).touch).toBe(false); // router prefetch
    expect(newOutcome(user, "idle", false, {}).touch).toBe(false);
    expect(newOutcome({ ...user, twoFactor: "verify" }, "ok", false, {}).touch).toBe(false);
  });

  it("the middleware's API decision: public and dev pass, signed out 401, signed in goes to the guard", () => {
    expect(decideApiRoute({ path: "/api/v1/auth/login", signedIn: false })).toEqual({ kind: "next", touch: false });
    expect(decideApiRoute({ path: "/api/health", signedIn: false })).toEqual({ kind: "next", touch: false });
    expect(decideApiRoute({ path: "/api/v1/portal/me", signedIn: false })).toEqual({ kind: "next", touch: false });
    expect(decideApiRoute({ path: "/api/dev/echo", signedIn: false })).toEqual({ kind: "next", touch: false });
    expect(decideApiRoute({ path: "/api/v1/students", signedIn: false })).toMatchObject({ kind: "api-error", status: 401 });
    expect(decideApiRoute({ path: "/api/v1/students", signedIn: true })).toEqual({ kind: "next", touch: false });
  });
});

// ---------------------------------------------------------------------------
// The guard with the school's settings, and the middleware on APIs and pages.
// ---------------------------------------------------------------------------
const state = vi.hoisted(() => ({ me: null as unknown, fetches: 0, signOuts: 0 }));
vi.mock("@/modules/auth/server/me", () => ({
  fetchMe: async () => {
    state.fetches += 1;
    return state.me;
  },
}));
vi.mock("@/lib/supabase/server", () => ({
  createServerSupabase: async () => ({ auth: { signOut: async () => { state.signOuts += 1; return { error: null }; } } }),
}));
vi.mock("@supabase/ssr", () => ({
  createServerClient: () => ({
    auth: {
      getClaims: async () => ({ data: state.me ? { claims: { sub: "u1" } } : null, error: null }),
      signOut: async () => ({ error: null }),
    },
  }),
}));

const ME = {
  userId: "6f1f6c3e-0000-4000-8000-00000000bb01",
  username: "teacher",
  fullName: "Fake Teacher",
  email: null,
  mustChangePassword: false,
  twoFactor: "ok",
  roles: ["teacher"],
  school: { id: "6f1f6c3e-0000-4000-8000-00000000bb02", name: "Fake School" },
  settings: { session_idle_minutes: 15 },
  isWarden: false,
  isHealthStaff: false,
};

describe("the guard: one get_me, the school's session limits", () => {
  beforeEach(() => {
    state.me = { ...ME };
    state.fetches = 0;
    state.signOuts = 0;
    testSession.reset();
  });

  it("calls get_me once and moves the idle clock on a good request", async () => {
    const { requireApiUser } = await import("../server/guard");
    expect((await requireApiUser()).me).toBeTruthy();
    expect(state.fetches).toBe(1);
    expect(testSession.touched).toBe(1);
    expect(testSession.cleared).toBe(0);
  });

  it("the school's shorter idle limit (15 min) ends the session: 401, sign out, cookies deleted, clock not moved", async () => {
    const { requireApiUser } = await import("../server/guard");
    const twentyMinutesAgo = String(Date.now() - 20 * 60_000);
    testSession.set({ startedAt: twentyMinutesAgo, lastSeenAt: twentyMinutesAgo, prefetch: false });
    const result = await requireApiUser();
    expect(result.response?.status).toBe(401);
    expect(state.signOuts).toBe(1);
    expect(testSession.cleared).toBe(1);
    expect(testSession.touched).toBe(0);
    // with the default 60 minutes the same session was still good
    state.me = { ...ME, settings: {} };
    testSession.reset();
    testSession.set({ startedAt: twentyMinutesAgo, lastSeenAt: twentyMinutesAgo, prefetch: false });
    expect((await requireApiUser()).me).toBeTruthy();
  });

  it("past the 12-hour limit, without the session cookies, or an inactive account (get_me null): 401 and the session ends", async () => {
    const { requireApiUser } = await import("../server/guard");
    const thirteenHoursAgo = String(Date.now() - 13 * 3_600_000);
    testSession.set({ startedAt: thirteenHoursAgo, lastSeenAt: String(Date.now()), prefetch: false });
    expect((await requireApiUser()).response?.status).toBe(401);
    testSession.set({ prefetch: false });
    expect((await requireApiUser()).response?.status).toBe(401);
    testSession.set(null);
    state.me = null;
    expect((await requireApiUser()).response?.status).toBe(401);
    expect(state.signOuts).toBe(3);
    expect(testSession.cleared).toBe(3);
  });
});

describe("the middleware after D-161", () => {
  const before = { ...process.env };
  beforeEach(() => {
    process.env.NEXT_PUBLIC_SUPABASE_URL = "https://demo-ref.supabase.co";
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY = "test-anon-key";
    state.me = { ...ME };
    state.fetches = 0;
  });
  afterEach(() => {
    process.env = { ...before };
  });
  const request = (path: string, init: { method?: string; headers?: Record<string, string> } = {}) => {
    const now = String(Date.now());
    return new NextRequest(`http://localhost${path}`, {
      method: init.method ?? "GET",
      headers: { cookie: `sf_session_started=${now}; sf_session_seen=${now}`, ...(init.headers ?? {}) },
    });
  };

  it("APIs: no get_me, no idle clock; CSRF 403 and signed-out 401 as before", async () => {
    const { middleware } = await import("@/middleware");
    const passed = await middleware(request("/api/v1/students"));
    expect(state.fetches).toBe(0);
    expect(passed.headers.get("x-middleware-next")).toBe("1");
    expect(passed.cookies.get("sf_session_seen")).toBeUndefined();
    const crossSite = await middleware(request("/api/v1/students", { method: "POST", headers: { "sec-fetch-site": "cross-site" } }));
    expect(crossSite.status).toBe(403);
    state.me = null;
    expect((await middleware(request("/api/v1/students"))).status).toBe(401);
    expect(state.fetches).toBe(0);
  });

  it("pages: get_me once and the same redirects (two-factor, password change, 403, idle)", async () => {
    const { middleware } = await import("@/middleware");
    const page = await middleware(request("/admin/sms"));
    expect(state.fetches).toBe(1);
    expect(page.status).toBe(403); // SMS Settings: Owner only (module access)
    state.me = { ...ME, twoFactor: "verify" };
    expect((await middleware(request("/attendance"))).headers.get("location")).toMatch(/\/two-factor$/);
    state.me = { ...ME, mustChangePassword: true };
    expect((await middleware(request("/attendance"))).headers.get("location")).toMatch(/\/change-password$/);
    state.me = { ...ME };
    const old = String(Date.now() - 3 * 3_600_000);
    const idle = await middleware(
      new NextRequest("http://localhost/attendance", { headers: { cookie: `sf_session_started=${old}; sf_session_seen=${old}` } }),
    );
    expect(idle.headers.get("location")).toMatch(/\/login\?reason=idle$/);
    expect(state.fetches).toBe(4);
  });
});
