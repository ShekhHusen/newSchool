import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import {
  startEnrolment,
  TwoFactorError,
  verifyCode,
  verifyInputSchema,
} from "../two-factor-service";
import { requireApiUser } from "./guard";
import { clientIp } from "./request-info";
import { twoFactorPorts } from "./two-factor";

const noStore = { headers: { "Cache-Control": "no-store" } };
/** D-161: /api/v1/auth/two-factor/* is on the middleware's TWO_FACTOR_ALLOWED list. */
const TWO_FACTOR_ROUTE = { twoFactor: true } as const;

function errorResponse(cause: unknown) {
  if (cause instanceof TwoFactorError) {
    if (cause.code === "LOCKED") return apiError("RATE_LIMITED", cause.message);
    if (cause.code === "WRONG_CODE") {
      return apiError("VALIDATION_ERROR", cause.message, [{ path: "code", issue: "wrong" }]);
    }
    return apiError("CONFLICT", cause.message);
  }
  console.error("two-factor failed", cause instanceof Error ? cause.message : cause);
  return apiError("INTERNAL", "Two-factor could not be checked. Try again.");
}

/** GET /api/v1/auth/two-factor: what the session still needs. */
export async function twoFactorStatus() {
  const guard = await requireApiUser({ allowTwoFactorPending: true, allowMustChangePassword: true, openWhile: TWO_FACTOR_ROUTE });
  if (guard.response) return guard.response;
  return NextResponse.json({ data: { state: guard.me.twoFactor } }, noStore);
}

/** POST /api/v1/auth/two-factor/enroll: a QR code and secret for the authenticator app. */
export async function twoFactorEnroll(request: NextRequest) {
  const guard = await requireApiUser({ allowTwoFactorPending: true, openWhile: TWO_FACTOR_ROUTE });
  if (guard.response) return guard.response;
  try {
    const enrolment = await startEnrolment(await twoFactorPorts(guard.me, clientIp(request.headers)), guard.me.twoFactor);
    return NextResponse.json({ data: enrolment }, noStore);
  } catch (cause) {
    return errorResponse(cause);
  }
}

/** POST /api/v1/auth/two-factor/verify `{ code, factorId? }`: raises the session to aal2. */
export async function twoFactorVerify(request: NextRequest) {
  const guard = await requireApiUser({ allowTwoFactorPending: true, openWhile: TWO_FACTOR_ROUTE });
  if (guard.response) return guard.response;
  const parsed = verifyInputSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    const ports = await twoFactorPorts(guard.me, clientIp(request.headers));
    const result = await verifyCode(ports, guard.me.twoFactor, parsed.data);
    return NextResponse.json({ data: result }, noStore);
  } catch (cause) {
    return errorResponse(cause);
  }
}
