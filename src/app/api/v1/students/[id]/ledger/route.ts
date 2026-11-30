import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { rangeSchema } from "@/modules/money/schemas";
import { MONEY_READERS, NO_STORE, notFound, read } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/students/:id/ledger?from&to&page&pageSize (O, M, A): the student's
 * Student Receivable lines with opening, running and closing balance (PRD §8).
 */
export async function GET(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const id = z.uuid().safeParse((await context.params).id);
  if (!id.success) return notFound("student");
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const range = rangeSchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!range.success) return validationError(range.error);
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read("ledger_lines", {
      p_party_type: "student",
      p_party_id: id.data,
      p_from: range.data.from,
      p_to: range.data.to,
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not load the ledger.");
  }
}
