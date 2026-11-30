import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { requestPasswordReset } from "@/modules/auth/forgot-service";
import { AUTH_MESSAGES } from "@/modules/auth/messages";
import { forgotPasswordInputSchema } from "@/modules/auth/schemas";
import { allowForgotPassword, resolveAccount } from "@/modules/auth/server/auth-db";
import { clientIp } from "@/modules/auth/server/request-info";

export const dynamic = "force-dynamic";

const sleep = (ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms));

/**
 * POST /api/v1/auth/forgot-password `{ identifier }`. Always the same reply (DESIGN §11).
 * The link opens /api/v1/auth/confirm on this site.
 */
export async function POST(request: NextRequest) {
  const parsed = forgotPasswordInputSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);

  const redirectTo = new URL("/api/v1/auth/confirm", request.nextUrl.origin).toString();
  try {
    const supabase = await createServerSupabase();
    await requestPasswordReset(
      {
        resolve: resolveAccount,
        allow: allowForgotPassword,
        sendResetEmail: async (email) => {
          const { error } = await supabase.auth.resetPasswordForEmail(email, { redirectTo });
          if (error) throw new Error(error.message);
        },
        sleep,
        now: Date.now,
      },
      { identifier: parsed.data.identifier, ip: clientIp(request.headers) },
    );
  } catch (cause) {
    // Same reply even when the database is unreachable: no hint about the account.
    console.error("forgot password failed", cause instanceof Error ? cause.message : cause);
  }
  return NextResponse.json(
    { data: { message: AUTH_MESSAGES.forgotReply } },
    { headers: { "Cache-Control": "no-store" } },
  );
}
