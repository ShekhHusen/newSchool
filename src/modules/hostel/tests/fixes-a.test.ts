import { NextRequest } from "next/server";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { accessSignature } from "@/config/modules";
import { nextRequestId } from "@/lib/request-id";
import { afterSync, outcomeForError, type QueueItem } from "@/modules/attendance/offline/queue";
import { addDaysAd, restsUntil, visitCreateSchema, visitUpdateSchema, visitValues } from "@/modules/health/schemas";
import { laundryAddSchema } from "@/modules/mess/schemas";
import { boardingListSchema, outpassStatusLabel, stepsFor, visitAddSchema } from "@/modules/outpass/schemas";

/*
 * D-147 (Fixes A): request ids against double clicks, the renamed hostel student picker,
 * outpass expiry / pick-up check, rest until, the 7-day night message on Pending Sync and the
 * menu refresh signature. The database rules themselves are in supabase/tests/fixes_a.sql.
 */
const HOSTEL = "6f1f6c3e-0000-4000-8000-0000000000c1";
const STUDENT = "6f1f6c3e-0000-4000-8000-0000000000c2";
const REQUEST = "6f1f6c3e-0000-4000-8000-0000000000c3";

const state = vi.hoisted(() => ({
  roles: ["teacher"] as string[],
  calls: [] as { fn: string; args: Record<string, unknown> }[],
  errors: {} as Record<string, { code: string; message: string }>,
}));
vi.mock("@/modules/auth/server/me", () => ({
  fetchMe: async () => ({
    userId: "6f1f6c3e-0000-4000-8000-0000000000c4",
    username: "warden",
    fullName: "Fake Warden",
    email: null,
    mustChangePassword: false,
    roles: state.roles,
    school: { id: "6f1f6c3e-0000-4000-8000-0000000000c5", name: "Fake School" },
    settings: {},
    isWarden: true,
    isHealthStaff: true,
  }),
}));
async function fakeRpc(fn: string, args: Record<string, unknown>) {
  state.calls.push({ fn, args });
  const error = state.errors[fn];
  if (error) return { data: null, error };
  return { data: fn === "outpass_expire_unused" ? 0 : { id: REQUEST, total: 0, totals: {}, rows: [] }, error: null };
}
vi.mock("@/lib/supabase/server", () => ({ createServerSupabase: async () => ({ rpc: fakeRpc }) }));
vi.mock("@/lib/supabase/admin", () => ({ createAdminSupabase: () => ({ rpc: fakeRpc }) }));

beforeEach(() => {
  state.roles = ["teacher"];
  state.calls = [];
  state.errors = {};
});
const send = (url: string, body: unknown, method = "POST") =>
  new NextRequest(`http://localhost${url}`, {
    method,
    body: JSON.stringify(body),
    headers: { "content-type": "application/json" },
  });

describe("A1 request ids (double click)", () => {
  const ids = ["id-2", "id-3"];
  const make = () => ids.shift() ?? "id-x";
  it("the id made when the form opens is used for the first save and kept for the same values", () => {
    let current = { id: "id-1", values: null as string | null };
    current = nextRequestId(current, { items: 5 }, make);
    expect(current.id).toBe("id-1");
    expect(nextRequestId(current, { items: 5 }, make).id).toBe("id-1");
  });
  it("changed values after a lost answer get a new id (a new entry, not the old row)", () => {
    const current = nextRequestId({ id: "id-1", values: null }, { items: 5 }, make);
    expect(nextRequestId(current, { items: 6 }, make).id).toBe("id-2");
  });
  it("the three forms accept a request id (uuid only)", () => {
    const laundry = { hostelId: HOSTEL, studentId: STUDENT, givenOn: "2026-11-28", items: 5 };
    expect(laundryAddSchema.safeParse({ ...laundry, requestId: REQUEST }).success).toBe(true);
    expect(laundryAddSchema.safeParse({ ...laundry, requestId: "x" }).success).toBe(false);
    expect(visitAddSchema.safeParse({ hostelId: HOSTEL, studentId: STUDENT, visitorName: "Ram", requestId: REQUEST }).success).toBe(true);
    expect(visitCreateSchema.safeParse({ studentId: STUDENT, complaint: "Fever", outcome: "rest", requestId: REQUEST }).success).toBe(true);
  });
  it("laundry, visit and health saves send p_request_id", async () => {
    const laundry = await import("@/app/api/v1/laundry/route");
    await laundry.POST(send("/api/v1/laundry", { hostelId: HOSTEL, studentId: STUDENT, givenOn: "2026-11-28", items: 5, requestId: REQUEST }));
    const visits = await import("@/app/api/v1/guardian-visits/route");
    await visits.POST(send("/api/v1/guardian-visits", { hostelId: HOSTEL, studentId: STUDENT, visitorName: "Ram", requestId: REQUEST }));
    const health = await import("@/app/api/v1/health-visits/route");
    await health.POST(send("/api/v1/health-visits", { studentId: STUDENT, complaint: "Fever", outcome: "rest", requestId: REQUEST }));
    expect(state.calls.map((call) => [call.fn, call.args.p_request_id])).toEqual([
      ["laundry_add", REQUEST],
      ["guardian_visit_add", REQUEST],
      ["health_visit_save", REQUEST],
    ]);
  });
  it("without a request id the database gets null (old clients still save)", async () => {
    const laundry = await import("@/app/api/v1/laundry/route");
    await laundry.POST(send("/api/v1/laundry", { hostelId: HOSTEL, studentId: STUDENT, givenOn: "2026-11-28", items: 5 }));
    expect(state.calls[0]?.args.p_request_id).toBeNull();
  });
});

