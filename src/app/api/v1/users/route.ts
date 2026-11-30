import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { createServerSupabase } from "@/lib/supabase/server";
import { createAccount } from "@/modules/accounts/account-service";
import { createAccountSchema, type AccountList } from "@/modules/accounts/schemas";
import { checkOptionalFields } from "@/modules/accounts/server/field-rules";
import {
  accountDeps,
  accountErrorResponse,
  requireOwner,
} from "@/modules/accounts/server/route-helpers";

export const dynamic = "force-dynamic";
const headers = { "Cache-Control": "no-store" };

const listQuerySchema = offsetQuerySchema.extend({
  q: z.string().trim().max(100).optional(),
  status: z.enum(["active", "inactive"]).optional(),
});

/** GET /api/v1/users?page&pageSize&q&status: the school's logins (Owner only). */
export async function GET(request: NextRequest) {
  const owner = await requireOwner(request);
  if (owner.response) return owner.response;
  const query = listQuerySchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  const { page, pageSize, q, status } = query.data;

  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("list_accounts", {
    p_q: q ?? null,
    p_status: status ?? null,
    p_limit: pageSize,
    p_offset: offsetFor(page, pageSize),
  });
  if (error) {
    console.error("list accounts failed", error.message);
    return apiError("INTERNAL", "Could not load the users.");
  }
  if (!data) return apiError("FORBIDDEN", "Only the Owner can open Account Access.");
  return NextResponse.json({ data: data as AccountList }, { headers });
}

/**
 * POST /api/v1/users: create a login. Username required; email optional except for an
 * Owner (no email = placeholder login address, D-074). Answers the temporary password
 * once; it is not stored anywhere and cannot be shown again.
 */
export async function POST(request: NextRequest) {
  const owner = await requireOwner(request);
  if (owner.response) return owner.response;
  const body = (await request.json().catch(() => null)) as Record<string, unknown> | null;
  const parsed = createAccountSchema.safeParse(body);
  if (!parsed.success) return validationError(parsed.error);
  try {
    const optional = await checkOptionalFields(body ?? {}, ["owner"], false);
    if (!optional.result.success) return validationError(optional.result.error);
    const result = await createAccount(accountDeps, owner.actor, {
      ...parsed.data,
      phone: (optional.result.data.phone as string | null | undefined) ?? null,
    });
    return NextResponse.json(
      { data: { userId: result.userId, temporaryPassword: result.temporaryPassword } },
      { status: 201, headers },
    );
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
