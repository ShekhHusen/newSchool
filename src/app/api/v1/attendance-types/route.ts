import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import {
  NO_STORE,
  TYPE_EDITORS,
  errorResponse,
  readPage,
  write,
} from "@/modules/attendance/server/db";
import { attendanceTypeListSchema } from "@/modules/attendance/schemas";
import { configuredValues } from "@/modules/purchasing/server/configured";

export const dynamic = "force-dynamic";

/** GET /api/v1/attendance-types?for=student|employee&page (everyone in the school). */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const filters = attendanceTypeListSchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!filters.success) return validationError(filters.error);
  if (!paging.success) return validationError(paging.error);
  try {
    const args = { p_for: filters.data.for ?? null };
    const offset = offsetFor(paging.data.page, paging.data.pageSize);
    const rows = await readPage("list_attendance_types", args, offset, paging.data.pageSize);
    const all = await readPage<{ id: string }>("list_attendance_types", args, 0, 1000);
    return NextResponse.json({ data: { rows, total: all.length } }, { headers: NO_STORE });
  } catch (cause) {
    return errorResponse(cause);
  }
}

/** POST /api/v1/attendance-types (O, A): a new type; audited. */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, TYPE_EDITORS);
  if (auth.response) return auth.response;
  const body = await configuredValues(
    "attendance_types",
    auth.me.roles,
    await request.json().catch(() => null),
    false,
  );
  if (body.response) return body.response;
  try {
    const id = await write<string>("attendance_type_save", {
      p_actor: auth.actor.userId,
      p_id: null,
      p_values: body.values,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { id } }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return errorResponse(cause);
  }
}
