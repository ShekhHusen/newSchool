import { createAdminSupabase } from "@/lib/supabase/admin";
import { AccountError, type AccountDeps } from "../account-service";

// Supabase Auth admin API (service role). Passwords are passed through, never logged.

/** About 100 years: Supabase's way to block a login until the ban is lifted. */
const BAN_FOREVER = "876000h";

function authFailure(action: string, error: { code?: string; message: string }): never {
  if (error.code === "email_exists" || /already been registered/i.test(error.message)) {
    throw new AccountError("conflict", "This email is already used by another login.");
  }
  if (error.code === "email_address_invalid" || error.code === "validation_failed") {
    throw new AccountError(
      "invalid",
      `The login service refused this login address (${error.message}).`,
    );
  }
  throw new AccountError("auth_service", `The login service could not ${action}. Try again.`);
}

export const authAdmin: AccountDeps["auth"] = {
  async createUser({ email, password, username, displayName }) {
    const { data, error } = await createAdminSupabase().auth.admin.createUser({
      email,
      password,
      email_confirm: true,
      user_metadata: { username, display_name: displayName },
    });
    if (error || !data.user)
      return authFailure("create the login", error ?? { message: "no user" });
    return data.user.id;
  },
  async deleteUser(userId) {
    const { error } = await createAdminSupabase().auth.admin.deleteUser(userId);
    if (error) authFailure("remove the login", error);
  },
  async setPassword(userId, password) {
    const { error } = await createAdminSupabase().auth.admin.updateUserById(userId, { password });
    if (error) authFailure("set the password", error);
  },
  async setEmail(userId, email) {
    const { error } = await createAdminSupabase().auth.admin.updateUserById(userId, {
      email,
      email_confirm: true,
    });
    if (error) authFailure("change the login email", error);
  },
  async setBanned(userId, banned) {
    const { error } = await createAdminSupabase().auth.admin.updateUserById(userId, {
      ban_duration: banned ? BAN_FOREVER : "none",
    });
    if (error) authFailure(banned ? "block the login" : "unblock the login", error);
  },
  async removeTwoFactor(userId) {
    const admin = createAdminSupabase().auth.admin.mfa;
    const { data, error } = await admin.listFactors({ userId });
    if (error) authFailure("read the two-factor setup", error);
    let removed = 0;
    for (const factor of data?.factors ?? []) {
      const result = await admin.deleteFactor({ id: factor.id, userId });
      if (result.error) authFailure("remove the two-factor setup", result.error);
      removed += 1;
    }
    return removed;
  },
};
