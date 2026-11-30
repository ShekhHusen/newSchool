import { z } from "zod";

const isoDate = z.string().regex(/^\d{4}-\d{2}-\d{2}$/, "Enter a valid date.");
const paisa = z.number().int("Amounts are whole paisa.").min(0).max(100_000_000_000);
const optionalText = (max: number) => z.string().trim().max(max).optional().default("");
const method = z.enum(["cash", "bank", "cheque", "ewallet"], {
  message: "Choose how it was paid.",
});

/** Back-dating (ARCHITECTURE §18): entryDate defaults to today; a reason when earlier. */
const dated = { date: isoDate, reason: optionalText(300) };

export const generateDuesSchema = z.object({
  bsYear: z.number().int().min(2000).max(2200),
  bsMonth: z.number().int().min(1).max(12),
  classIds: z.array(z.uuid()).min(1, "Choose at least one class.").max(200),
  dueDate: isoDate,
  excludeStudentIds: z.array(z.uuid()).max(5000).default([]),
  remarks: optionalText(300),
});

/** GET /dues/fallback: the classes of a dues run that would use last year's fees (D-162). */
export const duesFallbackQuerySchema = z.object({
  bsYear: z.coerce.number().int().min(2000).max(2200),
  bsMonth: z.coerce.number().int().min(1).max(12),
  classIds: z
    .string()
    .transform((value) => value.split(",").filter(Boolean))
    .pipe(z.array(z.uuid()).min(1, "Choose at least one class.").max(200)),
});

export type DuesFallback = {
  from_year: string | null;
  classes: { id: string; name: string }[];
};

export const paymentSchema = z
  .object({
    studentId: z.uuid("Choose a student."),
    ...dated,
    method,
    bankAccountId: z.uuid().nullable().optional(),
    amount_paisa: paisa,
    discount_paisa: paisa.default(0),
    discountReason: optionalText(300),
    dueIds: z.array(z.uuid()).max(200).nullable().optional(),
    paidBy: optionalText(200),
    reference: optionalText(100),
    chequeDate: isoDate.nullable().optional(),
    chequeBank: optionalText(100),
    remarks: optionalText(300),
  })
  .refine((value) => value.amount_paisa + value.discount_paisa > 0, {
    path: ["amount_paisa"],
    message: "Enter the amount received.",
  })
  .refine((value) => value.discount_paisa === 0 || value.discountReason.length >= 3, {
    path: ["discountReason"],
    message: "Give a reason for the discount.",
  });

export const journalReceiptSchema = z.object({
  ...dated,
  receivedFrom: z.string().trim().min(1, "Who paid?").max(200),
  phone: optionalText(20),
  address: optionalText(200),
  headId: z.uuid("Choose an income head."),
  amount_paisa: paisa.min(1, "Enter the amount."),
  method,
  bankAccountId: z.uuid().nullable().optional(),
  reference: optionalText(100),
  narration: optionalText(300),
});

export const voucherSchema = z.object({
  ...dated,
  kind: z.enum(["expense", "payment"]),
  paidTo: z.string().trim().min(1, "Paid to whom?").max(200),
  headId: z.uuid("Choose an expense head."),
  amount_paisa: paisa.min(1, "Enter the amount."),
  method,
  bankAccountId: z.uuid().nullable().optional(),
  reference: optionalText(100),
  narration: optionalText(300),
  billNo: optionalText(50),
  approvedBy: optionalText(100),
});

export const openingSchema = z.object({
  partyType: z.enum(["student", "cash", "bank", "employee", "supplier"]),
  partyId: z.uuid().nullable().optional(),
  asOf: isoDate,
  /** Positive: owes the school / money held / the school owes a supplier. Negative: the opposite. */
  amount_paisa: z
    .number()
    .int()
    .min(-100_000_000_000)
    .max(100_000_000_000)
    .refine((v) => v !== 0, "Enter an amount other than zero."),
  oldLedgerName: optionalText(200),
  oldLedgerNo: optionalText(50),
});

export const dayCloseSchema = z.object({
  date: isoDate,
  cashCounted_paisa: paisa,
  banks: z
    .array(
      z.object({
        bankAccountId: z.uuid(),
        counted_paisa: z.number().int().min(-100_000_000_000).max(100_000_000_000),
      }),
    )
    .max(50)
    .default([]),
  note: optionalText(500),
});

export const reasonSchema = z.object({
  reason: z.string().trim().min(3, "Give a reason (at least 3 characters).").max(300),
  date: isoDate.optional(),
});

export const rangeSchema = z.object({
  from: isoDate,
  to: isoDate,
  q: z.string().trim().max(100).optional(),
});

export const idempotencyKeySchema = z
  .string({ message: "The Idempotency-Key header is required." })
  .min(8, "The Idempotency-Key header is required.")
  .max(100);

/** Database refusal codes that reach the API as `details: [{ path: "code", issue }]`. */
export const CONFLICT_CODES = [
  "DAY_CLOSED",
  "CLOSED_PERIOD",
  "BACKDATED",
  "SERIES_CLOSED",
  "IN_USE",
  "NEGATIVE_STOCK",
  "APPROVAL_PENDING",
  "STALE",
  "UNMARKED",
  "NEGATIVE_NET",
  "OVERDRAWN",
  "NOTHING_DUE",
] as const;
export type ConflictCode = (typeof CONFLICT_CODES)[number];

/** API code for a database refusal message prefix (API.md §1). */
export function conflictCode(message: string): ConflictCode | null {
  const match = /^([A-Z_]+):/.exec(message);
  const code = match?.[1];
  return code && (CONFLICT_CODES as readonly string[]).includes(code)
    ? (code as ConflictCode)
    : null;
}

const adjustBase = {
  amount_paisa: paisa.min(1, "Enter the amount."),
  date: isoDate.optional(),
  reason: z.string().trim().min(3, "Give a reason (at least 3 characters).").max(300),
};

/** FIELDS Entries §13 adjust: student due (reduce / increase) or between two ledgers. */
export const adjustSchema = z.discriminatedUnion("kind", [
  z.object({
    kind: z.literal("student"),
    studentId: z.uuid("Choose the student."),
    direction: z.enum(["reduce", "increase"]),
    ...adjustBase,
  }),
  z
    .object({
      kind: z.literal("ledger"),
      debitAccountId: z.uuid("Choose the account to debit."),
      creditAccountId: z.uuid("Choose the account to credit."),
      ...adjustBase,
    })
    .refine((value) => value.debitAccountId !== value.creditAccountId, {
      path: ["creditAccountId"],
      message: "Choose two different accounts.",
    }),
]);

export const decideSchema = z
  .object({ approve: z.boolean(), note: z.string().trim().max(300).optional().default("") })
  .refine((value) => value.approve || value.note.length >= 3, {
    path: ["note"],
    message: "Give a reason for rejecting.",
  });
