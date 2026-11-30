import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import type { Role } from "@/lib/roles";
import { createServerSupabase } from "@/lib/supabase/server";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireRole } from "@/modules/auth/server/require-role";
import { buildRecordSchema, type FieldValue } from "@/modules/form-config/field-config";
import { MASTER_REFS, listQuerySchema, toDatabaseValues, type MasterKind } from "../kinds";
import { deleteMaster, listMasters, masterConfig, saveMaster } from "./masters";

/** PRD §4: fee setup, heads, banks: view O/M/A, write O/A. The database checks again. */
export const MONEY_WRITERS: readonly Role[] = ["owner", "accountant"];
export const MONEY_VIEWERS: readonly Role[] = ["owner", "manager", "accountant"];
const headers = { "Cache-Control": "no-store" };
type Context = { params: Promise<{ id: string }> };

async function parse(kind: MasterKind, roles: readonly Role[], raw: unknown, partial: boolean) {
  const body = (raw && typeof raw === "object" ? raw : {}) as Record<string, unknown>;
  const refsSchema = partial ? MASTER_REFS[kind].partial() : MASTER_REFS[kind];
  const refs = refsSchema.safeParse(body);
  if (!refs.success) return { ok: false as const, response: validationError(refs.error) };
  const refKeys = new Set(Object.keys(MASTER_REFS[kind].shape));
  const rest = Object.fromEntries(Object.entries(body).filter(([key]) => !refKeys.has(key)));
  const config = await masterConfig(await createServerSupabase(), kind, roles);
  const parsed = buildRecordSchema(config.fields, { partial }).safeParse(rest);
  if (!parsed.success) return { ok: false as const, response: validationError(parsed.error) };
  const refValues = Object.fromEntries(
    Object.entries(refs.data as Record<string, FieldValue | undefined>).filter(
      ([, value]) => value !== undefined,
    ),
  ) as Record<string, FieldValue>;
  return { ok: true as const, values: toDatabaseValues(kind, { ...parsed.data, ...refValues }) };
}

/** GET (paged list, D-047) and POST (create) for one money master. */
export function collectionRoutes(kind: MasterKind, label: string) {
  return {
    async GET(request: NextRequest) {
      const auth = await requireRole(request, MONEY_VIEWERS);
      if (auth.response) return auth.response;
      const params = Object.fromEntries(request.nextUrl.searchParams);
      const paging = offsetQuerySchema.safeParse(params);
      const filters = listQuerySchema.safeParse(params);
      if (!paging.success) return validationError(paging.error);
      if (!filters.success) return validationError(filters.error);
      try {
        const data = await listMasters(await createServerSupabase(), kind, filters.data, {
          limit: paging.data.pageSize,
          offset: offsetFor(paging.data.page, paging.data.pageSize),
        });
        return NextResponse.json({ data }, { headers });
      } catch (cause) {
        console.error(cause instanceof Error ? cause.message : cause);
        return apiError("INTERNAL", `Could not load the ${label}.`);
      }
    },
    async POST(request: NextRequest) {
      const auth = await requireRole(request, MONEY_WRITERS);
      if (auth.response) return auth.response;
      try {
        const parsed = await parse(
          kind,
          auth.me.roles,
          await request.json().catch(() => null),
          false,
        );
        if (!parsed.ok) return parsed.response;
        const id = await saveMaster(auth.actor, kind, null, parsed.values);
        return NextResponse.json({ data: { id } }, { status: 201, headers });
      } catch (cause) {
        return accountErrorResponse(cause);
      }
    },
  };
}

/** PATCH (only the sent fields) and DELETE (lines and concessions only) for one row. */
export function itemRoutes(kind: MasterKind) {
  const idOf = async (context: Context) => {
    const parsed = z.uuid().safeParse((await context.params).id);
    return parsed.success ? parsed.data : null;
  };
  return {
    async PATCH(request: NextRequest, context: Context) {
      const auth = await requireRole(request, MONEY_WRITERS);
      if (auth.response) return auth.response;
      const id = await idOf(context);
      if (!id) return apiError("NOT_FOUND", "This record was not found.");
      try {
        const parsed = await parse(
          kind,
          auth.me.roles,
          await request.json().catch(() => null),
          true,
        );
        if (!parsed.ok) return parsed.response;
        await saveMaster(auth.actor, kind, id, parsed.values);
        return NextResponse.json({ data: { saved: true } }, { headers });
      } catch (cause) {
        return accountErrorResponse(cause);
      }
    },
    async DELETE(request: NextRequest, context: Context) {
      const auth = await requireRole(request, MONEY_WRITERS);
      if (auth.response) return auth.response;
      const id = await idOf(context);
      if (!id) return apiError("NOT_FOUND", "This record was not found.");
      try {
        await deleteMaster(auth.actor, kind, id);
        return NextResponse.json({ data: { deleted: true } }, { headers });
      } catch (cause) {
        return accountErrorResponse(cause);
      }
    },
  };
}
