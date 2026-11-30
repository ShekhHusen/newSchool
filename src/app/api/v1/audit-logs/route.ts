import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { decodeTimeCursor, encodeTimeCursor, keysetQuerySchema } from "@/lib/paging";
import { createServerSupabase } from "@/lib/supabase/server";
import { requireApiUser } from "@/modules/auth/server/guard";
import type { AuditRow } from "@/modules/audit/diff";

export const dynamic = "force-dynamic";

const isoDate = z.string().regex(/^\d{4}-\d{2}-\d{2}$/, "Use YYYY-MM-DD.");
const querySchema = keysetQuerySchema.extend({
  from: isoDate,
  to: isoDate,
  user: z.uuid().optional(),
  action: z.string().max(60).optional(),
  table: z.string().max(63).optional(),
  q: z.string().trim().max(100).optional(),
});

/**
 * GET /api/v1/audit-logs?from&to&user&action&table&q&cursor&limit (Owner only,
 * SECURITY §7). Newest first, keyset paging (D-047); `total` covers the whole filter.
 */
export async function GET(request: NextRequest) {
  const guard = await requireApiUser({ roles: ["owner"] });
  if (guard.response) return guard.response;
  const query = querySchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  const { from, to, user, action, table, q, cursor, limit } = query.data;
  const after = cursor ? decodeTimeCursor(cursor) : null;
  if (cursor && !after)
    return apiError("VALIDATION_ERROR", "This page link is not valid any more.");

  const { data, error } = await (
    await createServerSupabase()
  ).rpc("list_audit_logs", {
    p_from: from,
    p_to: to,
    p_user: user ?? null,
    p_action: action ?? null,
    p_table: table ?? null,
    p_q: q ?? null,
    p_limit: limit,
    p_after_at: after?.at ?? null,
    p_after_id: after?.id ?? null,
  });
  if (error) {
    console.error("audit list failed", error.message);
    return apiError(
      error.code === "22023" ? "VALIDATION_ERROR" : "INTERNAL",
      "Could not load the audit trail.",
    );
  }
  if (!data) return apiError("FORBIDDEN", "Only the Owner can open the audit trail.");
  const body = data as { rows: AuditRow[]; hasMore: boolean; total: number };
  const last = body.rows.at(-1);
  return NextResponse.json(
    {
      data: {
        rows: body.rows,
        total: body.total,
        nextCursor: body.hasMore && last ? encodeTimeCursor({ at: last.at, id: last.id }) : null,
      },
    },
    { headers: { "Cache-Control": "no-store" } },
  );
}
