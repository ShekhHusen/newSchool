import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { screenDef, type ScreenDef } from "@/config/form-fields";
import { createServerSupabase } from "@/lib/supabase/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, errorResponse, read, write } from "@/modules/attendance/server/db";
import { leaveApplySchema, leaveListSchema, leaveValues } from "@/modules/attendance/schemas";
import { loadScreenConfig } from "@/modules/form-config/server/load-config";

export const dynamic = "force-dynamic";

/** GET /api/v1/leave?from&to&status&page: what the caller may see (RLS); pending ignores dates. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const filters = leaveListSchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!filters.success) return validationError(filters.error);
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read("list_leave_applications", {
      p_from: filters.data.from,
      p_to: filters.data.to,
      p_status: filters.data.status ?? null,
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return errorResponse(cause);
  }
}

/**
 * POST /api/v1/leave (everyone): a student (office or class teacher) or an employee
 * (self, or the office on behalf). The database checks who may apply for whom.
 */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request);
  if (auth.response) return auth.response;
  const body = leaveApplySchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  if (body.data.halfDay) {
    const config = await loadScreenConfig(
      await createServerSupabase(),
      screenDef("leave_applications") as ScreenDef,
      auth.me.roles,
    );
    if (!config.fields.some((field) => field.key === "half_day" && field.enabled)) {
      return apiError("VALIDATION_ERROR", "Half-day option is switched off for this school.");
    }
  }
  try {
    const id = await write<string>("leave_apply", {
      p_actor: auth.actor.userId,
      p_values: leaveValues(body.data),
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { id } }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return errorResponse(cause);
  }
}
