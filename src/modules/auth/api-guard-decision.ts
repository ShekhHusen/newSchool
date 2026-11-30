import type { Role } from "@/lib/roles";
import { AUTH_MESSAGES } from "./messages";
import type { TwoFactorState } from "./route-decision";
import type { SessionState } from "./session-limits";

// D-161 (Option A): what the route guard decides for one API request, now that the
// middleware no longer calls get_me() on /api/*. Pure and unit-tested. The checks run in
// the order the middleware and then the guard ran them before, so the answer (status,
// message) and whether the idle clock moves are the same as before:
//   1. no active user (get_me null)        → 401, end the session (sign out, cookies)
//   2. session idle / expired / no clock    → 401, end the session
//   3. two-factor first (was the middleware) → 403 unless the route is open while two-factor
//      is pending (`openWhile.twoFactor`: the middleware's TWO_FACTOR_ALLOWED)
//   4. password change first (middleware)    → 403 unless open while the password must be
//      changed (`openWhile.passwordChange`: the middleware's MUST_CHANGE_ALLOWED)
//   5. the guard's own two-factor and password rules (unchanged)
//   → from here the idle clock moves (the middleware touched it at this point before),
//     except for a router prefetch
//   6. none of the roles                    → 403
// `openWhile` replaces the middleware's two path lists; a test keeps every route's
// `openWhile` equal to whether its path is on those lists. The allow options keep their
// old meaning (the guard's own rules, step 5).

export type GuardOptions = {
  roles?: readonly Role[];
  allowMustChangePassword?: boolean;
  /** The two-factor routes themselves (T7.4). */
  allowTwoFactorPending?: boolean;
  /**
   * D-161: the route's path is on the middleware's lists TWO_FACTOR_ALLOWED /
   * MUST_CHANGE_ALLOWED (only /api/v1/me, /api/v1/auth/heartbeat,
   * /api/v1/auth/change-password and /api/v1/auth/two-factor/*).
   */
  openWhile?: { twoFactor?: boolean; passwordChange?: boolean };
};

export type GuardMe = {
  roles: readonly Role[];
  mustChangePassword: boolean;
  twoFactor?: TwoFactorState;
};

export type GuardDecision =
  | { kind: "ok"; touch: boolean }
  | {
      kind: "deny";
      status: 401 | 403;
      code: "UNAUTHENTICATED" | "FORBIDDEN";
      message: string;
      /** Sign out and delete the session cookies (the middleware's "end-session"). */
      endSession: boolean;
      touch: boolean;
    };

const ended = (): GuardDecision => ({
  kind: "deny",
  status: 401,
  code: "UNAUTHENTICATED",
  message: AUTH_MESSAGES.sessionExpired,
  endSession: true,
  touch: false,
});

const forbidden = (message: string, touch: boolean): GuardDecision => ({
  kind: "deny",
  status: 403,
  code: "FORBIDDEN",
  message,
  endSession: false,
  touch,
});

export function decideApiGuard(input: {
  me: GuardMe | null;
  session: SessionState;
  options: GuardOptions;
  prefetch: boolean;
}): GuardDecision {
  const { me, session, options } = input;
  if (!me) return ended();
  if (session !== "ok") return ended();

  // 3-4: the middleware's rules, with the route's `openWhile` in place of its path lists.
  const twoFactor = me.twoFactor ?? "ok"; // get_me() always sends it; older test doubles do not
  const twoFactorFirst = twoFactor === "verify" || (twoFactor === "enroll" && !me.mustChangePassword);
  if (twoFactorFirst && !options.openWhile?.twoFactor) return forbidden(AUTH_MESSAGES.twoFactorFirst, false);
  if (me.mustChangePassword && !twoFactorFirst && !options.openWhile?.passwordChange) {
    return forbidden(AUTH_MESSAGES.passwordChangeFirst, false);
  }

  // The middleware moved the idle clock here (before the route ran).
  const touch = !input.prefetch;

  // 5: the guard's own rules (T7.4), unchanged.
  const passwordFirst = twoFactor === "enroll" && me.mustChangePassword && options.allowMustChangePassword;
  if (twoFactor !== "ok" && !options.allowTwoFactorPending && !passwordFirst) {
    return forbidden(AUTH_MESSAGES.twoFactorFirst, touch);
  }
  if (me.mustChangePassword && !options.allowMustChangePassword) {
    return forbidden(AUTH_MESSAGES.passwordChangeFirst, touch);
  }

  // 6: the role.
  if (options.roles && !options.roles.some((role) => me.roles.includes(role))) {
    return forbidden("You do not have permission for this.", touch);
  }
  return { kind: "ok", touch };
}
