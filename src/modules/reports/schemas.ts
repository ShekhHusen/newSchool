import { z } from "zod";
import { adToBs, formatBs } from "@/lib/dates-bs";
import type { Column, ReportDef, Row, Total } from "./registry";

const isoDate = z.string().regex(/^\d{4}-\d{2}-\d{2}$/, "Use a date.");
const blank = (value: unknown) => (value === "" ? undefined : value);
const id = z.preprocess(blank, z.uuid().optional());
const choice = <T extends readonly [string, ...string[]]>(values: T) =>
  z.preprocess(blank, z.enum(values).optional());

/** Every filter a report may take (each report uses only its own, D-125). */
export const reportQuerySchema = z.object({
  from: isoDate.optional(),
  to: isoDate.optional(),
  q: z.string().trim().max(100).optional(),
  classId: id,
  sectionId: id,
  routeId: id,
  studentId: id,
  employeeId: id,
  variantId: id,
  hostelId: id,
  accountType: choice(["asset", "liability", "equity", "income", "expense"] as const),
  method: choice(["cash", "bank", "cheque", "ewallet", "on_account"] as const),
  kind: choice([
    "expense",
    "payment",
    "supplier_payment",
    "salary",
    "advance",
    "founder_withdrawal",
    "student",
    "employee",
  ] as const),
  section: choice(["student_receipt", "journal_receipt", "payment", "sale", "purchase"] as const),
  minRupees: z.preprocess(blank, z.coerce.number().int().min(0).max(100_000_000).optional()),
  format: choice(["json", "csv"] as const),
  part: z.preprocess(blank, z.coerce.number().int().min(1).max(1000).optional()),
});
export type ReportQuery = z.infer<typeof reportQuerySchema>;

const FILTER_PARAMS: Record<string, readonly (keyof ReportQuery)[]> = {
  class: ["classId"],
  section: ["sectionId"],
  route: ["routeId"],
  method: ["method"],
  paymentKind: ["kind"],
  attendanceKind: ["kind"],
  student: ["studentId"],
  employee: ["employeeId"],
  dayBookSection: ["section"],
  minRupees: ["minRupees"],
  accountType: ["accountType"],
  incomeExpenseType: ["accountType"],
  variant: ["variantId"],
  hostel: ["hostelId"],
};

/** The database filter of a report: only the keys it declares (rupees → paisa as text). */
export function filterFor(report: ReportDef, query: ReportQuery): Record<string, string> {
  const filter: Record<string, string> = {};
  if (report.search && query.q) filter.q = query.q;
  for (const key of report.filters) {
    for (const param of FILTER_PARAMS[key] ?? []) {
      const value = query[param];
      if (value === undefined || value === "") continue;
      if (param === "minRupees") filter.minPaisa = `${String(value)}00`;
      else filter[param] = String(value);
    }
  }
  return filter;
}

/** Rows per CSV part: 10 database pages of 100 (D-047: exports stream in chunks). */
export const CSV_PART_ROWS = 1000;
export const csvParts = (total: number) => Math.max(1, Math.ceil(total / CSV_PART_ROWS));

/** Paisa → "1500.00" for spreadsheets (formatting only; the sums come from the database). */
export function rupeesText(paisa: number): string {
  const sign = paisa < 0 ? "-" : "";
  const abs = Math.abs(Math.trunc(paisa));
  return `${sign}${Math.floor(abs / 100)}.${String(abs % 100).padStart(2, "0")}`;
}

export function bsText(ad: string): string {
  try {
    return formatBs(adToBs(ad), "YYYY-MM-DD");
  } catch {
    return ad;
  }
}

export function cellText(column: Column | Total, value: string | number | null): string {
  if (value === null || value === undefined) return "";
  switch (column.kind) {
    case "money":
      return rupeesText(Number(value));
    case "date":
      return bsText(String(value));
    case "status":
      return value === "posted" ? "" : String(value).toUpperCase();
    default:
      return String(value);
  }
}

/** CSV lines of one part; the whole-filter totals go at the end of the last part. */
export function reportCsv(
  report: ReportDef,
  range: { from: string; to: string },
  part: { no: number; of: number },
  rows: readonly Row[],
  totals: Record<string, unknown>,
): (string | number | null)[][] {
  const lines: (string | number | null)[][] = [
    [report.title],
    [
      report.dateMode === "as_of" ? "As of (BS)" : "From (BS)",
      bsText(report.dateMode === "as_of" ? range.to : range.from),
    ],
    ...(report.dateMode === "as_of" ? [] : [["To (BS)", bsText(range.to)]]),
    ["Part", `${part.no} of ${part.of}`],
    [],
    report.columns.map((column) => column.header),
    ...rows.map((row) => report.columns.map((column) => cellText(column, column.get(row)))),
  ];
  if (part.no === part.of) {
    lines.push([], ["Totals of the whole filter"]);
    for (const total of report.totals) {
      lines.push([total.label, cellText(total, (totals[total.key] as number | undefined) ?? 0)]);
    }
  }
  return lines;
}
