import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { NextRequest } from "next/server";
import { describe, expect, it, vi } from "vitest";
import { canOpenPath } from "@/config/modules";
import { attendanceRowsSchema, componentColumns, type MarksheetStudent } from "../marksheet";
import { fixed2, marksText, reasonSchema, unverifySchema } from "../schemas";

const me = vi.hoisted(() => ({ roles: ["teacher"] as string[] }));
vi.mock("@/modules/auth/server/me", () => ({
  fetchMe: async () => ({
    userId: "u1",
    username: "x",
    fullName: "Fake User",
    email: null,
    mustChangePassword: false,
    roles: me.roles,
    school: { id: "s1", name: "Fake School" },
    settings: {},
  }),
}));
vi.mock("@/lib/supabase/server", () => ({ createServerSupabase: async () => ({}) }));
vi.mock("@/lib/supabase/admin", () => ({
  createAdminSupabase: () => {
    throw new Error("the database must not be called for a refused role");
  },
}));

const ID = "6f1f6c3e-0000-4000-8000-000000000001";
const ctx = { params: Promise.resolve({ id: ID }) };
const get = (url: string) => new NextRequest(`http://localhost${url}`);
const post = (url: string, body: unknown) =>
  new NextRequest(`http://localhost${url}`, { method: "POST", body: JSON.stringify(body) });

describe("T3.5 API refusals before any database call", () => {
  it.each([["teacher"], ["accountant"]])("%s gets 403 on every results route", async (role) => {
    me.roles = [role];
    const verify = await import("@/app/api/v1/marks/verify/route");
    const unverify = await import("@/app/api/v1/marks/unverify/route");
    const results = await import("@/app/api/v1/exams/[id]/results/route");
    const sheets = await import("@/app/api/v1/exams/[id]/sheets/route");
    const publish = await import("@/app/api/v1/exams/[id]/results/publish/route");
    const unpublish = await import("@/app/api/v1/results/[id]/unpublish/route");
    const yearly = await import("@/app/api/v1/results/yearly/route");
    const yearlyPublish = await import("@/app/api/v1/results/yearly/publish/route");
    const sheet = { examSubjectId: ID, sectionId: null };
    const responses = await Promise.all([
      verify.POST(post("/api/v1/marks/verify", sheet)),
      unverify.POST(post("/api/v1/marks/unverify", { ...sheet, reason: "fix it" })),
      results.GET(get(`/api/v1/exams/${ID}/results`), ctx),
      sheets.GET(get(`/api/v1/exams/${ID}/sheets`), ctx),
      publish.POST(post(`/api/v1/exams/${ID}/results/publish`, {}), ctx),
      unpublish.POST(post(`/api/v1/results/${ID}/unpublish`, { reason: "fix it" }), ctx),
      yearly.GET(get(`/api/v1/results/yearly?yearId=${ID}&classId=${ID}`)),
      yearlyPublish.POST(post("/api/v1/results/yearly/publish", { yearId: ID, classId: ID })),
    ]);
    expect(responses.map((response) => response.status)).toEqual(Array(8).fill(403));
  });

  it("Manager cannot unpublish or send verified marks back (Owner only)", async () => {
    me.roles = ["manager"];
    const unverify = await import("@/app/api/v1/marks/unverify/route");
    const unpublish = await import("@/app/api/v1/results/[id]/unpublish/route");
    const responses = await Promise.all([
      unverify.POST(
        post("/api/v1/marks/unverify", { examSubjectId: ID, sectionId: null, reason: "fix it" }),
      ),
      unpublish.POST(post(`/api/v1/results/${ID}/unpublish`, { reason: "fix it" }), ctx),
    ]);
    expect(responses.map((response) => response.status)).toEqual([403, 403]);
  });

  it("the Results page is Owner and Manager only", () => {
    expect(canOpenPath("/academics/results", ["teacher"])).toBe(false);
    expect(canOpenPath("/academics/results", ["accountant"])).toBe(false);
    expect(canOpenPath("/academics/results", ["manager"])).toBe(true);
  });
});

