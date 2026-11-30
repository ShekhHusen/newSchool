import { z } from "zod";

export const DOCUMENT_TYPES = [
  { value: "student_no", label: "Student number" },
  { value: "student_receipt", label: "Student receipt" },
  { value: "journal_receipt", label: "Journal receipt" },
  { value: "voucher", label: "Payment / expense voucher" },
  { value: "purchase", label: "Purchase" },
  { value: "supplier_payment", label: "Supplier payment" },
  { value: "sale", label: "Sale" },
  { value: "bill", label: "Fee bill" },
  { value: "character_certificate", label: "Character certificate" },
  { value: "transfer_certificate", label: "Transfer certificate" },
  { value: "marksheet", label: "Marksheet" },
  { value: "advance", label: "Employee advance" },
  { value: "salary_payment", label: "Salary payment" },
  { value: "founder_entry", label: "Founder capital / withdrawal" },
] as const;

export const documentTypeSchema = z.enum(
  DOCUMENT_TYPES.map((item) => item.value) as [string, ...string[]],
  { message: "Choose a document type." },
);

export type SeriesDesign = {
  kind: "auto" | "numeric" | "alphanumeric";
  prefix: string;
  suffix: string;
  bodyLength: number;
  totalLength: number | null;
};

/** Live sample of a number (the database formats the same way, format_series_no). */
export function formatSeriesNo(design: SeriesDesign, no: number, fiscalYear: string): string {
  const prefix = design.kind === "numeric" ? "" : design.prefix.split("{FY}").join(fiscalYear);
  const suffix = design.kind === "numeric" ? "" : design.suffix.split("{FY}").join(fiscalYear);
  return `${prefix}${String(no).padStart(design.bodyLength, "0")}${suffix}`;
}

/** Problems the database would refuse, shown before saving. */
export function seriesProblems(design: SeriesDesign, start: number, end: number | null): string[] {
  const problems: string[] = [];
  if (design.kind === "numeric" && (design.prefix || design.suffix)) {
    problems.push("A numeric series has no prefix or suffix.");
  }
  if (design.kind !== "auto" && `${design.prefix}${design.suffix}`.includes("{FY}")) {
    problems.push("{FY} is allowed only in an auto number series.");
  }
  if (end !== null && end < start)
    problems.push("The end number must not be below the start number.");
  const sample = formatSeriesNo(design, end ?? start, "2083/84");
  if (design.totalLength !== null && sample.length > design.totalLength) {
    problems.push(`"${sample}" is longer than the total length ${design.totalLength}.`);
  }
  return problems;
}
