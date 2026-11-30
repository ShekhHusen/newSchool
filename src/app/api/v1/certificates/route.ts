import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { createServerSupabase } from "@/lib/supabase/server";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { characterExtraSchema, registerQuerySchema } from "@/modules/certificates/schemas";
import {
  certificateRegister,
  issueCharacter,
  parseCertificateFields,
} from "@/modules/certificates/server/certificates";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { MANAGERS, headers } from "@/modules/results/server/route-helpers";

export const dynamic = "force-dynamic";

/** GET /api/v1/certificates?kind&q&page&pageSize: the certificate register (O, M; paged). */
export async function GET(request: NextRequest) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const paging = offsetQuerySchema.safeParse(params);
  const query = registerQuerySchema.safeParse(params);
  if (!paging.success) return validationError(paging.error);
  if (!query.success) return validationError(query.error);
  try {
    const data = await certificateRegister(await createServerSupabase(), {
      ...query.data,
      offset: offsetFor(paging.data.page, paging.data.pageSize),
      limit: paging.data.pageSize,
    });
    if (!data) return apiError("FORBIDDEN", "You do not have permission for this.");
    return NextResponse.json({ data }, { headers });
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not load the register.");
  }
}

/** POST /api/v1/certificates `{ student_id, issued_on, ...fields }`: character certificate (O, M). */
export async function POST(request: NextRequest) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const body = ((await request.json().catch(() => null)) ?? {}) as Record<string, unknown>;
  const extra = characterExtraSchema.safeParse(body);
  if (!extra.success) return validationError(extra.error);
  try {
    const fields = await parseCertificateFields(await createServerSupabase(), auth.me.roles, body, [
      "student_id",
    ]);
    if (!fields.ok) return fields.response;
    const id = await issueCharacter(auth.actor, extra.data.student_id, fields.values);
    return NextResponse.json({ data: { id } }, { status: 201, headers });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
