import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { isDevelopment } from "@/lib/dev-only";
import { apiError, validationError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { requireApiUser } from "@/modules/auth/server/guard";
import { clientIp } from "@/modules/auth/server/request-info";
import { DEMO_CONTACT_SCREEN, updateDemoContact } from "@/modules/dev-demo/server/demo-contacts";
import { buildRecordSchema, visibleValues } from "@/modules/form-config/field-config";
import { loadScreenConfig } from "@/modules/form-config/server/load-config";

export const dynamic = "force-dynamic";

/** PATCH /api/dev/demo-contacts/:id: edit visible fields only; hidden data stays (dev only). */
export async function PATCH(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  if (!isDevelopment()) return apiError("NOT_FOUND", "Not found.");
  const guard = await requireApiUser({ roles: ["owner", "manager", "accountant"] });
  if (guard.response) return guard.response;
  const id = z.uuid().safeParse((await context.params).id);
  if (!id.success) return apiError("NOT_FOUND", "This item was not found.");
  try {
    const config = await loadScreenConfig(
      await createServerSupabase(),
      DEMO_CONTACT_SCREEN,
      guard.me.roles,
    );
    const parsed = buildRecordSchema(config.fields, { partial: true }).safeParse(
      await request.json().catch(() => null),
    );
    if (!parsed.success) return validationError(parsed.error);
    const row = await updateDemoContact(
      { userId: guard.me.userId, schoolId: guard.me.school.id, ip: clientIp(request.headers) },
      id.data,
      parsed.data,
    );
    if (!row) return apiError("NOT_FOUND", "This item was not found.");
    return NextResponse.json(
      { data: visibleValues(row, config.fields) },
      { headers: { "Cache-Control": "no-store" } },
    );
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not save. Try again.");
  }
}
