import { NextRequest } from "next/server";
import { describe, expect, it, vi } from "vitest";
import { renderToStaticMarkup } from "react-dom/server";
import { NewYearFallbackBanner, fallbackParts } from "./new-year-fallback-banner";

// AppLink needs the app router; a plain anchor is enough to check the markup.
vi.mock("@/components/ui/app-link", () => ({
  default: ({ href, children, className }: { href: string; children: React.ReactNode; className?: string }) => (
    <a href={href} className={className}>
      {children}
    </a>
  ),
}));

const me = vi.hoisted(() => ({ roles: ["manager"] as string[] }));
const rpc = vi.hoisted(() => ({ calls: [] as { fn: string; args: unknown }[] }));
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
vi.mock("@/lib/supabase/server", () => ({
  createServerSupabase: async () => ({
    rpc: async (fn: string, args: unknown) => {
      rpc.calls.push({ fn, args });
      return { data: { from_year: "2083", classes: [{ id: "c1", name: "Fake Class 1" }] }, error: null };
    },
  }),
}));
vi.mock("@/lib/supabase/admin", () => ({
  createAdminSupabase: () => {
    throw new Error("the preview never uses the service role");
  },
}));

const classId = "6f1f6c3e-0000-4000-8000-000000000001";
const url = (query: string) => new NextRequest(`http://localhost/api/v1/dues/fallback?${query}`);

describe("D-162 new-year fallback banner", () => {
  it("says nothing when nothing falls back", () => {
    expect(fallbackParts(null)).toEqual([]);
    expect(
      fallbackParts({ year: "2084", from_year: "2083", fee_classes: 0, fee_class_names: [], class_teacher_sections: 0 }),
    ).toEqual([]);
  });

  it("names the fee classes and counts the sections", () => {
    expect(
      fallbackParts({
        year: "2084",
        from_year: "2083",
        fee_classes: 12,
        fee_class_names: ["Class 1", "Class 2"],
        class_teacher_sections: 1,
      }),
    ).toEqual([
      "12 classes are billed from last year's fees (Class 1, Class 2 and 10 more)",
      "1 section keeps last year's class teacher",
    ]);
    expect(
      fallbackParts({ year: "2084", from_year: "2083", fee_classes: 1, fee_class_names: ["Nursery"], class_teacher_sections: 3 }),
    ).toEqual(["1 class is billed from last year's fees (Nursery)", "3 sections keep last year's class teacher"]);
    expect(
      fallbackParts({
        year: "2084",
        from_year: "2083",
        fee_classes: 0,
        fee_class_names: [],
        class_teacher_sections: 0,
        routine_sections: 4,
      }),
    ).toEqual(["the routine of 4 class sections is last year's"]);
    expect(
      fallbackParts({ year: "2084", from_year: "2083", fee_classes: 0, fee_class_names: [], class_teacher_sections: 0, routine_sections: 1 }),
    ).toEqual(["the routine of 1 class section is last year's"]);
  });
});

describe("D-162 banner markup", () => {
  it("renders nothing without a fallback, and the text with a link to New-Year Setup", () => {
    expect(renderToStaticMarkup(<NewYearFallbackBanner status={null} />)).toBe("");
    const html = renderToStaticMarkup(
      <NewYearFallbackBanner
        status={{ year: "2084", from_year: "2083", fee_classes: 1, fee_class_names: ["Class 1"], class_teacher_sections: 2 }}
      />,
    );
    expect(html).toContain("New-Year Setup for 2084 is not done yet: 1 class is billed from last year&#x27;s fees (Class 1); 2 sections keep last year&#x27;s class teacher (from 2083).");
    expect(html).toContain('href="/generation/new-year"');
    expect(html).toContain('role="status"');
  });
});

describe("GET /api/v1/dues/fallback", () => {
  it("is for the Owner and Accountant only (403 before the database)", async () => {
    const route = await import("@/app/api/v1/dues/fallback/route");
    for (const role of ["manager", "teacher"]) {
      me.roles = [role];
      const response = await route.GET(url(`bsYear=2084&bsMonth=1&classIds=${classId}`));
      expect(response.status).toBe(403);
    }
    expect(rpc.calls).toEqual([]);
  });

  it("validates the query and asks the database with the signed-in user's client", async () => {
    const route = await import("@/app/api/v1/dues/fallback/route");
    me.roles = ["accountant"];
    expect((await route.GET(url("bsYear=2084&bsMonth=13&classIds=" + classId))).status).toBe(422);
    expect((await route.GET(url("bsYear=2084&bsMonth=1&classIds=not-a-uuid"))).status).toBe(422);
    const response = await route.GET(url(`bsYear=2084&bsMonth=1&classIds=${classId}`));
    expect(response.status).toBe(200);
    expect((await response.json()).data.classes).toEqual([{ id: "c1", name: "Fake Class 1" }]);
    expect(rpc.calls).toEqual([
      { fn: "dues_run_fallback", args: { p_bs_year: 2084, p_bs_month: 1, p_class_ids: [classId] } },
    ]);
  });
});
