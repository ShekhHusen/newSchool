import { parseCsv } from "@/lib/csv";
import { bsToAd, isValidAd } from "@/lib/dates-bs";
import { toPaisa } from "@/lib/money";

/**
 * CSV import of opening balances (T1.11, FR-7, FR-20). One row per party:
 * type (student, supplier, employee, cash, bank, stock), party (student number, supplier
 * name, employee code, bank account name, item name), size (stock only, default
 * Standard), as of (BS or AD), amount in Rs. (negative = advance / overdrawn / advance
 * to a supplier), quantity and rate (stock), old ledger name and number.
 */
export const OPENING_COLUMNS = [
  { key: "type", label: "Type", required: true },
  { key: "party", label: "Party", required: false },
  { key: "size", label: "Size", required: false },
  { key: "as_of", label: "As of", required: true },
  { key: "amount", label: "Amount", required: false },
  { key: "quantity", label: "Quantity", required: false },
  { key: "rate", label: "Rate", required: false },
  { key: "old_ledger_name", label: "Old ledger name", required: false },
  { key: "old_ledger_no", label: "Old ledger no", required: false },
] as const;

export const OPENING_TYPES = ["student", "supplier", "employee", "cash", "bank", "stock"] as const;

export type OpeningRow = {
  row: number;
  party_type: (typeof OPENING_TYPES)[number];
  key: string;
  size?: string;
  as_of: string;
  amount_paisa?: number;
  quantity?: number;
  rate_paisa?: number;
  old_ledger_name?: string;
  old_ledger_no?: string;
};
export type RowError = { row: number; message: string };

export const OPENINGS_TEMPLATE = [
  OPENING_COLUMNS.map((column) => column.label),
  ["cash", "", "", "2083-01-01", "25000", "", "", "", ""],
  ["bank", "Demo Bank Current", "", "2083-01-01", "100000", "", "", "", ""],
  ["student", "STU-0001", "", "2083-01-01", "1200", "", "", "Ram old ledger", "45"],
  ["student", "STU-0002", "", "2083-01-01", "-500", "", "", "", ""],
  ["supplier", "Kathmandu Books", "", "2083-01-01", "5000", "", "", "", ""],
  ["stock", "T-shirt", "M", "2083-01-01", "", "20", "300", "", ""],
];

const normal = (text: string) => text.toLowerCase().replace(/[^a-z0-9]/g, "");

/** Column index of each known header (by label or key, ignoring case and marks). */
export function mapHeaders(headers: readonly string[]): Record<string, number> {
  const mapping: Record<string, number> = {};
  for (const column of OPENING_COLUMNS) {
    const wanted = new Set([normal(column.label), normal(column.key)]);
    const index = headers.findIndex((header) => wanted.has(normal(header)));
    if (index >= 0) mapping[column.key] = index;
  }
  return mapping;
}

function toAd(text: string, format: "bs" | "ad"): string | null {
  const value = text.trim().replace(/\//g, "-");
  try {
    if (format === "ad") return isValidAd(value) ? value : null;
    const [year, month, day] = value.split("-");
    return bsToAd(`${year}-${(month ?? "").padStart(2, "0")}-${(day ?? "").padStart(2, "0")}`);
  } catch {
    return null;
  }
}

function rupees(text: string): number | null {
  try {
    return Number(toPaisa(text));
  } catch {
    return null;
  }
}

/** Parses the file into rows for `opening_import`; row numbers count the header as 1. */
export function parseOpenings(
  csv: string,
  format: "bs" | "ad",
): { rows: OpeningRow[]; errors: RowError[]; missing: string[] } {
  const lines = parseCsv(csv);
  const headers = lines[0] ?? [];
  const mapping = mapHeaders(headers);
  const missing = OPENING_COLUMNS.filter((c) => c.required && mapping[c.key] === undefined).map(
    (c) => c.label,
  );
  const rows: OpeningRow[] = [];
  const errors: RowError[] = [];
  if (missing.length > 0) return { rows, errors, missing };
  const cell = (line: string[], key: string) =>
    mapping[key] === undefined ? "" : (line[mapping[key]!] ?? "").trim();
  lines.slice(1).forEach((line, index) => {
    const row = index + 2;
    const type = cell(line, "type").toLowerCase() as OpeningRow["party_type"];
    const fail = (message: string) => errors.push({ row, message });
    if (!(OPENING_TYPES as readonly string[]).includes(type))
      return fail("Type must be student, supplier, employee, cash, bank or stock.");
    const key = cell(line, "party");
    if (type !== "cash" && !key) return fail("Give the party (number, name or code).");
    const asOf = toAd(cell(line, "as_of"), format);
    if (!asOf) return fail(`"${cell(line, "as_of")}" is not a valid ${format.toUpperCase()} date.`);
    const out: OpeningRow = { row, party_type: type, key, as_of: asOf };
    if (type === "stock") {
      const quantity = Number(cell(line, "quantity"));
      const rate = rupees(cell(line, "rate"));
      if (!Number.isInteger(quantity) || quantity < 1)
        return fail("Stock needs a whole quantity of at least 1.");
      if (rate === null || rate <= 0) return fail("Stock needs a rate above zero.");
      Object.assign(out, { quantity, rate_paisa: rate, size: cell(line, "size") || undefined });
    } else {
      const amount = rupees(cell(line, "amount"));
      if (amount === null || amount === 0)
        return fail("Give an amount other than zero (Rs., up to 2 decimals).");
      Object.assign(out, {
        amount_paisa: amount,
        old_ledger_name: cell(line, "old_ledger_name") || undefined,
        old_ledger_no: cell(line, "old_ledger_no") || undefined,
      });
    }
    rows.push(out);
  });
  return { rows, errors, missing };
}
