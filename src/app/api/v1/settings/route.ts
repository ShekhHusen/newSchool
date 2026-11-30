import { NextResponse, type NextRequest } from "next/server";
import { SETTING_GROUPS, SETTINGS, saveSettingsSchema } from "@/config/settings";
import { apiError, validationError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { accountErrorResponse, requireOwner } from "@/modules/accounts/server/route-helpers";
import { requireApiUser } from "@/modules/auth/server/guard";
import { getSettings, saveSettings } from "@/modules/organization/server/settings";

export const dynamic = "force-dynamic";
const headers = { "Cache-Control": "no-store" };

async function settingsBody() {
  const { values, stored } = await getSettings(await createServerSupabase());
  return {
    groups: SETTING_GROUPS,
    settings: SETTINGS.map((def) => ({
      ...def,
      value: values[def.key],
      isDefault: !(def.key in stored),
    })),
  };
}

/** GET /api/v1/settings: every setting with its value in force today (Owner, Manager view). */
export async function GET() {
  const guard = await requireApiUser({ roles: ["owner", "manager"] });
  if (guard.response) return guard.response;
  try {
    return NextResponse.json({ data: await settingsBody() }, { headers });
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not load the settings.");
  }
}

/**
 * PUT /api/v1/settings `{ changes: [{ key, value }] }` (Owner): validated against the
 * registry; saved from today forward (money rules keep their history); audited.
 */
export async function PUT(request: NextRequest) {
  const owner = await requireOwner(request);
  if (owner.response) return owner.response;
  const parsed = saveSettingsSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    const changed = await saveSettings(owner.actor, parsed.data);
    return NextResponse.json({ data: { changed, ...(await settingsBody()) } }, { headers });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
