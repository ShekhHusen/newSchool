import { createAdminSupabase } from "@/lib/supabase/admin";
import { AccountError, type AccountDeps, type Actor } from "../account-service";

// Service-role calls to the T1.3 account functions. Database rule errors become
// AccountError with the database's plain message (written for the Owner).

type PgError = { code?: string; message: string };

export function toAccountError(error: PgError): AccountError {
  switch (error.code) {
    case "42501":
      return new AccountError("forbidden", "Only an active Owner can manage accounts.");
    case "P0002":
      return new AccountError("not_found", "This user was not found.");
    case "23505":
      return new AccountError("conflict", "This username is already used in the school.");
    case "23514":
      return new AccountError("conflict", sentence(error.message));
    case "22023":
      return new AccountError("invalid", sentence(error.message));
    default:
      return new Error(`account database call failed: ${error.message}`) as AccountError;
  }
}

const sentence = (text: string) => `${text.charAt(0).toUpperCase()}${text.slice(1)}.`;

async function call(fn: () => PromiseLike<{ data: unknown; error: PgError | null }>) {
  const { data, error } = await fn();
  if (error) throw toAccountError(error);
  return data;
}

export const accountsDb: AccountDeps["db"] = {
  async create(actor: Actor, userId, input) {
    await call(() =>
      createAdminSupabase().rpc("account_create", {
        p_actor: actor.userId,
        p_user_id: userId,
        p_username: input.username,
        p_full_name: input.fullName,
        p_email: input.email,
        p_phone: input.phone,
        p_roles: input.roles,
        p_ip: actor.ip,
      }),
    );
  },
  async update(actor, userId, input) {
    await call(() =>
      createAdminSupabase().rpc("account_update", {
        p_actor: actor.userId,
        p_user_id: userId,
        p_full_name: input.fullName,
        p_email: input.email,
        p_phone: input.phone,
        p_roles: input.roles,
        p_ip: actor.ip,
      }),
    );
  },
  async current(actor, userId) {
    const { data, error } = await createAdminSupabase()
      .from("profiles")
      .select("username, email, phone")
      .eq("user_id", userId)
      .eq("school_id", actor.schoolId)
      .maybeSingle();
    if (error) throw new Error(`profile read failed: ${error.message}`);
    return data;
  },
  async setStatus(actor, userId, status) {
    await call(() =>
      createAdminSupabase().rpc("account_set_status", {
        p_actor: actor.userId,
        p_user_id: userId,
        p_status: status,
        p_ip: actor.ip,
      }),
    );
  },
  async markPasswordReset(actor, userId) {
    await call(() =>
      createAdminSupabase().rpc("account_mark_password_reset", {
        p_actor: actor.userId,
        p_user_id: userId,
        p_ip: actor.ip,
      }),
    );
  },
  async unlock(actor, userId) {
    const data = await call(() =>
      createAdminSupabase().rpc("account_unlock", {
        p_actor: actor.userId,
        p_user_id: userId,
        p_ip: actor.ip,
      }),
    );
    return data === true;
  },
  async markTwoFactorReset(actor, userId) {
    await call(() =>
      createAdminSupabase().rpc("account_mark_mfa_reset", {
        p_actor: actor.userId,
        p_user_id: userId,
        p_ip: actor.ip,
      }),
    );
  },
};
