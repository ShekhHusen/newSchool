import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import type { Role } from "@/lib/roles";
import { createServerSupabase } from "@/lib/supabase/server";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";

export const MANAGERS: readonly Role[] = ["owner", "manager"];
export const OWNER: readonly Role[] = ["owner"];
export const headers = { "Cache-Control": "no-store" };
export type IdContext = { params: Promise<{ id: string }> };

export async function idOf(context: IdContext) {
  const id = z.uuid().safeParse((await context.params).id);
  return id.success ? id.data : null;
}

/** Guard + body parse + action, with the usual error answers. */
export async function act<T>(
  request: NextRequest,
  roles: readonly Role[],
  schema: z.ZodType<T>,
  run: (actor: { userId: string; ip: string }, body: T) => Promise<unknown>,
) {
  const auth = await requireEmployeeRole(request, roles);
  if (auth.response) return auth.response;
  const parsed = schema.safeParse(await request.json().catch(() => ({})));
  if (!parsed.success) return validationError(parsed.error);
  try {
    return NextResponse.json(
      { data: (await run(auth.actor, parsed.data)) ?? { done: true } },
      { headers },
    );
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}

/**
 * Guard + query + paging + read (D-161: the guard runs first, so a signed-out request is
 * 401 before its query is checked); 404 when the database returns nothing for this user.
 */
export async function readWith<Q>(
  request: NextRequest,
  schema: z.ZodType<Q>,
  load: (
    supabase: Awaited<ReturnType<typeof createServerSupabase>>,
    query: Q,
    offset: number,
    limit: number,
  ) => Promise<unknown>,
  notFound: string,
) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const query = schema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  return loadPage(request, (supabase, offset, limit) => load(supabase, query.data, offset, limit), notFound);
}

/** Guard + paging + read; 404 when the database returns nothing for this user. */
export async function read(
  request: NextRequest,
  load: (
    supabase: Awaited<ReturnType<typeof createServerSupabase>>,
    offset: number,
    limit: number,
  ) => Promise<unknown>,
  notFound: string,
) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  return loadPage(request, load, notFound);
}

/** Paging + read after the guard. */
async function loadPage(
  request: NextRequest,
  load: (
    supabase: Awaited<ReturnType<typeof createServerSupabase>>,
    offset: number,
    limit: number,
  ) => Promise<unknown>,
  notFound: string,
) {
  const paging = offsetQuerySchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await load(
      await createServerSupabase(),
      offsetFor(paging.data.page, paging.data.pageSize),
      paging.data.pageSize,
    );
    if (!data) return apiError("NOT_FOUND", notFound);
    return NextResponse.json({ data }, { headers });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
