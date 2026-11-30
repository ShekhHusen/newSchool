import type { SupabaseClient } from "@supabase/supabase-js";
import { z } from "zod";
import { screenDef, type ScreenDef } from "@/config/form-fields";
import type { Role } from "@/lib/roles";
import { parseCsv } from "@/lib/csv";
import { createAdminSupabase } from "@/lib/supabase/admin";
import type { Database } from "@/lib/supabase/database.types";
import { ruleError } from "@/lib/supabase/rule-error";
import type { Actor } from "@/modules/auth/server/require-role";
import { PRIVATE_EMPLOYEE_FIELDS } from "@/modules/employees/schemas";
import { loadScreenConfig } from "@/modules/form-config/server/load-config";
import { guardianConfig, studentConfig } from "@/modules/students/server/students";
import { importTargets, type ImportKind } from "../targets";
import { validateImport, type ImportContext, type ImportResult } from "../validate";

type Client = SupabaseClient<Database>;
export const MAX_IMPORT_ROWS = 5000;

export const importBodySchema = z.object({
  csv: z
    .string()
    .min(1, "Choose a CSV file.")
    .max(5 * 1024 * 1024, "The file must be 5 MB or smaller."),
  mapping: z.record(z.string(), z.number().int().min(0).max(200)),
  dateFormat: z.enum(["bs", "ad"]).default("bs"),
  dryRun: z.boolean().default(true),
});

/** Columns this user may import: Configure settings, minus D-081 fields for non-Owners. */
export async function targetsFor(supabase: Client, kind: ImportKind, roles: readonly Role[]) {
  if (kind === "students") {
    const [config, guardians] = await Promise.all([
      studentConfig(supabase, roles),
      guardianConfig(supabase, roles),
    ]);
    return { config, guardianConfig: guardians, targets: importTargets(kind, config) };
  }
  const config = await loadScreenConfig(supabase, screenDef("employees") as ScreenDef, roles);
  const hidden = roles.includes("owner") ? [] : PRIVATE_EMPLOYEE_FIELDS;
  return { config, guardianConfig: undefined, targets: importTargets(kind, config, hidden) };
}

async function loadContext(
  supabase: Client,
  kind: ImportKind,
  keys: string[],
): Promise<ImportContext> {
  const [classes, sections, provinces, districts, existing] = await Promise.all([
    supabase.from("classes").select("id, name").is("archived_at", null).limit(200),
    supabase.from("sections").select("id, class_id, name").is("archived_at", null).limit(1000),
    supabase.from("provinces").select("id, name"),
    supabase.from("districts").select("id, province_id, name"),
    supabase.rpc("import_existing_keys", { p_kind: kind, p_keys: keys }),
  ]);
  if (existing.error) throw new Error(`import key check failed: ${existing.error.message}`);
  const classMap: ImportContext["classes"] = new Map();
  for (const row of classes.data ?? []) {
    classMap.set(row.name.trim().toLowerCase(), {
      id: row.id,
      sections: new Map(
        (sections.data ?? [])
          .filter((section) => section.class_id === row.id)
          .map((section) => [section.name.trim().toLowerCase(), section.id]),
      ),
    });
  }
  return {
    classes: classMap,
    provinces: new Map((provinces.data ?? []).map((row) => [row.name.toLowerCase(), row.id])),
    districts: new Map(
      (districts.data ?? []).map((row) => [
        row.name.toLowerCase(),
        { id: row.id, provinceId: row.province_id },
      ]),
    ),
    existingKeys: new Set((existing.data as string[] | null) ?? []),
  };
}

export type ImportReport = Omit<ImportResult, "payloads"> & { valid: number };

/** Parses and checks a file; the report never holds the rows themselves. */
export async function checkFile(
  supabase: Client,
  kind: ImportKind,
  roles: readonly Role[],
  body: z.infer<typeof importBodySchema>,
): Promise<{ report: ImportReport; result: ImportResult } | { tooMany: true }> {
  const lines = parseCsv(body.csv);
  const data = lines.slice(1);
  if (data.length > MAX_IMPORT_ROWS) return { tooMany: true };
  const { config, guardianConfig: guardians, targets } = await targetsFor(supabase, kind, roles);
  const keyColumn = body.mapping[kind === "students" ? "student_no" : "code"];
  const keys =
    keyColumn === undefined
      ? []
      : data.map((line) => (line[keyColumn] ?? "").trim()).filter(Boolean);
  const context = await loadContext(supabase, kind, keys);
  const result = validateImport({
    kind,
    rows: data,
    mapping: body.mapping,
    targets,
    dateFormat: body.dateFormat,
    config,
    guardianConfig: guardians,
    context,
    headers: lines[0] ?? [],
  });
  const { payloads, ...rest } = result;
  return { report: { ...rest, valid: payloads.length }, result };
}

/** Runs the import in one database transaction (all or nothing). */
export async function runImport(actor: Actor, kind: ImportKind, result: ImportResult) {
  const rows = result.payloads.map(({ payload }) =>
    payload.kind === "students"
      ? { values: payload.values, guardians: payload.guardians }
      : payload.values,
  );
  const { data, error } = await createAdminSupabase().rpc(
    kind === "students" ? "student_import" : "employee_import",
    {
      p_actor: actor.userId,
      p_rows:
        rows as unknown as Database["public"]["Functions"]["student_import"]["Args"]["p_rows"],
      p_ip: actor.ip,
    },
  );
  if (error) {
    throw ruleError(error, {
      notFound: "A class or record in the file was not found.",
      duplicate:
        kind === "students"
          ? "A student number is already used."
          : "An employee code is already used.",
    });
  }
  return data as { created: number; skipped: number };
}
