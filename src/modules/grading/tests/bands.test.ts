import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  DEFAULT_BANDS,
  bandForCgpa,
  bandForPercent,
  bandsSchema,
  checkBands,
  roundHalfUp2,
  type Band,
} from "../bands";
import { classSubjectMarksSchema, fullTotal } from "../components";
import { DEFAULT_GRADING_SETTINGS, gradingSettingsSchema, saveGradingSchema } from "../settings";

const band = (min: number, max: number, grade = "X", gp = 1): Band => ({
  min_percent: min,
  max_percent: max,
  grade,
  grade_point: gp,
  division: "D",
  remark: null,
});

describe("default band table (GRADING §2)", () => {
  it("is contiguous, has no overlap and covers 0 to 100", () => {
    expect(checkBands(DEFAULT_BANDS)).toEqual([]);
    const sorted = [...DEFAULT_BANDS].sort((a, b) => a.min_percent - b.min_percent);
    expect(sorted[0]!.min_percent).toBe(0);
    expect(sorted.at(-1)!.max_percent).toBe(100);
    for (let i = 1; i < sorted.length; i += 1) {
      expect(Math.round(sorted[i]!.min_percent * 100)).toBe(
        Math.round(sorted[i - 1]!.max_percent * 100) + 1,
      );
    }
  });

  it("matches the document's rows", () => {
    expect(
      DEFAULT_BANDS.map(
        (b) => `${b.min_percent}-${b.max_percent} ${b.grade} ${b.grade_point} ${b.division}`,
      ),
    ).toEqual([
      "90-100 A+ 4 Distinction",
      "80-89.99 A 3.6 Distinction",
      "70-79.99 B+ 3.2 First Division",
      "60-69.99 B 2.8 First Division",
      "50-59.99 C+ 2.4 Second Division",
      "45-49.99 C 2 Second Division",
      "40-44.99 C 2 Third Division",
      "0-39.99 NG 0 Fail",
    ]);
  });

  it("is the same list the migration stores as the database default", () => {
    const sql = readFileSync("supabase/migrations/20261203000000_grading_settings.sql", "utf8");
    const json = sql.match(/grading_default_bands\(\)[\s\S]*?select '(\[[\s\S]*?\])'::jsonb/);
    expect(json).not.toBeNull();
    const fromSql = JSON.parse(json![1]!) as Band[];
    expect(fromSql).toEqual(DEFAULT_BANDS.map((b) => ({ ...b })));
  });
});

describe("checkBands", () => {
  it("accepts any order", () => {
    expect(checkBands([band(0, 49.99), band(50, 100)])).toEqual([]);
    expect(checkBands([band(50, 100), band(0, 49.99)])).toEqual([]);
  });

  it("finds a gap", () => {
    expect(checkBands([band(50, 100), band(0, 48)])).toEqual(["Gap between 48 and 50."]);
    expect(checkBands([band(50, 100), band(0, 49.98)])).toEqual(["Gap between 49.98 and 50."]);
  });

  it("finds an overlap", () => {
    expect(checkBands([band(50, 100), band(0, 50)])).toEqual(["Bands overlap at 50."]);
    expect(checkBands([band(40, 100), band(0, 60)])).toEqual(["Bands overlap at 40."]);
  });

  it("needs 0 at the bottom and 100 at the top", () => {
    expect(checkBands([band(1, 100)])).toEqual(["The lowest band must start at 0."]);
    expect(checkBands([band(0, 99.99)])).toEqual(["The highest band must end at 100."]);
  });

  it("checks each row: range, decimals, Min above Max, empty grade, grade point", () => {
    expect(checkBands([band(0, 100.5)])).toEqual([
      "Row 1: Min and Max must be from 0 to 100 with at most 2 decimals.",
    ]);
    expect(checkBands([band(0, 49.995), band(50, 100)])[0]).toMatch(/2 decimals/);
    expect(checkBands([band(60, 50)])).toEqual(["Row 1: Min is above Max."]);
    expect(checkBands([{ ...band(0, 100), grade: " " }])).toEqual(["Row 1: enter the grade."]);
    expect(checkBands([band(0, 100, "A", 11)])).toEqual([
      "Row 1: grade point must be from 0 to 10.",
    ]);
    expect(checkBands([band(0, 100, "A", Number.NaN)])).toHaveLength(1);
    expect(checkBands([])).toEqual(["Add at least one band."]);
  });

  it("bandsSchema refuses a broken table and sorts a good one highest first", () => {
    expect(bandsSchema.safeParse([band(50, 100), band(0, 49)]).success).toBe(false);
    const parsed = bandsSchema.parse([band(0, 49.99, "F", 0), band(50, 100, "P", 4)]);
    expect(parsed.map((b) => b.grade)).toEqual(["P", "F"]);
  });
});

