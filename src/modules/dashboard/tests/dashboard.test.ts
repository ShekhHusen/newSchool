import { describe, expect, it } from "vitest";
import { moneyHeld } from "../types";

describe("dashboard (T1.20)", () => {
  it("adds cash and every bank, overdrawn banks included", () => {
    expect(
      moneyHeld({
        cash_closing_paisa: 1250000,
        banks: [
          { bank_account_id: "a", name: "A", closing_paisa: 10000000 },
          { bank_account_id: "b", name: "B", closing_paisa: -50000 },
        ],
        student_receivable_paisa: 0,
        students_owing: 0,
        supplier_payable_paisa: 0,
        stock_value_paisa: 0,
        low_stock: 0,
      }),
    ).toBe(11200000);
  });
});
