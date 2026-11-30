import { z } from "zod";

const isoDate = z.string().regex(/^\d{4}-\d{2}-\d{2}$/, "Enter a valid date.");
const paisa = z.number().int("Amounts are whole paisa.").min(0).max(100_000_000_000);
const optionalText = (max: number) => z.string().trim().max(max).optional().default("");
const method = z.enum(["cash", "bank", "cheque", "ewallet"], {
  message: "Choose how it was paid.",
});

/** One purchase line: an expense head (T1.17) or a stock item size (T1.18). */
export const purchaseLineSchema = z
  .object({
    description: optionalText(200),
    quantity: z.number().int("Quantity is a whole number.").min(1).max(1_000_000),
    rate_paisa: paisa,
    headId: z.uuid().nullable().optional(),
    variantId: z.uuid().nullable().optional(),
  })
  .refine((line) => Boolean(line.headId) !== Boolean(line.variantId), {
    path: ["headId"],
    message: "Choose an expense head or an item for each line.",
  });

/** FIELDS Entries §5: supplier, bill date (= posting date, D-040), lines, discount, VAT. */
export const purchaseSchema = z
  .object({
    supplierId: z.uuid("Choose a supplier."),
    billDate: isoDate,
    reason: optionalText(300),
    supplierBillNo: optionalText(50),
    lines: z.array(purchaseLineSchema).min(1, "Add at least one line.").max(100),
    discount_paisa: paisa.default(0),
    vat_paisa: paisa.default(0),
    narration: optionalText(300),
  })
  .refine(
    (value) => value.discount_paisa < purchaseSubtotal(value.lines) || value.discount_paisa === 0,
    {
      path: ["discount_paisa"],
      message: "The discount must be less than the lines total.",
    },
  )
  .refine((value) => purchaseSubtotal(value.lines) > 0, {
    path: ["lines"],
    message: "The purchase total must be above zero.",
  });

export const allocationSchema = z.object({
  purchaseId: z.uuid(),
  amount_paisa: paisa.min(1, "An allocation must be above zero."),
});

/** FIELDS Entries §6 + D-053: against purchases or on account; TDS optional. */
export const supplierPaymentSchema = z
  .object({
    supplierId: z.uuid("Choose a supplier."),
    date: isoDate,
    reason: optionalText(300),
    amount_paisa: paisa.min(1, "Enter the amount paid."),
    tds_paisa: paisa.default(0),
    method,
    bankAccountId: z.uuid().nullable().optional(),
    reference: optionalText(100),
    narration: optionalText(300),
    allocations: z.array(allocationSchema).max(100).default([]),
  })
  .refine(
    (value) =>
      value.allocations.reduce((sum, item) => sum + item.amount_paisa, 0) <=
      value.amount_paisa + value.tds_paisa,
    { path: ["allocations"], message: "The allocations are more than the payment." },
  );

export const allocateSchema = z.object({
  allocations: z.array(allocationSchema).min(1, "Give at least one allocation.").max(100),
});

export const supplierListSchema = z.object({
  q: z.string().trim().max(100).optional(),
  archived: z.enum(["1", "0"]).optional(),
});

export const registerQuerySchema = z.object({
  from: isoDate,
  to: isoDate,
  q: z.string().trim().max(100).optional(),
  supplierId: z.uuid().optional(),
});

export const activeSchema = z.object({ active: z.boolean() });

/** Lines total before discount and VAT (integer paisa). */
export function purchaseSubtotal(lines: readonly { quantity: number; rate_paisa: number }[]) {
  return lines.reduce((sum, line) => sum + line.quantity * line.rate_paisa, 0);
}

/** Suggested VAT on (subtotal - discount) at a whole-percent rate, rounded half up. */
export function suggestedVat(netPaisa: number, ratePercent: number): number {
  if (netPaisa <= 0 || ratePercent <= 0) return 0;
  return Math.floor((netPaisa * ratePercent + 50) / 100);
}

/**
 * The discount spread over lines the way the database posts it: by amount, rounded
 * down, the leftover paisa (fewer than the lines) taken from the largest line. Returns net amounts.
 */
export function spreadDiscount(amounts: readonly number[], discount: number): number[] {
  const subtotal = amounts.reduce((sum, value) => sum + value, 0);
  if (subtotal <= 0 || discount <= 0) return [...amounts];
  const net = amounts.map((amount) => amount - Math.floor((discount * amount) / subtotal));
  let left = discount - (subtotal - net.reduce((sum, value) => sum + value, 0));
  const order = amounts
    .map((amount, index) => ({ amount, index }))
    .sort((a, b) => b.amount - a.amount || a.index - b.index);
  while (left > 0) {
    const next = order.find((item) => (net[item.index] ?? 0) > 0);
    if (!next) break;
    net[next.index] = (net[next.index] ?? 0) - 1;
    left -= 1;
  }
  return net;
}
