import { NextResponse, type NextRequest } from "next/server";
import { z, type ZodType } from "zod";
import { apiError, validationError } from "@/lib/errors";
import type { Role } from "@/lib/roles";
import { createServerSupabase } from "@/lib/supabase/server";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { buildRecordSchema, type FieldValue } from "@/modules/form-config/field-config";
import { archiveSchema, type AcademicKind } from "../schemas";
import { academicConfig, archiveAcademic, deleteAcademic, saveAcademic } from "./academics";

/** O and M manage the academic structure (PRD FR-1, T1.6); the database checks again. */
export const MANAGERS: readonly Role[] = ["owner", "manager"];
const headers = { "Cache-Control": "no-store" };
type Context = { params: Promise<{ id: string }> };

/**
 * Validates a body for a kind: fields of its Configure screen (hidden refused,
 * required enforced), plus `extra` (references such as class_id) when given.
 */
async function parseBody(
  kind: AcademicKind,
  roles: readonly Role[],
  body: unknown,
  options: { partial: boolean; extra?: ZodType },
): Promise<
  { ok: true; values: Record<string, FieldValue> } | { ok: false; response: NextResponse }
> {
  const record = (body && typeof body === "object" ? body : {}) as Record<string, unknown>;
  const config = await academicConfig(await createServerSupabase(), kind, roles);
  let values: Record<string, FieldValue> = {};
  let rest = record;
  if (options.extra) {
    const extra = options.extra.safeParse(record);
    if (!extra.success) return { ok: false, response: validationError(extra.error) };
    values = { ...(extra.data as Record<string, FieldValue>) };
    const extraKeys = new Set(Object.keys(values));
    rest = Object.fromEntries(Object.entries(record).filter(([key]) => !extraKeys.has(key)));
  }
  if (config) {
    const parsed = buildRecordSchema(config.fields, { partial: options.partial }).safeParse(rest);
    if (!parsed.success) return { ok: false, response: validationError(parsed.error) };
    values = { ...values, ...parsed.data };
  }
  return { ok: true, values };
}

/** POST handler: create a row of `kind`. */
export function createHandler(kind: AcademicKind, extra?: ZodType) {
  return async (request: NextRequest) => {
    const auth = await requireEmployeeRole(request, MANAGERS);
    if (auth.response) return auth.response;
    try {
      const parsed = await parseBody(kind, auth.me.roles, await request.json().catch(() => null), {
        partial: false,
        extra,
      });
      if (!parsed.ok) return parsed.response;
      const id = await saveAcademic(auth.actor, kind, null, parsed.values);
      return NextResponse.json({ data: { id } }, { status: 201, headers });
    } catch (cause) {
      return accountErrorResponse(cause);
    }
  };
}

/** PATCH handler: only the given fields change. */
export function updateHandler(kind: AcademicKind, extra?: ZodType) {
  return async (request: NextRequest, context: Context) => {
    const auth = await requireEmployeeRole(request, MANAGERS);
    if (auth.response) return auth.response;
    const id = z.uuid().safeParse((await context.params).id);
    if (!id.success) return apiError("NOT_FOUND", "This record was not found.");
    try {
      const parsed = await parseBody(kind, auth.me.roles, await request.json().catch(() => null), {
        partial: true,
        extra,
      });
      if (!parsed.ok) return parsed.response;
      await saveAcademic(auth.actor, kind, id.data, parsed.values);
      return NextResponse.json({ data: { saved: true } }, { headers });
    } catch (cause) {
      return accountErrorResponse(cause);
    }
  };
}

/** DELETE handler: only unused records; otherwise 409 with "archive it instead". */
export function deleteHandler(kind: AcademicKind) {
  return async (request: NextRequest, context: Context) => {
    const auth = await requireEmployeeRole(request, MANAGERS);
    if (auth.response) return auth.response;
    const id = z.uuid().safeParse((await context.params).id);
    if (!id.success) return apiError("NOT_FOUND", "This record was not found.");
    try {
      await deleteAcademic(auth.actor, kind, id.data);
      return NextResponse.json({ data: { deleted: true } }, { headers });
    } catch (cause) {
      return accountErrorResponse(cause);
    }
  };
}

/** POST …/archive `{ archived }`: hide from pick lists or restore; history stays. */
export function archiveHandler(kind: "classes" | "sections" | "subjects") {
  return async (request: NextRequest, context: Context) => {
    const auth = await requireEmployeeRole(request, MANAGERS);
    if (auth.response) return auth.response;
    const id = z.uuid().safeParse((await context.params).id);
    if (!id.success) return apiError("NOT_FOUND", "This record was not found.");
    const parsed = archiveSchema.safeParse(await request.json().catch(() => null));
    if (!parsed.success) return validationError(parsed.error);
    try {
      await archiveAcademic(auth.actor, kind, id.data, parsed.data.archived);
      return NextResponse.json({ data: { archived: parsed.data.archived } }, { headers });
    } catch (cause) {
      return accountErrorResponse(cause);
    }
  };
}
