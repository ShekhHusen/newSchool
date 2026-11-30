import { readdirSync, statSync } from "node:fs";
import { join, resolve } from "node:path";
import { NextRequest } from "next/server";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { requireApiUser } from "@/modules/auth/server/guard";
import { API_MUST_CHANGE_ALLOWED, API_TWO_FACTOR_ALLOWED } from "@/modules/auth/route-decision";
import { testSession } from "@/test/session";
import { OTHER, PUBLIC } from "./api-route-lists";

/*
 * D-161 (Option A): the middleware no longer checks the session, two-factor or the
 * password change on /api/*, so every staff API handler must refuse by itself, before it
 * touches the database. This sweep calls EVERY exported handler of every staff route (not
 * the public / portal / secret / development ones of api-route-lists.ts) in four states:
 *   signed out → 401 · two-factor pending → 403 · password change pending → 403 · idle → 401
 * and fails on any other answer or on any database call (the Supabase clients below throw
 * and count). The routes on the middleware's allow lists may pass the matching state.
 * It also checks that each route's `openWhile` equals its path being on those lists.
 */
const calls = vi.hoisted(() => ({ db: 0, me: null as unknown, options: [] as unknown[] }));

vi.mock("@/modules/auth/server/me", () => ({ fetchMe: async () => calls.me }));
vi.mock("@/lib/supabase/server", () => ({ createServerSupabase: async () => dbDouble() }));
vi.mock("@/lib/supabase/admin", () => ({ createAdminSupabase: () => dbDouble() }));
vi.mock("@/modules/auth/api-guard-decision", async (importOriginal) => {
  const real = await importOriginal<typeof import("@/modules/auth/api-guard-decision")>();
  return {
    ...real,
    decideApiGuard: (input: Parameters<typeof real.decideApiGuard>[0]) => {
      calls.options.push(input.options);
      return real.decideApiGuard(input);
    },
  };
});

/** Any database use counts and throws; only signing out (no data) is allowed. */
function dbDouble(): unknown {
  return new Proxy(
    {},
    {
      get(_target, key) {
        if (key === "then") return undefined;
        if (key === "auth") return { signOut: async () => ({ error: null }) };
        return () => {
          calls.db += 1;
          throw new Error(`database used before the guard (${String(key)})`);
        };
      },
    },
  );
}

const ME = {
  userId: "6f1f6c3e-0000-4000-8000-00000000aa01",
  username: "owner",
  fullName: "Fake Owner",
  email: null,
  mustChangePassword: false,
  twoFactor: "ok",
  roles: ["owner", "manager", "accountant", "teacher"],
  school: { id: "6f1f6c3e-0000-4000-8000-00000000aa02", name: "Fake School" },
  settings: {},
  isWarden: true,
  isHealthStaff: true,
};
const ID = "6f1f6c3e-0000-4000-8000-00000000aa03";
type State = "signed out" | "two-factor pending" | "password pending" | "idle";
const STATES: { state: State; status: number }[] = [
  { state: "signed out", status: 401 },
  { state: "two-factor pending", status: 403 },
  { state: "password pending", status: 403 },
  { state: "idle", status: 401 },
];

function enter(state: State) {
  testSession.reset();
  calls.db = 0;
  calls.options = [];
  calls.me = { ...ME };
  if (state === "signed out") calls.me = null;
  if (state === "two-factor pending") calls.me = { ...ME, twoFactor: "verify" };
  if (state === "password pending") calls.me = { ...ME, mustChangePassword: true };
  if (state === "idle") {
    const old = String(Date.now() - 3 * 3_600_000); // 3 hours without activity (limit 60 min)
    testSession.set({ startedAt: old, lastSeenAt: old, prefetch: false });
  }
}

const API = "src/app/api";
function walk(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    return statSync(path).isDirectory() ? walk(path) : name === "route.ts" ? [path.replace(/\\/g, "/")] : [];
  });
}
const relative = (file: string) => file.slice(API.length + 1);
/** The URL path of a route file (dynamic parts filled in). */
const urlPath = (file: string) =>
  `/api/${relative(file).replace(/\/route\.ts$/, "").replace(/\[\.\.\.[^\]]+\]/g, "x").replace(/\[[^\]]+\]/g, ID)}`;
const onList = (path: string, list: readonly string[]) =>
  list.some((entry) => path === entry || path.startsWith(`${entry}/`));

const staff = walk(API).filter((file) => !OTHER[relative(file)] && !PUBLIC[relative(file)]);
const METHODS = ["GET", "POST", "PUT", "PATCH", "DELETE"] as const;

type Handler = (request: NextRequest, context: { params: Promise<Record<string, string>> }) => Promise<Response>;

/** Calls one handler in one state; the answer's status and how many database calls ran. */
async function call(handler: Handler, method: string, path: string, state: State) {
  enter(state);
  const request = new NextRequest(`http://localhost${path}`, {
    method,
    headers: { "content-type": "application/json" },
    body: method === "GET" || method === "DELETE" ? undefined : "{}",
  });
  const params = Promise.resolve(new Proxy({}, { get: () => ID }) as Record<string, string>);
  let status: number | string;
  try {
    status = (await handler(request, { params })).status;
  } catch (cause) {
    status = `threw: ${cause instanceof Error ? cause.message : String(cause)}`;
  }
  return { status, db: calls.db, options: [...calls.options] as { openWhile?: { twoFactor?: boolean; passwordChange?: boolean }; allowTwoFactorPending?: boolean; allowMustChangePassword?: boolean }[] };
}

