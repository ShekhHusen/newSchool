import { describe, expect, it } from "vitest";
import { classesCsv, registerCsv, registerQuerySchema, summaryCsv } from "../reports";

describe("attendance report exports (T2.3)", () => {
  it("register CSV has one column per day and the row totals", () => {
    const lines = registerCsv(
      {
        days: ["2026-11-16", "2026-11-17"],
        rows: [
          {
            id: "1",
            no: "STU-1",
            roll: 1,
            name: "Asha",
            marks: { "2026-11-16": "P" },
            present: 1,
            absent: 0,
            leave: 0,
            holiday: 0,
          },
        ],
      },
      (ad) => ad.slice(8),
    );
    expect(lines[0]).toEqual([
      "No.",
      "Roll",
      "Name",
      "16",
      "17",
      "Present",
      "Absent",
      "Leave",
      "Holiday",
    ]);
    expect(lines[1]).toEqual(["STU-1", 1, "Asha", "P", "", 1, 0, 0, 0]);
  });

  it("summary and class CSV keep an empty percentage when nothing is countable", () => {
    const summary = summaryCsv([
      {
        id: "1",
        no: "E-1",
        roll: null,
        name: "Hari",
        class_name: null,
        section_name: null,
        marked: 1,
        present: 0,
        absent: 0,
        leave: 0,
        holiday: 1,
        other: 0,
        present_pct: null,
      },
    ]);
    expect(summary[1]?.at(-1)).toBe("");
    const classes = classesCsv([
      {
        section_id: "s",
        class_name: "Class 5",
        section_name: "A",
        students: 2,
        marked: 10,
        present: 8,
        absent: 1,
        leave: 1,
        holiday: 0,
        present_pct: 80,
      },
    ]);
    expect(classes[1]).toEqual(["Class 5", "A", 2, 10, 8, 1, 1, 0, "80"]);
  });

  it("a student register needs the section", () => {
    expect(
      registerQuerySchema.safeParse({ kind: "student", from: "2026-11-16", to: "2026-12-15" })
        .success,
    ).toBe(false);
    expect(
      registerQuerySchema.safeParse({ kind: "employee", from: "2026-11-16", to: "2026-12-15" })
        .success,
    ).toBe(true);
  });
});
