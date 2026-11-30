import { AUTH_MESSAGES } from "./messages";
import type { SessionState } from "./session-limits";

/** Reachable without signing in. */
const PUBLIC_PATHS = [
  "/login",
  "/forgot-password",
  "/api/health",
  "/api/v1/auth/login",
  "/api/v1/auth/logout",
  "/api/v1/auth/forgot-password",
  "/api/v1/auth/confirm",
  // T5.2: no user session; the worker checks SMS_CRON_SECRET, the webhook its signature.
  "/api/v1/sms/worker",
  "/api/v1/webhooks/sms",
  // D-154: the daily job checks MAINTENANCE_CRON_SECRET itself.
  "/api/v1/maintenance/daily",
  // T5.3: the student / guardian portal has its own session cookie, never a
  // staff session; its routes check that session themselves.
  "/portal",
  "/api/v1/portal",
];
/** Development tools keep their own 404-in-production rule (D-062, D-066). */
const DEV_PREFIXES = ["/design-preview", "/api/dev/"];
/** Still open while the password must be changed (FR-9). */
const MUST_CHANGE_ALLOWED = [
  "/change-password",
  "/api/v1/auth/change-password",
  "/api/v1/auth/heartbeat",
  "/api/v1/me",
];
/** Still open while the session needs two-factor (T7.4, D-142). */
const TWO_FACTOR_ALLOWED = [
  "/two-factor",
  "/api/v1/auth/two-factor",
  "/api/v1/auth/heartbeat",
  "/api/v1/me",
];

export type TwoFactorState = "ok" | "enroll" | "verify";

export type RouteDecision =
  | { kind: "next"; touch: boolean }
  | { kind: "redirect"; to: string }
  | { kind: "forbidden" }
  | { kind: "api-error"; status: number; code: "UNAUTHENTICATED" | "FORBIDDEN"; message: string }
  | { kind: "end-session"; api: boolean; reason: "expired" | "idle" | "inactive" };

const matches = (path: string, list: readonly string[]) =>
  list.some((entry) => path === entry || path.startsWith(`${entry}/`));

/**
 * What the middleware does with a request (pure, unit-tested). `me` is null when the
 * user is signed out, the session ended, or the account is inactive; "unknown" when the
 * database did not answer (the request goes on; the page and RLS decide).
 */
export function decideRoute(input: {
  path: string;
  signedIn: boolean;
  session: SessionState;
  me: { mustChangePassword: boolean; twoFactor?: TwoFactorState } | null | "unknown";
  canOpen: boolean;
}): RouteDecision {
  const { path, signedIn, session, me } = input;
  const api = path.startsWith("/api/");

  if (DEV_PREFIXES.some((prefix) => path.startsWith(prefix))) return { kind: "next", touch: false };

  if (matches(path, PUBLIC_PATHS)) {
    // A signed-in user opening the login page goes home instead.
    if (path === "/login" && signedIn && session === "ok" && me && me !== "unknown") {
      return { kind: "redirect", to: "/" };
    }
    return { kind: "next", touch: false };
  }

  if (!signedIn) {
    if (api) {
      return {
        kind: "api-error",
        status: 401,
        code: "UNAUTHENTICATED",
        message: AUTH_MESSAGES.sessionExpired,
      };
    }
    const next = path === "/" ? "" : `?next=${encodeURIComponent(path)}`;
    return { kind: "redirect", to: `/login${next}` };
  }

  if (session === "idle") return { kind: "end-session", api, reason: "idle" };
  if (session !== "ok") return { kind: "end-session", api, reason: "expired" };
  if (!me) return { kind: "end-session", api, reason: "inactive" };
  if (me === "unknown") return { kind: "next", touch: false };

  // A user with an authenticator proves it first (Supabase needs aal2 to change the
  // password then); a new Owner sets the password first and then enrols.
  const twoFactor = me.twoFactor ?? "ok";
  const twoFactorFirst = twoFactor === "verify" || (twoFactor === "enroll" && !me.mustChangePassword);
  if (twoFactorFirst && !matches(path, TWO_FACTOR_ALLOWED)) {
    return api
      ? { kind: "api-error", status: 403, code: "FORBIDDEN", message: AUTH_MESSAGES.twoFactorFirst }
      : { kind: "redirect", to: "/two-factor" };
  }
  if (twoFactor === "ok" && path === "/two-factor") return { kind: "redirect", to: "/" };

  if (me.mustChangePassword && !twoFactorFirst && !matches(path, MUST_CHANGE_ALLOWED)) {
    return api
      ? {
          kind: "api-error",
          status: 403,
          code: "FORBIDDEN",
          message: AUTH_MESSAGES.passwordChangeFirst,
        }
      : { kind: "redirect", to: "/change-password" };
  }
  if (!me.mustChangePassword && path === "/change-password") return { kind: "redirect", to: "/" };
  if (twoFactorFirst) return { kind: "next", touch: true };

  if (!api && !input.canOpen) return { kind: "forbidden" };
  return { kind: "next", touch: true };
}

/** API paths the middleware checks only for sign-in (D-161): everything under /api/. */
export const isApiPath = (path: string) => path.startsWith("/api/");

/**
 * D-161 (Option A): the middleware on an API request. Public and development paths pass
 * as before; a signed-out request is 401 as before; a signed-in one goes on to its route
 * guard, which runs the only get_me() of the request and decides the session limits,
 * two-factor, the password change and the role (`decideApiGuard`). The middleware does not
 * move the idle clock on APIs any more: the guard does, where the middleware did.
 */
export function decideApiRoute(input: { path: string; signedIn: boolean }): RouteDecision {
  const { path, signedIn } = input;
  if (DEV_PREFIXES.some((prefix) => path.startsWith(prefix))) return { kind: "next", touch: false };
  if (matches(path, PUBLIC_PATHS)) return { kind: "next", touch: false };
  if (!signedIn) {
    return { kind: "api-error", status: 401, code: "UNAUTHENTICATED", message: AUTH_MESSAGES.sessionExpired };
  }
  return { kind: "next", touch: false };
}

/** The API paths of the middleware's allow lists (the guard's allow options must match them). */
export const API_MUST_CHANGE_ALLOWED = MUST_CHANGE_ALLOWED.filter(isApiPath);
export const API_TWO_FACTOR_ALLOWED = TWO_FACTOR_ALLOWED.filter(isApiPath);
