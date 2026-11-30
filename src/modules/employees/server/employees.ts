import type { FieldValue } from "@/modules/form-config/field-config";
import type { SupabaseClient } from "@supabase/supabase-js";
import { screenDef, type ScreenDef } from "@/config/form-fields";
import type { Role } from "@/lib/roles";
import { createAdminSupabase } from "@/lib/supabase/admin";
import type { Database } from "@/lib/supabase/database.types";
import { AccountError } from "@/modules/accounts/account-service";
import { toAccountError } from "@/modules/accounts/server/accounts-db";
import { loadScreenConfig } from "@/modules/form-config/server/load-config";
import type { EmployeeRow } from "../schemas";

export const EMPLOYEE_SCREEN = screenDef("employees") as ScreenDef;
type Actor = { userId: string; schoolId: string; ip: string };
type PgError = { code?: string; message: string };

/** Database rule errors in words for the Owner/Manager. */
function employeeError(error: PgError): Error {
  if (error.code === "23505")
    return new AccountError("conflict", "This employee code is already used.");
  if (error.code === "P0002") return new AccountError("not_found", "This employee was not found.");
  return toAccountError(error);
}

export async function employeeConfig(supabase: SupabaseClient<Database>, roles: readonly Role[]) {
  return loadScreenConfig(supabase, EMPLOYEE_SCREEN, roles);
}

export async function listEmployees(
  supabase: SupabaseClient<Database>,
  query: { q?: string; status?: "active" | "inactive"; type?: EmployeeRow["employment_type"] },
  page: { limit: number; offset: number },
): Promise<{ rows: EmployeeRow[]; total: number } | null> {
  const { data, error } = await supabase.rpc("list_employees", {
    p_q: query.q ?? null,
    p_status: query.status ?? null,
    p_type: query.type ?? null,
    p_limit: page.limit,
    p_offset: page.offset,
  });
  if (error) throw new Error(`employee list failed: ${error.message}`);
  return (data as { rows: EmployeeRow[]; total: number } | null) ?? null;
}

/**
 * One employee as the caller may see it (RLS: O/M/A, or the own row), with a photo URL.
 * PAN, bank and SSF/PF (D-081) are added only for the Owner, the Accountant or the
 * employee themself; the database refuses them to everyone else.
 */
export async function getEmployee(supabase: SupabaseClient<Database>, id: string) {
  const [{ data, error }, privateFields] = await Promise.all([
    supabase.from("employees").select(EMPLOYEE_COLUMNS).eq("id", id).maybeSingle(),
    supabase.rpc("employee_private_fields", { p_employee_id: id }),
  ]);
  if (error) throw new Error(`employee read failed: ${error.message}`);
  if (!data) return null;
  let photoUrl: string | null = null;
  if (data.photo_path) {
    const signed = await createAdminSupabase()
      .storage.from("school-assets")
      .createSignedUrl(data.photo_path, 3600);
    photoUrl = signed.data?.signedUrl ?? null;
  }
  const extra = (privateFields.data as Record<string, string | null> | null) ?? {};
  return { ...data, ...extra, photoUrl } as EmployeeRow;
}

/** Columns every reader may select (no school, audit, delete or private columns, D-081). */
const EMPLOYEE_COLUMNS =
  "id, code, full_name, employment_type, designation, phone, joined_on, status, status_reason, status_date, photo_path, province_id, district_id, municipality_id, ward_no, tole, date_of_birth, gender, email, qualification, emergency_contact_name, emergency_contact_phone, emergency_contact_relation, created_at, updated_at";
export async function saveEmployee(
  actor: Actor,
  id: string | null,
  values: Record<string, FieldValue>,
) {
  const { data, error } = await createAdminSupabase().rpc("employee_save", {
    p_actor: actor.userId,
    p_id: id as string,
    p_values: values,
    p_ip: actor.ip,
  });
  if (error) throw employeeError(error);
  return data as string;
}

export async function setEmployeeStatus(
  actor: Actor,
  id: string,
  status: "active" | "inactive",
  reason: string,
  date: string,
) {
  const { error } = await createAdminSupabase().rpc("employee_set_status", {
    p_actor: actor.userId,
    p_id: id,
    p_status: status,
    p_reason: reason,
    p_date: date,
    p_ip: actor.ip,
  });
  if (error) throw employeeError(error);
}

export async function linkLogin(actor: Actor, id: string, userId: string | null) {
  const { error } = await createAdminSupabase().rpc("employee_link_login", {
    p_actor: actor.userId,
    p_id: id,
    p_user_id: userId as string,
    p_ip: actor.ip,
  });
  if (error) throw employeeError(error);
}

export async function deleteEmployee(actor: Actor, id: string) {
  const { error } = await createAdminSupabase().rpc("employee_delete", {
    p_actor: actor.userId,
    p_id: id,
    p_ip: actor.ip,
  });
  if (error) throw employeeError(error);
}

export async function nextEmployeeCode(supabase: SupabaseClient<Database>) {
  const { data } = await supabase.rpc("employee_next_code");
  return (data as string | null) ?? "EMP-0001";
}
