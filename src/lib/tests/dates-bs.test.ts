import { describe, expect, it } from "vitest";
import { BS_MONTH_DAYS } from "@/lib/dates-bs-data";
import {
  BS_MAX_YEAR,
  BS_MIN_YEAR,
  BS_MONTHS_EN,
  adToBs,
  bsDaysInMonth,
  bsMonthGrid,
  isDatePreset,
  resolvePreset,
  type DatePreset,
  bsMonthRange,
  bsToAd,
  currentBsMonth,
  formatAd,
  formatBs,
  isValidBs,
  normalizeBsInput,
  parseBs,
  todayAd,
  todayBs,
} from "@/lib/dates-bs";

// First and last day of every month of 2083, from the published 2083 calendar
// (merokalam.com/nepali-calendar, read 2026-11-25). Not taken from our own table.
const CALENDAR_2083: [bs: string, ad: string][] = [
  ["2083-01-01", "2026-04-14"],
  ["2083-01-31", "2026-05-14"],
  ["2083-02-01", "2026-05-15"],
  ["2083-02-31", "2026-06-14"],
  ["2083-03-01", "2026-06-15"],
  ["2083-03-32", "2026-07-16"],
  ["2083-04-01", "2026-07-17"],
  ["2083-04-31", "2026-08-16"],
  ["2083-05-01", "2026-08-17"],
  ["2083-05-31", "2026-09-16"],
  ["2083-06-01", "2026-09-17"],
  ["2083-06-31", "2026-10-17"],
  ["2083-07-01", "2026-10-18"],
  ["2083-07-30", "2026-11-16"],
  ["2083-08-01", "2026-11-17"],
  ["2083-08-29", "2026-12-15"],
  ["2083-09-01", "2026-12-16"],
  ["2083-09-30", "2027-01-14"],
  ["2083-10-01", "2027-01-15"],
  ["2083-10-29", "2027-02-12"],
  ["2083-11-01", "2027-02-13"],
  ["2083-11-30", "2027-03-14"],
  ["2083-12-01", "2027-03-15"],
  ["2083-12-30", "2027-04-13"],
];

// Well-known dates from public records.
const KNOWN_DATES: [bs: string, ad: string, what: string][] = [
  ["2000-01-01", "1943-04-14", "start of the supported range"],
  ["2072-01-12", "2015-04-25", "Gorkha earthquake"],
  ["2072-06-03", "2015-09-20", "Constitution of Nepal promulgated"],
  ["2080-01-01", "2023-04-14", "New Year 2080"],
  ["2082-01-01", "2025-04-14", "New Year 2082"],
];

describe("BS ↔ AD known pairs", () => {
  it.each(CALENDAR_2083)("2083 month boundary %s ↔ %s", (bs, ad) => {
    expect(bsToAd(bs)).toBe(ad);
    expect(adToBs(ad)).toBe(bs);
  });

  it.each(KNOWN_DATES)("%s ↔ %s (%s)", (bs, ad) => {
    expect(bsToAd(bs)).toBe(ad);
    expect(adToBs(ad)).toBe(bs);
  });

  it("round-trips every day of the supported range without gaps", () => {
    let ad = "1943-04-14";
    let days = 0;
    let previousBs = "";
    while (ad <= "2034-04-13") { // 2090 Chaitra end (D-150)
      const bs = adToBs(ad);
      expect(bsToAd(bs)).toBe(ad);
      expect(bs > previousBs).toBe(true);
      previousBs = bs;
      days++;
      ad = new Date(Date.parse(`${ad}T00:00:00Z`) + 86_400_000).toISOString().slice(0, 10);
    }
    const tableDays = BS_MONTH_DAYS.flat().reduce((sum, d) => sum + d, 0);
    expect(days).toBe(tableDays);
  });
});

describe("supported range (documented in dates-bs-data.ts)", () => {
  it("is 2000 Baisakh 1 to 2090 Chaitra end (D-150)", () => {
    expect([BS_MIN_YEAR, BS_MAX_YEAR]).toEqual([2000, 2090]);
    expect(BS_MONTH_DAYS).toHaveLength(BS_MAX_YEAR - BS_MIN_YEAR + 1);
    expect(BS_MONTH_DAYS.every((row) => row.length === 12)).toBe(true);
    expect(BS_MONTH_DAYS.flat().every((d) => d >= 29 && d <= 32)).toBe(true);
  });

  it("refuses dates outside the range with a clear message", () => {
    expect(() => bsToAd("2091-01-01")).toThrow(/outside the supported calendar/);
    expect(() => bsToAd("1999-12-30")).toThrow(/outside the supported calendar/);
    expect(() => adToBs("2034-04-14")).toThrow(/outside the supported calendar/);
    expect(() => adToBs("1943-04-13")).toThrow(/outside the supported calendar/);
  });
});

describe("validation", () => {
  it("knows month lengths", () => {
    expect(bsDaysInMonth(2083, 3)).toBe(32);
    expect(bsDaysInMonth(2083, 8)).toBe(29);
    expect(isValidBs("2083-03-32")).toBe(true);
    expect(isValidBs("2083-08-30")).toBe(false);
  });

  it.each(["2083-13-01", "2083-00-10", "2083-01-00", "2083-1-1", "abc", ""])(
    "rejects BS %j",
    (text) => {
      expect(isValidBs(text)).toBe(false);
      expect(() => parseBs(text)).toThrow();
    },
  );

  it("rejects impossible AD dates", () => {
    expect(() => adToBs("2026-02-29")).toThrow(/not a valid AD date/);
    expect(() => adToBs("2026-11-31")).toThrow(/not a valid AD date/);
  });
});

