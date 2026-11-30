import { NextRequest } from "next/server";
import { beforeEach, describe, expect, it, vi } from "vitest";
import {
  changedMenu,
  laundryCloseSchema,
  menuCell,
  menuSchema,
  planToDatabase,
  planToForm,
} from "../schemas";

/*
 * T6.3 (D-135): helpers and the API routes against a fake database (who reaches it, what is
 * sent, refusals as 403 / 409 / 422). The real role, warden and fee-line rules are in
 * supabase/tests/mess_laundry.sql.
 */
const STUDENT = "6f1f6c3e-0000-4000-8000-0000000000f1";
const PLAN = "6f1f6c3e-0000-4000-8000-0000000000f2";
const HOSTEL = "6f1f6c3e-0000-4000-8000-0000000000f3";
const LOG = "6f1f6c3e-0000-4000-8000-0000000000f4";

const state = vi.hoisted(() => ({
  roles: ["owner"] as string[],
  calls: [] as { fn: string; args: Record<string, unknown> }[],
  error: null as { code: string; message: string } | null,
}));
vi.mock("@/modules/auth/server/me", () => ({
  fetchMe: async () => ({
    userId: "6f1f6c3e-0000-4000-8000-0000000000f5",
    username: "user",
    fullName: "Fake User",
    email: null,
    mustChangePassword: false,
    roles: state.roles,
    school: { id: "6f1f6c3e-0000-4000-8000-0000000000f6", name: "Fake School" },
    settings: {},
    isWarden: false,
  }),
}));
async function fakeRpc(fn: string, args: Record<string, unknown>) {
  state.calls.push({ fn, args });
  if (state.error) return { data: null, error: state.error };
  return { data: { total: 0, totals: {}, rows: [] }, error: null };
}
vi.mock("@/lib/supabase/server", () => ({ createServerSupabase: async () => ({ rpc: fakeRpc }) }));
vi.mock("@/lib/supabase/admin", () => ({ createAdminSupabase: () => ({ rpc: fakeRpc }) }));

beforeEach(() => {
  state.roles = ["owner"];
  state.calls = [];
  state.error = null;
});

const context = (id: string) => ({ params: Promise.resolve({ id }) });
const send = (url: string, body: unknown, method = "POST") =>
  new NextRequest(`http://localhost${url}`, {
    method,
    body: JSON.stringify(body),
    headers: { "content-type": "application/json", "x-forwarded-for": "10.6.3.1" },
  });
const get = (url: string) => new NextRequest(`http://localhost${url}`);

describe("mess helpers", () => {
  it("plan fee in rupees on the form, paisa in the database", () => {
    expect(planToDatabase({ name: "Full board", monthly_fee: 6000 })).toEqual({
      name: "Full board",
      monthly_fee_paisa: 600000,
    });
    expect(planToForm({ monthly_fee_paisa: 200050 })).toMatchObject({ monthly_fee: "2000.50" });
  });
  it("menu: only changed cells are sent; an emptied cell is sent as empty (removed)", () => {
    const before = [
      { weekday: 0, meal: "lunch", items: "Rice" },
      { weekday: 1, meal: "dinner", items: "Roti" },
    ];
    const after = [
      { weekday: 0, meal: "lunch", items: "Rice" },
      { weekday: 1, meal: "dinner", items: "" },
      { weekday: 2, meal: "breakfast", items: "Tea" },
      { weekday: 3, meal: "snacks", items: "" },
    ];
    expect(changedMenu(before, after)).toEqual([
      { weekday: 1, meal: "dinner", items: "" },
      { weekday: 2, meal: "breakfast", items: "Tea" },
    ]);
    expect(menuCell(before, 0, "lunch")).toBe("Rice");
    expect(menuSchema.safeParse({ rows: [{ weekday: 7, meal: "lunch", items: "x" }] }).success).toBe(false);
    expect(menuSchema.safeParse({ rows: [{ weekday: 1, meal: "brunch", items: "x" }] }).success).toBe(false);
  });
  it("laundry close: return needs a date and count; cancel needs a reason", () => {
    expect(laundryCloseSchema.safeParse({ action: "return", returnedOn: "2026-11-27", count: 7 }).success).toBe(true);
    expect(laundryCloseSchema.safeParse({ action: "cancel", reason: "x" }).success).toBe(false);
    expect(laundryCloseSchema.safeParse({ action: "lost" }).success).toBe(false);
  });
});

