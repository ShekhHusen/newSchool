import { NextRequest } from "next/server";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { daysQuerySchema, figureSchema } from "../schemas";

/*
 * T7.6 (D-144): the old software's figures (counts and rupees → paisa, empty = remove) and
 * the API roles. SchoolFlow's figures and the comparison run in supabase/tests/parallel_run.sql.
 */
const BANK = "6f1f6c3e-0000-4000-8000-0000000000d9";
const state = vi.hoisted(() => ({ roles: ["accountant"] as string[], calls: [] as { fn: string; args: Record<string, unknown> }[] }));
vi.mock("@/modules/auth/server/me", () => ({
  fetchMe: async () => ({
    userId: "6f1f6c3e-0000-4000-8000-0000000000d8",
    username: "acct",
    fullName: "Fake Accountant",
    email: null,
    mustChangePassword: false,
    roles: state.roles,
    school: { id: "6f1f6c3e-0000-4000-8000-0000000000d7", name: "Fake School" },
    settings: {},
  }),
}));
async function fakeRpc(fn: string, args: Record<string, unknown>) {
  state.calls.push({ fn, args });
  return { data: { day: "2026-11-28", status: "not_entered", rows: [] }, error: null };
}
vi.mock("@/lib/supabase/server", () => ({ createServerSupabase: async () => ({ rpc: fakeRpc }) }));
vi.mock("@/lib/supabase/admin", () => ({ createAdminSupabase: () => ({ rpc: fakeRpc }) }));
beforeEach(() => {
  state.roles = ["accountant"];
  state.calls = [];
});
const request = (method: string, url: string, body?: unknown) =>
  new NextRequest(`http://localhost${url}`, {
    method,
    ...(body === undefined ? {} : { body: JSON.stringify(body), headers: { "content-type": "application/json" } }),
  });

describe("old software figures", () => {
  it("counts are whole numbers; money is rupees to paisa (commas, minus); empty removes", () => {
    const day = "2026-11-28";
    expect(figureSchema.parse({ day, key: "student_receipts_count", value: "42" }).amount).toBe(42);
    expect(figureSchema.parse({ day, key: "student_receipts_total", value: "1,25,000.50" }).amount).toBe(12500050);
    expect(figureSchema.parse({ day, key: `bank:${BANK}`, value: "-250" }).amount).toBe(-25000);
    expect(figureSchema.parse({ day, key: "cash", value: "" }).amount).toBeNull();
    expect(figureSchema.safeParse({ day, key: "journal_receipts_count", value: "2.5" }).success).toBe(false);
    expect(figureSchema.safeParse({ day, key: "cash", value: "4.123" }).success).toBe(false);
    expect(figureSchema.safeParse({ day, key: "profit", value: "1" }).success).toBe(false);
    expect(figureSchema.safeParse({ day: "28-11-2026", key: "cash", value: "1" }).success).toBe(false);
  });
  it("days: a range with paging; the end after the start", () => {
    expect(daysQuerySchema.parse({ from: "2026-10-29", to: "2026-11-28" })).toMatchObject({ page: 1, pageSize: 25 });
    expect(daysQuerySchema.safeParse({ from: "2026-11-28", to: "2026-11-01" }).success).toBe(false);
    expect(daysQuerySchema.safeParse({ from: "2026-11-01", to: "2026-11-28", pageSize: "500" }).success).toBe(false);
  });
});

describe("parallel run API", () => {
  it("the Accountant enters a figure (paisa, the actor from the session); Manager and Teacher cannot", async () => {
    const route = await import("@/app/api/v1/parallel-run/route");
    const put = (body: unknown) => route.PUT(request("PUT", "/api/v1/parallel-run", body));
    expect((await put({ day: "2026-11-28", key: "cash", value: "12,500", note: "Old book" })).status).toBe(200);
    expect(state.calls[0]).toMatchObject({
      fn: "parallel_run_set",
      args: { p_actor: "6f1f6c3e-0000-4000-8000-0000000000d8", p_day: "2026-11-28", p_key: "cash", p_amount: 1250000, p_note: "Old book" },
    });
    for (const role of ["manager", "teacher"]) {
      state.roles = [role];
      expect((await put({ day: "2026-11-28", key: "cash", value: "1" })).status).toBe(403);
    }
    expect(state.calls).toHaveLength(1);
  });
  it("the Manager reads a day and the days list (paged); the Teacher cannot; a day is required", async () => {
    const day = await import("@/app/api/v1/parallel-run/route");
    const list = await import("@/app/api/v1/parallel-run/days/route");
    state.roles = ["manager"];
    expect((await day.GET(request("GET", "/api/v1/parallel-run?day=2026-11-28"))).status).toBe(200);
    expect(state.calls.at(-1)).toMatchObject({ fn: "parallel_run_day", args: { p_day: "2026-11-28" } });
    expect((await list.GET(request("GET", "/api/v1/parallel-run/days?from=2026-10-29&to=2026-11-28&page=2&pageSize=25"))).status).toBe(200);
    expect(state.calls.at(-1)).toMatchObject({ fn: "parallel_run_days", args: { p_limit: 25, p_offset: 25 } });
    expect((await day.GET(request("GET", "/api/v1/parallel-run"))).status).toBe(422);
    state.roles = ["teacher"];
    expect((await day.GET(request("GET", "/api/v1/parallel-run?day=2026-11-28"))).status).toBe(403);
  });
});
