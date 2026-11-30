import { resolveSettings } from "@/config/settings";
import { createAdminSupabase } from "@/lib/supabase/admin";
import { createServerSupabase } from "@/lib/supabase/server";
import type { Me } from "../schemas";
import type { FactorInfo, TwoFactorPorts } from "../two-factor-service";

/*
 * T7.4 server adapter: the user's own Supabase session (cookie) enrols and verifies the
 * authenticator (Supabase raises the session to aal2 and the cookie is rewritten); the
 * service role records attempts for the audit and the lockout. Server only.
 */
export async function twoFactorPorts(me: Me, ip: string): Promise<TwoFactorPorts> {
  const supabase = await createServerSupabase();
  const admin = createAdminSupabase();
  const settings = resolveSettings(me.settings);
  return {
    async listFactors() {
      const { data, error } = await supabase.auth.mfa.listFactors();
      if (error) throw new Error(`list factors failed: ${error.message}`);
      return (data?.all ?? []).map(
        (factor): FactorInfo => ({
          id: factor.id,
          type: factor.factor_type,
          status: factor.status === "verified" ? "verified" : "unverified",
        }),
      );
    },
    async enroll() {
      const { data, error } = await supabase.auth.mfa.enroll({
        factorType: "totp",
        issuer: "SchoolFlow",
        // Unique per user (Supabase refuses a repeated name).
        friendlyName: `SchoolFlow ${new Date().toISOString().slice(0, 16)}`,
      });
      if (error || !data) throw new Error(`enroll failed: ${error?.message ?? "no data"}`);
      return { factorId: data.id, qrCode: data.totp.qr_code, secret: data.totp.secret };
    },
    async unenroll(factorId) {
      const { error } = await supabase.auth.mfa.unenroll({ factorId });
      if (error) throw new Error(`unenroll failed: ${error.message}`);
    },
    async verify(factorId, code) {
      const { error } = await supabase.auth.mfa.challengeAndVerify({ factorId, code });
      if (!error) return "ok";
      if (["mfa_verification_failed", "mfa_challenge_expired", "mfa_verification_rejected"].includes(error.code ?? "")) {
        return "wrong";
      }
      throw new Error(`verify failed: ${error.message}`);
    },
    async lockedUntil() {
      const { data, error } = await admin.rpc("two_factor_gate", { p_user_id: me.userId });
      if (error) throw new Error(`two-factor gate failed: ${error.message}`);
      return data ?? null;
    },
    async record(success, enrolled) {
      const { data, error } = await admin.rpc("two_factor_attempt", {
        p_user_id: me.userId,
        p_ip: ip,
        p_success: success,
        p_enrolled: enrolled,
        p_max_failures: settings.login_max_failures,
        p_window_minutes: settings.login_window_minutes,
        p_lock_minutes: settings.login_lock_minutes,
      });
      if (error) throw new Error(`two-factor attempt failed: ${error.message}`);
      return ((data ?? {}) as { lockedUntil?: string | null }).lockedUntil ?? null;
    },
    async signOut() {
      await supabase.auth.signOut({ scope: "local" });
    },
  };
}
