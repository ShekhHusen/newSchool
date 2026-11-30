import { describe, expect, it, vi } from "vitest";

// The signed-in user's client: academic years (newest first) and class_routines rows by
// year, both already limited to the own school by RLS in the real database.
const Y2084 = "6f1f6c3e-0000-4000-8000-000000002084";
const Y2083 = "6f1f6c3e-0000-4000-8000-000000002083";
const db = vi.hoisted(() => ({
  years: [
    { id: "6f1f6c3e-0000-4000-8000-000000002084", label_bs: "2084", start_date: "2027-04-14", end_date: "2028-04-12", status: "open" },
    { id: "6f1f6c3e-0000-4000-8000-000000002083", label_bs: "2083", start_date: "2026-04-14", end_date: "2027-04-13", status: "open" },
  ],
  routineYears: new Set<string>(),
  tables: [] as string[],
  signedIn: true,
}));

vi.mock("@/modules/auth/server/guard", () => ({
  requireApiUser: async () =>
    db.signedIn
      ? { me: { roles: ["teacher"] } }
      : { response: new Response(JSON.stringify({ error: { code: "UNAUTHENTICATED" } }), { status: 401 }) },
}));
vi.mock("@/lib/supabase/admin", () => ({
  createAdminSupabase: () => {
    throw new Error("the routine year is read with the user's own client only");
  },
}));
vi.mock("@/lib/supabase/server", () => ({
  createServerSupabase: async () => ({
    from: (table: string) => {
      db.tables.push(table);
      if (table === "academic_years") {
        return { select: () => ({ order: () => ({ limit: async () => ({ data: db.years, error: null }) }) }) };
      }
      return {
        select: () => ({
          eq: (_column: string, year: string) => ({
            limit: async () => ({ data: db.routineYears.has(year) ? [{ id: "r1" }] : [], error: null }),
          }),
        }),
      };
    },
  }),
}));
vi.mock("@/lib/dates-bs", async (original) => ({
  ...(await original<typeof import("@/lib/dates-bs")>()),
  todayAd: () => "2027-04-14",
}));

describe("GET /api/v1/routine/year (D-163)", () => {
  it("Baisakh 1 with only last year's routine: opens on 2083 with the fallback flag", async () => {
    db.routineYears = new Set([Y2083]);
    db.tables = [];
    const { GET } = await import("@/app/api/v1/routine/year/route");
    const response = await GET();
    expect(response.status).toBe(200);
    expect((await response.json()).data).toEqual({
      yearId: Y2083,
      current: { id: Y2084, label: "2084" },
      previous: { id: Y2083, label: "2083" },
      fallback: true,
    });
    expect(db.tables).toEqual(["academic_years", "class_routines", "class_routines"]);
  });

  it("once 2084 has a routine entry it opens on 2084", async () => {
    db.routineYears = new Set([Y2084, Y2083]);
    const { GET } = await import("@/app/api/v1/routine/year/route");
    const body = await (await GET()).json();
    expect(body.data.yearId).toBe(Y2084);
    expect(body.data.fallback).toBe(false);
  });

  it("needs a signed-in user", async () => {
    db.signedIn = false;
    const { GET } = await import("@/app/api/v1/routine/year/route");
    expect((await GET()).status).toBe(401);
    db.signedIn = true;
  });
});
