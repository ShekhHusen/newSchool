import { NextResponse, type NextRequest } from "next/server";
import { apiError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { requireRole } from "@/modules/auth/server/require-role";

export const dynamic = "force-dynamic";

export type ClassOption = {
  value: string;
  label: string;
  sections: { value: string; label: string }[];
};

/**
 * GET /api/v1/classes/options: active classes with their sections for pick lists (all
 * signed-in users). A school has a few dozen classes; capped at 200 rows each (D-047).
 */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request);
  if (auth.response) return auth.response;
  const supabase = await createServerSupabase();
  const [classes, sections] = await Promise.all([
    supabase
      .from("classes")
      .select("id, name, display_order")
      .is("archived_at", null)
      .order("display_order")
      .order("name")
      .limit(200),
    supabase
      .from("sections")
      .select("id, class_id, name")
      .is("archived_at", null)
      .order("name")
      .limit(1000),
  ]);
  if (classes.error || sections.error) return apiError("INTERNAL", "Could not load the classes.");
  const rows: ClassOption[] = (classes.data ?? []).map((row) => ({
    value: row.id,
    label: row.name,
    sections: (sections.data ?? [])
      .filter((section) => section.class_id === row.id)
      .map((section) => ({ value: section.id, label: section.name })),
  }));
  return NextResponse.json({ data: { rows } }, { headers: { "Cache-Control": "no-store" } });
}
