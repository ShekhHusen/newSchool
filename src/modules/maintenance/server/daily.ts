import { createAdminSupabase } from "@/lib/supabase/admin";

// Daily maintenance (D-154): login, audit and portal data reduction. Server only.

export const RETENTION = {
  /** login_attempts kept this many days; the database refuses less than 30 (known place). */
  loginAttemptDays: 90,
  /** Ended login_locks rows kept this many hours (count markers of D-153). */
  loginLockKeepHours: 24,
  /** Audit rows login, logout, login_failed, login_blocked, account_locked (min 2). */
  auditSignInYears: 2,
  /** Audit rows of health room reads ('view' on health_visits) (min 2). */
  auditHealthReadYears: 3,
  /** portal_login_attempts kept this many days (the portal limits look back 7). */
  portalAttemptDays: 90,
  /** Expired / revoked portal sessions and expired codes kept this many hours. */
  portalKeepHours: 24,
} as const;

export type DailySummary = {
  login: { attemptsDeleted: number; locksDeleted: number };
  audit: { auditDeleted: number };
  portal: { otpsDeleted: number; sessionsDeleted: number; attemptsDeleted: number };
};

type RpcResult = { data: unknown; error: { message: string } | null };

function counts(fn: string, { data, error }: RpcResult): Record<string, unknown> {
  if (error) throw new Error(`${fn} failed: ${error.message}`);
  return (data ?? {}) as Record<string, unknown>;
}

const count = (value: Record<string, unknown>, key: string) => Number(value[key] ?? 0);

/** Every school (p_school null), in this order; counts only. Stops at the first error. */
export async function runDailyMaintenance(): Promise<DailySummary> {
  const db = createAdminSupabase();
  const login = counts(
    "login housekeeping",
    await db.rpc("login_housekeeping", {
      p_school: null,
      p_attempt_days: RETENTION.loginAttemptDays,
      p_lock_keep_hours: RETENTION.loginLockKeepHours,
    }),
  );
  const audit = counts(
    "audit retention",
    await db.rpc("audit_retention_purge", {
      p_school: null,
      p_sign_in_years: RETENTION.auditSignInYears,
      p_health_read_years: RETENTION.auditHealthReadYears,
    }),
  );
  const portal = counts(
    "portal housekeeping",
    await db.rpc("portal_housekeeping", {
      p_school: null,
      p_attempt_days: RETENTION.portalAttemptDays,
      p_keep_hours: RETENTION.portalKeepHours,
    }),
  );
  return {
    login: {
      attemptsDeleted: count(login, "attemptsDeleted"),
      locksDeleted: count(login, "locksDeleted"),
    },
    audit: { auditDeleted: count(audit, "auditDeleted") },
    portal: {
      otpsDeleted: count(portal, "otpsDeleted"),
      sessionsDeleted: count(portal, "sessionsDeleted"),
      attemptsDeleted: count(portal, "attemptsDeleted"),
    },
  };
}
