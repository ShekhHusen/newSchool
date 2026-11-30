import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { createServerSupabase } from "@/lib/supabase/server";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireRole } from "@/modules/auth/server/require-role";
import { listQuerySchema } from "@/modules/students/schemas";
import { parseStudentBody } from "@/modules/students/server/body";
import { STUDENT_EDITORS } from "@/modules/students/server/roles";
import {
  guardianConfig,
  listStudents,
  saveStudent,
  studentConfig,
} from "@/modules/students/server/students";
import {
  applyStudentTransport,
  parseStudentTransport,
} from "@/modules/transport/server/student-body";

export const dynamic = "force-dynamic";
const headers = { "Cache-Control": "no-store" };

/**
 * GET /api/v1/students?page&pageSize&q&classId&sectionId&status (O, M, A all; a Teacher
 * only own classes, enforced by RLS). Server-paged (D-047).
 */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const paging = offsetQuerySchema.safeParse(params);
  const filters = listQuerySchema.safeParse(params);
  if (!paging.success) return validationError(paging.error);
  if (!filters.success) return validationError(filters.error);
  try {
    const data = await listStudents(await createServerSupabase(), filters.data, {
      limit: paging.data.pageSize,
      offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers });
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not load the students.");
  }
}

/**
 * POST /api/v1/students (O, M): admission with guardians; fields per Configure; audited.
 * Optional `transport: { stopId, startBsYear, startBsMonth }` assigns the stop (T4.2).
 */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, STUDENT_EDITORS);
  if (auth.response) return auth.response;
  try {
    const supabase = await createServerSupabase();
    const [student, guardian] = await Promise.all([
      studentConfig(supabase, auth.me.roles),
      guardianConfig(supabase, auth.me.roles),
    ]);
    const raw = await request.json().catch(() => null);
    const parsed = parseStudentBody(raw, student, guardian, { partial: false });
    if (!parsed.ok) return validationError(parsed.error);
    const transport = parseStudentTransport(raw, student);
    if (!transport.ok) return validationError(transport.error);
    const id = await saveStudent(auth.actor, null, parsed.values, parsed.guardians ?? []);
    const extra = await applyStudentTransport(auth.actor, id, transport.change);
    return NextResponse.json({ data: { id, ...extra } }, { status: 201, headers });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
