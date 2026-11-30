import type { SupabaseClient } from "@supabase/supabase-js";
import { screenDef, type ScreenDef } from "@/config/form-fields";
import type { Role } from "@/lib/roles";
import { createAdminSupabase } from "@/lib/supabase/admin";
import type { Database } from "@/lib/supabase/database.types";
import { AccountError } from "@/modules/accounts/account-service";
import { toAccountError } from "@/modules/accounts/server/accounts-db";
import type { FieldValue, ScreenConfig } from "@/modules/form-config/field-config";
import { loadScreenConfig } from "@/modules/form-config/server/load-config";
import { DUPLICATE_MESSAGE, SCREEN_OF, type AcademicKind, type ClassDetail } from "../schemas";

type Actor = { userId: string; ip: string };
type PgError = { code?: string; message: string };

function academicError(kind: AcademicKind, error: PgError): Error {
  if (error.code === "23505") return new AccountError("conflict", DUPLICATE_MESSAGE[kind]);
  if (error.code === "P0002") return new AccountError("not_found", "This record was not found.");
  return toAccountError(error);
}

export async function academicConfig(
  supabase: SupabaseClient<Database>,
  kind: AcademicKind,
  roles: readonly Role[],
): Promise<ScreenConfig | null> {
  const screen = SCREEN_OF[kind];
  return screen ? loadScreenConfig(supabase, screenDef(screen) as ScreenDef, roles) : null;
}

/** Classes or subjects, paged (D-047); archived ones only when asked. */
export async function listAcademic(
  supabase: SupabaseClient<Database>,
  kind: "classes" | "subjects",
  query: { q?: string; archived: boolean; offset: number; limit: number },
) {
  let request = supabase
    .from(kind)
    .select("*", { count: "exact" })
    .range(query.offset, query.offset + query.limit - 1);
  request = query.archived
    ? request.not("archived_at", "is", null)
    : request.is("archived_at", null);
  if (query.q) {
    const q = query.q.replace(/[%_,()]/g, " ");
    request =
      kind === "subjects"
        ? request.or(`name.ilike.%${q}%,code.ilike.%${q}%`)
        : request.ilike("name", `%${q}%`);
  }
  request =
    kind === "classes" ? request.order("display_order").order("name") : request.order("name");
  const { data, error, count } = await request;
  if (error) throw new Error(`${kind} read failed: ${error.message}`);
  return { rows: (data ?? []) as Record<string, unknown>[], total: count ?? 0 };
}

export async function classDetail(supabase: SupabaseClient<Database>, classId: string) {
  const { data, error } = await supabase.rpc("class_detail", { p_class_id: classId });
  if (error) throw new Error(`class detail failed: ${error.message}`);
  return (data as ClassDetail | null) ?? null;
}

export async function saveAcademic(
  actor: Actor,
  kind: AcademicKind,
  id: string | null,
  values: Record<string, FieldValue>,
) {
  const { data, error } = await createAdminSupabase().rpc("academic_save", {
    p_actor: actor.userId,
    p_kind: kind,
    p_id: id as string,
    p_values: values,
    p_ip: actor.ip,
  });
  if (error) throw academicError(kind, error);
  return data as string;
}

export async function archiveAcademic(
  actor: Actor,
  kind: "classes" | "sections" | "subjects",
  id: string,
  archived: boolean,
) {
  const { error } = await createAdminSupabase().rpc("academic_archive", {
    p_actor: actor.userId,
    p_kind: kind,
    p_id: id,
    p_archived: archived,
    p_ip: actor.ip,
  });
  if (error) throw academicError(kind, error);
}

export async function deleteAcademic(actor: Actor, kind: AcademicKind, id: string) {
  const { error } = await createAdminSupabase().rpc("academic_delete", {
    p_actor: actor.userId,
    p_kind: kind,
    p_id: id,
    p_ip: actor.ip,
  });
  if (error) throw academicError(kind, error);
}

export async function setClassTeacher(actor: Actor, sectionId: string, teacherId: string | null) {
  const { error } = await createAdminSupabase().rpc("class_teacher_set", {
    p_actor: actor.userId,
    p_section_id: sectionId,
    p_teacher_employee_id: teacherId as string,
    p_ip: actor.ip,
  });
  if (error) throw academicError("sections", error);
}
