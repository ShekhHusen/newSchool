import { NextResponse, type NextRequest } from "next/server";
import { createServerSupabase } from "@/lib/supabase/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { STUDENT_EDITORS } from "@/modules/students/server/roles";
import { nextStudentNo } from "@/modules/students/server/students";

export const dynamic = "force-dynamic";

/** GET /api/v1/students/next-number: suggested number for a new student (O, M). */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, STUDENT_EDITORS);
  if (auth.response) return auth.response;
  const studentNo = await nextStudentNo(await createServerSupabase());
  return NextResponse.json({ data: { studentNo } }, { headers: { "Cache-Control": "no-store" } });
}
