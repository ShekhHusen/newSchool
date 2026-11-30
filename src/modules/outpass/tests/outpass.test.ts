import { NextRequest } from "next/server";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { prefillOutpass } from "@/modules/hostel/schemas";
import { outpassRequestSchema, outpassStepSchema, stepsFor, visitAddSchema } from "../schemas";

/*
 * T6.4 (D-136): the step rules the screen offers, the night roll call pre-fill, input
 * checks and the API routes against a fake database. The real state machine, roles and
 * warden scoping are in supabase/tests/outpass_visits.sql.
 */
const HOSTEL = "6f1f6c3e-0000-4000-8000-0000000000a1";
const STUDENT = "6f1f6c3e-0000-4000-8000-0000000000a2";
const OUTPASS = "6f1f6c3e-0000-4000-8000-0000000000a3";

const state = vi.hoisted(() => ({
  roles: ["teacher"] as string[],
  calls: [] as { fn: string; args: Record<string, unknown> }[],
  error: null as { code: string; message: string } | null,
}));
vi.mock("@/modules/auth/server/me", () => ({
  fetchMe: async () => ({
    userId: "6f1f6c3e-0000-4000-8000-0000000000a4",
    username: "warden",
    fullName: "Fake Warden",
    email: null,
    mustChangePassword: false,
    roles: state.roles,
    school: { id: "6f1f6c3e-0000-4000-8000-0000000000a5", name: "Fake School" },
    settings: {},
    isWarden: true,
  }),
}));
async function fakeRpc(fn: string, args: Record<string, unknown>) {
  state.calls.push({ fn, args });
  if (state.error) return { data: null, error: state.error };
  return { data: { id: OUTPASS, status: "approved" }, error: null };
}
vi.mock("@/lib/supabase/server", () => ({ createServerSupabase: async () => ({ rpc: fakeRpc }) }));
vi.mock("@/lib/supabase/admin", () => ({ createAdminSupabase: () => ({ rpc: fakeRpc }) }));

beforeEach(() => {
  state.roles = ["teacher"];
  state.calls = [];
  state.error = null;
});
const context = (id: string) => ({ params: Promise.resolve({ id }) });
const post = (url: string, body: unknown) =>
  new NextRequest(`http://localhost${url}`, {
    method: "POST",
    body: JSON.stringify(body),
    headers: { "content-type": "application/json" },
  });

describe("outpass rules on the screen", () => {
  it("only the Owner / Manager gets Approve and Reject; Out after approval; Returned after Out", () => {
    expect(stepsFor("requested", true)).toEqual(["approve", "reject", "cancel"]);
    expect(stepsFor("requested", false)).toEqual(["cancel"]);
    expect(stepsFor("approved", false)).toEqual(["out", "cancel"]);
    expect(stepsFor("out", false)).toEqual(["returned"]);
    expect(stepsFor("returned", true)).toEqual([]);
    expect(stepsFor("rejected", true)).toEqual([]);
  });
  it("reject and cancel need a reason; dates in order; visitor name required", () => {
    expect(outpassStepSchema.safeParse({ step: "reject" }).success).toBe(false);
    expect(outpassStepSchema.safeParse({ step: "reject", note: "Exams" }).success).toBe(true);
    expect(outpassStepSchema.safeParse({ step: "out" }).success).toBe(true);
    const base = { hostelId: HOSTEL, studentId: STUDENT, outDate: "2026-11-28", reason: "Wedding" };
    expect(outpassRequestSchema.safeParse({ ...base, returnDate: "2026-11-27" }).success).toBe(false);
    expect(outpassRequestSchema.safeParse({ ...base, returnDate: "2026-11-30" }).success).toBe(true);
    expect(visitAddSchema.safeParse({ hostelId: HOSTEL, studentId: STUDENT, visitorName: " " }).success).toBe(false);
  });
  it("night roll call: an outpass pre-fills On leave only on unmarked rows; nothing else changes", () => {
    const rows = [
      { id: "a", typeId: null, remark: null },
      { id: "b", typeId: "present", remark: null },
      { id: "c", typeId: null, remark: null },
    ];
    const sheet = {
      rows: [
        { student_id: "a", outpass: { id: "o1", reason: "Sister's wedding", return_date: "2026-11-30" } },
        { student_id: "b", outpass: { id: "o2", reason: "Home", return_date: "2026-11-30" } },
        { student_id: "c", outpass: null },
      ],
    } as never;
    expect(prefillOutpass(rows, sheet)).toEqual([
      { id: "a", typeId: "on_leave", remark: "Outpass: Sister's wedding" },
      { id: "b", typeId: "present", remark: null },
      { id: "c", typeId: null, remark: null },
    ]);
  });
});

