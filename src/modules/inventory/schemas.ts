import { z } from "zod";
import { toPaisa } from "@/lib/money";
import type { FieldValue } from "@/modules/form-config/field-config";

const isoDate = z.string().regex(/^\d{4}-\d{2}-\d{2}$/, "Enter a valid date.");
const paisa = z.number().int("Amounts are whole paisa.").min(0).max(100_000_000_000);
const optionalText = (max: number) => z.string().trim().max(max).optional().default("");
const quantity = z.number().int("Quantity is a whole number.");

/** Price fields of the item and size forms (rupees) → *_paisa for the database. */
const PRICE_KEYS = {
  purchase_price: "purchase_price_paisa",
  sale_price: "sale_price_paisa",
} as const;

export function toItemValues(values: Record<string, FieldValue>): Record<string, FieldValue> {
  const out: Record<string, FieldValue> = { ...values };
  for (const [key, target] of Object.entries(PRICE_KEYS)) {
    if (!(key in out)) continue;
    const value = out[key];
    out[target] = typeof value === "number" ? Number(toPaisa(value.toFixed(2))) : 0;
    delete out[key];
  }
  if ("reorder_level" in out) out.reorder_level = Number(out.reorder_level ?? 0);
  return out;
}

export const itemListSchema = z.object({
  q: z.string().trim().max(100).optional(),
  category: z.string().trim().max(60).optional(),
  archived: z.enum(["1", "0"]).optional(),
});

export const stockListSchema = z.object({
  q: z.string().trim().max(100).optional(),
  low: z.enum(["1", "0"]).optional(),
});

export const archiveSchema = z.object({ active: z.boolean() });

/** FIELDS Entries §8 opening stock: size, as of, quantity, rate. */
export const stockOpeningSchema = z.object({
  variantId: z.uuid("Choose an item."),
  asOf: isoDate,
  quantity: quantity.min(1, "At least 1.").max(1_000_000),
  rate_paisa: paisa,
});

/** FIELDS Entries §8 adjustment: quantity in (+) or out (−), date, reason. */
export const stockAdjustmentSchema = z.object({
  variantId: z.uuid("Choose an item."),
  date: isoDate,
  reason: z.string().trim().min(3, "Give a reason (at least 3 characters).").max(300),
  quantity: quantity
    .min(-1_000_000)
    .max(1_000_000)
    .refine((value) => value !== 0, "Enter the quantity in or out."),
  rate_paisa: paisa.nullable().optional(),
});

export const saleLineSchema = z.object({
  variantId: z.uuid("Choose an item."),
  quantity: quantity.min(1).max(1_000_000),
  rate_paisa: paisa,
});

/** FIELDS Entries §7: buyer (student / other), payment cash, bank or on account (dues). */
export const saleSchema = z
  .object({
    date: isoDate,
    reason: optionalText(300),
    buyerKind: z.enum(["student", "other"]),
    studentId: z.uuid().nullable().optional(),
    buyerName: optionalText(200),
    method: z.enum(["cash", "bank", "cheque", "ewallet", "on_account"], {
      message: "Choose how it is paid.",
    }),
    bankAccountId: z.uuid().nullable().optional(),
    lines: z.array(saleLineSchema).min(1, "Add at least one item.").max(100),
    discount_paisa: paisa.default(0),
    remarks: optionalText(300),
  })
  .refine((value) => value.buyerKind !== "student" || Boolean(value.studentId), {
    path: ["studentId"],
    message: "Choose the student.",
  })
  .refine((value) => value.buyerKind !== "other" || value.buyerName.length > 0, {
    path: ["buyerName"],
    message: "Give the buyer's name.",
  })
  .refine((value) => value.method !== "on_account" || value.buyerKind === "student", {
    path: ["method"],
    message: "Only a student can buy on account.",
  })
  .refine((value) => value.discount_paisa < saleSubtotal(value.lines), {
    path: ["discount_paisa"],
    message: "The discount must be below the lines total.",
  });

export function saleSubtotal(lines: readonly { quantity: number; rate_paisa: number }[]) {
  return lines.reduce((sum, line) => sum + line.quantity * line.rate_paisa, 0);
}

/** Moving average cost of taking `qty` out of `stockQty` worth `stockValue` (half up). */
export function averageCostOut(stockQty: number, stockValue: number, qty: number): number {
  if (qty >= stockQty) return stockValue;
  return Math.floor((stockValue * qty * 2 + stockQty) / (stockQty * 2));
}
