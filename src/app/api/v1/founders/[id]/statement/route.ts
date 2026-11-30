import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { adToBs, formatBs } from "@/lib/dates-bs";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { csvResponse, readAllPages } from "@/modules/attendance/server/report-routes";
import {
  FOUNDER_READERS,
  statementCsv,
  statementQuerySchema,
  type Statement,
  type StatementLine,
} from "@/modules/founders/schemas";
import { NO_STORE, notFound, read } from "@/modules/money/server/money";
import { idOf, type Context } from "@/modules/purchasing/server/routes";

export const dynamic = "force-dynamic";

const bs = (ad: string) => {
  try {
    return formatBs(adToBs(ad), "YYYY-MM-DD");
  } catch {
    return ad;
  }
};

/**
 * GET /api/v1/founders/:id/statement?from&to&page[&format=csv] (O, A): the founder's
 * capital in and withdrawals with opening, running and closing balance (server-paged;
 * CSV reads every page in chunks of 100, D-047).
 */
export async function GET(request: NextRequest, context: Context) {
  const auth = await requireRole(request, FOUNDER_READERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("founder");
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const query = statementQuerySchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!query.success) return validationError(query.error);
  if (!paging.success) return validationError(paging.error);
  const args = { p_founder: id, p_from: query.data.from ?? null, p_to: query.data.to ?? null };
  try {
    if (query.data.format === "csv") {
      const head = await read<Statement>("founder_statement", { ...args, p_limit: 1, p_offset: 0 });
      if (!head) return notFound("founder");
      const rows = await readAllPages<StatementLine>("founder_statement", args);
      const name = head.founder.name.replace(/[^A-Za-z0-9]+/g, "-").toLowerCase();
      return csvResponse(
        `founder-statement-${name}-${query.data.from ?? "start"}-${query.data.to ?? "today"}`,
        statementCsv(head, rows, bs),
      );
    }
    const data = await read<Statement>("founder_statement", {
      ...args,
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    if (!data) return notFound("founder");
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not load the statement.");
  }
}