describe("grade lookup", () => {
  it("percentage bands, edges included", () => {
    expect(bandForPercent(DEFAULT_BANDS, 91.91)?.grade).toBe("A+");
    expect(bandForPercent(DEFAULT_BANDS, 90)?.grade).toBe("A+");
    expect(bandForPercent(DEFAULT_BANDS, 89.99)?.grade).toBe("A");
    expect(bandForPercent(DEFAULT_BANDS, 100)?.grade).toBe("A+");
    expect(bandForPercent(DEFAULT_BANDS, 0)?.grade).toBe("NG");
    expect(bandForPercent(DEFAULT_BANDS, 44.99)?.division).toBe("Third Division");
    expect(bandForPercent(DEFAULT_BANDS, 45)?.division).toBe("Second Division");
    expect(bandForPercent(DEFAULT_BANDS, 39.99)?.division).toBe("Fail");
  });

  it("rounds half up before the lookup (89.995 is 90.00)", () => {
    expect(bandForPercent(DEFAULT_BANDS, 89.995)?.grade).toBe("A+");
    expect(bandForPercent(DEFAULT_BANDS, 89.994)?.grade).toBe("A");
  });

  it("overall grade from CGPA: highest grade point not above it (3.90 → A, 4.00 → A+)", () => {
    expect(bandForCgpa(DEFAULT_BANDS, 3.9)?.grade).toBe("A");
    expect(bandForCgpa(DEFAULT_BANDS, 4)?.grade).toBe("A+");
    expect(bandForCgpa(DEFAULT_BANDS, 3.59)?.grade).toBe("B+");
    expect(bandForCgpa(DEFAULT_BANDS, 2)?.grade).toBe("C");
    expect(bandForCgpa(DEFAULT_BANDS, 0)?.grade).toBe("NG");
  });

  it("a changed band changes the result", () => {
    const changed = DEFAULT_BANDS.map((b) =>
      b.grade === "A+"
        ? { ...b, min_percent: 92 }
        : b.grade === "A"
          ? { ...b, max_percent: 91.99 }
          : b,
    );
    expect(checkBands(changed)).toEqual([]);
    expect(bandForPercent(changed, 91.91)?.grade).toBe("A");
    expect(bandForPercent(changed, 91.91)?.grade_point).toBe(3.6);
  });
});

describe("roundHalfUp2", () => {
  it("rounds half up to 2 decimals", () => {
    expect(roundHalfUp2(91.909)).toBe(91.91);
    expect(roundHalfUp2(1.005)).toBe(1.01);
    expect(roundHalfUp2(2.675)).toBe(2.68);
    expect(roundHalfUp2(91.90909)).toBe(91.91);
    expect(roundHalfUp2(3.8974)).toBe(3.9);
  });
});

describe("settings and marks setup bodies", () => {
  it("defaults are valid and unknown values refused", () => {
    expect(gradingSettingsSchema.parse(DEFAULT_GRADING_SETTINGS)).toEqual(DEFAULT_GRADING_SETTINGS);
    expect(
      gradingSettingsSchema.safeParse({ ...DEFAULT_GRADING_SETTINGS, rank_scope: "school" })
        .success,
    ).toBe(false);
    expect(
      gradingSettingsSchema.parse({
        ...DEFAULT_GRADING_SETTINGS,
        extra_components: ["presentation", "homework"],
      }).extra_components,
    ).toEqual(["homework", "presentation"]);
    expect(saveGradingSchema.safeParse({}).success).toBe(false);
  });

  it("components: decimals allowed, pass not above full, each once, sorted", () => {
    const parsed = classSubjectMarksSchema.parse({
      credit_hours: 4.5,
      components: [
        { component: "practical", full_marks: 25, pass_marks: 10 },
        { component: "theory", full_marks: 75, pass_marks: 26.25 },
      ],
    });
    expect(parsed.components.map((row) => row.component)).toEqual(["theory", "practical"]);
    expect(fullTotal(parsed.components)).toBe(100);
    expect(
      classSubjectMarksSchema.safeParse({
        credit_hours: null,
        components: [{ component: "theory", full_marks: 50, pass_marks: 51 }],
      }).success,
    ).toBe(false);
    expect(
      classSubjectMarksSchema.safeParse({
        credit_hours: 1,
        components: [
          { component: "theory", full_marks: 50, pass_marks: 20 },
          { component: "theory", full_marks: 50, pass_marks: 20 },
        ],
      }).success,
    ).toBe(false);
    expect(
      classSubjectMarksSchema.safeParse({
        credit_hours: 1,
        components: [{ component: "theory", full_marks: 97.555, pass_marks: 20 }],
      }).success,
    ).toBe(false);
    expect(classSubjectMarksSchema.safeParse({ credit_hours: 1, components: [] }).success).toBe(
      false,
    );
  });
});