/** May this route pass this state? (the middleware's allow lists, unchanged) */
function mayPass(path: string, state: State) {
  if (state === "two-factor pending") return onList(path, API_TWO_FACTOR_ALLOWED);
  if (state === "password pending") return onList(path, API_MUST_CHANGE_ALLOWED);
  return false;
}

/** The problems of one handler in one state ([] = refused in time). */
async function problems(handler: Handler, method: string, path: string, state: State, want: number) {
  const out = await call(handler, method, path, state);
  if (mayPass(path, state)) return [];
  const found: string[] = [];
  if (out.status !== want) found.push(`${method} ${path} [${state}]: ${out.status}, want ${want}`);
  if (out.db > 0) found.push(`${method} ${path} [${state}]: ${out.db} database call(s) before refusing`);
  return found;
}

beforeEach(() => testSession.reset());

describe("D-161 runtime sweep of every staff API handler", () => {
  it("finds the routes (300+ files, 400+ handlers)", async () => {
    let count = 0;
    for (const file of staff) {
      const routeModule = (await import(resolve(file))) as Record<string, unknown>;
      count += METHODS.filter((method) => typeof routeModule[method] === "function").length;
    }
    expect(staff.length).toBeGreaterThan(280);
    expect(count).toBeGreaterThan(380);
  });

  for (const { state, status } of STATES) {
    it(`${state}: every handler answers ${status} with no database call`, { timeout: 60_000 }, async () => {
      const found: string[] = [];
      for (const file of staff) {
        const routeModule = (await import(resolve(file))) as Record<string, unknown>;
        for (const method of METHODS) {
          if (typeof routeModule[method] !== "function") continue;
          found.push(...(await problems(routeModule[method] as Handler, method, urlPath(file), state, status)));
        }
      }
      expect(found).toEqual([]);
    });
  }

  it("each route's openWhile is exactly its path on the middleware's lists; allow options only there", { timeout: 60_000 }, async () => {
    const found: string[] = [];
    for (const file of staff) {
      const routeModule = (await import(resolve(file))) as Record<string, unknown>;
      const path = urlPath(file);
      for (const method of METHODS) {
        if (typeof routeModule[method] !== "function") continue;
        const { options } = await call(routeModule[method] as Handler, method, path, "idle");
        const first = options[0];
        if (!first) {
          found.push(`${method} ${path}: no guard decision`);
          continue;
        }
        const twoFactor = onList(path, API_TWO_FACTOR_ALLOWED);
        const password = onList(path, API_MUST_CHANGE_ALLOWED);
        if (Boolean(first.openWhile?.twoFactor) !== twoFactor) found.push(`${method} ${path}: openWhile.twoFactor`);
        if (Boolean(first.openWhile?.passwordChange) !== password) found.push(`${method} ${path}: openWhile.passwordChange`);
        if (first.allowTwoFactorPending && !twoFactor) found.push(`${method} ${path}: allowTwoFactorPending off the list`);
        if (first.allowMustChangePassword && !password && !twoFactor) {
          found.push(`${method} ${path}: allowMustChangePassword off the lists`);
        }
      }
    }
    expect(found).toEqual([]);
    expect(API_TWO_FACTOR_ALLOWED).toEqual(["/api/v1/auth/two-factor", "/api/v1/auth/heartbeat", "/api/v1/me"]);
    expect(API_MUST_CHANGE_ALLOWED).toEqual(["/api/v1/auth/change-password", "/api/v1/auth/heartbeat", "/api/v1/me"]);
  });

  it("the sweep catches an unguarded route and one that reads before its guard (mutation check)", async () => {
    const unguarded: Handler = async () => new Response("{}", { status: 200 });
    const readsFirst: Handler = async () => {
      const { createServerSupabase } = await import("@/lib/supabase/server");
      try {
        await (await createServerSupabase()).rpc("list_students" as never);
      } catch {
        // the double throws; a real route would have read data here
      }
      const guard = await requireApiUser({ roles: ["owner"] });
      return guard.response ?? new Response("{}", { status: 200 });
    };
    const guarded: Handler = async () => {
      const guard = await requireApiUser({ roles: ["owner"] });
      return guard.response ?? new Response("{}", { status: 200 });
    };
    for (const { state, status } of STATES) {
      expect(await problems(unguarded, "GET", "/api/v1/zz-fake", state, status)).not.toEqual([]);
      const late = await problems(readsFirst, "GET", "/api/v1/zz-fake", state, status);
      expect(late.some((line) => line.includes("database call"))).toBe(true);
      expect(await problems(guarded, "GET", "/api/v1/zz-fake", state, status)).toEqual([]);
    }
  });

  it("an Owner session at aal1 cannot write through a service-role route (actor_school does not check aal2)", async () => {
    const students = (await import(resolve(`${API}/v1/students/route.ts`))) as Record<string, Handler>;
    for (const twoFactor of ["verify", "enroll"]) {
      testSession.reset();
      calls.db = 0;
      calls.me = { ...ME, roles: ["owner"], twoFactor };
      const request = new NextRequest("http://localhost/api/v1/students", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ full_name: "Fake Kid" }),
      });
      const response = await students.POST!(request, { params: Promise.resolve({}) });
      expect(response.status).toBe(403);
      expect(calls.db).toBe(0);
      expect((await response.json()).error.message).toMatch(/authenticator/);
    }
  });
});
