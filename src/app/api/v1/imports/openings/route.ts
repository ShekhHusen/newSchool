import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { parseOpenings, type RowError } from "@/modules/imports/openings";
import { MONEY_POSTERS, NO_STORE, moneyErrorResponse, post } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";
const MAX_ROWS = 5000;

const bodySchema = z.object({
  csv: z
    .string()
    .min(1, "Choose a CSV file.")
    .max(5 * 1024 * 1024, "The file must be 5 MB or smaller."),
  dateFormat: z.enum(["bs", "ad"]).default("bs"),
  dryRun: z.boolean().default(true),
});

type DbResult = { posted: number; skipped: number[]; errors: RowError[]; dry_run: boolean };

/**
 * POST /api/v1/imports/openings `{ csv, dateFormat, dryRun }` (O, A): opening balances
 * from a CSV (T1.11). The dry run posts every row inside a transaction that is rolled
 * back and reports what would fail; a real run is all or nothing; parties that already
 * have an opening are skipped (no duplicates on re-import).
 */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, MONEY_POSTERS);
  if (auth.response) return auth.response;
  const body = bodySchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  const parsed = parseOpenings(body.data.csv, body.data.dateFormat);
  if (parsed.missing.length > 0) {
    return apiError(
      "VALIDATION_ERROR",
      `The file needs the columns: ${parsed.missing.join(", ")}.`,
    );
  }
  if (parsed.rows.length + parsed.errors.length > MAX_ROWS) {
    return apiError("VALIDATION_ERROR", `A file can hold at most ${MAX_ROWS} rows; split it.`);
  }
  if (!body.data.dryRun && parsed.errors.length > 0) {
    return NextResponse.json(
      {
        error: {
          code: "VALIDATION_ERROR",
          message: "Fix the rows in the report first. Nothing was imported.",
        },
        data: {
          report: { posted: 0, skipped: [], errors: parsed.errors, total: parsed.rows.length },
        },
      },
      { status: 422, headers: NO_STORE },
    );
  }
  try {
    const result = await post<DbResult>("opening_import", {
      p_actor: auth.actor.userId,
      p_rows: parsed.rows,
      p_dry_run: body.data.dryRun || parsed.errors.length > 0,
      p_ip: auth.actor.ip,
    });
    const errors = [...parsed.errors, ...result.errors].sort((a, b) => a.row - b.row);
    const report = {
      posted: result.posted,
      skipped: result.skipped,
      errors,
      total: parsed.rows.length + parsed.errors.length,
      dryRun: body.data.dryRun,
    };
    if (!body.data.dryRun && errors.length > 0) {
      return NextResponse.json(
        {
          error: {
            code: "VALIDATION_ERROR",
            message: "Some rows were refused. Nothing was imported.",
          },
          data: { report },
        },
        { status: 422, headers: NO_STORE },
      );
    }
    return NextResponse.json({ data: { report } }, { headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
