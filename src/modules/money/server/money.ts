import { NextResponse } from "next/server";
import type { SupabaseClient } from "@supabase/supabase-js";
import { apiError, validationError } from "@/lib/errors";
import type { Role } from "@/lib/roles";
import { createAdminSupabase } from "@/lib/supabase/admin";
import { ruleError, type PgError } from "@/lib/supabase/rule-error";
import { createServerSupabase } from "@/lib/supabase/server";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireRole, type Actor } from "@/modules/auth/server/require-role";
import type { Me } from "@/modules/auth/schemas";
import { conflictCode, idempotencyKeySchema } from "../schemas";

/** PRD §4: collection, receipts, vouchers, dues, day closing O/A; Day Book and ledgers view O/M/A. */
export const MONEY_POSTERS: readonly Role[] = ["owner", "accountant"];
export const MONEY_READERS: readonly Role[] = ["owner", "manager", "accountant"];
export const NO_STORE = { "Cache-Control": "no-store" };

// The money functions after T1.10 are not in the generated types yet (`pnpm db:types`
// regenerates them on the owner's PC). Calls go through untyped clients; the database
// checks the actor's role and the school either way.
const admin = () => createAdminSupabase() as unknown as SupabaseClient;
export const reader = async () => (await createServerSupabase()) as unknown as SupabaseClient;

export class MoneyRuleError extends Error {
  constructor(
    readonly code: string,
    message: string,
  ) {
    super(message);
  }
}

const sentence = (text: string) => `${text.charAt(0).toUpperCase()}${text.slice(1)}.`;

function toError(error: PgError): Error {
  if (error.code === "P0001") {
    const code = conflictCode(error.message);
    return new MoneyRuleError(
      code ?? "CONFLICT",
      sentence(error.message.replace(/^[A-Z_]+: /, "")),
    );
  }
  return ruleError(error, {
    notFound: "A record in this entry was not found.",
    forbidden: "Only the Owner or Accountant can post money.",
  });
}

/** Calls a service-role money function with the actor; database rule errors become API errors. */
export async function post<T>(fn: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await admin().rpc(fn, args);
  if (error) throw toError(error);
  return data as T;
}

/** Reads through the signed-in user's client (RLS and the function's role check apply). */
export async function read<T>(fn: string, args: Record<string, unknown>): Promise<T | null> {
  const { data, error } = await (await reader()).rpc(fn, args);
  if (error) throw new Error(`${fn} failed: ${error.message}`);
  return (data as T | null) ?? null;
}

export function moneyErrorResponse(cause: unknown): NextResponse {
  if (cause instanceof MoneyRuleError) {
    return NextResponse.json(
      {
        error: {
          code: "CONFLICT",
          message: cause.message,
          details: [{ path: "code", issue: cause.code }],
        },
      },
      { status: 409, headers: NO_STORE },
    );
  }
  return accountErrorResponse(cause);
}

/** Guard + Idempotency-Key header for a money POST (API.md §1, D-068). */
export async function requirePoster(
  request: Request,
): Promise<{ me: Me; actor: Actor; key: string; response?: never } | { response: NextResponse }> {
  const auth = await requireRole(request, MONEY_POSTERS);
  if (auth.response) return { response: auth.response };
  const key = idempotencyKeySchema.safeParse(request.headers.get("Idempotency-Key") ?? undefined);
  if (!key.success) return { response: validationError(key.error) };
  return { me: auth.me, actor: auth.actor, key: key.data };
}

export const notFound = (what: string) => apiError("NOT_FOUND", `This ${what} was not found.`);
