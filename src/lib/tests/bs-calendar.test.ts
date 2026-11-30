import { readFileSync, readdirSync } from "node:fs";
import { describe, expect, it } from "vitest";
import calendar from "@/lib/bs-calendar.json";
import { BS_MAX_YEAR, BS_MIN_YEAR, BS_MONTH_DAYS, PROVISIONAL_YEARS, bsYearSources } from "@/lib/dates-bs-data";
import { adToBs, bsDaysInMonth, bsToAd } from "@/lib/dates-bs";

/*
 * D-150: the BS calendar 2000-2090 from one data file (src/lib/bs-calendar.json).
 * - every year has 12 months of 29-32 days and 365 or 366 days;
 * - Baisakh 1 of 2000, 2050, 2081, 2082, 2083 and 2084 falls on the AD date two websites
 *   show (englishtonepali.com and hamropatro.com, read 2026-11-28), not a remembered date;
 * - every day from 2000 Baisakh 1 to 2090 Chaitra end converts both ways, no gap or overlap;
 * - a date outside the table is refused with a clear message, never guessed;
 * - 2000-2083 are unchanged (verified); 2084-2090 are provisional with their sources;
 * - the bs_years rows in the migrations equal the file for every year (one truth).
 */
const next = (ad: string) => new Date(Date.parse(`${ad}T00:00:00Z`) + 86_400_000).toISOString().slice(0, 10);
const lastDay = (year: number) => `${year}-12-${String(bsDaysInMonth(year, 12)).padStart(2, "0")}`;

describe("BS calendar data file (D-150)", () => {
  it("covers 2000 to 2090, one row per year, in order", () => {
    expect([BS_MIN_YEAR, BS_MAX_YEAR]).toEqual([2000, 2090]);
    expect(calendar.years.map((row) => row.year)).toEqual(Array.from({ length: 91 }, (_, i) => 2000 + i));
  });

  it.each(calendar.years.map((row) => [row.year, row.days] as const))("%i: 12 months of 29-32 days, 365 or 366 in all", (_year, days) => {
    expect(days).toHaveLength(12);
    expect(days.every((d) => d >= 29 && d <= 32)).toBe(true);
    expect([365, 366]).toContain(days.reduce((sum, d) => sum + d, 0));
  });

  it("2000-2083 are verified; 2084-2090 are provisional, each with its sources", () => {
    expect(PROVISIONAL_YEARS).toEqual([2084, 2085, 2086, 2087, 2088, 2089, 2090]);
    for (const row of calendar.years) {
      expect(row.status).toBe(row.year <= 2083 ? "verified" : "provisional");
      expect(bsYearSources(row.year)?.length).toBeGreaterThan(5);
    }
    expect(bsYearSources(2090)).toContain("3 libraries only");
    expect(calendar.provisional_note).toContain("no official calendar published yet");
  });

  it("2084-2090 are the agreed rows (the owner's table, D-150)", () => {
    const rows = Object.fromEntries(calendar.years.filter((row) => row.year >= 2084).map((row) => [row.year, row.days.join(" ")]));
    expect(rows).toEqual({
      2084: "31 31 32 31 31 30 30 30 29 30 30 30",
      2085: "31 32 31 32 30 31 30 30 29 30 30 30",
      2086: "30 32 31 32 31 30 30 30 29 30 30 30",
      2087: "31 31 32 31 31 31 30 30 29 30 30 30",
      2088: "30 31 32 32 30 31 30 30 29 30 30 30",
      2089: "30 32 31 32 31 30 30 30 29 30 30 30",
      2090: "30 32 31 32 31 30 30 30 29 30 30 30",
    });
  });
});

describe("anchors: Baisakh 1 as two websites show it", () => {
  it.each([
    [2000, "1943-04-14"],
    [2050, "1993-04-13"],
    [2081, "2024-04-13"],
    [2082, "2025-04-14"],
    [2083, "2026-04-14"],
    [2084, "2027-04-14"],
  ])("%i Baisakh 1 = %s", (year, ad) => {
    expect(bsToAd(`${year}-01-01`)).toBe(ad);
    expect(adToBs(ad)).toBe(`${year}-01-01`);
  });
  it("2083 Chaitra end is the day before 2084 Baisakh 1; 2090 Chaitra end is 2034-04-13", () => {
    expect(next(bsToAd(lastDay(2083)))).toBe("2027-04-14");
    expect(bsToAd(lastDay(2090))).toBe("2034-04-13");
  });
});

describe("conversion over the whole range", () => {
  it("every day from 2000 Baisakh 1 to 2090 Chaitra end round-trips, in order, no gap or overlap", () => {
    let ad = bsToAd("2000-01-01");
    const end = bsToAd(lastDay(2090));
    let previous = "";
    let days = 0;
    for (;;) {
      const bs = adToBs(ad);
      expect(bsToAd(bs)).toBe(ad);
      expect(bs > previous).toBe(true);
      if (previous) {
        const [py, pm, pd] = previous.split("-").map(Number) as [number, number, number];
        const [y, m, d] = bs.split("-").map(Number) as [number, number, number];
        const step = (y === py && m === pm && d === pd + 1) || (y === py && m === pm + 1 && d === 1 && pd === bsDaysInMonth(py, pm)) || (y === py + 1 && m === 1 && d === 1 && pm === 12 && pd === bsDaysInMonth(py, 12));
        expect(step, `${previous} → ${bs}`).toBe(true);
      }
      previous = bs;
      days++;
      if (ad === end) break;
      ad = next(ad);
    }
    expect(days).toBe(BS_MONTH_DAYS.flat().reduce((sum, d) => sum + d, 0));
  });

  it("outside the table: a clear error, never a guess", () => {
    expect(() => bsToAd("2091-01-01")).toThrow(/outside the supported calendar \(2000 Baisakh 1 to 2090 Chaitra end\)/);
    expect(() => adToBs("2034-04-14")).toThrow(/outside the supported calendar/);
    expect(() => adToBs("1943-04-13")).toThrow(/outside the supported calendar/);
    expect(() => bsDaysInMonth(2091, 1)).toThrow(/outside the supported calendar/);
  });
});

describe("one truth: the bs_years rows in the migrations equal the data file", () => {
  const sql = readdirSync("supabase/migrations")
    .filter((name) => name.endsWith(".sql"))
    .sort()
    .map((name) => readFileSync(`supabase/migrations/${name}`, "utf8"))
    .join("\n");
  it("start and end of every year", () => {
    const rows = new Map([...sql.matchAll(/\((\d{4}), '(\d{4}-\d{2}-\d{2})', '(\d{4}-\d{2}-\d{2})'/g)].map((m) => [Number(m[1]), [m[2], m[3]]]));
    for (const row of calendar.years) {
      expect(rows.get(row.year), String(row.year)).toEqual([bsToAd(`${row.year}-01-01`), bsToAd(lastDay(row.year))]);
    }
  });
  it("month lengths of every year", () => {
    const rows = new Map([...sql.matchAll(/\((\d{4}), (?:'\d{4}-\d{2}-\d{2}', '\d{4}-\d{2}-\d{2}', )?'\{([\d,]+)\}'/g)].map((m) => [Number(m[1]), m[2]]));
    for (const row of calendar.years) expect(rows.get(row.year), String(row.year)).toBe(row.days.join(","));
  });
  it("the provisional years are flagged in the database too", () => {
    const flagged = /update public\.bs_years set provisional = true where bs_year between (\d{4}) and (\d{4})/.exec(sql);
    expect(flagged?.slice(1).map(Number)).toEqual([2084, 2090]);
  });
});
