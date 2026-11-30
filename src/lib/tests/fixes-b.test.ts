import { readFileSync } from "node:fs";
import { NextRequest } from "next/server";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { screenDef, type ScreenDef } from "@/config/form-fields";
import { parseCsv } from "@/lib/csv";
import { formatRs } from "@/lib/format";
import { mergeFields, type ScreenConfig } from "@/modules/form-config/field-config";
import { currentMess, currentStay } from "@/modules/hostel/boarding-summary";
import type { StayRow } from "@/modules/hostel/schemas";
import { ROLL_COLUMN_MESSAGE, autoMap, importTargets, isRollHeader } from "@/modules/imports/targets";
import { validateImport, type ImportContext } from "@/modules/imports/validate";
import type { MessStay } from "@/modules/mess/schemas";
import { reversedLine, reviewSchema } from "@/modules/parallel-run/schemas";

/*
 * D-149 (Fixes B): the CSV import refuses a roll column, the read-only hostel and mess lines,
 * the parallel run's reversed-receipts line and the Owner-only review. The database rules
 * are in supabase/tests/fixes_b.sql.
 */
const state = vi.hoisted(() => ({
  roles: ["owner"] as string[],
  calls: [] as { fn: string; args: Record<string, unknown> }[],
}));
vi.mock("@/modules/auth/server/me", () => ({
  fetchMe: async () => ({
    userId: "6f1f6c3e-0000-4000-8000-0000000000d1",
    username: "user",
    fullName: "Fake User",
    email: null,
    mustChangePassword: false,
    roles: state.roles,
    school: { id: "6f1f6c3e-0000-4000-8000-0000000000d2", name: "Fake School" },
    settings: {},
    isWarden: false,
  }),
}));
async function fakeRpc(fn: string, args: Record<string, unknown>) {
  state.calls.push({ fn, args });
  return { data: { changed: true }, error: null };
}
vi.mock("@/lib/supabase/server", () => ({ createServerSupabase: async () => ({ rpc: fakeRpc }) }));
vi.mock("@/lib/supabase/admin", () => ({ createAdminSupabase: () => ({ rpc: fakeRpc }) }));
beforeEach(() => {
  state.roles = ["owner"];
  state.calls = [];
});

const screen = (key: string) =>
  ({ screen: key, label: key, canConfigure: true, fields: mergeFields(screenDef(key) as ScreenDef, []) }) satisfies ScreenConfig;
const students = screen("students");
const context: ImportContext = {
  classes: new Map([["class 5", { id: "6f1c2b9e-4b7a-4e3a-9a77-0d2b8f6a1c11", sections: new Map([["a", "7a2d3c0f-5c8b-4f4b-8b88-1e3c9a7b2d22"]]) }]]),
  provinces: new Map(),
  districts: new Map(),
  existingKeys: new Set(),
};
function check(text: string) {
  const [headers = [], ...rows] = parseCsv(text);
  const targets = importTargets("students", students);
  return validateImport({
    kind: "students",
    rows,
    mapping: autoMap(headers, targets),
    targets,
    dateFormat: "bs",
    config: students,
    guardianConfig: screen("guardians"),
    context,
    headers,
  });
}

describe("B4 CSV import: no roll column", () => {
  it("roll is not an import column (the template has none)", () => {
    expect(importTargets("students", students).map((target) => target.key)).not.toContain("roll_no");
  });
  it("a roll column in the file, by any usual name, is a clear row-1 error", () => {
    for (const header of ["Roll", "Roll no.", "Roll number", "roll_no", "ROLL NUM"]) expect(isRollHeader(header), header).toBe(true);
    for (const header of ["Enrolled on", "Payroll", "Student number"]) expect(isRollHeader(header), header).toBe(false);
    const result = check("Student number,Date of joining,Class,Name,Gender,Roll no.\nFAKE-1,2083-01-01,Class 5,Fake One,Male,7");
    expect(result.errors).toContainEqual({ row: 1, column: "Roll no.", message: ROLL_COLUMN_MESSAGE });
    expect(ROLL_COLUMN_MESSAGE).toContain("Academics > Roll Numbers");
  });
  it("the sample CSV in docs/samples has no roll column and checks clean", () => {
    const sample = readFileSync("docs/samples/students-import-sample.csv", "utf8");
    const result = check(sample);
    expect(sample.split(/\r?\n/)[0]).not.toMatch(/roll/i);
    expect(result.errors).toEqual([]);
    expect(result.payloads).toHaveLength(2);
  });
});

