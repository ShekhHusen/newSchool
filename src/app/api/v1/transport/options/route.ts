import { NextResponse, type NextRequest } from "next/server";
import { apiError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_READERS, NO_STORE } from "@/modules/money/server/money";
import { read } from "@/modules/transport/server/db";

export const dynamic = "force-dynamic";

/** GET /api/v1/transport/options (O, M, A): active routes with stops, fees and seats (≤ 200). */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  try {
    const rows = await read("transport_options");
    return NextResponse.json({ data: { rows: rows ?? [] } }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not load the routes.");
  }
}
