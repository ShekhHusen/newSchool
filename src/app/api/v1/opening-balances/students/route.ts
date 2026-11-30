import { NextResponse, type NextRequest } from "next/server";
import { NO_STORE, moneyErrorResponse, post, requirePoster } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/** POST /api/v1/opening-balances/students + Idempotency-Key (O, A): posts every opening typed on admission forms. */
export async function POST(request: NextRequest) {
  const auth = await requirePoster(request);
  if (auth.response) return auth.response;
  try {
    const posted = await post<number>("post_student_openings", {
      p_actor: auth.actor.userId,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { posted } }, { headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
