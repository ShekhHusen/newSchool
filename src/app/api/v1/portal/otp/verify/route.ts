import { NextResponse, type NextRequest } from "next/server";
import { isDevelopment } from "@/lib/dev-only";
import { apiError, validationError } from "@/lib/errors";
import { clientIp } from "@/modules/auth/server/request-info";
import { normalizeMobile } from "@/modules/sms/schemas";
import { MESSAGES, otpVerifySchema } from "@/modules/portal/schemas";
import { newSessionToken, otpHash, tokenHash } from "@/modules/portal/server/crypto";
import { NO_STORE, call, isJson, setCookie } from "@/modules/portal/server/portal";

export const dynamic = "force-dynamic";

type Verified = {
  status: "ok" | "invalid" | "rate_limited" | "unavailable";
  max_age_seconds?: number;
};

/**
 * POST /api/v1/portal/otp/verify `{ school, phone, code }` (public, rate limited): a right
 * code starts a portal session (own httpOnly cookie; only the token's hash is stored).
 * Wrong, expired, used codes and unknown numbers get the same answer.
 */
export async function POST(request: NextRequest) {
  if (!isJson(request)) return apiError("VALIDATION_ERROR", "Send JSON.");
  const body = otpVerifySchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  const phone = normalizeMobile(body.data.phone) ?? "";
  try {
    const token = newSessionToken();
    const result = await call<Verified>("portal_otp_verify", {
      p_school_code: body.data.school,
      p_phone: phone,
      p_code_hash: otpHash(body.data.school, phone, body.data.code),
      p_token_hash: tokenHash(token),
      p_ip: clientIp(request.headers),
      // T5.4: the MOCK provider never serves portal logins in production.
      p_allow_mock: isDevelopment(),
    });
    if (result.status === "rate_limited") return apiError("RATE_LIMITED", MESSAGES.rateLimited);
    if (result.status === "unavailable")
      return apiError("CONFLICT", MESSAGES.unavailable, undefined, 503);
    if (result.status !== "ok") return apiError("UNAUTHENTICATED", MESSAGES.invalid);
    const response = NextResponse.json({ data: { signedIn: true } }, { headers: NO_STORE });
    return setCookie(response, token, result.max_age_seconds ?? 1800);
  } catch {
    return apiError("CONFLICT", MESSAGES.unavailable, undefined, 503);
  }
}
