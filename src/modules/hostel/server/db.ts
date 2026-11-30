import type { SupabaseClient } from "@supabase/supabase-js";
import { NextResponse } from "next/server";
import { apiError } from "@/lib/errors";
import { createAdminSupabase } from "@/lib/supabase/admin";
import { ruleError, type PgError } from "@/lib/supabase/rule-error";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { reader } from "@/modules/money/server/money";

// Hostel functions are not in the generated types yet (`pnpm db:types` on the owner's PC);
// the database checks the actor's role, the school and the warden's hostel either way.
const admin = () => createAdminSupabase() as unknown as SupabaseClient;

/** Refusals the hostel functions raise as "CODE: text" (P0001); the screen acts on them. */
export const HOSTEL_CODES = [
  "BED_TAKEN",
  "GENDER_MISMATCH",
  "IN_USE",
  // T6.4
  "OPEN_OUTPASS",
  "STEP_NOT_ALLOWED",
  "UNREGISTERED_VISITOR",
  // D-147 (A3c): the outpass pick-up person is not a saved guardian.
  "UNSAVED_PICKUP",
] as const;
export type HostelCode = (typeof HOSTEL_CODES)[number];

export class HostelRuleError extends Error {
  constructor(
    readonly code: HostelCode,
    message: string,
  ) {
    super(message);
    this.name = "HostelRuleError";
  }
}

const sentence = (text: string) => `${text.charAt(0).toUpperCase()}${text.slice(1)}.`;

export function toHostelError(error: PgError): Error {
  const code = /^([A-Z_]+):/.exec(error.message)?.[1];
  if (error.code === "P0001" && code && (HOSTEL_CODES as readonly string[]).includes(code)) {
    return new HostelRuleError(code as HostelCode, sentence(error.message.replace(/^[A-Z_]+: /, "")));
  }
  return ruleError(error, {
    notFound: sentence(error.message || "not found"),
    duplicate: sentence(error.message || "this is already used"),
    forbidden: "You do not have permission for this.",
  });
}

/** API answer: 409 with the code (BED_TAKEN, GENDER_MISMATCH, IN_USE), else the usual mapping. */
export function hostelErrorResponse(cause: unknown): NextResponse {
  if (cause instanceof HostelRuleError) {
    return apiError("CONFLICT", cause.message, [{ path: "code", issue: cause.code }]);
  }
  return accountErrorResponse(cause);
}

/** Service-role write with the actor (the database checks the actor's role). */
export async function write<T>(fn: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await admin().rpc(fn, args);
  if (error) throw toHostelError(error);
  return data as T;
}

/** Read through the signed-in user's client (school, role and warden checked inside). */
export async function read<T>(fn: string, args: Record<string, unknown> = {}): Promise<T | null> {
  const { data, error } = await (await reader()).rpc(fn, args);
  if (error) throw toHostelError(error);
  return (data as T | null) ?? null;
}

export const NO_STORE = { "Cache-Control": "no-store" };