describe("A3 outpass", () => {
  it("the list sweeps unused approved outpasses first (expired), then reads", async () => {
    const route = await import("@/app/api/v1/outpasses/route");
    expect((await route.GET(new NextRequest("http://localhost/api/v1/outpasses?status=expired"))).status).toBe(200);
    expect(state.calls.map((call) => call.fn)).toEqual(["outpass_expire_unused", "outpass_list"]);
    expect(state.calls[1]?.args.p_filter).toEqual({ status: "expired" });
  });
  it("expired is a status of its own with no step; the filter accepts it", () => {
    expect(outpassStatusLabel("expired")).toBe("Expired (not used)");
    expect(stepsFor("expired", true)).toEqual([]);
    expect(boardingListSchema.safeParse({ status: "expired" }).success).toBe(true);
  });
  it("a pick-up person who is not a saved guardian is 409 UNSAVED_PICKUP until confirmed", async () => {
    const route = await import("@/app/api/v1/outpasses/route");
    const body = {
      hostelId: HOSTEL,
      studentId: STUDENT,
      outDate: "2026-11-28",
      returnDate: "2026-11-29",
      reason: "Home visit",
      pickupBy: "Hari Uncle",
    };
    state.errors.outpass_request = { code: "P0001", message: "UNSAVED_PICKUP: Hari Uncle is not a guardian saved on this student" };
    const refused = await route.POST(send("/api/v1/outpasses", body));
    expect(refused.status).toBe(409);
    expect((await refused.json()).error.details).toEqual([{ path: "code", issue: "UNSAVED_PICKUP" }]);
    delete state.errors.outpass_request;
    expect((await route.POST(send("/api/v1/outpasses", { ...body, confirmPickup: true }))).status).toBe(201);
    expect(state.calls.at(-1)?.args).toMatchObject({ p_pickup_by: "Hari Uncle", p_confirm_pickup: true });
  });
  it("the hostel student picker has a neutral name: /api/v1/hostel-students", async () => {
    const route = await import("@/app/api/v1/hostel-students/route");
    expect((await route.GET(new NextRequest(`http://localhost/api/v1/hostel-students?hostelId=${HOSTEL}&q=ram`))).status).toBe(200);
    expect(state.calls[0]).toMatchObject({ fn: "laundry_student_options", args: { p_hostel: HOSTEL, p_q: "ram" } });
  });
});

describe("A4 health room rest until", () => {
  it("rest until goes to the database as rest_until; an edit can clear it", () => {
    const body = visitCreateSchema.parse({ studentId: STUDENT, complaint: "Fever", outcome: "rest", restUntil: "2026-12-01" });
    expect(visitValues(body)).toMatchObject({ outcome: "rest", rest_until: "2026-12-01" });
    expect(visitValues(visitUpdateSchema.parse({ restUntil: null }))).toEqual({ rest_until: null });
    expect(visitCreateSchema.safeParse({ studentId: STUDENT, complaint: "Fever", outcome: "rest", restUntil: "1 Dec" }).success).toBe(false);
  });
  it("14 days after the visit day, across a month end", () => {
    expect(addDaysAd("2026-11-28", 14)).toBe("2026-12-12");
    expect(addDaysAd("2026-12-25", 14)).toBe("2027-01-08");
  });
  it("only a rest visit shows its rest until", () => {
    expect(restsUntil({ outcome: "rest", rest_until: "2026-12-01" })).toBe("2026-12-01");
    expect(restsUntil({ outcome: "sent_home", rest_until: "2026-12-01" })).toBeNull();
  });
  it("a new health staff user gets the menu without a new sign-in: the access signature changes", () => {
    const before = accessSignature({ roles: ["teacher"], isWarden: false, isHealthStaff: false });
    expect(accessSignature({ roles: ["teacher"], isHealthStaff: true })).not.toBe(before);
    expect(accessSignature({ roles: ["teacher", "manager"] })).toBe(accessSignature({ roles: ["manager", "teacher"] }));
  });
});

describe("A5 night roll call older than 7 days", () => {
  const MESSAGE = "this night is older than 7 days. Ask the Manager to mark it";
  it("the database refusal reaches the device as a plain sentence (422)", async () => {
    const route = await import("@/app/api/v1/hostel-night/route");
    state.errors.night_attendance_sync = { code: "22023", message: MESSAGE };
    const answer = await route.PUT(
      send(
        "/api/v1/hostel-night",
        { batchId: REQUEST, hostelId: HOSTEL, date: "2026-11-10", rows: [{ studentId: STUDENT, status: "present" }] },
        "PUT",
      ),
    );
    expect(answer.status).toBe(422);
    expect((await answer.json()).error.message).toBe("This night is older than 7 days. Ask the Manager to mark it.");
  });
  it("Pending Sync keeps the item as Not accepted with that reason (no retry)", () => {
    const item = { status: "pending", attempts: 0, error: null } as unknown as QueueItem;
    const shown = "This night is older than 7 days. Ask the Manager to mark it.";
    const after = afterSync(item, outcomeForError("VALIDATION_ERROR", shown), Date.now());
    expect(after.status).toBe("failed");
    expect(after.error).toBe(shown);
  });
});
