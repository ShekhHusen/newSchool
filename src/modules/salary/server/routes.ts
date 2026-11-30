import { NextResponse, type NextRequest } from "next/server";
import type { ZodType } from "zod";
import { validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import type { Role } from "@/lib/roles";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, moneyErrorResponse, read } from "@/modules/money/server/money";

export { idOf, type Context } from "@/modules/purchasing/server/routes";

/** Parsed JSON body or the 422 response. */
export async function bodyOf<T>(request: Request, schema: ZodType<T>) {
  const parsed = schema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return { response: validationError(parsed.error) } as const;
  return { value: parsed.data } as const;
}

export const ok = (data: unknown, status = 200) =>
  NextResponse.json({ data }, { status, headers: NO_STORE });

/** Database refusals become 403 / 404 / 409 / 422 (API.md §1). */
export const fail = (cause: unknown) => moneyErrorResponse(cause);

/**
 * A paged GET that reads one database function: role guard, query schema, paging,
 * then `args(query, limit, offset)` builds the function arguments.
 */
export async function pagedRead<Q>(
  request: NextRequest,
  roles: readonly Role[] | undefined,
  fn: string,
  schema: ZodType<Q>,
  args: (query: Q, limit: number, offset: number) => Record<string, unknown>,
  /** D-161: only for a path on the middleware's allow lists. */
  extra?: Parameters<typeof requireRole>[2],
) {
  const auth = await requireRole(request, roles, extra);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const query = schema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!query.success) return validationError(query.error);
  if (!paging.success) return validationError(paging.error);
  try {
    const limit = paging.data.pageSize;
    return ok(await read(fn, args(query.data, limit, offsetFor(paging.data.page, limit))));
  } catch (cause) {
    return fail(cause);
  }
}
