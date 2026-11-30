import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_READERS, NO_STORE, notFound, read } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/** GET /api/v1/students/:id/dues (O, M, A): open dues oldest first, due and advance. */
export async function GET(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const id = z.uuid().safeParse((await context.params).id);
  if (!id.success) return notFound("student");
  try {
    const data = await read("student_dues", { p_student: id.data });
    if (!data) return notFound("student");
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not load the dues.");
  }
}
