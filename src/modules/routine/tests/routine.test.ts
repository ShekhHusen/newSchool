import { NextRequest } from "next/server";
import { describe, expect, it, vi } from "vitest";
import { canOpenPath } from "@/config/modules";
import {
  bellTimeFor,
  bellsSchema,
  clashText,
  periodRows,
  slotSchema,
  usedWeekdays,
  type Slot,
} from "../schemas";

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
const slot = {
  academic_year_id: ID,
  class_id: ID,
  section_id: null,
  weekday: 0,
  period_no: 1,
  start_time: "10:00",
  end_time: "10:45",
  class_subject_id: ID,
  teacher_employee_id: null,
  room: " ",
};

describe("T3.8 class routine", () => {
  it("validates times and trims the room", () => {
    expect(slotSchema.parse(slot).room).toBeNull();
    expect(slotSchema.safeParse({ ...slot, end_time: "09:00" }).success).toBe(false);
    expect(slotSchema.safeParse({ ...slot, start_time: "25:00" }).success).toBe(false);
    expect(slotSchema.safeParse({ ...slot, period_no: 13 }).success).toBe(false);
  });

  it("grid rows and clash text", () => {
    expect(periodRows([])).toHaveLength(8);
    expect(periodRows([{ period_no: 10 } as Slot])).toHaveLength(10);
    expect(
      clashText({
        kind: "teacher",
        id: ID,
        class_name: "Class 5",
        section_name: "A",
        period_no: 2,
        start_time: "10:00:00",
        end_time: "10:45:00",
      }),
    ).toBe("Same teacher: Class 5 A, period 2 (10:00–10:45)");
  });

  it.each([["teacher"], ["accountant"]])("%s cannot change the routine (403)", async (role) => {
    me.roles = [role];
    const main = await import("@/app/api/v1/routine/route");
    const check = await import("@/app/api/v1/routine/check/route");
    const one = await import("@/app/api/v1/routine/[id]/route");
    const responses = await Promise.all([
      main.PUT(
        new NextRequest("http://localhost/api/v1/routine", {
          method: "PUT",
          body: JSON.stringify({ id: null, slot }),
        }),
      ),
      check.POST(
        new NextRequest("http://localhost/api/v1/routine/check", {
          method: "POST",
          body: JSON.stringify({ id: null, slot }),
        }),
      ),
      one.DELETE(new NextRequest(`http://localhost/api/v1/routine/${ID}`, { method: "DELETE" }), {
        params: Promise.resolve({ id: ID }),
      }),
    ]);
    expect(responses.map((response) => response.status)).toEqual([403, 403, 403]);
  });

  it("everyone opens the routine page (read only for Teacher and Accountant)", () => {
    expect(canOpenPath("/academics/routine", ["teacher"])).toBe(true);
    expect(canOpenPath("/academics/routine", ["accountant"])).toBe(true);
  });
});

describe("C2 routine: bells, teacher view, print", () => {
  const bell = (period_no: number, start_time: string, end_time: string) => ({
    period_no,
    start_time,
    end_time,
  });

  it("bell timings: end after start, one row per period, no overlap", () => {
    expect(
      bellsSchema.safeParse({ bells: [bell(1, "10:00", "10:45"), bell(2, "10:45", "11:30")] })
        .success,
    ).toBe(true);
    expect(bellsSchema.safeParse({ bells: [] }).success).toBe(true);
    expect(bellsSchema.safeParse({ bells: [bell(1, "10:45", "10:00")] }).success).toBe(false);
    expect(
      bellsSchema.safeParse({ bells: [bell(1, "10:00", "10:30"), bell(1, "10:30", "11:00")] })
        .success,
    ).toBe(false);
    expect(
      bellsSchema.safeParse({ bells: [bell(2, "10:30", "11:00"), bell(1, "10:00", "10:45")] })
        .success,
    ).toBe(false);
    expect(bellsSchema.safeParse({ bells: [bell(13, "10:00", "10:45")] }).success).toBe(false);
  });

  it("a new period starts with the bell time; none when the period has no bell", () => {
    const bells = [bell(1, "10:00", "10:45"), bell(2, "10:45", "11:30")];
    expect(bellTimeFor(bells, 2)).toEqual({ start: "10:45", end: "11:30" });
    expect(bellTimeFor(bells, 5)).toEqual({ start: "", end: "" });
  });

  it("the print shows only the weekdays that have periods (all seven when empty)", () => {
    expect(usedWeekdays([{ weekday: 3 }, { weekday: 1 }, { weekday: 3 }])).toEqual([1, 3]);
    expect(usedWeekdays([])).toHaveLength(7);
  });

  it.each([["teacher"], ["accountant"]])(
    "%s cannot read or save the bell timings (403)",
    async (role) => {
      me.roles = [role];
      const bells = await import("@/app/api/v1/routine/bells/route");
      const responses = await Promise.all([
        bells.GET(new NextRequest("http://localhost/api/v1/routine/bells")),
        bells.PUT(
          new NextRequest("http://localhost/api/v1/routine/bells", {
            method: "PUT",
            body: JSON.stringify({ bells: [] }),
          }),
        ),
      ]);
      expect(responses.map((response) => response.status)).toEqual([403, 403]);
    },
  );

  it("everyone opens the routine print pages (the database limits a Teacher to own)", () => {
    expect(canOpenPath("/academics/routine/print", ["teacher"])).toBe(true);
    expect(canOpenPath("/academics/routine/print/teacher", ["teacher"])).toBe(true);
  });
});
