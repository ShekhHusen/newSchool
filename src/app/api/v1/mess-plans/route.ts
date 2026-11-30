import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { hostelListSchema } from "@/modules/hostel/schemas";
import { NO_STORE, hostelErrorResponse, read, write } from "@/modules/hostel/server/db";
import { MESS_EDITORS, MESS_OFFICE, planToDatabase, planToForm } from "@/modules/mess/schemas";
import { configuredValues } from "@/modules/purchasing/server/configured";

export const dynamic = "force-dynamic";

type List = { total: number; rows: Record<string, unknown>[] };

/** GET /api/v1/mess-plans?q&archived&page (O, M, A): plans with their fee and students. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, MESS_OFFICE);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const filters = hostelListSchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!filters.success) return validationError(filters.error);
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read<List>("list_mess_plans", {
      p_q: filters.data.q ?? null,
      p_include_archived: filters.data.archived === "1",
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json(
      { data: { total: data?.total ?? 0, rows: (data?.rows ?? []).map(planToForm) } },
      { headers: NO_STORE },
    );
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}

/** POST /api/v1/mess-plans (O, M): new plan from the Configure screen fields; audited. */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, MESS_EDITORS);
  if (auth.response) return auth.response;
  const body = await configuredValues("mess_plans", auth.me.roles, await request.json().catch(() => null), false);
  if (body.response) return body.response;
  try {
    const id = await write<string>("mess_plan_save", {
      p_actor: auth.actor.userId,
      p_id: null,
      p_values: planToDatabase(body.values),
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { id } }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