describe("B5 hostel and mess lines (read-only)", () => {
  const stay = (status: "active" | "ended", hostel: string): StayRow => ({
    id: hostel,
    status,
    hostel_id: hostel,
    hostel_name: hostel,
    room_no: "B1",
    floor: 1,
    bed_no: "2",
    start_date: "2026-04-14",
    end_date: null,
    end_reason: null,
    fee_from_bs_year: 2083,
    fee_from_bs_month: 1,
    fee_paisa: null,
  });
  it("the current bed, or none for a day scholar", () => {
    expect(currentStay([stay("ended", "Old"), stay("active", "Boys Hostel")])).toBe("Boys Hostel · Room B1 · Bed 2");
    expect(currentStay([stay("ended", "Old")])).toBeNull();
    expect(currentStay(undefined)).toBeNull();
  });
  it("the current mess plan with its start month", () => {
    const plan = { status: "active", plan_name: "Full board", start_bs_year: 2083, start_bs_month: 8 } as MessStay;
    expect(currentMess([plan])).toBe("Full board (from Mangsir 2083)");
    expect(currentMess([{ ...plan, status: "ended" }])).toBeNull();
  });
  it("the panel only reads (no POST) and the parents show it to the office alone", () => {
    const panel = readFileSync("src/app/(app)/people/students/boarding-panel.tsx", "utf8");
    expect(panel).not.toMatch(/json:|method: "(POST|PUT|PATCH|DELETE)"/);
    expect(readFileSync("src/app/(app)/people/students/student-detail.tsx", "utf8")).toContain("{canTransport && <BoardingPanel");
    expect(readFileSync("src/app/(app)/people/students/students-list.tsx", "utf8")).toContain("showBoarding={canTransport}");
    expect(readFileSync("src/app/(app)/people/students/page.tsx", "utf8")).toMatch(/canTransport = canEdit \|\| me\.roles\.includes\("accountant"\)/);
  });
});

describe("B2 parallel run", () => {
  it("the reversed line names both kinds and says they are not counted", () => {
    expect(reversedLine({ student_count: 1, student_total: 40000, journal_count: 1, journal_total: 70000 }, formatRs)).toBe(
      "Reversed receipts of this day (not counted above): 1 student receipt(s), Rs. 400.00 · 1 journal receipt(s), Rs. 700.00.",
    );
    expect(reversedLine({ student_count: 0, student_total: 0, journal_count: 0, journal_total: 0 }, formatRs)).toBeNull();
    expect(reversedLine(undefined, formatRs)).toBeNull();
  });
  it("review: the Owner reaches parallel_run_review; Manager and Accountant are refused before the database", async () => {
    const route = await import("@/app/api/v1/parallel-run/review/route");
    const put = () =>
      new NextRequest("http://localhost/api/v1/parallel-run/review", {
        method: "PUT",
        body: JSON.stringify({ day: "2026-11-28", reviewed: true }),
        headers: { "content-type": "application/json" },
      });
    expect((await route.PUT(put())).status).toBe(200);
    expect(state.calls[0]).toMatchObject({ fn: "parallel_run_review", args: { p_day: "2026-11-28", p_reviewed: true } });
    for (const role of ["manager", "accountant"]) {
      state.roles = [role];
      expect((await route.PUT(put())).status).toBe(403);
    }
    expect(state.calls).toHaveLength(1);
    expect(reviewSchema.safeParse({ day: "2026-11-28" }).success).toBe(false);
  });
});
