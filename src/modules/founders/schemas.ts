import { z } from "zod";

const isoDate = z.string().regex(/^\d{4}-\d{2}-\d{2}$/, "Enter a valid date.");
const optionalText = (max: number) => z.string().trim().max(max).optional().default("");

/** PRD §4 / API.md: only the Owner records founders and their money; O, M, A read. */
export const FOUNDER_WRITERS = ["owner"] as const;
/** Founder data is for the Owner and the Accountant only, never the Manager (T4.5, D-127). */
export const FOUNDER_READERS = ["owner", "accountant"] as const;

/** Founder capital in or withdrawal (FIELDS Entries §12, D-122). */
export const founderEntrySchema = z.object({
  date: isoDate,
  reason: optionalText(300),
  kind: z.enum(["capital_in", "withdrawal"], { message: "Choose capital in or withdrawal." }),
  amount_paisa: z
    .number()
    .int("Amounts are whole paisa.")
    .min(1, "Enter the amount.")
    .max(100_000_000_000),
  method: z.enum(["cash", "bank", "cheque", "ewallet"], { message: "Choose how it was paid." }),
  bankAccountId: z.uuid().nullable().optional(),
  reference: optionalText(100),
  narration: optionalText(300),
});
export type FounderEntryInput = z.infer<typeof founderEntrySchema>;

export const founderListSchema = z.object({
  q: z.string().trim().max(100).optional(),
  archived: z.enum(["1", "0"]).optional(),
});

/** Register of founder entries: date range, search, one founder. */
export const founderEntriesQuerySchema = z.object({
  from: isoDate,
  to: isoDate,
  q: z.string().trim().max(100).optional(),
  founderId: z.uuid().optional(),
});

/** Statement range; both ends optional (the screen sends the preset range). */
export const statementQuerySchema = z.object({
  from: isoDate.optional(),
  to: isoDate.optional(),
  format: z.enum(["csv"]).optional(),
});

export type StatementLine = {
  id: number;
  entry_no: number;
  entry_date: string;
  narration: string;
  document_no: string | null;
  debit_paisa: number;
  credit_paisa: number;
  balance_paisa: number;
  status: string;
};

export type Statement = {
  founder: { id: string; name: string; phone: string | null; address: string | null };
  school: { name: string; address: string | null };
  opening_paisa: number;
  closing_paisa: number;
  total_debit_paisa: number;
  total_credit_paisa: number;
  balance_paisa: number;
  total: number;
  rows: StatementLine[];
};

/** Rupees with two decimals for CSV (no grouping, so spreadsheets read a number). */
export const rupees = (paisa: number) => {
  const sign = paisa < 0 ? "-" : "";
  const abs = Math.abs(paisa);
  return `${sign}${Math.floor(abs / 100)}.${String(abs % 100).padStart(2, "0")}`;
};

/**
 * Founder statement as CSV rows. The ledger balance is debit − credit, so capital held
 * is a negative number there; the statement shows it as a positive "Balance" (what the
 * school holds for the founder). Capital in = credit, Withdrawal = debit.
 */
export function statementCsv(
  statement: Pick<Statement, "founder" | "opening_paisa" | "closing_paisa">,
  rows: readonly StatementLine[],
  bs: (ad: string) => string,
) {
  return [
    ["Founder", statement.founder.name],
    [],
    [
      "Date (BS)",
      "Date (AD)",
      "Document",
      "Particulars",
      "Capital in",
      "Withdrawal",
      "Balance",
      "Status",
    ],
    ["", "", "", "Opening balance", "", "", rupees(-statement.opening_paisa), ""],
    ...rows.map((row) => [
      bs(row.entry_date),
      row.entry_date,
      row.document_no ?? `#${row.entry_no}`,
      row.narration,
      row.credit_paisa ? rupees(row.credit_paisa) : "",
      row.debit_paisa ? rupees(row.debit_paisa) : "",
      rupees(-row.balance_paisa),
      row.status === "reversed" ? "REVERSED" : "",
    ]),
    ["", "", "", "Closing balance", "", "", rupees(-statement.closing_paisa), ""],
  ];
}