describe("outpass and visit API", () => {
  it("a step goes to outpass_step with the actor; the database decides who may approve", async () => {
    const route = await import("@/app/api/v1/outpasses/[id]/route");
    expect((await route.POST(post(`/api/v1/outpasses/${OUTPASS}`, { step: "out" }), context(OUTPASS))).status).toBe(200);
    expect(state.calls[0]).toMatchObject({ fn: "outpass_step", args: { p_id: OUTPASS, p_step: "out", p_note: null } });
    state.error = { code: "42501", message: "only the Owner or the Manager approves an outpass" };
    expect((await route.POST(post(`/api/v1/outpasses/${OUTPASS}`, { step: "approve" }), context(OUTPASS))).status).toBe(403);
  });
  it("out of order is 409 STEP_NOT_ALLOWED; a second open outpass is 409 OPEN_OUTPASS", async () => {
    const step = await import("@/app/api/v1/outpasses/[id]/route");
    state.error = { code: "P0001", message: "STEP_NOT_ALLOWED: only an approved outpass can be marked Out" };
    const answer = await step.POST(post(`/api/v1/outpasses/${OUTPASS}`, { step: "out" }), context(OUTPASS));
    expect(answer.status).toBe(409);
    expect((await answer.json()).error.details).toEqual([{ path: "code", issue: "STEP_NOT_ALLOWED" }]);
    const list = await import("@/app/api/v1/outpasses/route");
    state.error = { code: "P0001", message: "OPEN_OUTPASS: this student already has an open outpass" };
    const open = await list.POST(
      post("/api/v1/outpasses", { hostelId: HOSTEL, studentId: STUDENT, outDate: "2026-11-28", returnDate: "2026-11-29", reason: "Home visit" }),
    );
    expect(open.status).toBe(409);
  });
  it("an unregistered visitor is 409 until confirmed; the confirm is sent through", async () => {
    const route = await import("@/app/api/v1/guardian-visits/route");
    const body = { hostelId: HOSTEL, studentId: STUDENT, visitorName: "Hari Uncle" };
    state.error = { code: "P0001", message: "UNREGISTERED_VISITOR: Hari Uncle is not a guardian saved on this student" };
    const refused = await route.POST(post("/api/v1/guardian-visits", body));
    expect(refused.status).toBe(409);
    expect((await refused.json()).error.details).toEqual([{ path: "code", issue: "UNREGISTERED_VISITOR" }]);
    state.error = null;
    expect((await route.POST(post("/api/v1/guardian-visits", { ...body, confirmUnregistered: true }))).status).toBe(201);
    expect(state.calls.at(-1)?.args).toMatchObject({ p_visitor_name: "Hari Uncle", p_confirm_unregistered: true });
  });
  it("the Accountant's list read is refused by the database (403)", async () => {
    const route = await import("@/app/api/v1/outpasses/route");
    state.roles = ["accountant"];
    state.error = { code: "42501", message: "not allowed for your role" };
    expect((await route.GET(new NextRequest("http://localhost/api/v1/outpasses"))).status).toBe(403);
  });
});
