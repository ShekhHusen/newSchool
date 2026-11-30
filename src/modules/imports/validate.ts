import { bsToAd, isValidAd } from "@/lib/dates-bs";
import type { FieldValue, ScreenConfig } from "@/modules/form-config/field-config";
import { buildRecordSchema } from "@/modules/form-config/field-config";
import { parseStudentBody } from "@/modules/students/server/body";
import { ROLL_COLUMN_MESSAGE, isRollHeader, type ImportKind, type ImportTarget } from "./targets";

export type ImportError = { row: number; column: string; message: string };
export type DateFormat = "bs" | "ad";

/** Names → ids from the school's data, loaded once per file. */
export type ImportContext = {
  classes: Map<string, { id: string; sections: Map<string, string> }>;
  provinces: Map<string, number>;
  districts: Map<string, { id: number; provinceId: number }>;
  existingKeys: Set<string>;
};

export type ImportPayload =
  | {
      kind: "students";
      values: Record<string, FieldValue>;
      guardians: Record<string, FieldValue>[];
    }
  | { kind: "employees"; values: Record<string, FieldValue> };

export type ImportResult = {
  total: number;
  payloads: { row: number; payload: ImportPayload }[];
  skipped: number[];
  errors: ImportError[];
};

const lower = (text: string) => text.trim().toLowerCase();
const TRUE = new Set(["yes", "y", "true", "1"]);
const FALSE = new Set(["no", "n", "false", "0", ""]);

