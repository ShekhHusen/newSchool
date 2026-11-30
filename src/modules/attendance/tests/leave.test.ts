import { describe, expect, it } from "vitest";
import { leaveApplySchema, leaveValues } from "../schemas";

const id = "6f1e0b54-8d1c-4b44-9a43-2f0c8a3f6c11";

describe("leave application input (T2.6)", () => {
  it("refuses an end date before the start date", () => {
    const parsed = leaveApplySchema.safeParse({
      applicantKind: "employee",
      fromDate: "2026-11-20",
      toDate: "2026-11-19",
      reason: "x",
    });
    expect(parsed.success).toBe(false);
  });

  it("needs the student for a student leave", () => {
    const parsed = leaveApplySchema.safeParse({
      applicantKind: "student",
      fromDate: "2026-11-20",
      toDate: "2026-11-20",
      reason: "Fever",
    });
    expect(parsed.success).toBe(false);
  });

  it("maps to the database keys and drops the other person", () => {
    const parsed = leaveApplySchema.parse({
      applicantKind: "employee",
      studentId: id,
      fromDate: "2026-11-20",
      toDate: "2026-11-21",
      reason: " Wedding ",
    });
    expect(leaveValues(parsed)).toEqual({
      applicant_kind: "employee",
      from_date: "2026-11-20",
      to_date: "2026-11-21",
      reason: "Wedding",
    });
  });
});
