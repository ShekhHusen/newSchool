import { NextResponse, type NextRequest } from "next/server";
import { screenDef, type ScreenDef } from "@/config/form-fields";
import { apiError, validationError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { accountErrorResponse, requireOwner } from "@/modules/accounts/server/route-helpers";
import { requireApiUser } from "@/modules/auth/server/guard";
import { buildRecordSchema, visibleValues } from "@/modules/form-config/field-config";
import { loadScreenConfig } from "@/modules/form-config/server/load-config";
import { getSchool, saveSchoolProfile } from "@/modules/organization/server/school";

export const dynamic = "force-dynamic";
const headers = { "Cache-Control": "no-store" };
const SCREEN = screenDef("school_profile") as ScreenDef;

/** GET /api/v1/school: the school profile (visible fields only) for every signed-in user. */
export async function GET() {
  const guard = await requireApiUser();
  if (guard.response) return guard.response;
  try {
    const supabase = await createServerSupabase();
    const [school, config] = await Promise.all([
      getSchool(supabase),
      loadScreenConfig(supabase, SCREEN, guard.me.roles),
    ]);
    if (!school) return apiError("NOT_FOUND", "School not found.");
    return NextResponse.json(
      { data: { ...visibleValues(school, config.fields, ["id", "imageUrls"]), config } },
      { headers },
    );
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not load the school profile.");
  }
}

/** PATCH /api/v1/school: Owner edits the profile; hidden fields refused (D-045); audited. */
export async function PATCH(request: NextRequest) {
  const owner = await requireOwner(request);
  if (owner.response) return owner.response;
  try {
    const config = await loadScreenConfig(await createServerSupabase(), SCREEN, ["owner"]);
    const parsed = buildRecordSchema(config.fields, { partial: true }).safeParse(
      await request.json().catch(() => null),
    );
    if (!parsed.success) return validationError(parsed.error);
    await saveSchoolProfile(owner.actor, parsed.data);
    return NextResponse.json({ data: { saved: true } }, { headers });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
