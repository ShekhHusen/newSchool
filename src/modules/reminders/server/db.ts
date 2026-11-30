import type { SupabaseClient } from "@supabase/supabase-js";
import { createAdminSupabase } from "@/lib/supabase/admin";
import { ruleError, type PgError } from "@/lib/supabase/rule-error";
import { MoneyRuleError, reader } from "@/modules/money/server/money";
import { conflictCode } from "@/modules/money/schemas";

// Reminder functions are not in the generated types yet (`pnpm db:types` on the owner's
// PC); the database checks the role and the school either way.
const admin = () => createAdminSupabase() as unknown as SupabaseClient;

function toError(error: PgError): Error {
  const code = error.code === "P0001" ? conflictCode(error.message) : null;
  if (code) {
    const text = error.message.replace(/^[A-Z_]+: /, "");
    return new MoneyRuleError(code, `${text.charAt(0).toUpperCase()}${text.slice(1)}.`);
  }
  return ruleError(error, {
    notFound: "This student was not found.",
    forbidden: "Only the Owner, Manager or Accountant can use collection reminders.",
  });
}

/** Service-role write with the actor (the database checks the actor's role). */
export async function write<T>(fn: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await admin().rpc(fn, args);
  if (error) throw toError(error);
  return data as T;
}

/** Read through the signed-in user's client (the function checks school and role). */
export async function read<T>(fn: string, args: Record<string, unknown> = {}): Promise<T> {
  const { data, error } = await (await reader()).rpc(fn, args);
  if (error) throw toError(error);
  return data as T;
}
