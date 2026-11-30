import type { NextResponse } from "next/server";
import { screenDef, type ScreenDef } from "@/config/form-fields";
import { validationError } from "@/lib/errors";
import type { Role } from "@/lib/roles";
import { createServerSupabase } from "@/lib/supabase/server";
import { buildRecordSchema, type FieldValue } from "@/modules/form-config/field-config";
import { loadScreenConfig } from "@/modules/form-config/server/load-config";

/**
 * Body of a master form checked against its Configure screen (D-045): hidden fields are
 * dropped, required ones enforced. `partial` for PATCH (only the sent fields).
 */
export async function configuredValues(
  screen: string,
  roles: readonly Role[],
  raw: unknown,
  partial: boolean,
): Promise<{ values: Record<string, FieldValue>; response?: never } | { response: NextResponse }> {
  const config = await loadScreenConfig(
    await createServerSupabase(),
    screenDef(screen) as ScreenDef,
    roles,
  );
  const parsed = buildRecordSchema(config.fields, { partial }).safeParse(
    raw && typeof raw === "object" ? raw : {},
  );
  if (!parsed.success) return { response: validationError(parsed.error) };
  return { values: parsed.data as Record<string, FieldValue> };
}