function convertDate(text: string, format: DateFormat): string | null {
  const value = text.trim().replace(/\//g, "-");
  if (!value) return "";
  try {
    if (format === "ad") return isValidAd(value) ? value : null;
    const [year, month, day] = value.split("-");
    return bsToAd(`${year}-${(month ?? "").padStart(2, "0")}-${(day ?? "").padStart(2, "0")}`);
  } catch {
    return null;
  }
}

/** One cell → the API value for its field; null with a message when it cannot be read. */
function convertCell(
  target: ImportTarget,
  text: string,
  format: DateFormat,
): { value?: FieldValue; error?: string } {
  const field = target.field;
  if (!field) return { value: text.trim() };
  const raw = text.trim();
  switch (field.type) {
    case "date": {
      const ad = convertDate(raw, format);
      return ad === null
        ? { error: `${field.label}: use YYYY-MM-DD (${format.toUpperCase()}).` }
        : { value: ad };
    }
    case "boolean":
      if (TRUE.has(lower(raw))) return { value: true };
      if (FALSE.has(lower(raw))) return { value: raw ? false : null };
      return { error: `${field.label}: use yes or no.` };
    case "select": {
      if (!raw) return { value: "" };
      const option = (field.options ?? []).find(
        (item) => lower(item.value) === lower(raw) || lower(item.label) === lower(raw),
      );
      return option
        ? { value: option.value }
        : { error: `${field.label}: "${raw}" is not an option.` };
    }
    case "checklist": {
      if (!raw) return { value: "" };
      const values: string[] = [];
      for (const part of raw.split(/[;,]/)) {
        const option = (field.options ?? []).find(
          (item) => lower(item.value) === lower(part) || lower(item.label) === lower(part),
        );
        if (!option) return { error: `${field.label}: "${part.trim()}" is not on the list.` };
        values.push(option.value);
      }
      return { value: values.join(",") };
    }
    case "number":
      return { value: raw.replace(/,/g, "") };
    default:
      return { value: raw };
  }
}

function resolveAddress(
  cells: Record<string, string>,
  context: ImportContext,
  out: Record<string, FieldValue>,
  errors: string[],
) {
  const province = cells.province?.trim();
  const district = cells.district?.trim();
  if (province) {
    const id = context.provinces.get(lower(province));
    if (id === undefined) errors.push(`Province "${province}" not found.`);
    else out.province_id = id;
  }
  if (district) {
    const found = context.districts.get(lower(district));
    if (!found) errors.push(`District "${district}" not found.`);
    else {
      out.district_id = found.id;
      if (out.province_id === undefined) out.province_id = found.provinceId;
    }
  }
  if (cells.ward_no?.trim()) out.ward_no = cells.ward_no.trim();
  if (cells.tole?.trim()) out.tole = cells.tole.trim();
}

/**
 * Validates every data row of a file against the school's settings (dry-run and real
 * run use the same code). Rows whose number/code exists are reported as skipped, not as
 * errors; a number repeated inside the file is an error.
 */
export function validateImport(input: {
  kind: ImportKind;
  rows: readonly (readonly string[])[];
  mapping: Record<string, number>;
  targets: readonly ImportTarget[];
  dateFormat: DateFormat;
  config: ScreenConfig;
  guardianConfig?: ScreenConfig;
  context: ImportContext;
  /** The file's header row (row 1), for columns that must not be in a file. */
  headers?: readonly string[];
}): ImportResult {
  const { kind, rows, mapping, targets, dateFormat, config, context } = input;
  const result: ImportResult = { total: rows.length, payloads: [], skipped: [], errors: [] };
  const keyField = kind === "students" ? "student_no" : "code";
  const seen = new Set<string>();
  if (kind === "students") {
    for (const header of input.headers ?? []) {
      if (isRollHeader(header)) result.errors.push({ row: 1, column: header.trim(), message: ROLL_COLUMN_MESSAGE });
    }
  }
  for (const target of targets) {
    if (target.required && mapping[target.key] === undefined) {
      result.errors.push({
        row: 1,
        column: target.label,
        message: "Required column is not mapped.",
      });
    }
  }
  if (result.errors.length > 0) return result;
  const employeeSchema = buildRecordSchema(config.fields, { partial: false });

  rows.forEach((line, index) => {
    const rowNo = index + 2; // header is row 1
    const problems: { column: string; message: string }[] = [];
    const cells: Record<string, string> = {};
    const values: Record<string, FieldValue> = {};
    for (const target of targets) {
      const column = mapping[target.key];
      const text = column === undefined ? "" : (line[column] ?? "");
      cells[target.key] = text;
      if (!target.field) continue;
      const converted = convertCell(target, text, dateFormat);
      if (converted.error) problems.push({ column: target.label, message: converted.error });
      else if (converted.value !== "" && converted.value !== null)
        values[target.key] = converted.value as FieldValue;
    }
    const addressErrors: string[] = [];
    resolveAddress(cells, context, values, addressErrors);
    addressErrors.forEach((message) => problems.push({ column: "Address", message }));

    const key = lower(String(values[keyField] ?? ""));
    if (key && seen.has(key))
      problems.push({
        column: keyField === "code" ? "Employee code" : "Student number",
        message: "Repeated in this file.",
      });
    if (key) seen.add(key);

    let payload: ImportPayload | null = null;
    if (kind === "students") {
      const klass = context.classes.get(lower(cells.class ?? ""));
      if (!klass)
        problems.push({
          column: "Class",
          message: `Class "${(cells.class ?? "").trim()}" not found.`,
        });
      else {
        values.class_id = klass.id;
        const section = (cells.section ?? "").trim();
        if (section) {
          const sectionId = klass.sections.get(lower(section));
          if (!sectionId)
            problems.push({
              column: "Section",
              message: `Section "${section}" is not in this class.`,
            });
          else values.section_id = sectionId;
        }
      }
      const guardians = (cells.guardian_name ?? "").trim()
        ? [
            {
              relation: lower(cells.guardian_relation ?? "") || "father",
              full_name: cells.guardian_name ?? "",
              phone: cells.guardian_phone ?? "",
              email: cells.guardian_email ?? "",
              is_primary: true,
            },
          ]
        : [];
      if (problems.length === 0 && input.guardianConfig) {
        const parsed = parseStudentBody({ ...values, guardians }, config, input.guardianConfig, {
          partial: false,
        });
        if (!parsed.ok)
          parsed.error.issues.forEach((issue) =>
            problems.push({
              column: String(issue.path.join(".")) || "Row",
              message: issue.message,
            }),
          );
        else payload = { kind, values: parsed.values, guardians: parsed.guardians ?? [] };
      }
    } else if (problems.length === 0) {
      const parsed = employeeSchema.safeParse(values);
      if (!parsed.success)
        parsed.error.issues.forEach((issue) =>
          problems.push({ column: String(issue.path.join(".")) || "Row", message: issue.message }),
        );
      else payload = { kind, values: parsed.data };
    }

    if (problems.length > 0) {
      problems.forEach((problem) => result.errors.push({ row: rowNo, ...problem }));
    } else if (context.existingKeys.has(key)) {
      result.skipped.push(rowNo);
    } else if (payload) {
      result.payloads.push({ row: rowNo, payload });
    }
  });
  return result;
}
