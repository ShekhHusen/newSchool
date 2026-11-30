import { NextRequest } from "next/server";
import { describe, expect, it, vi } from "vitest";
import { canOpenPath } from "@/config/modules";
import { closeSchema, overrideSchema } from "../schemas";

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
const post = (url: string, body: unknown) =>
  new NextRequest(`http://localhost${url}`, { method: "POST", body: JSON.stringify(body) });

describe("T3.9 year-end", () => {
  it.each([["teacher"], ["accountant"]])("%s gets 403 on every year-end route", async (role) => {
    me.roles = [role];
    const preview = await import("@/app/api/v1/year-end/route");
    const override = await import("@/app/api/v1/year-end/override/route");
    const close = await import("@/app/api/v1/year-end/close/route");
    const responses = await Promise.all([
      preview.GET(new NextRequest(`http://localhost/api/v1/year-end?fiscalYearId=${ID}`)),
      override.POST(
        post("/api/v1/year-end/override", {
          academicYearId: ID,
          studentId: ID,
          action: "stay",
          reason: "abc",
        }),
      ),
      close.POST(
        post("/api/v1/year-end/close", {
          fiscalYearId: ID,
          confirm: "2082/83",
          reason: "Year done",
        }),
      ),
    ]);
    expect(responses.map((response) => response.status)).toEqual([403, 403, 403]);
  });

  it("Manager cannot close the year (Owner only)", async () => {
    me.roles = ["manager"];
    const close = await import("@/app/api/v1/year-end/close/route");
    expect(
      (
        await close.POST(
          post("/api/v1/year-end/close", {
            fiscalYearId: ID,
            confirm: "2082/83",
            reason: "Year done",
          }),
        )
      ).status,
    ).toBe(403);
  });

  it("close needs the typed year and a reason; an override needs a reason", () => {
    expect(
      closeSchema.safeParse({ fiscalYearId: ID, confirm: "", reason: "Year done" }).success,
    ).toBe(false);
    expect(
      closeSchema.safeParse({ fiscalYearId: ID, confirm: "2082/83", reason: "x" }).success,
    ).toBe(false);
    expect(
      overrideSchema.safeParse({ academicYearId: ID, studentId: ID, action: "stay", reason: "" })
        .success,
    ).toBe(false);
    expect(
      overrideSchema.safeParse({ academicYearId: ID, studentId: ID, action: null }).success,
    ).toBe(true);
  });

  it("the page is Owner and Manager only", () => {
    expect(canOpenPath("/generation/year-end", ["teacher"])).toBe(false);
    expect(canOpenPath("/generation/year-end", ["accountant"])).toBe(false);
    expect(canOpenPath("/generation/year-end", ["manager"])).toBe(true);
  });
});
