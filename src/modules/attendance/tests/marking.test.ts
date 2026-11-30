import { describe, expect, it } from "vitest";
import { applyStatus, changedMarks, countMarks, fillUnmarked, studentLabel } from "../marking";

const rows = [
  { id: "s1", typeId: null, remark: null },
  { id: "s2", typeId: "A", remark: "Fever" },
  { id: "s3", typeId: null, remark: null },
];

describe("student attendance marking (D-054)", () => {
  it("Mark all present fills only unmarked rows", () => {
    expect(fillUnmarked(rows, "P").map((row) => row.typeId)).toEqual(["P", "A", "P"]);
    expect(fillUnmarked(rows, "P")[1]?.remark).toBe("Fever");
  });

  it("Present drops the remark; Absent or Leave keeps it trimmed", () => {
    const present = applyStatus(rows, "s2", { id: "P", code: "P" }, "Fever");
    expect(present[1]).toEqual({ id: "s2", typeId: "P", remark: null });
    const leave = applyStatus(rows, "s1", { id: "PL", code: "PL" }, "  Wedding ");
    expect(leave[0]).toEqual({ id: "s1", typeId: "PL", remark: "Wedding" });
  });

  it("counts marks per type and the unmarked rows", () => {
    expect(countMarks(rows)).toEqual({ byType: { A: 1 }, unmarked: 2 });
  });

  it("only changed, marked rows are saved", () => {
    const edited = applyStatus(fillUnmarked(rows, "P"), "s3", { id: "A", code: "A" }, "");
    expect(changedMarks(edited, rows).map((row) => row.id)).toEqual(["s1", "s3"]);
    expect(changedMarks(rows, rows)).toEqual([]);
  });

  it("names the single leave type Leave", () => {
    expect(studentLabel({ name: "Paid Leave", is_leave: true }, 1)).toBe("Leave");
    expect(studentLabel({ name: "Paid Leave", is_leave: true }, 2)).toBe("Paid Leave");
    expect(studentLabel({ name: "Absent", is_leave: false }, 1)).toBe("Absent");
  });
});
