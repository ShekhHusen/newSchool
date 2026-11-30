import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireApiUser } from "@/modules/auth/server/guard";
import { ALWAYS_KEEP } from "@/modules/employees/schemas";
import {
  deleteEmployee,
  employeeConfig,
  getEmployee,
  saveEmployee,
} from "@/modules/employees/server/employees";
import { EDITORS, requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { buildRecordSchema, visibleValues } from "@/modules/form-config/field-config";

export const dynamic = "force-dynamic";
type Context = { params: Promise<{ id: string }> };
const headers = { "Cache-Control": "no-store" };

async function idOf(context: Context) {
  const parsed = z.uuid().safeParse((await context.params).id);
  return parsed.success ? parsed.data : null;
}

/** GET /api/v1/employees/:id (O, M, A; a Teacher only the own record; others 404). */
export async function GET(_request: NextRequest, context: Context) {
  const guard = await requireApiUser();
  if (guard.response) return guard.response;
  const id = await idOf(context);
  if (!id) return apiError("NOT_FOUND", "This employee was not found.");
  try {
    const supabase = await createServerSupabase();
    const [config, employee, taught] = await Promise.all([
      employeeConfig(supabase, guard.me.roles),
      getEmployee(supabase, id),
      supabase.rpc("subjects_taught", { p_employee_id: id }),
    ]);
    if (!employee) return apiError("NOT_FOUND", "This employee was not found.");
    return NextResponse.json(
      {
        data: {
          ...visibleValues(employee, config.fields, ALWAYS_KEEP),
          // FIELDS §18: subjects taught come from the class-subject-teacher mapping.
          subjectsTaught: taught.data ?? [],
          config,
        },
      },
      { headers },
    );
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not load the employee.");
  }
}

/** PATCH /api/v1/employees/:id (O, M): only the given fields; hidden fields refused. */
export async function PATCH(request: NextRequest, context: Context) {
  const auth = await requireEmployeeRole(request, EDITORS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return apiError("NOT_FOUND", "This employee was not found.");
  try {
    const config = await employeeConfig(await createServerSupabase(), auth.me.roles);
    const parsed = buildRecordSchema(config.fields, { partial: true }).safeParse(
      await request.json().catch(() => null),
    );
    if (!parsed.success) return validationError(parsed.error);
    await saveEmployee(auth.actor, id, parsed.data);
    return NextResponse.json({ data: { saved: true } }, { headers });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}

/** DELETE /api/v1/employees/:id (O, M): only an unused employee; else 409, deactivate. */
export async function DELETE(request: NextRequest, context: Context) {
  const auth = await requireEmployeeRole(request, EDITORS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return apiError("NOT_FOUND", "This employee was not found.");
  try {
    await deleteEmployee(auth.actor, id);
    return NextResponse.json({ data: { deleted: true } }, { headers });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
