import { describe, expect, it } from "vitest";
import { fillOldestFirst } from "../allocation";
import {
  purchaseSchema,
  purchaseSubtotal,
  spreadDiscount,
  suggestedVat,
  supplierPaymentSchema,
} from "../schemas";

const SUPPLIER = "6f1c2b9e-4b7a-4e3a-9a77-0d2b8f6a1c11";
const HEAD = "7a1c2b9e-4b7a-4e3a-9a77-0d2b8f6a1c22";
const PURCHASE = "8b1c2b9e-4b7a-4e3a-9a77-0d2b8f6a1c33";
const line = { quantity: 100, rate_paisa: 5000, headId: HEAD };

describe("purchase body (FIELDS Entries §5)", () => {
  it("accepts a credit purchase with lines, discount and VAT", () => {
    const parsed = purchaseSchema.safeParse({
      supplierId: SUPPLIER,
      billDate: "2026-11-20",
      reason: "Bill came late",
      lines: [line, { quantity: 1, rate_paisa: 100000, headId: HEAD, description: "Repair" }],
      discount_paisa: 10000,
      vat_paisa: 77000,
    });
    expect(parsed.success).toBe(true);
  });

  it("needs a head or an item on every line, not both", () => {
    const none = purchaseSchema.safeParse({
      supplierId: SUPPLIER,
      billDate: "2026-11-20",
      lines: [{ quantity: 1, rate_paisa: 100 }],
    });
    const both = purchaseSchema.safeParse({
      supplierId: SUPPLIER,
      billDate: "2026-11-20",
      lines: [{ quantity: 1, rate_paisa: 100, headId: HEAD, variantId: PURCHASE }],
    });
    expect(none.success).toBe(false);
    expect(both.success).toBe(false);
  });

  it("refuses a discount equal to the lines and a zero total", () => {
    expect(
      purchaseSchema.safeParse({
        supplierId: SUPPLIER,
        billDate: "2026-11-20",
        lines: [line],
        discount_paisa: 500000,
      }).success,
    ).toBe(false);
    expect(
      purchaseSchema.safeParse({
        supplierId: SUPPLIER,
        billDate: "2026-11-20",
        lines: [{ quantity: 1, rate_paisa: 0, headId: HEAD }],
      }).success,
    ).toBe(false);
  });

  it("refuses fractional quantities and paisa", () => {
    expect(
      purchaseSchema.safeParse({
        supplierId: SUPPLIER,
        billDate: "2026-11-20",
        lines: [{ quantity: 1.5, rate_paisa: 100, headId: HEAD }],
      }).success,
    ).toBe(false);
  });
});

describe("discount and VAT arithmetic (integer paisa)", () => {
  it("spreads the discount exactly like the database", () => {
    // 5,00,000 + 9,999 + 1,00,000 less 10,001 → the nets add up to 5,99,998.
    const net = spreadDiscount([500000, 9999, 100000], 10001);
    expect(net.reduce((sum, value) => sum + value, 0)).toBe(609999 - 10001);
    expect(net.every((value) => value >= 0)).toBe(true);
  });

  it("leaves lines alone without a discount", () => {
    expect(spreadDiscount([100, 200], 0)).toEqual([100, 200]);
  });

  it("suggests VAT rounded half up", () => {
    expect(suggestedVat(599998, 13)).toBe(78000);
    expect(suggestedVat(50, 13)).toBe(7);
    expect(suggestedVat(0, 13)).toBe(0);
  });

  it("adds up the lines", () => {
    expect(purchaseSubtotal([line, { quantity: 3, rate_paisa: 3333 }])).toBe(509999);
  });
});

describe("supplier payment (D-053)", () => {
  const base = { supplierId: SUPPLIER, date: "2026-11-25", method: "bank", amount_paisa: 300000 };

  it("allows a payment on account (no allocations)", () => {
    expect(supplierPaymentSchema.safeParse(base).success).toBe(true);
  });

  it("allows allocations up to amount plus TDS", () => {
    expect(
      supplierPaymentSchema.safeParse({
        ...base,
        tds_paisa: 3000,
        allocations: [{ purchaseId: PURCHASE, amount_paisa: 303000 }],
      }).success,
    ).toBe(true);
    expect(
      supplierPaymentSchema.safeParse({
        ...base,
        allocations: [{ purchaseId: PURCHASE, amount_paisa: 300001 }],
      }).success,
    ).toBe(false);
  });

  it("fills the oldest bills first", () => {
    const filled = fillOldestFirst(
      [
        {
          id: "a",
          purchase_no: "PU-1",
          bill_date: "2026-11-01",
          supplier_bill_no: null,
          total_paisa: 1000,
          remaining_paisa: 1000,
        },
        {
          id: "b",
          purchase_no: "PU-2",
          bill_date: "2026-11-02",
          supplier_bill_no: null,
          total_paisa: 5000,
          remaining_paisa: 5000,
        },
      ],
      3000,
    );
    expect(filled).toEqual({ a: "10.00", b: "20.00" });
  });
});
