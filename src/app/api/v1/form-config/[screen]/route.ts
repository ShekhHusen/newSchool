import { NextResponse, type NextRequest } from "next/server";
import { canConfigureScreen, screenDef } from "@/config/form-fields";
import { isDevelopment } from "@/lib/dev-only";
import { apiError, validationError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { requireApiUser } from "@/modules/auth/server/guard";
import { clientIp } from "@/modules/auth/server/request-info";
import { buildSettingsSchema } from "@/modules/form-config/field-config";
import { loadScreenConfig } from "@/modules/form-config/server/load-config";
import { saveScreenSettings } from "@/modules/form-config/server/save-config";

export const dynamic = "force-dynamic";

type Context = { params: Promise<{ screen: string }> };
const headers = { "Cache-Control": "no-store" };

async function findScreen(context: Context) {
  const screen = screenDef((await context.params).screen);
  return screen && (!screen.devOnly || isDevelopment()) ? screen : undefined;
}

/** GET /api/v1/form-config/:screen: fields with core/optional, enabled, required (all roles). */
export async function GET(_request: NextRequest, context: Context) {
  const guard = await requireApiUser();
  if (guard.response) return guard.response;
  const screen = await findScreen(context);
  if (!screen) return apiError("NOT_FOUND", "This screen has no field settings.");
  try {
    const config = await loadScreenConfig(await createServerSupabase(), screen, guard.me.roles);
    return NextResponse.json({ data: config }, { headers });
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not load the field settings.");
  }
}

/**
 * PUT /api/v1/form-config/:screen `{ fields: [{ key, enabled, required }] }`.
 * Optional fields only; roles per D-045; audited with before/after.
 */
export async function PUT(request: NextRequest, context: Context) {
  const guard = await requireApiUser();
  if (guard.response) return guard.response;
  const screen = await findScreen(context);
  if (!screen) return apiError("NOT_FOUND", "This screen has no field settings.");
  if (!canConfigureScreen(screen, guard.me.roles)) {
    return apiError("FORBIDDEN", "You cannot change the fields of this screen.");
  }

  const parsed = buildSettingsSchema(screen).safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);

  try {
    await saveScreenSettings({
      userId: guard.me.userId,
      screen: screen.key,
      rows: parsed.data.fields,
      ip: clientIp(request.headers),
    });
    const config = await loadScreenConfig(await createServerSupabase(), screen, guard.me.roles);
    return NextResponse.json({ data: config }, { headers });
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not save the field settings. Try again.");
  }
}
