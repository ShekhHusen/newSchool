import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { validationError } from "@/lib/errors";
import { adjustSchema } from "@/modules/money/schemas";
import {
  MoneyRuleError,
  NO_STORE,
  moneyErrorResponse,
  notFound,
  post,
  requirePoster,
} from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/entries/:id/adjust + Idempotency-Key (O, A): an adjusting entry linked
 * to this one with a reason (FR-19): a student's due reduced or increased, or an amount
 * moved between two ordinary accounts. With the Owner-approval setting on, an
 * Accountant's adjustment becomes a request: 202 `{ pending, requestId }`.
 */
export async function POST(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  const auth = await requirePoster(request);
  if (auth.response) return auth.response;
  const id = z.uuid().safeParse((await context.params).id);
  if (!id.success) return notFound("entry");
  const body = adjustSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  const value = body.data;
  const payload =
    value.kind === "student"
      ? {
          student_id: value.studentId,
          direction: value.direction,
          amount_paisa: value.amount_paisa,
          date: value.date ?? "",
        }
      : {
          debit_account_id: value.debitAccountId,
          credit_account_id: value.creditAccountId,
          amount_paisa: value.amount_paisa,
          date: value.date ?? "",
        };
  try {
    const data =
      value.kind === "student"
        ? await post("post_student_adjustment", {
            p_actor: auth.actor.userId,
            p_entry: id.data,
            p_student: value.studentId,
            p_direction: value.direction,
            p_amount: value.amount_paisa,
            p_date: value.date ?? null,
            p_reason: value.reason,
            p_idempotency_key: auth.key,
            p_ip: auth.actor.ip,
          })
        : await post("post_ledger_adjustment", {
            p_actor: auth.actor.userId,
            p_entry: id.data,
            p_debit: value.debitAccountId,
            p_credit: value.creditAccountId,
            p_amount: value.amount_paisa,
            p_date: value.date ?? null,
            p_reason: value.reason,
            p_idempotency_key: auth.key,
            p_ip: auth.actor.ip,
          });
    return NextResponse.json({ data }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    if (cause instanceof MoneyRuleError && cause.code === "APPROVAL_PENDING") {
      try {
        const requestId = await post<string>("request_correction", {
          p_actor: auth.actor.userId,
          p_kind: value.kind === "student" ? "student_adjustment" : "ledger_adjustment",
          p_entry: id.data,
          p_reason: value.reason,
          p_payload: payload,
          p_idempotency_key: auth.key,
          p_ip: auth.actor.ip,
        });
        return NextResponse.json(
          { data: { pending: true, requestId } },
          { status: 202, headers: NO_STORE },
        );
      } catch (inner) {
        return moneyErrorResponse(inner);
      }
    }
    return moneyErrorResponse(cause);
  }
}
