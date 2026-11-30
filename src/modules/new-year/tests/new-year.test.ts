import { NextRequest } from "next/server";
import { describe, expect, it, vi } from "vitest";
import { canOpenPath } from "@/config/modules";
import { copySchema, previewQuerySchema, sectionsFor } from "../schemas";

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

describe("T3.9b new-year setup", () => {
  it("sections follow the roles (fees O/A, academic O/M)", () => {
    expect(sectionsFor(["accountant"]).map((item) => item.value)).toEqual([
      "fee_structures",
      "fee_plans",
      "concessions",
    ]);
    expect(sectionsFor(["manager"]).map((item) => item.value)).toEqual([
      "class_teachers",
      "routine",
      "holidays",
    ]);
    expect(sectionsFor(["owner"])).toHaveLength(6);
    expect(sectionsFor(["teacher"])).toHaveLength(0);
  });

  it("bodies", () => {
    expect(copySchema.safeParse({ fromId: ID, toId: ID, sections: [] }).success).toBe(false);
    expect(copySchema.safeParse({ fromId: ID, toId: ID, sections: ["salary"] }).success).toBe(
      false,
    );
    expect(
      previewQuerySchema.parse({ fromId: ID, toId: ID, sections: "routine,holidays" }).sections,
    ).toEqual(["routine", "holidays"]);
  });

  it("Teacher gets 403 on every route; Accountant cannot confirm holidays", async () => {
    me.roles = ["teacher"];
    const preview = await import("@/app/api/v1/new-year/preview/route");
    const copy = await import("@/app/api/v1/new-year/copy/route");
    const confirm = await import("@/app/api/v1/new-year/holidays/[id]/confirm/route");
    const responses = await Promise.all([
      preview.GET(
        new NextRequest(
          `http://localhost/api/v1/new-year/preview?fromId=${ID}&toId=${ID}&sections=routine`,
        ),
      ),
      copy.POST(
        new NextRequest("http://localhost/api/v1/new-year/copy", {
          method: "POST",
          body: JSON.stringify({ fromId: ID, toId: ID, sections: ["routine"] }),
        }),
      ),
      confirm.POST(
        new NextRequest(`http://localhost/api/v1/new-year/holidays/${ID}/confirm`, {
          method: "POST",
          body: "{}",
        }),
        { params: Promise.resolve({ id: ID }) },
      ),
    ]);
    expect(responses.map((response) => response.status)).toEqual([403, 403, 403]);
    me.roles = ["accountant"];
    const again = await confirm.POST(
      new NextRequest(`http://localhost/api/v1/new-year/holidays/${ID}/confirm`, {
        method: "POST",
        body: "{}",
      }),
      { params: Promise.resolve({ id: ID }) },
    );
    expect(again.status).toBe(403);
    expect(canOpenPath("/generation/new-year", ["teacher"])).toBe(false);
    expect(canOpenPath("/generation/new-year", ["accountant"])).toBe(true);
  });
});
