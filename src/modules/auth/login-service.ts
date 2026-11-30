import { AUTH_LIMITS } from "./config";
import { UNKNOWN_IP } from "./server/request-info";
import { lockKey, normalizeIdentifier } from "./identifier";
import { AUTH_MESSAGES } from "./messages";

export type ResolvedAccount = {
  userId: string;
  loginEmail: string;
  hasRealEmail: boolean;
  isActive: boolean;
};

/** Everything the login flow needs from the outside, so it can be tested with fakes. */
export type LoginDeps = {
  /** Exactly one account, or null for none or ambiguous. */
  resolve(identifier: string): Promise<ResolvedAccount | null>;
  /** D-153: lock of this (account, IP) or the account, soft wait, failures from this IP. */
  gate(
    key: string,
    ip: string,
  ): Promise<{ lockedUntil: string | null; waitSeconds: number; ipFailures: number }>;
  record(input: {
    key: string;
    userId: string | null;
    ip: string;
    success: boolean;
    blocked: boolean;
    throttled?: boolean;
  }): Promise<{ lockedUntil: string | null }>;
  /** Supabase Auth password check; sets the session cookies on success. */
  signIn(email: string, password: string): Promise<boolean>;
  sleep(ms: number): Promise<void>;
  now(): number;
};

export type LoginResult =
  | { ok: true; userId: string }
  | { ok: false; reason: "failed" | "locked" | "wait"; message: string };

/**
 * Extra wait for an IP with many recent failures (SECURITY §2 "slow the IP"). Never for
 * "unknown": without a trusted IP every client would share one counter (D-153).
 */
export function ipDelayMs(ipFailures: number, limits = AUTH_LIMITS, ip?: string): number {
  if (ip === UNKNOWN_IP) return 0;
  const over = ipFailures - limits.ipSlowAfter;
  return over > 0 ? Math.min(limits.ipDelayMaxMs, over * limits.ipDelayStepMs) : 0;
}

const failed = (): LoginResult => ({
  ok: false,
  reason: "failed",
  message: AUTH_MESSAGES.loginFailed,
});
const locked = (): LoginResult => ({ ok: false, reason: "locked", message: AUTH_MESSAGES.locked });
const wait = (seconds: number): LoginResult => ({
  ok: false,
  reason: "wait",
  message: AUTH_MESSAGES.wait(seconds),
});

/**
 * POST /auth/login (ARCHITECTURE §19). The answer never says whether the account
 * exists: unknown, inactive and wrong-password all give the same message, unknown
 * names lock like real ones, and every answer takes at least `minResponseMs`.
 * A locked (account, IP) is refused before the password is checked; so is a check
 * inside the soft wait of D-153 ("Wait N seconds"), which is not counted as a failure.
 */
export async function performLogin(
  deps: LoginDeps,
  input: { identifier: string; password: string; ip: string },
): Promise<LoginResult> {
  const started = deps.now();
  const result = await attemptLogin(deps, input);
  const elapsed = deps.now() - started;
  if (elapsed < AUTH_LIMITS.minResponseMs) await deps.sleep(AUTH_LIMITS.minResponseMs - elapsed);
  return result;
}

async function attemptLogin(
  deps: LoginDeps,
  input: { identifier: string; password: string; ip: string },
): Promise<LoginResult> {
  const identifier = normalizeIdentifier(input.identifier);
  const account = await deps.resolve(identifier);
  const userId = account?.userId ?? null;
  const key = lockKey(userId, identifier);

  const gate = await deps.gate(key, input.ip);
  const delay = ipDelayMs(gate.ipFailures, AUTH_LIMITS, input.ip);
  if (delay > 0) await deps.sleep(delay);

  if (gate.lockedUntil) {
    await deps.record({ key, userId, ip: input.ip, success: false, blocked: true });
    return locked();
  }

  if (gate.waitSeconds > 0) {
    await deps.record({
      key,
      userId,
      ip: input.ip,
      success: false,
      blocked: false,
      throttled: true,
    });
    return wait(gate.waitSeconds);
  }

  const passwordOk =
    account !== null && account.isActive && (await deps.signIn(account.loginEmail, input.password));

  if (passwordOk && account) {
    await deps.record({ key, userId, ip: input.ip, success: true, blocked: false });
    return { ok: true, userId: account.userId };
  }

  const recorded = await deps.record({ key, userId, ip: input.ip, success: false, blocked: false });
  return recorded.lockedUntil ? locked() : failed();
}
