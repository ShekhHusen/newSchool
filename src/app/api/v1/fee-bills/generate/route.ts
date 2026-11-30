import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { validationError } from "@/lib/errors";
import { NO_STORE, moneyErrorResponse, post, requirePoster } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";
const bodySchema = z.object({
  bsYear: z.number().int().min(2000).max(2200),
  bsMonth: z.number().int().min(1).max(12),
  classIds: z.array(z.uuid()).min(1, "Choose at least one class.").max(200),
});

/** POST /api/v1/fee-bills/generate (O, A): one bill per student for the month (D-052); posts nothing. */
export async function POST(request: NextRequest) {
  const auth = await requirePoster(request);
  if (auth.response) return auth.response;
  const body = bodySchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const bills = await post<number>("generate_fee_bills", {
      p_actor: auth.actor.userId,
      p_bs_year: body.data.bsYear,
      p_bs_month: body.data.bsMonth,
      p_class_ids: body.data.classIds,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { bills } }, { headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
