import { type NextRequest } from "next/server";
import { toCsv } from "@/lib/csv";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_POSTERS } from "@/modules/money/server/money";
import { OPENINGS_TEMPLATE } from "@/modules/imports/openings";

export const dynamic = "force-dynamic";

/** GET /api/v1/imports/openings/template (O, A): CSV template with sample rows (BS dates). */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, MONEY_POSTERS);
  if (auth.response) return auth.response;
  return new Response(toCsv(OPENINGS_TEMPLATE), {
    headers: {
      "Content-Type": "text/csv; charset=utf-8",
      "Content-Disposition": 'attachment; filename="opening-balances-template.csv"',
      "Cache-Control": "no-store",
    },
  });
}
