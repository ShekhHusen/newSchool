import { NextResponse } from "next/server";
import type { SupabaseClient } from "@supabase/supabase-js";
import { createAdminSupabase } from "@/lib/supabase/admin";
import { ruleError } from "@/lib/supabase/rule-error";
import { createServerSupabase } from "@/lib/supabase/server";
import type { Role } from "@/lib/roles";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";

/** PRD §4: who does what in attendance (the database checks every role again). */
export const OFFICE: readonly Role[] = ["owner", "manager", "accountant"];
export const TYPE_EDITORS: readonly Role[] = ["owner", "accountant"];
export const STUDENT_MARKERS: readonly Role[] = ["owner", "manager", "teacher"];
export const LEAVE_DECIDERS: readonly Role[] = ["owner", "manager"];
export const EVENT_EDITORS: readonly Role[] = ["owner", "manager"];
export const NO_STORE = { "Cache-Control": "no-store" };

// Attendance functions are not in the generated types yet (`pnpm db:types` on the
// owner's PC regenerates them), so calls go through untyped clients.
const admin = () => createAdminSupabase() as unknown as SupabaseClient;
const reader = async () => (await createServerSupabase()) as unknown as SupabaseClient;

/** Service-role write with the actor; rule errors become API errors. */
export async function write<T>(fn: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await admin().rpc(fn, args);
  if (error) {
    throw ruleError(error, {
      notFound: "This record was not found.",
      forbidden: "You do not have permission for this attendance.",
    });
  }
  return data as T;
}

/** Read through the signed-in user's client (RLS and the function's own checks apply). */
export async function read<T>(fn: string, args: Record<string, unknown> = {}): Promise<T> {
  const { data, error } = await (await reader()).rpc(fn, args);
  if (error) {
    throw ruleError(error, {
      notFound: "This record was not found.",
      forbidden: "You do not have permission to see this attendance.",
    });
  }
  return data as T;
}

/** Read a set-returning function one page at a time (D-047). */
export async function readPage<T>(
  fn: string,
  args: Record<string, unknown>,
  offset: number,
  limit: number,
): Promise<T[]> {
  const { data, error } = await (await reader()).rpc(fn, args).range(offset, offset + limit - 1);
  if (error) throw new Error(`${fn} failed: ${error.message}`);
  return (data as T[] | null) ?? [];
}

/** Rule errors → 403/404/409/422; anything else is logged and answered with a plain 500. */
export const errorResponse = (cause: unknown): NextResponse => accountErrorResponse(cause);
