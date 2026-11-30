import { NextResponse, type NextRequest } from "next/server";
import { apiError } from "@/lib/errors";
import { LOOKUP_LIMIT } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { FOUNDER_READERS } from "@/modules/founders/schemas";
import { NO_STORE, read } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/** GET /api/v1/founders/lookup?q&all (O, A): async search (D-047), active only unless all=1. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, FOUNDER_READERS);
  if (auth.response) return auth.response;
  const q = (request.nextUrl.searchParams.get("q") ?? "").trim().slice(0, 100);
  try {
    const data = await read<{ rows: { id: string; name: string; phone: string | null }[] }>(
      "list_founders",
      {
        p_q: q || null,
        p_include_archived: request.nextUrl.searchParams.get("all") === "1",
        p_limit: LOOKUP_LIMIT,
        p_offset: 0,
      },
    );
    const rows = (data?.rows ?? []).map((row) => ({
      value: row.id,
      label: row.phone ? `${row.name} · ${row.phone}` : row.name,
    }));
    return NextResponse.json({ data: { rows } }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not search the founders.");
  }
}
