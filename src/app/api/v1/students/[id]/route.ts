import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireRole } from "@/modules/auth/server/require-role";
import { visibleValues } from "@/modules/form-config/field-config";
import { ALWAYS_KEEP } from "@/modules/students/schemas";
import { parseStudentBody } from "@/modules/students/server/body";
import { STUDENT_EDITORS } from "@/modules/students/server/roles";
import {
  getStudent,
  guardianConfig,
  saveStudent,
  studentConfig,
} from "@/modules/students/server/students";
import {
  applyStudentTransport,
  parseStudentTransport,
} from "@/modules/transport/server/student-body";

export const dynamic = "force-dynamic";
type Context = { params: Promise<{ id: string }> };
const headers = { "Cache-Control": "no-store" };

async function idOf(context: Context) {
  const parsed = z.uuid().safeParse((await context.params).id);
  return parsed.success ? parsed.data : null;
}

/** GET /api/v1/students/:id (O, M, A; a Teacher own classes; else 404). */
export async function GET(request: NextRequest, context: Context) {
  const auth = await requireRole(request);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return apiError("NOT_FOUND", "This student was not found.");
  try {
    const supabase = await createServerSupabase();
    const [student, guardian, record] = await Promise.all([
      studentConfig(supabase, auth.me.roles),
      guardianConfig(supabase, auth.me.roles),
      getStudent(supabase, id),
    ]);
    if (!record) return apiError("NOT_FOUND", "This student was not found.");
    return NextResponse.json(
      {
        data: {
          ...visibleValues(record, student.fields, ALWAYS_KEEP),
          guardians: record.guardians.map((row) =>
            visibleValues(row, guardian.fields, ["id", "is_primary"]),
          ),
          config: student,
          guardianConfig: guardian,
        },
      },
      { headers },
    );
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not load the student.");
  }
}

/**
 * PATCH /api/v1/students/:id (O, M): only the given fields; the number cannot change.
 * `transport`: a stop to assign or change, `null` to end it with this month (T4.2).
 */
export async function PATCH(request: NextRequest, context: Context) {
  const auth = await requireRole(request, STUDENT_EDITORS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return apiError("NOT_FOUND", "This student was not found.");
  try {
    const supabase = await createServerSupabase();
    const [student, guardian] = await Promise.all([
      studentConfig(supabase, auth.me.roles),
      guardianConfig(supabase, auth.me.roles),
    ]);
    const raw = await request.json().catch(() => null);
    const parsed = parseStudentBody(raw, student, guardian, { partial: true });
    if (!parsed.ok) return validationError(parsed.error);
    const transport = parseStudentTransport(raw, student);
    if (!transport.ok) return validationError(transport.error);
    await saveStudent(auth.actor, id, parsed.values, parsed.guardians);
    const extra = await applyStudentTransport(auth.actor, id, transport.change);
    return NextResponse.json({ data: { saved: true, ...extra } }, { headers });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
