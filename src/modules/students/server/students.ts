import type { SupabaseClient } from "@supabase/supabase-js";
import { screenDef, type ScreenDef } from "@/config/form-fields";
import type { Role } from "@/lib/roles";
import { createAdminSupabase } from "@/lib/supabase/admin";
import type { Database } from "@/lib/supabase/database.types";
import { ruleError, type PgError } from "@/lib/supabase/rule-error";
import type { Actor } from "@/modules/auth/server/require-role";
import type { FieldValue } from "@/modules/form-config/field-config";
import { loadScreenConfig } from "@/modules/form-config/server/load-config";
import { paisaToRupees, type StudentDetail, type StudentListRow } from "../schemas";

export const STUDENT_SCREEN = screenDef("students") as ScreenDef;
export const GUARDIAN_SCREEN = screenDef("guardians") as ScreenDef;
type Client = SupabaseClient<Database>;

const studentError = (error: PgError) =>
  ruleError(error, {
    notFound: "This student was not found.",
    duplicate: "This student number is already used.",
    forbidden: "Only the Owner or Manager can change students.",
  });

export const studentConfig = (supabase: Client, roles: readonly Role[]) =>
  loadScreenConfig(supabase, STUDENT_SCREEN, roles);
export const guardianConfig = (supabase: Client, roles: readonly Role[]) =>
  loadScreenConfig(supabase, GUARDIAN_SCREEN, roles);

export async function listStudents(
  supabase: Client,
  query: {
    q?: string;
    classId?: string;
    sectionId?: string;
    status: "active" | "inactive" | "all";
  },
  page: { limit: number; offset: number },
): Promise<{ rows: StudentListRow[]; total: number }> {
  const { data, error } = await supabase.rpc("list_students", {
    p_q: query.q ?? null,
    p_class_id: query.classId ?? null,
    p_section_id: query.sectionId ?? null,
    p_status: query.status === "all" ? null : query.status,
    p_limit: page.limit,
    p_offset: page.offset,
  });
  if (error) throw new Error(`student list failed: ${error.message}`);
  return (data as { rows: StudentListRow[]; total: number } | null) ?? { rows: [], total: 0 };
}

/**
 * One student as the caller may see it (RLS: O/M/A, or a Teacher's own class), with the
 * opening balance in rupees and a photo URL. Restricted fields are added only for the
 * Owner and Manager; the database returns null to everyone else.
 */
export async function getStudent(supabase: Client, id: string): Promise<StudentDetail | null> {
  const [{ data, error }, privateFields] = await Promise.all([
    supabase.rpc("get_student", { p_id: id }),
    supabase.rpc("student_private_fields", { p_student_id: id }),
  ]);
  if (error) throw new Error(`student read failed: ${error.message}`);
  if (!data) return null;
  const row = data as StudentDetail & {
    photo_path?: string | null;
    opening_balance_paisa?: number;
  };
  let photoUrl: string | null = null;
  if (row.photo_path) {
    const signed = await createAdminSupabase()
      .storage.from("school-assets")
      .createSignedUrl(row.photo_path, 3600);
    photoUrl = signed.data?.signedUrl ?? null;
  }
  const extra = (privateFields.data as Record<string, string | null> | null) ?? {};
  return {
    ...row,
    ...extra,
    opening_balance: paisaToRupees(row.opening_balance_paisa ?? 0),
    photoUrl,
  };
}

export async function saveStudent(
  actor: Actor,
  id: string | null,
  values: Record<string, FieldValue>,
  guardians: Record<string, FieldValue>[] | null,
) {
  const { data, error } = await createAdminSupabase().rpc("student_save", {
    p_actor: actor.userId,
    p_id: id as string,
    p_values: values,
    p_guardians:
      guardians as unknown as Database["public"]["Functions"]["student_save"]["Args"]["p_guardians"],
    p_ip: actor.ip,
  });
  if (error) throw studentError(error);
  return data as string;
}

export async function deactivateStudent(
  actor: Actor,
  id: string,
  input: { reason: "left" | "tc_issued" | "passed_out"; date: string; note: string; tcNo: string },
) {
  const { error } = await createAdminSupabase().rpc("student_deactivate", {
    p_actor: actor.userId,
    p_id: id,
    p_reason: input.reason,
    p_date: input.date,
    p_note: input.note,
    p_tc_no: input.tcNo,
    p_ip: actor.ip,
  });
  if (error) throw studentError(error);
}

export async function readmitStudent(
  actor: Actor,
  id: string,
  input: {
    date: string;
    classId: string;
    sectionId: string | null;
    rollNo: number | null;
    reason: string;
  },
) {
  const { error } = await createAdminSupabase().rpc("student_readmit", {
    p_actor: actor.userId,
    p_id: id,
    p_date: input.date,
    p_class_id: input.classId,
    p_section_id: input.sectionId as string,
    p_roll_no: input.rollNo as number,
    p_reason: input.reason,
    p_ip: actor.ip,
  });
  if (error) throw studentError(error);
}

export async function linkSibling(actor: Actor, id: string, siblingId: string) {
  const { error } = await createAdminSupabase().rpc("student_link_sibling", {
    p_actor: actor.userId,
    p_student: id,
    p_sibling: siblingId,
    p_ip: actor.ip,
  });
  if (error) throw studentError(error);
}

export async function unlinkFamily(actor: Actor, id: string) {
  const { error } = await createAdminSupabase().rpc("student_unlink_family", {
    p_actor: actor.userId,
    p_student: id,
    p_ip: actor.ip,
  });
  if (error) throw studentError(error);
}

export async function siblingSuggestions(supabase: Client, id: string) {
  const { data } = await supabase.rpc("sibling_suggestions", { p_student: id });
  return (data as unknown[] | null) ?? [];
}

export async function lookupStudents(supabase: Client, q: string, activeOnly: boolean) {
  const { data, error } = await supabase.rpc("student_lookup", {
    p_q: q || null,
    p_active_only: activeOnly,
  });
  if (error) throw new Error(`student lookup failed: ${error.message}`);
  return (data as { value: string; label: string }[] | null) ?? [];
}

export async function nextStudentNo(supabase: Client) {
  const { data } = await supabase.rpc("student_next_no");
  return (data as string | null) ?? "STU-0001";
}
