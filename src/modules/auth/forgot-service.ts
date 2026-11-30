import { AUTH_LIMITS } from "./config";
import { lockKey, normalizeIdentifier } from "./identifier";
import type { ResolvedAccount } from "./login-service";

export type ForgotDeps = {
  resolve(identifier: string): Promise<ResolvedAccount | null>;
  /** Records the request; false when over the rate limit. */
  allow(input: { key: string; userId: string | null; ip: string }): Promise<boolean>;
  sendResetEmail(email: string): Promise<void>;
  sleep(ms: number): Promise<void>;
  now(): number;
};

/**
 * POST /auth/forgot-password. Sends a link only to an active user with a real email
 * and within the limit; the caller always gets the same reply and roughly the same
 * response time, so it cannot be used to find accounts. Returns whether a mail went out
 * (for tests and logs only, never for the response).
 */
export async function requestPasswordReset(
  deps: ForgotDeps,
  input: { identifier: string; ip: string },
): Promise<boolean> {
  const started = deps.now();
  let sent = false;
  try {
    const identifier = normalizeIdentifier(input.identifier);
    const account = await deps.resolve(identifier);
    const key = lockKey(account?.userId ?? null, identifier);
    const allowed = await deps.allow({ key, userId: account?.userId ?? null, ip: input.ip });
    if (allowed && account?.isActive && account.hasRealEmail) {
      try {
        await deps.sendResetEmail(account.loginEmail);
        sent = true;
      } catch (cause) {
        // A mail failure must not change the reply (it would reveal the account).
        console.error("reset email failed", cause instanceof Error ? cause.message : cause);
      }
    }
  } finally {
    const elapsed = deps.now() - started;
    if (elapsed < AUTH_LIMITS.minResponseMs) await deps.sleep(AUTH_LIMITS.minResponseMs - elapsed);
  }
  return sent;
}
