import { NextResponse } from "next/server";
import type { ZodError } from "zod";

// Error envelope from API.md §1: { error: { code, message, details? } }.

export type ErrorCode =
  | "UNAUTHENTICATED"
  | "FORBIDDEN"
  | "NOT_FOUND"
  | "CONFLICT"
  | "VALIDATION_ERROR"
  | "RATE_LIMITED"
  | "INTERNAL";

const STATUS: Record<ErrorCode, number> = {
  UNAUTHENTICATED: 401,
  FORBIDDEN: 403,
  NOT_FOUND: 404,
  CONFLICT: 409,
  VALIDATION_ERROR: 422,
  RATE_LIMITED: 429,
  INTERNAL: 500,
};

export type ErrorDetail = { path: string; issue: string };

/** `status` overrides the code's usual status, e.g. 503 for a temporary outage. */
export function apiError(
  code: ErrorCode,
  message: string,
  details?: ErrorDetail[],
  status: number = STATUS[code],
) {
  return NextResponse.json(
    { error: { code, message, ...(details ? { details } : {}) } },
    { status, headers: { "Cache-Control": "no-store" } },
  );
}

export function validationError(error: ZodError) {
  const details = error.issues.map((issue) => ({
    path: issue.path.join("."),
    issue: issue.message,
  }));
  return apiError("VALIDATION_ERROR", "Some values are not valid.", details);
}
