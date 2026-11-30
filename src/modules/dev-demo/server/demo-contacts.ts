import { screenDef, type ScreenDef } from "@/config/form-fields";
import { createAdminSupabase } from "@/lib/supabase/admin";
import type { Database } from "@/lib/supabase/database.types";
import { offsetFor } from "@/lib/paging";
import type { FieldValue } from "@/modules/form-config/field-config";

// Development-only demo for field configuration (T0.8b, D-076). Reads and writes use the
// service role scoped to the caller's school (D-156: app users have no SELECT on the table).

export const DEMO_CONTACT_SCREEN = screenDef("dev_demo_contact") as ScreenDef;

const COLUMNS = "id, name, phone, email, note, created_at";

export type DemoContact = {
  id: string;
  name: string;
  phone: string | null;
  email: string | null;
  note: string | null;
  created_at: string;
};

export async function listDemoContacts(
  schoolId: string,
  page: number,
  pageSize: number,
): Promise<{ rows: DemoContact[]; total: number }> {
  const from = offsetFor(page, pageSize);
  const { data, error, count } = await createAdminSupabase()
    .from("dev_demo_contacts")
    .select(COLUMNS, { count: "exact" })
    .eq("school_id", schoolId)
    .is("deleted_at", null)
    .order("created_at", { ascending: false })
    .order("id", { ascending: false })
    .range(from, from + pageSize - 1);
  if (error) throw new Error(`demo contacts read failed: ${error.message}`);
  return { rows: data ?? [], total: count ?? 0 };
}

type Values = Record<string, FieldValue>;
type ContactUpdate = Database["public"]["Tables"]["dev_demo_contacts"]["Update"];

const textOrNull = (value: FieldValue | undefined) => (typeof value === "string" ? value : null);

/** Only the registry's columns, typed for the table (the validator already checked them). */
function toColumns(values: Values): ContactUpdate {
  const columns: ContactUpdate = {};
  if (typeof values.name === "string") columns.name = values.name;
  if ("phone" in values) columns.phone = textOrNull(values.phone);
  if ("email" in values) columns.email = textOrNull(values.email);
  if ("note" in values) columns.note = textOrNull(values.note);
  return columns;
}

async function audit(input: {
  schoolId: string;
  userId: string;
  action: "create" | "update";
  recordId: string;
  before: Values | null;
  after: Values;
  ip: string;
}) {
  const { error } = await createAdminSupabase().from("audit_logs").insert({
    school_id: input.schoolId,
    user_id: input.userId,
    action: input.action,
    table_name: "dev_demo_contacts",
    record_id: input.recordId,
    before: input.before,
    after: input.after,
    ip: input.ip,
  });
  if (error) throw new Error(`audit failed: ${error.message}`);
}

export async function createDemoContact(
  actor: { userId: string; schoolId: string; ip: string },
  values: Values,
): Promise<DemoContact> {
  const { data, error } = await createAdminSupabase()
    .from("dev_demo_contacts")
    .insert({
      ...toColumns(values),
      name: String(values.name),
      school_id: actor.schoolId,
      created_by: actor.userId,
    })
    .select(COLUMNS)
    .single();
  if (error) throw new Error(`demo contact create failed: ${error.message}`);
  await audit({ ...actor, action: "create", recordId: data.id, before: null, after: values });
  return data;
}

/** Updates only the given fields; hidden fields are never in `values`, so their data stays. */
export async function updateDemoContact(
  actor: { userId: string; schoolId: string; ip: string },
  id: string,
  values: Values,
): Promise<DemoContact | null> {
  const admin = createAdminSupabase();
  const { data: before, error: readError } = await admin
    .from("dev_demo_contacts")
    .select(COLUMNS)
    .eq("id", id)
    .eq("school_id", actor.schoolId)
    .is("deleted_at", null)
    .maybeSingle();
  if (readError) throw new Error(`demo contact read failed: ${readError.message}`);
  if (!before) return null;
  if (Object.keys(values).length === 0) return before;

  const { data, error } = await admin
    .from("dev_demo_contacts")
    .update(toColumns(values))
    .eq("id", id)
    .eq("school_id", actor.schoolId)
    .select(COLUMNS)
    .single();
  if (error) throw new Error(`demo contact update failed: ${error.message}`);
  const changedBefore = Object.fromEntries(
    Object.keys(values).map((key) => [key, (before as Record<string, FieldValue>)[key] ?? null]),
  );
  await audit({ ...actor, action: "update", recordId: id, before: changedBefore, after: values });
  return data;
}
