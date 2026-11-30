import { NextResponse, type NextRequest } from "next/server";
import { apiError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_READERS, NO_STORE, reader } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/** GET /api/v1/bank-accounts/options?kind=income|expense: active banks (and heads) for pick lists (O, M, A). */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const client = await reader();
  const kind = request.nextUrl.searchParams.get("kind");
  const [banks, heads] = await Promise.all([
    client.from("bank_accounts").select("id, name").eq("is_active", true).order("name").limit(50),
    kind === "income" || kind === "expense"
      ? client
          .from("income_expense_heads")
          .select("id, name")
          .eq("is_active", true)
          .eq("kind", kind)
          .order("name")
          .limit(200)
      : Promise.resolve({ data: [], error: null }),
  ]);
  if (banks.error || heads.error) return apiError("INTERNAL", "Could not load the options.");
  const options = (rows: { id: string; name: string }[] | null) =>
    (rows ?? []).map((row) => ({ value: row.id, label: row.name }));
  return NextResponse.json(
    {
      data: {
        banks: options(banks.data as { id: string; name: string }[]),
        heads: options(heads.data as { id: string; name: string }[]),
      },
    },
    { headers: NO_STORE },
  );
}
