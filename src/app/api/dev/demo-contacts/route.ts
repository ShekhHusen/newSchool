import { NextResponse, type NextRequest } from "next/server";
import { isDevelopment } from "@/lib/dev-only";
import { apiError, validationError } from "@/lib/errors";
import { offsetQuerySchema } from "@/lib/paging";
import { createServerSupabase } from "@/lib/supabase/server";
import { requireApiUser } from "@/modules/auth/server/guard";
import { clientIp } from "@/modules/auth/server/request-info";
import {
  DEMO_CONTACT_SCREEN,
  createDemoContact,
  listDemoContacts,
} from "@/modules/dev-demo/server/demo-contacts";
import { buildRecordSchema, visibleValues } from "@/modules/form-config/field-config";
import { loadScreenConfig } from "@/modules/form-config/server/load-config";

export const dynamic = "force-dynamic";
const headers = { "Cache-Control": "no-store" };

/** GET /api/dev/demo-contacts?page&pageSize: paged list with only the visible fields (dev only). */
export async function GET(request: NextRequest) {
  if (!isDevelopment()) return apiError("NOT_FOUND", "Not found.");
  const guard = await requireApiUser();
  if (guard.response) return guard.response;
  const query = offsetQuerySchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  try {
    const supabase = await createServerSupabase();
    const config = await loadScreenConfig(supabase, DEMO_CONTACT_SCREEN, guard.me.roles);
    const { rows, total } = await listDemoContacts(
      guard.me.school.id,
      query.data.page,
      query.data.pageSize,
    );
    return NextResponse.json(
      { data: { rows: rows.map((row) => visibleValues(row, config.fields)), total } },
      { headers },
    );
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not load the list.");
  }
}

/** POST /api/dev/demo-contacts: create with the school's field rules (dev only). */
export async function POST(request: NextRequest) {
  if (!isDevelopment()) return apiError("NOT_FOUND", "Not found.");
  const guard = await requireApiUser({ roles: ["owner", "manager", "accountant"] });
  if (guard.response) return guard.response;
  try {
    const config = await loadScreenConfig(
      await createServerSupabase(),
      DEMO_CONTACT_SCREEN,
      guard.me.roles,
    );
    const parsed = buildRecordSchema(config.fields, { partial: false }).safeParse(
      await request.json().catch(() => null),
    );
    if (!parsed.success) return validationError(parsed.error);
    const row = await createDemoContact(
      { userId: guard.me.userId, schoolId: guard.me.school.id, ip: clientIp(request.headers) },
      parsed.data,
    );
    return NextResponse.json({ data: visibleValues(row, config.fields) }, { status: 201, headers });
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not save. Try again.");
  }
}
