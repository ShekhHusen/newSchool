import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { lookupQuerySchema } from "@/modules/academics/schemas";
import { requireApiUser } from "@/modules/auth/server/guard";

export const dynamic = "force-dynamic";

const LABELS = {
  metropolitan: "Metropolitan City",
  sub_metropolitan: "Sub-Metropolitan City",
  municipality: "Municipality",
  rural_municipality: "Rural Municipality",
} as const;

/**
 * GET /api/v1/lookups/provinces | districts?parent=<province> | municipalities?parent=<district>
 * (all signed-in users). Short lists (at most a few dozen), so no paging.
 */
export async function GET(request: NextRequest, context: { params: Promise<{ kind: string }> }) {
  const guard = await requireApiUser();
  if (guard.response) return guard.response;
  const parsed = lookupQuerySchema.safeParse({
    kind: (await context.params).kind,
    parent: request.nextUrl.searchParams.get("parent") ?? undefined,
  });
  if (!parsed.success) return validationError(parsed.error);
  const { kind, parent } = parsed.data;
  if (kind !== "provinces" && !parent)
    return apiError("VALIDATION_ERROR", "Choose the parent first.");

  const supabase = await createServerSupabase();
  const result =
    kind === "provinces"
      ? await supabase.from("provinces").select("id, name").order("id")
      : kind === "districts"
        ? await supabase
            .from("districts")
            .select("id, name")
            .eq("province_id", parent!)
            .order("name")
        : await supabase
            .from("municipalities")
            .select("id, name, kind")
            .eq("district_id", parent!)
            .order("name");
  if (result.error) return apiError("INTERNAL", "Could not load the list.");
  const rows = (result.data as { id: number; name: string; kind?: keyof typeof LABELS }[]).map(
    (row) => ({
      value: String(row.id),
      label: row.kind ? `${row.name} ${LABELS[row.kind]}` : row.name,
    }),
  );
  return NextResponse.json(
    { data: { rows } },
    { headers: { "Cache-Control": "private, max-age=3600" } },
  );
}