describe("mess and laundry API", () => {
  it("assign: Owner reaches mess_assign; Accountant and Teacher are refused before the database", async () => {
    const route = await import("@/app/api/v1/students/[id]/mess/route");
    const body = { planId: PLAN, startBsYear: 2083, startBsMonth: 8 };
    expect((await route.POST(send(`/api/v1/students/${STUDENT}/mess`, body), context(STUDENT))).status).toBe(200);
    expect(state.calls[0]).toMatchObject({
      fn: "mess_assign",
      args: { p_student: STUDENT, p_plan: PLAN, p_start_bs_year: 2083, p_start_bs_month: 8 },
    });
    for (const role of ["accountant", "teacher"]) {
      state.roles = [role];
      expect((await route.POST(send(`/api/v1/students/${STUDENT}/mess`, body), context(STUDENT))).status).toBe(403);
    }
    expect(state.calls).toHaveLength(1);
  });
  it("menu: the Accountant reads but cannot save", async () => {
    const route = await import("@/app/api/v1/mess-menu/route");
    state.roles = ["accountant"];
    expect((await route.GET(get("/api/v1/mess-menu"))).status).toBe(200);
    expect((await route.PUT(send("/api/v1/mess-menu", { rows: [] }, "PUT"))).status).toBe(403);
  });
  it("laundry list: opens on Today; a plain teacher's 42501 from the database becomes 403", async () => {
    const route = await import("@/app/api/v1/laundry/route");
    await route.GET(get(`/api/v1/laundry?hostelId=${HOSTEL}&status=given`));
    const args = state.calls[0]?.args ?? {};
    expect(args.p_from).toBe(args.p_to);
    expect(args.p_filter).toEqual({ hostelId: HOSTEL, status: "given" });
    state.roles = ["teacher"];
    state.error = { code: "42501", message: "not allowed for your role" };
    expect((await route.GET(get("/api/v1/laundry"))).status).toBe(403);
  });
  it("laundry return / cancel map to laundry_close; another hostel's warden gets 403", async () => {
    const route = await import("@/app/api/v1/laundry/[id]/route");
    await route.POST(send(`/api/v1/laundry/${LOG}`, { action: "return", returnedOn: "2026-11-27", count: 7, issue: "One shirt missing" }), context(LOG));
    await route.POST(send(`/api/v1/laundry/${LOG}`, { action: "cancel", reason: "Wrong student" }), context(LOG));
    expect(state.calls.map((call) => call.args)).toMatchObject([
      { p_action: "return", p_date: "2026-11-27", p_count: 7, p_text: "One shirt missing" },
      { p_action: "cancel", p_date: null, p_count: null, p_text: "Wrong student" },
    ]);
    state.error = { code: "42501", message: "only the Owner, the Manager or this hostel's warden can keep its laundry log" };
    expect((await route.POST(send(`/api/v1/laundry/${LOG}`, { action: "cancel", reason: "Wrong" }), context(LOG))).status).toBe(403);
  });
  it("a used plan cannot be deleted: 409 with IN_USE", async () => {
    const route = await import("@/app/api/v1/mess-plans/[id]/route");
    state.error = { code: "P0001", message: "IN_USE: a student has used this plan; archive it instead" };
    const response = await route.DELETE(get(`/api/v1/mess-plans/${PLAN}`), context(PLAN));
    expect(response.status).toBe(409);
    expect((await response.json()).error.details).toEqual([{ path: "code", issue: "IN_USE" }]);
  });
});
