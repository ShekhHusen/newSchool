import type { NextRequest } from "next/server";
import { z } from "zod";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_POSTERS, MONEY_READERS, post } from "@/modules/money/server/money";
import { structureSchema } from "@/modules/salary/schemas";
import { bodyOf, fail, ok, pagedRead } from "@/modules/salary/server/routes";

export const dynamic = "force-dynamic";

/** GET /api/v1/salary/structures?q&page (O, M, A): active employees with the structure in force this month. */
export async function GET(request: NextRequest) {
  return pagedRead(
    request,
    MONEY_READERS,
    "list_salary_structures",
    z.object({ q: z.string().trim().max(100).optional() }),
    (query, limit, offset) => ({ p_q: query.q ?? null, p_limit: limit, p_offset: offset }),
  );
}

/** POST /api/v1/salary/structures (O, A): a structure from the 1st of a BS month; an increment is a later month. */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, MONEY_POSTERS);
  if (auth.response) return auth.response;
  const body = await bodyOf(request, structureSchema);
  if (body.response) return body.response;
  const value = body.value;
  try {
    const id = await post<string>("salary_structure_save", {
      p_actor: auth.actor.userId,
      p_employee: value.employeeId,
      p_effective_from: value.effectiveFrom,
      p_basic: value.basic_paisa,
      p_components: value.components,
      p_ssf: value.ssf,
      p_pf: value.pf,
      p_monthly_tax: value.monthly_tax_paisa,
      p_note: value.note,
      p_ip: auth.actor.ip,
    });
    return ok({ id }, 201);
  } catch (cause) {
    return fail(cause);
  }
}
