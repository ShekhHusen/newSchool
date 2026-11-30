import type { SupabaseClient } from "@supabase/supabase-js";
import type { z } from "zod";
import { screenDef, type ScreenDef } from "@/config/form-fields";
import type { Role } from "@/lib/roles";
import { createAdminSupabase } from "@/lib/supabase/admin";
import type { Database } from "@/lib/supabase/database.types";
import { ruleError } from "@/lib/supabase/rule-error";
import type { Actor } from "@/modules/auth/server/require-role";
import type { FieldValue } from "@/modules/form-config/field-config";
import { loadScreenConfig } from "@/modules/form-config/server/load-config";
import { toFormValues, type MasterKind, type listQuerySchema } from "../kinds";

type Client = SupabaseClient<Database>;
// Tables after T1.7 are not in the generated types yet (`pnpm db:types` on the owner's
// PC regenerates them); reads go through the untyped client, RLS still applies.
const untyped = (client: Client) => client as unknown as SupabaseClient;

const LIST: Record<MasterKind, { select: string; order: string[]; deleted: boolean }> = {
  bank_accounts: {
    select: "id, name, bank_name, account_ref_masked, is_active, ledger_account_id, accounts(code)",
    order: ["name"],
    deleted: false,
  },
  income_expense_heads: {
    select:
      "id, name, kind, head_group, default_payment_method, is_active, account_id, accounts(code)",
    order: ["kind", "name"],
    deleted: false,
  },
  fee_heads: {
    select:
      "id, name, category, is_refundable, default_frequency, display_order, is_active, income_account_id, accounts(code)",
    order: ["display_order", "name"],
    deleted: false,
  },
  fee_structure_lines: {
    select:
      "id, academic_year_id, class_id, fee_head_id, bs_month, amount_paisa, due_day, applies_to, fee_heads(name, display_order), classes(name)",
    order: ["bs_month"],
    deleted: true,
  },
  student_fee_plan_lines: {
    select:
      "id, student_id, fee_head_id, bs_month, amount_paisa, reason, valid_from, valid_to, fee_heads(name)",
    order: ["bs_month"],
    deleted: true,
  },
  concessions: {
    select:
      "id, student_id, concession_type, fee_head_id, value_kind, amount_paisa, percent_bp, valid_from, valid_to, reason, is_active, approved_by, sponsor_name, fee_heads(name), students(student_no, full_name)",
    order: ["valid_from"],
    deleted: true,
  },
};

export const masterConfig = (supabase: Client, kind: MasterKind, roles: readonly Role[]) =>
  loadScreenConfig(supabase, screenDef(kind) as ScreenDef, roles);

/** Paged list for O/M/A (RLS; a Teacher gets nothing). */
export async function listMasters(
  supabase: Client,
  kind: MasterKind,
  filters: z.infer<typeof listQuerySchema>,
  page: { limit: number; offset: number },
) {
  const def = LIST[kind];
  let query = untyped(supabase).from(kind).select(def.select, { count: "exact" });
  if (def.deleted) query = query.is("deleted_at", null);
  // Masters with a name are searchable; lines and concessions filter by their parent.
  if (filters.q && !def.deleted) query = query.ilike("name", `%${filters.q.replace(/[%_]/g, "")}%`);
  if (filters.academicYearId) query = query.eq("academic_year_id", filters.academicYearId);
  if (filters.classId) query = query.eq("class_id", filters.classId);
  if (filters.studentId) query = query.eq("student_id", filters.studentId);
  if (filters.kind) query = query.eq("kind", filters.kind);
  if (filters.active) query = query.eq("is_active", filters.active === "1");
  for (const column of def.order)
    query = query.order(column, { ascending: true, nullsFirst: true });
  const { data, error, count } = await query
    .order("id")
    .range(page.offset, page.offset + page.limit - 1);
  if (error) throw new Error(`${kind} list failed: ${error.message}`);
  return {
    rows: ((data ?? []) as unknown as Record<string, unknown>[]).map(toFormValues),
    total: count ?? 0,
  };
}

const words = {
  notFound: "This record was not found, or a linked record is missing.",
  duplicate: "This already exists (same name, or the same head and month).",
  forbidden: "Only the Owner or Accountant can change this.",
};

export async function saveMaster(
  actor: Actor,
  kind: MasterKind,
  id: string | null,
  values: Record<string, FieldValue>,
) {
  const { data, error } = await createAdminSupabase().rpc("money_master_save", {
    p_actor: actor.userId,
    p_kind: kind,
    p_id: id as string,
    p_values: values,
    p_ip: actor.ip,
  });
  if (error) throw ruleError(error, words);
  return data as string;
}

export async function deleteMaster(actor: Actor, kind: MasterKind, id: string) {
  const { error } = await createAdminSupabase().rpc("money_master_delete", {
    p_actor: actor.userId,
    p_kind: kind,
    p_id: id,
    p_ip: actor.ip,
  });
  if (error) throw ruleError(error, words);
}
