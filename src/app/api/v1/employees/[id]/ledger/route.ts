import type { NextRequest } from "next/server";
import { rangeSchema } from "@/modules/money/schemas";
import { notFound } from "@/modules/money/server/money";
import { EMPLOYEE_LEDGER_READERS } from "@/modules/reports/registry";
import { idOf, pagedRead, type Context } from "@/modules/salary/server/routes";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/employees/:id/ledger?from&to&page (O, A; T4.5): the employee's Employee
 * Advances and Salary Payable lines (openings, advances, salary, recoveries, payments)
 * with the running balance; debit − credit, so salary owed shows negative.
 */
export async function GET(request: NextRequest, context: Context) {
  const id = await idOf(context);
  if (!id) return notFound("employee");
  return pagedRead(
    request,
    EMPLOYEE_LEDGER_READERS,
    "ledger_lines",
    rangeSchema,
    (query, limit, offset) => ({
      p_party_type: "employee",
      p_party_id: id,
      p_from: query.from,
      p_to: query.to,
      p_limit: limit,
      p_offset: offset,
    }),
  );
}
