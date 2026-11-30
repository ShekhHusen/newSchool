import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { MANAGERS } from "@/modules/academics/server/route-factory";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { deleteExam, examDetail, parseExamBody, saveExam } from "@/modules/exams/server/exams";

export const dynamic = "force-dynamic";
const headers = { "Cache-Control": "no-store" };
type Context = { params: Promise<{ id: string }> };

async function examId(context: Context) {
  const id = z.uuid().safeParse((await context.params).id);
  return id.success ? id.data : null;
}

/** GET /api/v1/exams/:id: the exam with its class, year and setup counts (O, M). */
export async function GET(request: NextRequest, context: Context) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const id = await examId(context);
  if (!id) return apiError("NOT_FOUND", "This exam was not found.");
  try {
    const data = await examDetail(await createServerSupabase(), id);
    if (!data) return apiError("NOT_FOUND", "This exam was not found.");
    return NextResponse.json({ data }, { headers });
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not load the exam.");
  }
}

/** PATCH /api/v1/exams/:id: name, dates, weightage (O, M); closed exams refuse. */
export async function PATCH(request: NextRequest, context: Context) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const id = await examId(context);
  if (!id) return apiError("NOT_FOUND", "This exam was not found.");
  try {
    const parsed = await parseExamBody(
      await createServerSupabase(),
      auth.me.roles,
      await request.json().catch(() => null),
      false,
    );
    if (!parsed.ok) return parsed.response;
    await saveExam(auth.actor, id, parsed.values);
    return NextResponse.json({ data: { saved: true } }, { headers });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}

/** DELETE /api/v1/exams/:id: only a draft exam (O, M). */
export async function DELETE(request: NextRequest, context: Context) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const id = await examId(context);
  if (!id) return apiError("NOT_FOUND", "This exam was not found.");
  try {
    await deleteExam(auth.actor, id);
    return NextResponse.json({ data: { deleted: true } }, { headers });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
