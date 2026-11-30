import type { SupabaseClient } from "@supabase/supabase-js";
import { createAdminSupabase } from "@/lib/supabase/admin";
import type { Database } from "@/lib/supabase/database.types";
import { AccountError } from "@/modules/accounts/account-service";
import { toAccountError } from "@/modules/accounts/server/accounts-db";
import type { SyncResult } from "@/modules/attendance/schemas";
import type { Assignment, MarksSheet } from "../schemas";

type Actor = { userId: string; ip: string };
type Db = SupabaseClient<Database>;
type PgError = { code?: string; message: string };

const sentence = (text: string) => `${text.charAt(0).toUpperCase()}${text.slice(1)}.`;

function marksError(error: PgError): Error {
  if (error.code === "42501") {
    return new AccountError(
      "forbidden",
      /subjects you teach/.test(error.message)
        ? "You can enter marks only for the subjects you teach."
        : "Not allowed for your role.",
    );
  }
  if (error.code === "P0002") return new AccountError("not_found", sentence(error.message));
  if (error.code === "23505") return new AccountError("conflict", sentence(error.message));
  if (error.code === "23514") {
    return new AccountError(
      "conflict",
      /violates check constraint/.test(error.message)
        ? "A value is not allowed."
        : sentence(error.message),
    );
  }
  return toAccountError(error);
}

const num = (value: unknown) => (value === null || value === undefined ? null : Number(value));

export async function listAssignments(
  supabase: Db,
  paging: { offset: number; limit: number },
): Promise<{ rows: Assignment[]; total: number }> {
  const { data, error } = await supabase.rpc("my_marks_assignments", {
    p_offset: paging.offset,
    p_limit: paging.limit,
  });
  if (error) throw new Error(`marks assignments failed: ${error.message}`);
  const raw = (data ?? { rows: [], total: 0 }) as { rows: Assignment[]; total: number };
  return { rows: raw.rows, total: Number(raw.total) };
}

export async function getSheet(
  supabase: Db,
  query: { examSubjectId: string; sectionId?: string; offset: number; limit: number },
): Promise<MarksSheet | null> {
  const { data, error } = await supabase.rpc("marks_sheet", {
    p_exam_subject: query.examSubjectId,
    p_section: query.sectionId ?? null,
    p_offset: query.offset,
    p_limit: query.limit,
  });
  if (error) throw new Error(`marks sheet failed: ${error.message}`);
  if (!data) return null;
  const raw = data as MarksSheet;
  return {
    ...raw,
    total: Number(raw.total),
    empty: Number(raw.empty),
    components: raw.components.map((row) => ({
      component: row.component,
      full_marks: Number(row.full_marks),
      pass_marks: num(row.pass_marks),
    })),
    rows: raw.rows.map((row) => ({
      ...row,
      marks: Object.fromEntries(
        Object.entries(row.marks ?? {}).map(([key, value]) => [
          key,
          { marks: num(value.marks), absent: value.absent === true },
        ]),
      ),
    })),
  };
}

/** Save one batch (idempotent by batchId); the answer has the shape of the sync queue. */
export async function saveMarks(
  actor: Actor,
  body: {
    batchId: string;
    /** D-148: the sending device (absent from clients before D-148). */
    deviceId?: string;
    examSubjectId: string;
    sectionId: string | null;
    reason: string | null;
    rows: {
      studentId: string;
      component: string;
      marks: number | null;
      absent: boolean;
      clientMarkedAt: string | null;
    }[];
  },
): Promise<SyncResult & { unchanged: number }> {
  const { data, error } = await createAdminSupabase().rpc("marks_save", {
    p_actor: actor.userId,
    p_batch: body.batchId,
    p_exam_subject: body.examSubjectId,
    p_section: body.sectionId,
    p_rows: body.rows.map((row) => ({
      student_id: row.studentId,
      component: row.component,
      marks: row.marks,
      absent: row.absent,
      client_marked_at: row.clientMarkedAt,
    })) as never,
    p_reason: body.reason,
    p_ip: actor.ip,
    p_device: body.deviceId ?? null,
  });
  if (error) throw marksError(error);
  const raw = data as {
    applied: number;
    unchanged: number;
    conflicts: {
      student_id: string;
      component: string;
      reason?: "other_device" | "other_user";
      client_marked_at?: string | null;
    }[];
    duplicate?: boolean;
  };
  return {
    applied: Number(raw.applied),
    skipped: Number(raw.unchanged) + raw.conflicts.length,
    unchanged: Number(raw.unchanged),
    duplicate: raw.duplicate,
    conflicts: raw.conflicts.map((row) => ({
      id: row.student_id,
      component: row.component,
      type_id: "",
      remark: null,
      marked_at: "",
      marked_by_name: null,
      reason: row.reason,
      client_marked_at: row.client_marked_at ?? null,
    })),
  };
}

export async function submitSheet(
  actor: Actor,
  body: { examSubjectId: string; sectionId: string | null },
) {
  const { error } = await createAdminSupabase().rpc("marks_submit", {
    p_actor: actor.userId,
    p_exam_subject: body.examSubjectId,
    p_section: body.sectionId,
    p_ip: actor.ip,
  });
  if (error) throw marksError(error);
}

export async function unlockSheet(
  actor: Actor,
  body: { examSubjectId: string; sectionId: string | null; reason: string },
) {
  const { error } = await createAdminSupabase().rpc("marks_unlock", {
    p_actor: actor.userId,
    p_exam_subject: body.examSubjectId,
    p_section: body.sectionId,
    p_reason: body.reason,
    p_ip: actor.ip,
  });
  if (error) throw marksError(error);
}
