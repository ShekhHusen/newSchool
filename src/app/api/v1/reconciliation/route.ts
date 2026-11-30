import { NextResponse, type NextRequest } from "next/server";
import { apiError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_READERS, NO_STORE, read } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/reconciliation (O, M, A): the ledger against its documents today — trial
 * balance, Student Receivable = dues, Supplier Payable, Inventory = stock, Salary Payable.
 */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  try {
    return NextResponse.json({ data: await read("reconciliation", {}) }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not run the checks.");
  }
}
