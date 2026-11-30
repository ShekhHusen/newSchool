import { NextRequest } from "next/server";
import { describe, expect, it, vi } from "vitest";
import { reminderText } from "./year-end-banner";

const me = vi.hoisted(() => ({ roles: ["accountant"] as string[] }));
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

const base = { fiscal_year_id: "f", label: "2082/83", end_date: "2026-04-13" };

describe("T3.9c year-end reminder and closed-year correction", () => {
  it("reminder text", () => {
    expect(reminderText({ ...base, days_left: 5, after_end: false })).toBe(
      "The year 2082/83 ends in 5 days.",
    );
    expect(reminderText({ ...base, days_left: 1, after_end: false })).toBe(
      "The year 2082/83 ends in 1 day.",
    );
    expect(reminderText({ ...base, days_left: 0, after_end: false })).toBe(
      "The year 2082/83 ends today.",
    );
    expect(reminderText({ ...base, days_left: -3, after_end: true })).toBe(
      "The year 2082/83 has ended and is not closed yet.",
    );
  });

  it("only the Owner may post a closed-year correction (Accountant 403 before the database)", async () => {
    const route = await import("@/app/api/v1/entries/[id]/correct-closed/route");
    const id = "6f1f6c3e-0000-4000-8000-000000000001";
    const response = await route.POST(
      new NextRequest(`http://localhost/api/v1/entries/${id}/correct-closed`, {
        method: "POST",
        headers: { "Idempotency-Key": "6f1f6c3e-0000-4000-8000-0000000000aa" },
        body: JSON.stringify({ reason: "Wrong account" }),
      }),
      { params: Promise.resolve({ id }) },
    );
    expect(response.status).toBe(403);
    me.roles = ["teacher"];
    const teacher = await route.POST(
      new NextRequest(`http://localhost/api/v1/entries/${id}/correct-closed`, {
        method: "POST",
        headers: { "Idempotency-Key": "6f1f6c3e-0000-4000-8000-0000000000ab" },
        body: JSON.stringify({ reason: "Wrong account" }),
      }),
      { params: Promise.resolve({ id }) },
    );
    expect(teacher.status).toBe(403);
  });
});
