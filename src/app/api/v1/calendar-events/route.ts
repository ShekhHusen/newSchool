import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import {
  EVENT_EDITORS,
  NO_STORE,
  errorResponse,
  read,
  write,
} from "@/modules/attendance/server/db";
import { eventListQuerySchema, eventTimesSchema } from "@/modules/events/calendar";
import { configuredValues } from "@/modules/purchasing/server/configured";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/calendar-events?from&to&q&type&view&page&pageSize (everyone): one server
 * page of events overlapping the range. O/M see all audiences and the drafts / archived
 * views; everyone else sees active events for All or Staff (the database decides).
 */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const query = eventListQuerySchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!query.success) return validationError(query.error);
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read("list_calendar_events", {
      p_from: query.data.from,
      p_to: query.data.to,
      p_q: query.data.q || null,
      p_type: query.data.type ?? null,
      p_view: query.data.view,
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return errorResponse(cause);
  }
}

/** POST /api/v1/calendar-events (O, M): a holiday or event; audited. */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, EVENT_EDITORS);
  if (auth.response) return auth.response;
  const body = await configuredValues(
    "calendar_events",
    auth.me.roles,
    await request.json().catch(() => null),
    false,
  );
  if (body.response) return body.response;
  const times = eventTimesSchema.safeParse(body.values);
  if (!times.success) return validationError(times.error);
  try {
    const id = await write<string>("calendar_event_save", {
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
