import type { SupabaseClient } from "@supabase/supabase-js";
import { NextResponse } from "next/server";
import { isDevelopment } from "@/lib/dev-only";
import { apiError } from "@/lib/errors";
import { createAdminSupabase } from "@/lib/supabase/admin";
import { ruleError, type PgError } from "@/lib/supabase/rule-error";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { reader } from "@/modules/money/server/money";
import { SecretConfigError } from "./secret-box";

// SMS functions are not in the generated types yet (`pnpm db:types` on the owner's PC);
// the database checks the role and the school either way.
const admin = () => createAdminSupabase() as unknown as SupabaseClient;

/** Refusal codes the SMS functions raise as "CODE: text" (P0001). */
export const SMS_CODES = [
  "SMS_DISABLED",
  "SMS_DAILY_CAP",
  "RATE_LIMITED",
  "OPTED_OUT",
  "NO_MOBILE",
  "NOTHING_DUE",
  "AMOUNT_CHANGED",
  "NO_RECIPIENTS",
] as const;
export type SmsCode = (typeof SMS_CODES)[number];

export class SmsRuleError extends Error {
  constructor(
    readonly code: SmsCode,
    message: string,
  ) {
    super(message);
    this.name = "SmsRuleError";
  }
}

const sentence = (text: string) => `${text.charAt(0).toUpperCase()}${text.slice(1)}.`;

export function toSmsError(error: PgError): Error {
  const code = /^([A-Z_]+):/.exec(error.message)?.[1];
  if (error.code === "P0001" && code && (SMS_CODES as readonly string[]).includes(code)) {
    return new SmsRuleError(code as SmsCode, sentence(error.message.replace(/^[A-Z_]+: /, "")));
  }
  return ruleError(error, {
    notFound: sentence(error.message || "not found"),
    duplicate: "This number is already on the list.",
    forbidden: "You do not have permission for this.",
  });
}

/** API answer for an SMS error: 429 for the rate limit, 409 with the code otherwise. */
export function smsErrorResponse(cause: unknown): NextResponse {
  if (cause instanceof SmsRuleError) {
    return apiError(cause.code === "RATE_LIMITED" ? "RATE_LIMITED" : "CONFLICT", cause.message, [
      { path: "code", issue: cause.code },
    ]);
  }
  if (cause instanceof SecretConfigError) return apiError("CONFLICT", cause.message);
  return accountErrorResponse(cause);
}

/** Service-role write with the actor (the database checks the actor's role). */
export async function write<T>(fn: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await admin().rpc(fn, args);
  if (error) throw toSmsError(error);
  return data as T;
}

/** Read through the signed-in user's client (the function checks school and role). */
export async function read<T>(fn: string, args: Record<string, unknown> = {}): Promise<T> {
  const { data, error } = await (await reader()).rpc(fn, args);
  if (error) throw toSmsError(error);
  return data as T;
}

/**
 * D-132 (owner decision on D-131): the Mock provider sends nothing real, so on the live app
 * (NODE_ENV production) it is refused for every send: test-send, announcements, reminders
 * and portal codes. Every SMS write passes this as p_allow_mock; the database refuses Mock
 * when it is false (also the default when a caller leaves it out).
 */
export function allowMockSms(): boolean {
  return isDevelopment();
}

export const NO_STORE = { "Cache-Control": "no-store" };
