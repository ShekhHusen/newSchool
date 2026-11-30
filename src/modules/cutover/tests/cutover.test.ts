import { NextRequest } from "next/server";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { controlSchema, datesSchema, takesFigure } from "../schemas";

/*
 * T7.3 (D-141): the old-system figures (rupees → paisa, a series' last number, empty =
 * remove) and the API roles. The readiness checks themselves run in supabase/tests/cutover.sql.
 */
const BANK = "6f1f6c3e-0000-4000-8000-0000000000c9";
const state = vi.hoisted(() => ({ roles: ["accountant"] as string[], calls: [] as { fn: string; args: Record<string, unknown> }[] }));
vi.mock("@/modules/auth/server/me", () => ({
  fetchMe: async () => ({
    userId: "6f1f6c3e-0000-4000-8000-0000000000c8",
    username: "acct",
    fullName: "Fake Accountant",
    email: null,
    mustChangePassword: false,
    roles: state.roles,
    school: { id: "6f1f6c3e-0000-4000-8000-0000000000c7", name: "Fake School" },
    settings: {},
  }),
}));
async function fakeRpc(fn: string, args: Record<string, unknown>) {
  state.calls.push({ fn, args });
  return { data: { configured: false, ok: false, checks: [] }, error: null };
}
vi.mock("@/lib/supabase/server", () => ({ createServerSupabase: async () => ({ rpc: fakeRpc }) }));
vi.mock("@/lib/supabase/admin", () => ({ createAdminSupabase: () => ({ rpc: fakeRpc }) }));
beforeEach(() => {
  state.roles = ["accountant"];
  state.calls = [];
});
const post = (body: unknown) =>
  new NextRequest("http://localhost/api/v1/cutover/controls", {
    method: "POST",
    body: JSON.stringify(body),
    headers: { "content-type": "application/json" },
  });

describe("old-system figures", () => {
  it("rupees become paisa (commas, minus for an advance); series take the last number; empty removes", () => {
    expect(controlSchema.parse({ key: "student_receivable", value: "4,100.50" }).amount).toBe(410050);
    expect(controlSchema.parse({ key: `bank:${BANK}`, value: "-250" }).amount).toBe(-25000);
    expect(controlSchema.parse({ key: "series:student_receipt", value: "1500" }).amount).toBe(1500);
    expect(controlSchema.parse({ key: "cash", value: "" }).amount).toBeNull();
    expect(controlSchema.safeParse({ key: "series:voucher", value: "15.5" }).success).toBe(false);
    expect(controlSchema.safeParse({ key: "cash", value: "4.123" }).success).toBe(false);
    expect(controlSchema.safeParse({ key: "profit", value: "1" }).success).toBe(false);
  });
  it("dates: go-live after the cut-off; which checks take a figure", () => {
    expect(datesSchema.safeParse({ cutoffDate: "2027-04-13", goLiveDate: "2027-04-14" }).success).toBe(true);
    expect(datesSchema.safeParse({ cutoffDate: "2027-04-14", goLiveDate: "2027-04-14" }).success).toBe(false);
    expect(takesFigure("inventory")).toBe(true);
    expect(takesFigure(`bank:${BANK}`)).toBe(true);
    expect(takesFigure("trial_balance")).toBe(false);
  });
});

describe("cut-over API", () => {
  it("the Accountant saves a figure in paisa; the Manager and Teacher are refused", async () => {
    const route = await import("@/app/api/v1/cutover/controls/route");
    expect((await route.POST(post({ key: "cash", value: "25000" }))).status).toBe(200);
    expect(state.calls[0]).toMatchObject({ fn: "cutover_control_set", args: { p_key: "cash", p_amount: 2500000 } });
    for (const role of ["manager", "teacher"]) {
      state.roles = [role];
      expect((await route.POST(post({ key: "cash", value: "1" }))).status).toBe(403);
    }
    expect(state.calls).toHaveLength(1);
  });
});
