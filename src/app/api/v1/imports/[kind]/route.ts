import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireRole } from "@/modules/auth/server/require-role";
import {
  MAX_IMPORT_ROWS,
  checkFile,
  importBodySchema,
  runImport,
} from "@/modules/imports/server/import";

export const dynamic = "force-dynamic";
const kindSchema = z.enum(["students", "employees"]);
const headers = { "Cache-Control": "no-store" };

/**
 * POST /api/v1/imports/:kind `{ csv, mapping, dateFormat, dryRun }` (O, M). Dry-run
 * returns the report and saves nothing. A real run is refused while any row has an
 * error; otherwise every valid row is saved in one transaction and existing numbers
 * are skipped (no duplicates on re-import).
 */
export async function POST(request: NextRequest, context: { params: Promise<{ kind: string }> }) {
  const auth = await requireRole(request, ["owner", "manager"]);
  if (auth.response) return auth.response;
  const kind = kindSchema.safeParse((await context.params).kind);
  if (!kind.success) return apiError("NOT_FOUND", "Unknown import.");
  const body = importBodySchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const checked = await checkFile(
      await createServerSupabase(),
      kind.data,
      auth.me.roles,
      body.data,
    );
    if ("tooMany" in checked) {
      return apiError(
        "VALIDATION_ERROR",
        `A file can hold at most ${MAX_IMPORT_ROWS} rows; split it.`,
      );
    }
    if (body.data.dryRun)
      return NextResponse.json({ data: { report: checked.report } }, { headers });
    if (checked.report.errors.length > 0) {
      return NextResponse.json(
        {
          error: {
            code: "VALIDATION_ERROR",
            message: "Fix the rows in the error report first. Nothing was imported.",
          },
          data: { report: checked.report },
        },
        { status: 422, headers },
      );
    }
    const saved = await runImport(auth.actor, kind.data, checked.result);
    return NextResponse.json({ data: { report: checked.report, ...saved } }, { headers });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
