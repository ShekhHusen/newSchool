import { describe, expect, it } from "vitest";
import { paisaOf } from "@/components/money/money-fields";
import {
  conflictCode,
  dayCloseSchema,
  generateDuesSchema,
  openingSchema,
  paymentSchema,
} from "../schemas";

const STUDENT = "6f1c2b9e-4b7a-4e3a-9a77-0d2b8f6a1c11";
const base = { studentId: STUDENT, date: "2026-11-25", method: "cash", amount_paisa: 300000 };

describe("student receipt body (T1.14)", () => {
  it("accepts a cash receipt in paisa", () => {
    expect(paymentSchema.safeParse(base).success).toBe(true);
  });
  it("refuses nothing received and a discount without a reason", () => {
    expect(paymentSchema.safeParse({ ...base, amount_paisa: 0 }).success).toBe(false);
    expect(paymentSchema.safeParse({ ...base, discount_paisa: 500 }).success).toBe(false);
    expect(
      paymentSchema.safeParse({ ...base, discount_paisa: 500, discountReason: "Sibling" }).success,
    ).toBe(true);
  });
  it("refuses fractions of a paisa", () => {
    expect(paymentSchema.safeParse({ ...base, amount_paisa: 10.5 }).success).toBe(false);
  });
});

describe("other money bodies", () => {
  it("needs at least one class for dues", () => {
    expect(
      generateDuesSchema.safeParse({
        bsYear: 2083,
        bsMonth: 8,
        classIds: [],
        dueDate: "2026-11-26",
      }).success,
    ).toBe(false);
  });
  it("needs a non-zero opening; negative is an advance", () => {
    expect(
      openingSchema.safeParse({ partyType: "cash", asOf: "2025-04-14", amount_paisa: 0 }).success,
    ).toBe(false);
    expect(
      openingSchema.safeParse({
        partyType: "student",
        partyId: STUDENT,
        asOf: "2025-04-14",
        amount_paisa: -500,
      }).success,
    ).toBe(true);
  });
  it("takes counted cash in paisa for a day close", () => {
    expect(
      dayCloseSchema.safeParse({ date: "2026-11-25", cashCounted_paisa: 1140000 }).success,
    ).toBe(true);
  });
});

describe("conflict codes from the database (API.md §1)", () => {
  it("reads the prefix", () => {
    expect(conflictCode("DAY_CLOSED: 2026-11-25 is closed")).toBe("DAY_CLOSED");
    expect(conflictCode("CLOSED_PERIOD: closed year")).toBe("CLOSED_PERIOD");
    expect(conflictCode("BACKDATED: needs a reason")).toBe("BACKDATED");
    expect(conflictCode("something else")).toBeNull();
  });
});

describe("typed rupees", () => {
  it("become exact paisa", () => {
    expect(paisaOf("3000")).toBe(300000);
    expect(paisaOf("1,250.50")).toBe(125050);
    expect(paisaOf("")).toBe(0);
    expect(paisaOf("12.345")).toBeNull();
    expect(paisaOf("-5")).toBeNull();
  });
});
