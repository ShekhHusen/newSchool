import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { screenDef, type ScreenDef } from "@/config/form-fields";
import { BS_MAX_YEAR, BS_MIN_YEAR } from "@/lib/dates-bs-data";
import { bsDaysInMonth } from "@/lib/dates-bs";
import { buildRecordSchema, mergeFields } from "@/modules/form-config/field-config";
import { MASTER_REFS, toDatabaseValues, toFormValues } from "../kinds";
import { formatSeriesNo, seriesProblems } from "../series";

describe("money master values", () => {
  it("turns rupees into paisa and percent into basis points", () => {
    expect(
      toDatabaseValues("concessions", { value_kind: "percent", percent: 12.5, amount: null }),
    ).toEqual({
      value_kind: "percent",
      percent_bp: 1250,
      amount_paisa: null,
    });
    expect(toDatabaseValues("fee_structure_lines", { amount: 5000.05, bs_month: "8" })).toEqual({
      amount_paisa: 500005,
      bs_month: 8,
    });
    expect(toDatabaseValues("fee_structure_lines", { amount: 0.1 + 0.2, bs_month: "" })).toEqual({
      amount_paisa: 30,
      bs_month: null,
    });
  });

  it("clears the value of the other concession kind", () => {
    expect(
      toDatabaseValues("concessions", { value_kind: "fixed", amount: 300, percent: 10 }),
    ).toEqual({
      value_kind: "fixed",
      amount_paisa: 30000,
      percent_bp: null,
    });
  });

  it("shows stored values back in rupees", () => {
    expect(toFormValues({ amount_paisa: 350000, percent_bp: 1000, bs_month: 8 })).toMatchObject({
      amount: "3500.00",
      percent: "10.00",
      bs_month: "8",
    });
  });

  it("needs class, year and head for a class fee", () => {
    expect(MASTER_REFS.fee_structure_lines.safeParse({ class_id: "x" }).success).toBe(false);
  });

  it("validates a concession from its Configure screen", () => {
    const fields = mergeFields(screenDef("concessions") as ScreenDef, []);
    const schema = buildRecordSchema(fields, { partial: false });
    expect(
      schema.safeParse({
        concession_type: "sibling",
        value_kind: "fixed",
        amount: "300",
        valid_from: "2026-04-14",
        reason: "Second child",
      }).success,
    ).toBe(true);
    expect(
      schema.safeParse({
        concession_type: "gift",
        value_kind: "fixed",
        valid_from: "2026-04-14",
        reason: "x x x",
      }).success,
    ).toBe(false);
    expect(
      schema.safeParse({
        concession_type: "discount",
        value_kind: "percent",
        percent: "150",
        valid_from: "2026-04-14",
        reason: "Too much",
      }).success,
    ).toBe(false);
  });
});

describe("number series (D-048)", () => {
  const sr = {
    kind: "alphanumeric" as const,
    prefix: "SR-",
    suffix: "",
    bodyLength: 4,
    totalLength: null,
  };
  it("formats the Done-when example", () => {
    expect(formatSeriesNo(sr, 1250, "2083/84")).toBe("SR-1250");
    expect(formatSeriesNo(sr, 1251, "2083/84")).toBe("SR-1251");
  });
  it("puts the fiscal year into an auto series", () => {
    expect(
      formatSeriesNo({ ...sr, kind: "auto", prefix: "SR-{FY}-", bodyLength: 6 }, 1, "2083/84"),
    ).toBe("SR-2083/84-000001");
  });
  it("lists what the database would refuse", () => {
    expect(seriesProblems({ ...sr, kind: "numeric" }, 1, null)).toHaveLength(1);
    expect(seriesProblems({ ...sr, prefix: "SR-{FY}-" }, 1, null)).toHaveLength(1);
    expect(seriesProblems(sr, 10, 5)).toHaveLength(1);
    expect(seriesProblems({ ...sr, totalLength: 6 }, 1250, null)).toHaveLength(1);
    expect(seriesProblems(sr, 1250, 9999)).toEqual([]);
  });
});

describe("bs_years.month_days in the money-setup migration (D-060)", () => {
  it("matches the app's BS calendar for every month", () => {
    const sql = readFileSync("supabase/migrations/20261127020000_money_setup.sql", "utf8");
    const rows = [...sql.matchAll(/\((\d{4}), '\{([\d,]+)\}'\)/g)];
    // This migration holds 2000-2083; later years come in later migrations (D-150).
    expect(rows.length).toBe(2083 - BS_MIN_YEAR + 1);
    expect(BS_MAX_YEAR).toBeGreaterThan(2083);
    for (const [, year, days] of rows) {
      const expected = Array.from({ length: 12 }, (_, index) =>
        bsDaysInMonth(Number(year), index + 1),
      );
      expect(days?.split(",").map(Number)).toEqual(expected);
    }
  });
});
