import { NextResponse, type NextRequest } from "next/server";
import { apiError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_READERS, NO_STORE, read } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/** GET /api/v1/accounts/adjustable (O, M, A): accounts a ledger adjustment may use. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  try {
    const rows = await read<unknown[]>("adjustable_accounts", {});
    return NextResponse.json({ data: { rows: rows ?? [] } }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not load the accounts.");
  }
}
