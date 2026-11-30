import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { AUTH_MESSAGES } from "@/modules/auth/messages";
import { passwordProblems } from "@/modules/auth/password-policy";
import { changePasswordInputSchema } from "@/modules/auth/schemas";
import { completePasswordChange } from "@/modules/auth/server/auth-db";
import { requireApiUser } from "@/modules/auth/server/guard";
import { clientIp } from "@/modules/auth/server/request-info";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/auth/change-password `{ newPassword, confirmPassword }`. Only while the
 * password must be changed (temporary password or reset link); a voluntary change with
 * the current password comes with the profile screen later.
 */
export async function POST(request: NextRequest) {
  // D-161: on the middleware's MUST_CHANGE_ALLOWED list.
  const guard = await requireApiUser({ allowMustChangePassword: true, openWhile: { passwordChange: true } });
  if (guard.response) return guard.response;
  const { me } = guard;
  if (!me.mustChangePassword) {
    return apiError("FORBIDDEN", "Your password does not need to be changed.");
  }

  const parsed = changePasswordInputSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  const problems = passwordProblems(parsed.data.newPassword, me);
  if (problems.length > 0) {
    return apiError(
      "VALIDATION_ERROR",
      problems[0]!,
      problems.map((issue) => ({ path: "newPassword", issue })),
    );
  }

  const supabase = await createServerSupabase();
  const { error } = await supabase.auth.updateUser({ password: parsed.data.newPassword });
  if (error) {
    if (error.code === "same_password") {
      return apiError("VALIDATION_ERROR", "Choose a password different from the old one.", [
        { path: "newPassword", issue: "same as the old password" },
      ]);
    }
    if (error.code === "weak_password") {
      return apiError("VALIDATION_ERROR", "This password is too weak. Choose a longer one.", [
        { path: "newPassword", issue: "weak" },
      ]);
    }
    console.error("password update failed", error.message);
    return apiError("INTERNAL", "Could not save the password. Try again.");
  }

  try {
    await completePasswordChange(me.userId, clientIp(request.headers));
  } catch (cause) {
    console.error("password flag update failed", cause instanceof Error ? cause.message : cause);
    return apiError(
      "INTERNAL",
      "The password was saved but the account was not updated. Try again.",
    );
  }
  return NextResponse.json(
    { data: { message: AUTH_MESSAGES.passwordChanged } },
    { headers: { "Cache-Control": "no-store" } },
  );
}
