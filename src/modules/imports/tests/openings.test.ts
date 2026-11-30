import { describe, expect, it } from "vitest";
import { toCsv } from "@/lib/csv";
import { OPENINGS_TEMPLATE, parseOpenings } from "../openings";

describe("opening balances CSV (T1.11)", () => {
  it("reads the template rows (BS dates)", () => {
    const { rows, errors, missing } = parseOpenings(toCsv(OPENINGS_TEMPLATE), "bs");
    expect(missing).toEqual([]);
    expect(errors).toEqual([]);
    expect(rows).toHaveLength(6);
    expect(rows[0]).toMatchObject({ row: 2, party_type: "cash", amount_paisa: 2500000 });
    expect(rows[3]).toMatchObject({ party_type: "student", key: "STU-0002", amount_paisa: -50000 });
    expect(rows[5]).toMatchObject({
      party_type: "stock",
      key: "T-shirt",
      size: "M",
      quantity: 20,
      rate_paisa: 30000,
    });
    expect(rows[0]?.as_of).toMatch(/^\d{4}-\d{2}-\d{2}$/);
  });

  it("matches headers loosely and reports bad rows with their line number", () => {
    const csv = [
      "TYPE,party,As Of,amount",
      'student,STU-1,2083-01-01,"1,250.50"',
      "teacher,X,2083-01-01,100",
      "student,STU-2,not a date,100",
      "student,STU-3,2083-01-01,0",
      "stock,Tie,2083-01-01,",
    ].join("\n");
    const { rows, errors } = parseOpenings(csv, "bs");
    expect(rows).toEqual([expect.objectContaining({ row: 2, key: "STU-1", amount_paisa: 125050 })]);
    expect(errors.map((error) => error.row)).toEqual([3, 4, 5, 6]);
  });

  it("names the missing required columns", () => {
    expect(parseOpenings("party,amount\nSTU-1,100", "bs").missing).toEqual(["Type", "As of"]);
  });

  it("accepts AD dates when chosen", () => {
    const { rows } = parseOpenings("type,party,as of,amount\ncash,,2026-04-14,500", "ad");
    expect(rows[0]).toMatchObject({ as_of: "2026-04-14", amount_paisa: 50000 });
  });
});
