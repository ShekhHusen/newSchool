import { describe, expect, it } from "vitest";
import { conflictCode } from "@/modules/money/schemas";
import {
  founderEntriesQuerySchema,
  founderEntrySchema,
  rupees,
  statementCsv,
  statementQuerySchema,
} from "../schemas";

const valid = {
  date: "2026-11-27",
  kind: "capital_in",
  amount_paisa: 20000000,
  method: "bank",
  bankAccountId: "6f9b1c2e-1d3a-4b5c-8d7e-9f0a1b2c3d4e",
};

describe("founder entry body (D-122)", () => {
  it("accepts capital in and withdrawal in whole paisa", () => {
    expect(founderEntrySchema.safeParse(valid).success).toBe(true);
    expect(founderEntrySchema.safeParse({ ...valid, kind: "withdrawal" }).success).toBe(true);
  });

  it("refuses zero, fractions, unknown kinds and bad dates", () => {
    expect(founderEntrySchema.safeParse({ ...valid, amount_paisa: 0 }).success).toBe(false);
    expect(founderEntrySchema.safeParse({ ...valid, amount_paisa: 10.5 }).success).toBe(false);
    expect(founderEntrySchema.safeParse({ ...valid, kind: "loan" }).success).toBe(false);
    expect(founderEntrySchema.safeParse({ ...valid, date: "27/11/2026" }).success).toBe(false);
  });

  it("reads OVERDRAWN as a conflict code", () => {
    expect(conflictCode("OVERDRAWN: Ram can withdraw at most Rs. 10.00")).toBe("OVERDRAWN");
  });

  it("checks the register and statement queries", () => {
    expect(
      founderEntriesQuerySchema.safeParse({ from: "2026-11-01", to: "2026-11-30" }).success,
    ).toBe(true);
    expect(founderEntriesQuerySchema.safeParse({ from: "x", to: "2026-11-30" }).success).toBe(
      false,
    );
    expect(statementQuerySchema.safeParse({ format: "csv" }).success).toBe(true);
    expect(statementQuerySchema.safeParse({ format: "xlsx" }).success).toBe(false);
  });
});

describe("founder statement CSV", () => {
  it("formats rupees from paisa without floating point", () => {
    expect(rupees(20000000)).toBe("200000.00");
    expect(rupees(5)).toBe("0.05");
    expect(rupees(-123456)).toBe("-1234.56");
    expect(rupees(0)).toBe("0.00");
  });

  it("shows capital held as a positive balance with opening and closing rows", () => {
    const rows = statementCsv(
      {
        founder: { id: "f", name: "Ram Founder", phone: null, address: null },
        opening_paisa: 0,
        closing_paisa: -22000000,
      },
      [
        {
          id: 1,
          entry_no: 10,
          entry_date: "2026-11-27",
          narration: "Founder capital in FE-1 · Ram Founder",
          document_no: "FE-2083/84-000001",
          debit_paisa: 0,
          credit_paisa: 25000000,
          balance_paisa: -25000000,
          status: "posted",
        },
        {
          id: 2,
          entry_no: 11,
          entry_date: "2026-11-27",
          narration: "Founder withdrawal FE-2 · Ram Founder",
          document_no: null,
          debit_paisa: 3000000,
          credit_paisa: 0,
          balance_paisa: -22000000,
          status: "reversed",
        },
      ],
      () => "2083-08-11",
    );
    expect(rows[2]).toEqual([
      "Date (BS)",
      "Date (AD)",
      "Document",
      "Particulars",
      "Capital in",
      "Withdrawal",
      "Balance",
      "Status",
    ]);
    expect(rows[3]?.[6]).toBe("0.00");
    expect(rows[4]?.slice(4, 7)).toEqual(["250000.00", "", "250000.00"]);
    expect(rows[5]?.slice(2, 8)).toEqual([
      "#11",
      "Founder withdrawal FE-2 · Ram Founder",
      "",
      "30000.00",
      "220000.00",
      "REVERSED",
    ]);
    expect(rows[6]?.[6]).toBe("220000.00");
  });
});
