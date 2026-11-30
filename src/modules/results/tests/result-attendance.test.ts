import { NextRequest } from "next/server";
import { describe, expect, it, vi } from "vitest";
import { canOpenPath } from "@/config/modules";
import { sectionAttendanceQuerySchema } from "../marksheet";

// C4 (D-121): result-card attendance screen for the class teacher.

const me = vi.hoisted(() => ({ roles: ["accountant"] as string[] }));
const rpc = vi.hoisted(() => vi.fn());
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
vi.mock("@/lib/supabase/server", () => ({ createServerSupabase: async () => ({ rpc }) }));
vi.mock("@/lib/supabase/admin", () => ({
  createAdminSupabase: () => {
    throw new Error("the database must not be called for a refused role");
  },
}));

const ID = "6f1f6c3e-0000-4000-8000-000000000001";
const url = `http://localhost/api/v1/results/attendance/section?yearId=${ID}&sectionId=${ID}`;

describe("C4 result attendance for the class teacher", () => {
  it("needs a year and a section; the exam is optional (none = yearly report card)", () => {
    expect(sectionAttendanceQuerySchema.safeParse({ yearId: ID, sectionId: ID }).success).toBe(
      true,
    );
    expect(sectionAttendanceQuerySchema.safeParse({ yearId: ID }).success).toBe(false);
  });

  it("Owner, Manager and Teacher open the screen; the Accountant does not", () => {
    expect(canOpenPath("/academics/result-attendance", ["teacher"])).toBe(true);
    expect(canOpenPath("/academics/result-attendance", ["manager"])).toBe(true);
    expect(canOpenPath("/academics/result-attendance", ["accountant"])).toBe(false);
  });

  it("the Accountant gets 403 before any database call", async () => {
    me.roles = ["accountant"];
    rpc.mockReset();
    const route = await import("@/app/api/v1/results/attendance/section/route");
    expect((await route.GET(new NextRequest(url))).status).toBe(403);
    expect(rpc).not.toHaveBeenCalled();
  });

  it("a Teacher of another section is refused (the database returns nothing)", async () => {
    me.roles = ["teacher"];
    rpc.mockReset();
    rpc.mockResolvedValue({ data: null, error: null });
    const route = await import("@/app/api/v1/results/attendance/section/route");
    const response = await route.GET(new NextRequest(url));
    expect(response.status).toBe(403);
    expect(rpc).toHaveBeenCalledWith(
      "result_attendance_sheet",
      expect.objectContaining({ p_section: ID }),
    );
  });
});