describe("bodies and display", () => {
  it("reasons are required", () => {
    expect(reasonSchema.safeParse({ reason: "  " }).success).toBe(false);
    expect(
      unverifySchema.safeParse({ examSubjectId: ID, sectionId: null, reason: "ok" }).success,
    ).toBe(false);
  });

  it("display helpers only format stored figures", () => {
    expect(fixed2("91.91")).toBe("91.91");
    expect(fixed2(3.9)).toBe("3.90");
    expect(fixed2(null)).toBe("—");
    expect(marksText("97.50")).toBe("97.5");
  });
});

describe("one source of truth (D-113)", () => {
  const files = (dir: string): string[] =>
    readdirSync(dir, { withFileTypes: true }).flatMap((entry) =>
      entry.isDirectory() ? files(join(dir, entry.name)) : [join(dir, entry.name)],
    );

  it("result screens and prints never compute grades, pass or ranks in TypeScript", () => {
    const shown = [
      ...files("src/app/(app)/academics/results"),
      ...files("src/app/(print)/academics/results"),
      ...files("src/modules/results").filter((file) => !/[\\/]tests[\\/]/.test(file)),
    ];
    for (const file of shown) {
      const text = readFileSync(file, "utf8");
      expect(text, file).not.toMatch(/bandForPercent|bandForCgpa|subjectOutcome|roundHalfUp2/);
    }
  });
});

describe("T3.6 marksheets", () => {
  it("print pages are Owner and Manager only (route guard; the database checks again)", () => {
    for (const path of [`/academics/results/${ID}/marksheets`]) {
      expect(canOpenPath(path, ["teacher"]), path).toBe(false);
      expect(canOpenPath(path, ["accountant"]), path).toBe(false);
      expect(canOpenPath(path, ["owner"]), path).toBe(true);
    }
  });

  it("Accountant gets 403 on the published list and attendance routes", async () => {
    me.roles = ["accountant"];
    const published = await import("@/app/api/v1/results/published/route");
    const attendance = await import("@/app/api/v1/results/attendance/route");
    const responses = await Promise.all([
      published.GET(get("/api/v1/results/published")),
      attendance.GET(get(`/api/v1/results/attendance?yearId=${ID}&classId=${ID}`)),
      attendance.PUT(
        new NextRequest("http://localhost/api/v1/results/attendance", {
          method: "PUT",
          body: JSON.stringify({
            yearId: ID,
            classId: ID,
            examId: null,
            rows: [{ studentId: ID, workingDays: 5, presentDays: 4 }],
          }),
        }),
      ),
    ]);
    expect(responses.map((response) => response.status)).toEqual([403, 403, 403]);
    me.roles = ["teacher"];
    expect((await published.GET(get("/api/v1/results/published"))).status).toBe(403);
  });

  it("theory and practical columns always; other components only when printed subjects have them", () => {
    const student = (components: string[]) =>
      ({
        subjects: [{ components: components.map((component) => ({ component })) }],
      }) as unknown as MarksheetStudent;
    const order = ["theory", "practical", "internal", "homework"];
    expect(componentColumns([student(["theory"])], order)).toEqual(["theory", "practical"]);
    expect(componentColumns([student(["theory"]), student(["homework"])], order)).toEqual([
      "theory",
      "practical",
      "homework",
    ]);
  });

  it("attendance days: present cannot exceed working; empty working clears", () => {
    const base = { yearId: ID, classId: ID, examId: null };
    expect(
      attendanceRowsSchema.safeParse({
        ...base,
        rows: [{ studentId: ID, workingDays: 5, presentDays: 6 }],
      }).success,
    ).toBe(false);
    expect(
      attendanceRowsSchema.safeParse({
        ...base,
        rows: [{ studentId: ID, workingDays: null, presentDays: null }],
      }).success,
    ).toBe(true);
  });
});
