import type { SupabaseClient } from "@supabase/supabase-js";
import { createAdminSupabase } from "@/lib/supabase/admin";
import { ruleError, type PgError } from "@/lib/supabase/rule-error";
import { MoneyRuleError, reader } from "@/modules/money/server/money";
import { conflictCode } from "@/modules/money/schemas";

// Transport functions are not in the generated types yet (`pnpm db:types` on the owner's
// PC); the database checks the actor's role and school either way.
const admin = () => createAdminSupabase() as unknown as SupabaseClient;

function toError(error: PgError): Error {
  const code = error.code === "P0001" ? conflictCode(error.message) : null;
  if (code) {
    const text = error.message.replace(/^[A-Z_]+: /, "");
    return new MoneyRuleError(code, `${text.charAt(0).toUpperCase()}${text.slice(1)}.`);
  }
  return ruleError(error, {
    notFound: "This route, stop or student was not found.",
    duplicate: "This name is already used.",
    forbidden: "Only the Owner or Manager can change transport.",
  });
}

/** Service-role write with the actor; rule errors become API errors (moneyErrorResponse). */
export async function write<T>(fn: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await admin().rpc(fn, args);
  if (error) throw toError(error);
  return data as T;
}

/** Read through the signed-in user's client (RLS and the function's role check apply). */
export async function read<T>(fn: string, args: Record<string, unknown> = {}): Promise<T | null> {
  const { data, error } = await (await reader()).rpc(fn, args);
  if (error) throw new Error(`${fn} failed: ${error.message}`);
  return (data as T | null) ?? null;
}
