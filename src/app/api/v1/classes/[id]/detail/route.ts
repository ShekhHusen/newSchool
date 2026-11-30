import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { classDetail } from "@/modules/academics/server/academics";
import { requireApiUser } from "@/modules/auth/server/guard";

export const dynamic = "force-dynamic";

/** GET /api/v1/classes/:id/detail: sections, class teachers and subjects (all signed-in). */
export async function GET(_request: NextRequest, context: { params: Promise<{ id: string }> }) {
  const guard = await requireApiUser();
  if (guard.response) return guard.response;
  const id = z.uuid().safeParse((await context.params).id);
  if (!id.success) return apiError("NOT_FOUND", "This class was not found.");
  try {
    const data = await classDetail(await createServerSupabase(), id.data);
    if (!data) return apiError("NOT_FOUND", "This class was not found.");
    return NextResponse.json({ data }, { headers: { "Cache-Control": "no-store" } });
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not load the class.");
  }
}