describe("today in Asia/Kathmandu (UTC+5:45)", () => {
  it("switches day at Kathmandu midnight, not UTC midnight", () => {
    const beforeMidnight = new Date("2026-11-24T18:14:59Z"); // 23:59:59 in Kathmandu
    const atMidnight = new Date("2026-11-24T18:15:00Z"); // 00:00:00 on 25 Nov
    expect(todayAd(beforeMidnight)).toBe("2026-11-24");
    expect(todayBs(beforeMidnight)).toBe("2083-08-08");
    expect(todayAd(atMidnight)).toBe("2026-11-25");
    expect(todayBs(atMidnight)).toBe("2083-08-09");
    expect(currentBsMonth(atMidnight)).toEqual({ year: 2083, month: 8 });
  });
});

describe("month range and formatting", () => {
  it("gives the AD range of a BS month", () => {
    expect(bsMonthRange(2083, 8)).toEqual({ from: "2026-11-17", to: "2026-12-15" });
    expect(bsMonthRange(2083, 12)).toEqual({ from: "2027-03-15", to: "2027-04-13" });
  });

  it("uses English month names only (D-025)", () => {
    expect(BS_MONTHS_EN).toHaveLength(12);
    expect(BS_MONTHS_EN.join(" ")).toMatch(/^[A-Za-z ]+$/);
    expect(formatBs("2083-08-09")).toBe("9 Mangsir 2083");
    expect(formatBs("2083-08-09", "YYYY MMMM DD")).toBe("2083 Mangsir 09");
    expect(formatBs("2083-01-01", "YYYY-MM-DD")).toBe("2083-01-01");
    expect(formatAd("2026-11-25")).toBe("25 Nov 2026");
  });
});

describe("date picker helpers", () => {
  it.each([
    ["2083/8/9", "2083-08-09"],
    ["2083-8-9", "2083-08-09"],
    [" 2083.08.09 ", "2083-08-09"],
    ["2083-03-32", "2083-03-32"],
  ])("reads typed %j as %s", (typed, expected) => {
    expect(normalizeBsInput(typed)).toBe(expected);
  });

  it.each(["2083-08-30", "2091-01-01", "83-8-9", "2083/8", "today"])("refuses %j", (typed) => {
    expect(normalizeBsInput(typed)).toBeNull();
  });

  it("lays out Mangsir 2083 starting on Tuesday 17 Nov 2026", () => {
    const grid = bsMonthGrid(2083, 8);
    expect(grid.blanks).toBe(2); // Sun, Mon empty
    expect(grid.days).toHaveLength(29);
    expect(grid.days[0]).toEqual({ bs: "2083-08-01", ad: "2026-11-17", day: 1, adDay: 17 });
    expect(grid.days[14]).toMatchObject({ bs: "2083-08-15", ad: "2026-12-01", adDay: 1 });
    expect(grid.days[28]).toMatchObject({ bs: "2083-08-29", ad: "2026-12-15" });
  });
});

describe("resolvePreset (D-046, Baisakh-start fiscal year)", () => {
  const TODAY = "2026-11-25"; // 9 Mangsir 2083

  it.each<[DatePreset, string, string]>([
    ["today", "2026-11-25", "2026-11-25"],
    ["yesterday", "2026-11-24", "2026-11-24"],
    ["this_month", "2026-11-17", "2026-12-15"], // Mangsir 2083
    ["previous_month", "2026-10-18", "2026-11-16"], // Kartik 2083
    ["q1", "2026-04-14", "2026-07-16"], // Baisakh-Asar
    ["q2", "2026-07-17", "2026-10-17"], // Shrawan-Ashwin
    ["q3", "2026-10-18", "2027-01-14"], // Kartik-Poush
    ["q4", "2027-01-15", "2027-04-13"], // Magh-Chaitra
    ["this_year", "2026-04-14", "2027-04-13"],
  ])("%s → %s to %s", (preset, from, to) => {
    expect(resolvePreset(preset, TODAY)).toEqual({ from, to });
  });

  it("on Baisakh 1 the previous month is last year's Chaitra", () => {
    const range = resolvePreset("previous_month", "2026-04-14"); // 2083 Baisakh 1
    expect(range.to).toBe("2026-04-13");
    expect(range.from).toBe(bsToAd("2082-12-01"));
    expect(resolvePreset("yesterday", "2026-04-14")).toEqual({
      from: "2026-04-13",
      to: "2026-04-13",
    });
    expect(resolvePreset("this_year", "2026-04-14")).toEqual({
      from: "2026-04-14",
      to: "2027-04-13",
    });
  });

  it("on Chaitra end the year is still the old fiscal year", () => {
    expect(resolvePreset("this_year", "2026-04-13").to).toBe("2026-04-13");
    expect(resolvePreset("q4", "2026-04-13").to).toBe("2026-04-13");
  });

  it("passes a valid custom range through and refuses a bad one", () => {
    expect(resolvePreset("custom", TODAY, { from: "2026-01-01", to: "2026-01-31" })).toEqual({
      from: "2026-01-01",
      to: "2026-01-31",
    });
    expect(() => resolvePreset("custom", TODAY)).toThrow(/valid custom/);
    expect(() =>
      resolvePreset("custom", TODAY, { from: "2026-02-30", to: "2026-03-01" }),
    ).toThrow();
    expect(() => resolvePreset("custom", TODAY, { from: "2026-03-02", to: "2026-03-01" })).toThrow(
      /after/,
    );
  });

  it("recognises preset names from the URL", () => {
    expect(isDatePreset("q3")).toBe(true);
    expect(isDatePreset("q5")).toBe(false);
    expect(isDatePreset(null)).toBe(false);
  });
});
