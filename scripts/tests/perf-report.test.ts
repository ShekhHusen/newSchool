import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { SCREENS, median, parseServerTiming, summarizeSteps } from "../perf-report.mjs";

describe("pnpm perf:report", () => {
  it("reads a Server-Timing header and sums its parts", () => {
    const steps = parseServerTiming(
      "mw.claims;dur=2, mw.get_me;dur=6, mw.total;dur=9, layout.get_me;dur=7, db.get_me;dur=6, db.get_me;dur=5, layout.listYears;dur=3, db.table.fiscal_years;dur=2, total;dur=40",
    );
    expect(summarizeSteps(steps)).toEqual({ middleware: 9, layout: 10, getMe: 3, dbCalls: 3, server: 40 });
    expect(parseServerTiming(null)).toEqual([]);
    expect(parseServerTiming('more;desc="5 steps"')).toEqual([{ name: "more", dur: 0 }]);
  });

  it("takes the median", () => {
    expect(median([5, 1, 3])).toBe(3);
    expect(median([])).toBe(0);
  });

  it("covers the ten screens with demo logins only, and never prints the password or cookies", () => {
    expect(SCREENS).toHaveLength(10);
    expect(new Set(SCREENS.map((screen: string[]) => screen[1]))).toEqual(new Set(["accountant", "teacher", "manager"]));
    const source = readFileSync("scripts/perf-report.mjs", "utf8");
    expect(source).not.toMatch(/console\.(log|error)\([^)]*(password|cookie)/i);
  });
});
