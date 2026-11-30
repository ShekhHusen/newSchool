import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { LOOKUP_LIMIT } from "@/lib/paging";
import { createServerSupabase } from "@/lib/supabase/server";
import { listAcademic } from "@/modules/academics/server/academics";
import { requireApiUser } from "@/modules/auth/server/guard";

export const dynamic = "force-dynamic";

/** GET /api/v1/subjects/lookup?q=: active subjects for pick lists (max 20, D-047). */
export async function GET(request: NextRequest) {
  const guard = await requireApiUser();
  if (guard.response) return guard.response;
  const query = z
    .object({ q: z.string().trim().max(100).default("") })
    .safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  try {
    const { rows } = await listAcademic(await createServerSupabase(), "subjects", {
      q: query.data.q || undefined,
      archived: false,
      offset: 0,
      limit: LOOKUP_LIMIT,
    });
    return NextResponse.json(
      {
        data: {
          rows: rows.map((row) => ({ value: String(row.id), label: `${row.name} (${row.code})` })),
        },
      },
      { headers: { "Cache-Control": "no-store" } },
    );
  } catch {
    return apiError("INTERNAL", "Could not search.");
  }
}
