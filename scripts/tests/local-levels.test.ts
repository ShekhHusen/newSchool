import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { OFFICIAL, checkLocalLevels, localLevelsSql, parseCsv } from "../local-levels.mjs";

const districts = {
  Kathmandu: { id: 27, provinceId: 3 },
  "Rukum East": { id: 57, provinceId: 5 },
};
const small = {
  total: 3,
  byKind: { metropolitan: 1, sub_metropolitan: 0, municipality: 1, rural_municipality: 1 },
  byProvince: { 3: 2, 5: 1 },
} as unknown as typeof OFFICIAL;
const rows = [
  { district: "Kathmandu", name: "Kathmandu", kind: "metropolitan" },
  { district: "Kathmandu", name: "Budhanilkantha", kind: "municipality" },
  { district: "Rukum East", name: "Bhume", kind: "rural_municipality" },
];

describe("local levels loader (D-080)", () => {
  it("uses the official totals: 753 = 6 + 11 + 276 + 460, and per province", () => {
    expect(Object.values(OFFICIAL.byKind).reduce((a, b) => a + b, 0)).toBe(753);
    expect(Object.values(OFFICIAL.byProvince).reduce((a, b) => a + b, 0)).toBe(753);
  });

  it("accepts a list that matches the totals", () => {
    expect(checkLocalLevels(rows, districts, small)).toEqual([]);
  });

  it("reports unknown districts, bad kinds, duplicates and wrong totals", () => {
    const problems = checkLocalLevels(
      [...rows, { district: "Nowhere", name: "X", kind: "city" }, { ...rows[0] }],
      districts,
      small,
    );
    expect(problems.join("\n")).toMatch(/unknown district "Nowhere"/);
    expect(problems.join("\n")).toMatch(/kind "city"/);
    expect(problems.join("\n")).toMatch(/appears twice in Kathmandu/);
    expect(problems.join("\n")).toMatch(/Found 5 rows; the official list has 3/);
  });

  it("writes ids by district then name, with quotes escaped", () => {
    const sql = localLevelsSql(
      [...rows, { district: "Kathmandu", name: "Chandragiri's", kind: "municipality" }],
      districts,
    );
    expect(sql).toContain("(1, 27, 'Budhanilkantha', 'municipality')");
    expect(sql).toContain("(2, 27, 'Chandragiri''s', 'municipality')");
    expect(sql).toContain("(4, 57, 'Bhume', 'rural_municipality')");
  });

  it("reads the draft CSV with its review columns", () => {
    const draft = parseCsv(readFileSync("supabase/data/local-levels.draft.csv", "utf8"));
    expect(draft.length).toBeGreaterThan(753);
    expect(Object.keys(draft[0]!)).toEqual([
      "district",
      "name",
      "kind",
      "sources",
      "status",
      "note",
    ]);
    expect(
      draft.filter((row: Record<string, string>) => row.status === "agreed").length,
    ).toBeGreaterThan(700);
  });
});
