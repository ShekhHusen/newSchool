import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, moneyErrorResponse, notFound } from "@/modules/money/server/money";
import { idOf, type Context } from "@/modules/purchasing/server/routes";
import { TRANSPORT_ASSIGNERS, endSchema } from "@/modules/transport/schemas";
import { endTransport } from "@/modules/transport/server/assign";

export const dynamic = "force-dynamic";

/** POST /api/v1/students/:id/transport/end `{ endBsYear, endBsMonth }` (O, M, A): last month billed. */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireRole(request, TRANSPORT_ASSIGNERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("student");
  const body = endSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    await endTransport(auth.actor, id, body.data.endBsYear, body.data.endBsMonth);
    return NextResponse.json({ data: { ended: true } }, { headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
