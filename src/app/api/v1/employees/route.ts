import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { createServerSupabase } from "@/lib/supabase/server";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { ALWAYS_KEEP, listQuerySchema } from "@/modules/employees/schemas";
import { employeeConfig, listEmployees, saveEmployee } from "@/modules/employees/server/employees";
import { EDITORS, VIEWERS, requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { buildRecordSchema, visibleValues } from "@/modules/form-config/field-config";

export const dynamic = "force-dynamic";
const headers = { "Cache-Control": "no-store" };

/** GET /api/v1/employees?page&pageSize&q&status&type (O, M, A; paged, D-047). */
export async function GET(request: NextRequest) {
  const auth = await requireEmployeeRole(request, VIEWERS);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const paging = offsetQuerySchema.safeParse(params);
  const filters = listQuerySchema.safeParse(params);
  if (!paging.success) return validationError(paging.error);
  if (!filters.success) return validationError(filters.error);
  try {
    const supabase = await createServerSupabase();
    const [config, list] = await Promise.all([
      employeeConfig(supabase, auth.me.roles),
      listEmployees(supabase, filters.data, {
        limit: paging.data.pageSize,
        offset: offsetFor(paging.data.page, paging.data.pageSize),
      }),
    ]);
    if (!list) return apiError("FORBIDDEN", "You do not have permission for this.");
    return NextResponse.json(
      {
        data: {
          rows: list.rows.map((row) => visibleValues(row, config.fields, ALWAYS_KEEP)),
          total: list.total,
        },
      },
      { headers },
    );
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not load the employees.");
  }
}

/** POST /api/v1/employees (O, M): fields per the school's Configure settings; audited. */
export async function POST(request: NextRequest) {
  const auth = await requireEmployeeRole(request, EDITORS);
  if (auth.response) return auth.response;
  try {
    const config = await employeeConfig(await createServerSupabase(), auth.me.roles);
    const parsed = buildRecordSchema(config.fields, { partial: false }).safeParse(
      await request.json().catch(() => null),
    );
    if (!parsed.success) return validationError(parsed.error);
    const id = await saveEmployee(auth.actor, null, parsed.data);
    return NextResponse.json({ data: { id } }, { status: 201, headers });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
