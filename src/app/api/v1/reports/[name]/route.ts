import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { csvResponse } from "@/modules/attendance/server/report-routes";
import { requireRole } from "@/modules/auth/server/require-role";
import { moneyErrorResponse } from "@/modules/money/server/money";
import { reportByName } from "@/modules/reports/registry";
import { csvParts, filterFor, reportCsv, reportQuerySchema } from "@/modules/reports/schemas";
import { logExport, rangeOf, readCsvPart, readReport } from "@/modules/reports/server/run";

export const dynamic = "force-dynamic";

const NO_STORE = { "Cache-Control": "no-store" };
type Context = { params: Promise<{ name: string }> };

/**
 * GET /api/v1/reports/:name?from&to&page&pageSize&<filters>[&format=csv&part=N]
 * (roles per report, D-125): one server-paged report with totals over the whole filter.
 * CSV is built here, 1,000 rows per part with a Link to the next part; every part is
 * audited, and only the roles that may see the report may export it.
 */
export async function GET(request: NextRequest, context: Context) {
  const report = reportByName((await context.params).name);
  // D-161: the guard first; an unknown report is 404 only for a signed-in user.
  const auth = await requireRole(request, report?.roles);
  if (auth.response) return auth.response;
  if (!report) return apiError("NOT_FOUND", "This report was not found.");
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const query = reportQuerySchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!query.success) return validationError(query.error);
  if (!paging.success) return validationError(paging.error);
  const range = rangeOf(query.data);
  const filter = filterFor(report, query.data);
  const required = report.requires;
  if (required && !filter[required]) {
    return NextResponse.json(
      { data: { total: 0, totals: {}, rows: [], needs: required } },
      { headers: NO_STORE },
    );
  }
  try {
    if (query.data.format === "csv") {
      const part = query.data.part ?? 1;
      const data = await readCsvPart(report, range, filter, part);
      const parts = csvParts(data.total);
      if (part > parts) return apiError("NOT_FOUND", "This part of the export does not exist.");
      await logExport(auth.actor, report, { ...filter, ...range }, part, data.rows.length);
      const response = csvResponse(
        `${report.name}-${range.from}-${range.to}${parts > 1 ? `-part-${part}` : ""}`,
        reportCsv(report, range, { no: part, of: parts }, data.rows, data.totals),
      );
      response.headers.set("X-Export-Part", `${part} of ${parts}`);
      if (part < parts) {
        const next = new URL(request.nextUrl);
        next.searchParams.set("part", String(part + 1));
        response.headers.set("Link", `<${next.pathname}${next.search}>; rel="next"`);
      }
      return response;
    }
    const data = await readReport(
      report,
      range,
      filter,
      paging.data.pageSize,
      offsetFor(paging.data.page, paging.data.pageSize),
    );
    return NextResponse.json(
      { data: { ...data, from: range.from, to: range.to, csvParts: csvParts(data.total) } },
      { headers: NO_STORE },
    );
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
