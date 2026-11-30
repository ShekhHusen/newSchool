import { describe, expect, it } from "vitest";
import {
  currentAndPrevious,
  pickRoutineYear,
  routineFallbackLine,
  teacherWeekFallbackYear,
} from "../routine-year";

// Newest first, as GET /api/v1/academic-years answers. 2084 starts on 2027-04-14.
const y2085 = { id: "y85", label_bs: "2085", start_date: "2028-04-13", end_date: "2029-04-13" };
const y2084 = { id: "y84", label_bs: "2084", start_date: "2027-04-14", end_date: "2028-04-12" };
const y2083 = { id: "y83", label_bs: "2083", start_date: "2026-04-14", end_date: "2027-04-13" };
const y2082 = { id: "y82", label_bs: "2082", start_date: "2025-04-14", end_date: "2026-04-13" };
const years = [y2084, y2083, y2082];
const baisakh1 = "2027-04-14";

describe("routine year (D-163)", () => {
  it("finds this year and the year just before it", () => {
    expect(currentAndPrevious(years, baisakh1)).toEqual({ current: y2084, previous: y2083 });
    expect(currentAndPrevious(years, "2027-04-13")).toEqual({ current: y2083, previous: y2082 });
    expect(currentAndPrevious([y2084], baisakh1)).toEqual({ current: y2084, previous: null });
  });

  it("Baisakh 1, new year empty, last year filled: opens on last year with the line", () => {
    expect(pickRoutineYear(years, baisakh1, new Set(["y83"]))).toEqual({
      yearId: "y83",
      current: { id: "y84", label: "2084" },
      previous: { id: "y83", label: "2083" },
      fallback: true,
    });
    expect(routineFallbackLine("2083", "2084")).toBe(
      "Showing last year's routine (2083). Copy it into 2084 in New-Year Setup.",
    );
  });

  it("this year has a routine entry: this year, no fallback", () => {
    const choice = pickRoutineYear(years, baisakh1, new Set(["y84", "y83"]));
    expect(choice.yearId).toBe("y84");
    expect(choice.fallback).toBe(false);
  });

  it("one year back only: a routine two years back is not used", () => {
    const choice = pickRoutineYear(years, baisakh1, new Set(["y82"]));
    expect(choice.yearId).toBe("y84");
    expect(choice.fallback).toBe(false);
  });

  it("nothing anywhere: this year, no fallback", () => {
    expect(pickRoutineYear(years, baisakh1, new Set()).yearId).toBe("y84");
  });

  it("before Baisakh 1 a draft next year is not opened (this year is)", () => {
    const choice = pickRoutineYear([y2085, y2084, y2083], "2028-04-01", new Set(["y85", "y84"]));
    expect(choice.yearId).toBe("y84");
    expect(choice.fallback).toBe(false);
  });

  it("no year around today: the newest year, as before", () => {
    expect(pickRoutineYear([y2083, y2082], "2030-01-01", new Set(["y83"]))).toMatchObject({
      yearId: "y83",
      fallback: false,
    });
  });

  it("teacher's own week falls back only on this year with no period of theirs", () => {
    const choice = pickRoutineYear(years, baisakh1, new Set(["y84", "y83"]));
    expect(teacherWeekFallbackYear(choice, "y84", 0)).toBe("y83");
    expect(teacherWeekFallbackYear(choice, "y84", 3)).toBeNull();
    expect(teacherWeekFallbackYear(choice, "y83", 0)).toBeNull();
    expect(teacherWeekFallbackYear(null, "y84", 0)).toBeNull();
    expect(
      teacherWeekFallbackYear(pickRoutineYear([y2084], baisakh1, new Set()), "y84", 0),
    ).toBeNull();
  });
});
