import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_READERS, NO_STORE, notFound, read } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/** GET /api/v1/payments/:id/receipt (O, M, A): print data for the A4 receipt. */
export async function GET(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const id = z.uuid().safeParse((await context.params).id);
  if (!id.success) return notFound("receipt");
  try {
    const data = await read("receipt_print", { p_payment: id.data });
    if (!data) return notFound("receipt");
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not load the receipt.");
  }
}
