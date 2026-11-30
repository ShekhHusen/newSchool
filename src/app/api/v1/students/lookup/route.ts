import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { STUDENT_OFFICE } from "@/modules/students/server/roles";
import { lookupStudents } from "@/modules/students/server/students";

export const dynamic = "force-dynamic";

/** GET /api/v1/students/lookup?q=&all=1: async student search by number or name (O, M, A; max 20). */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, STUDENT_OFFICE);
  if (auth.response) return auth.response;
  const query = z
    .object({ q: z.string().trim().max(100).default(""), all: z.literal("1").optional() })
    .safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  try {
    const rows = await lookupStudents(await createServerSupabase(), query.data.q, !query.data.all);
    return NextResponse.json({ data: { rows } }, { headers: { "Cache-Control": "no-store" } });
  } catch {
    return apiError("INTERNAL", "Could not search.");
  }
}
