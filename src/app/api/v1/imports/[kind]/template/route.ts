import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError } from "@/lib/errors";
import { toCsv } from "@/lib/csv";
import { createServerSupabase } from "@/lib/supabase/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { targetsFor } from "@/modules/imports/server/import";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/imports/:kind/template (O, M): CSV header of the columns the school can
 * import now. A field switched off in Configure is not in it (D-045); for GET with
 * `?format=json` the column list is returned for the mapping step.
 */
export async function GET(request: NextRequest, context: { params: Promise<{ kind: string }> }) {
  const auth = await requireRole(request, ["owner", "manager"]);
  if (auth.response) return auth.response;
  const kind = z.enum(["students", "employees"]).safeParse((await context.params).kind);
  if (!kind.success) return apiError("NOT_FOUND", "Unknown import.");
  const { targets } = await targetsFor(await createServerSupabase(), kind.data, auth.me.roles);
  if (request.nextUrl.searchParams.get("format") === "json") {
    return NextResponse.json(
      { data: { targets: targets.map(({ key, label, required }) => ({ key, label, required })) } },
      { headers: { "Cache-Control": "no-store" } },
    );
  }
  return new NextResponse(`${toCsv([targets.map((target) => target.label)])}\r\n`, {
    headers: {
      "Content-Type": "text/csv; charset=utf-8",
      "Content-Disposition": `attachment; filename="${kind.data}-template.csv"`,
      "Cache-Control": "no-store",
    },
  });
}
