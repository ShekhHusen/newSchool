import { createAdminSupabase } from "@/lib/supabase/admin";
import { resolveSettings, type Settings } from "@/config/settings";
import { AUTH_LIMITS } from "../config";
import type { ResolvedAccount } from "../login-service";

// Service-role calls to the T1.2 auth functions (migration 20261126020000). Server only.

function db() {
  return createAdminSupabase();
}

function fail(what: string, message: string): never {
  throw new Error(`${what} failed: ${message}`);
}

/** Exactly one account for a username or email, else null (none or ambiguous). */
export async function resolveAccount(identifier: string): Promise<ResolvedAccount | null> {
  const { data, error } = await db().rpc("auth_resolve_login", { p_identifier: identifier });
  if (error) fail("resolve login", error.message);
  if (!data || data.length !== 1) return null;
  const row = data[0]!;
  return {
    userId: row.user_id,
    loginEmail: row.login_email,
    hasRealEmail: row.has_real_email,
    isActive: row.is_active,
  };
}

/** Settings of the school for the login screens (no session yet; one school per project). */
export async function loginSettings(): Promise<Settings> {
  const { data, error } = await db().rpc("login_settings");
  if (error) fail("login settings", error.message);
  return resolveSettings(data as Record<string, unknown>);
}

export async function loginGate(key: string, ip: string, settings: Settings) {
  const { data, error } = await db().rpc("auth_login_gate", {
    p_key: key,
    p_ip: ip,
    p_window_minutes: settings.login_window_minutes,
    p_max_failures: settings.login_max_failures,
    p_known_place_days: AUTH_LIMITS.knownPlaceDays,
    p_max_gap_seconds: AUTH_LIMITS.softWaitMaxSeconds,
  });
  if (error) fail("login gate", error.message);
  const value = (data ?? {}) as {
    lockedUntil?: string | null;
    waitSeconds?: number;
    ipFailures?: number;
  };
  return {
    lockedUntil: value.lockedUntil ?? null,
    waitSeconds: Number(value.waitSeconds ?? 0),
    ipFailures: Number(value.ipFailures ?? 0),
  };
}

export async function recordLogin(
  input: {
    key: string;
    userId: string | null;
    ip: string;
    success: boolean;
    blocked: boolean;
    throttled?: boolean;
  },
  settings: Settings,
) {
  const { data, error } = await db().rpc("auth_login_record", {
    p_key: input.key,
    p_user_id: input.userId,
    p_ip: input.ip,
    p_success: input.success,
    p_blocked: input.blocked,
    p_max_failures: settings.login_max_failures,
    p_window_minutes: settings.login_window_minutes,
    p_lock_minutes: settings.login_lock_minutes,
    p_known_place_failures: AUTH_LIMITS.knownPlaceMaxFailures,
    p_known_place_days: AUTH_LIMITS.knownPlaceDays,
    p_throttled: input.throttled ?? false,
  });
  if (error) fail("record login", error.message);
  const value = (data ?? {}) as { lockedUntil?: string | null };
  return { lockedUntil: value.lockedUntil ?? null };
}

export async function allowForgotPassword(input: {
  key: string;
  userId: string | null;
  ip: string;
}) {
  const { data, error } = await db().rpc("auth_forgot_password_allow", {
    p_key: input.key,
    p_user_id: input.userId,
    p_ip: input.ip,
    p_max_per_key: AUTH_LIMITS.forgotPerAccount,
    p_max_per_ip: AUTH_LIMITS.forgotPerIp,
    p_window_minutes: AUTH_LIMITS.forgotWindowMinutes,
  });
  if (error) fail("forgot password limit", error.message);
  return data === true;
}

export async function completePasswordChange(userId: string, ip: string) {
  const { error } = await db().rpc("complete_password_change", { p_user_id: userId, p_ip: ip });
  if (error) fail("complete password change", error.message);
}

export async function startPasswordReset(userId: string, ip: string) {
  const { error } = await db().rpc("start_password_reset", { p_user_id: userId, p_ip: ip });
  if (error) fail("start password reset", error.message);
}

export async function logAuthEvent(userId: string, action: "logout", ip: string) {
  const { error } = await db().rpc("log_auth_event", {
    p_user_id: userId,
    p_action: action,
    p_ip: ip,
  });
  if (error) fail("auth event", error.message);
}

/** School name for the login page; "SchoolFlow" when the database cannot answer. */
export async function loginSchoolName(): Promise<string> {
  try {
    const { data, error } = await db().rpc("login_school_name");
    return !error && data ? data : "SchoolFlow";
  } catch {
    return "SchoolFlow";
  }
}
