import { describe, expect, it } from "vitest";
import { averageCostOut, saleSchema, stockAdjustmentSchema, toItemValues } from "../schemas";

const STUDENT = "6f1c2b9e-4b7a-4e3a-9a77-0d2b8f6a1c11";
const VARIANT = "7a1c2b9e-4b7a-4e3a-9a77-0d2b8f6a1c22";
const line = { variantId: VARIANT, quantity: 2, rate_paisa: 45000 };
const base = { date: "2026-11-25", buyerKind: "student", studentId: STUDENT, lines: [line] };

describe("sale body (FIELDS Entries §7)", () => {
  it("accepts a sale on account to a student", () => {
    expect(saleSchema.safeParse({ ...base, method: "on_account" }).success).toBe(true);
  });

  it("refuses on account for someone who is not a student", () => {
    expect(
      saleSchema.safeParse({
        ...base,
        buyerKind: "other",
        buyerName: "Parent",
        method: "on_account",
      }).success,
    ).toBe(false);
  });

  it("needs the student or the buyer's name", () => {
    expect(saleSchema.safeParse({ ...base, studentId: null, method: "cash" }).success).toBe(false);
    expect(
      saleSchema.safeParse({ ...base, buyerKind: "other", studentId: null, method: "cash" })
        .success,
    ).toBe(false);
  });

  it("refuses a discount equal to the lines", () => {
    expect(saleSchema.safeParse({ ...base, method: "cash", discount_paisa: 90000 }).success).toBe(
      false,
    );
  });
});

describe("stock arithmetic (integer paisa)", () => {
  it("takes out at the moving average, half up", () => {
    // 10 shirts worth Rs. 2,999.93: two of them cost Rs. 599.986 → 59,999 paisa.
    expect(averageCostOut(10, 299993, 2)).toBe(59999);
    expect(averageCostOut(3, 1000, 1)).toBe(333);
  });

  it("takes the whole value with the last piece", () => {
    expect(averageCostOut(3, 1000, 3)).toBe(1000);
  });

  it("adjustments need a reason and a quantity", () => {
    expect(
      stockAdjustmentSchema.safeParse({
        variantId: VARIANT,
        date: "2026-11-25",
        quantity: -1,
        reason: "ok",
      }).success,
    ).toBe(false);
    expect(
      stockAdjustmentSchema.safeParse({
        variantId: VARIANT,
        date: "2026-11-25",
        quantity: 0,
        reason: "lost",
      }).success,
    ).toBe(false);
    expect(
      stockAdjustmentSchema.safeParse({
        variantId: VARIANT,
        date: "2026-11-25",
        quantity: -1,
        reason: "Damaged",
      }).success,
    ).toBe(true);
  });
});

describe("item form values", () => {
  it("turn rupee prices into paisa", () => {
    expect(
      toItemValues({ name: "Tie", purchase_price: 100.5, sale_price: 150, reorder_level: 5 }),
    ).toEqual({
      name: "Tie",
      purchase_price_paisa: 10050,
      sale_price_paisa: 15000,
      reorder_level: 5,
    });
  });
});
