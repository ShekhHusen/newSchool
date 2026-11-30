import { NextResponse, type NextRequest } from "next/server";
import { isDevelopment } from "@/lib/dev-only";
import { apiError, validationError } from "@/lib/errors";
import { clientIp } from "@/modules/auth/server/request-info";
import { normalizeMobile } from "@/modules/sms/schemas";
import { MESSAGES, otpRequestSchema } from "@/modules/portal/schemas";
import { newOtp, otpHash, otpSmsText } from "@/modules/portal/server/crypto";
import { NO_STORE, call, isJson } from "@/modules/portal/server/portal";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/portal/otp/request `{ school, phone }` (public, rate limited). One answer
 * for every number, so nobody learns whether a number is registered. The code goes only
 * into the SMS queue; it is never in this answer or a log line.
 */
export async function POST(request: NextRequest) {
  if (!isJson(request)) return apiError("VALIDATION_ERROR", "Send JSON.");
  const body = otpRequestSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  const phone = normalizeMobile(body.data.phone) ?? "";
  try {
    const code = newOtp();
    const status = await call<string>("portal_otp_request", {
      p_school_code: body.data.school,
      p_phone: phone,
      p_ip: clientIp(request.headers),
      p_code_hash: otpHash(body.data.school, phone, code),
      p_sms_body: otpSmsText(code),
      // T5.4: the MOCK provider never serves portal logins in production.
      p_allow_mock: isDevelopment(),
    });
    if (status === "rate_limited") return apiError("RATE_LIMITED", MESSAGES.rateLimited);
    if (status !== "sent") return unavailable();
    return NextResponse.json({ data: { message: MESSAGES.sent } }, { headers: NO_STORE });
  } catch {
    // Missing SMS_ENCRYPTION_KEY or a database error: the portal is simply not available.
    return unavailable();
  }
}

const unavailable = () =>
  apiError("CONFLICT", MESSAGES.unavailable, [{ path: "code", issue: "PORTAL_UNAVAILABLE" }], 503);
