import { NextRequest } from "next/server";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { prefillOutpass } from "@/modules/hostel/schemas";
import { visitCreateSchema, visitValues, voidSchema } from "../schemas";

/*
 * T6.5 (D-137): input checks, the night roll call pre-fill (Sick, "Health room", no detail),
 * and the API routes against a fake database. Who may read, the view log and the missing
 * table grants are proven in supabase/tests/health_room.sql.
 */
const STUDENT = "6f1f6c3e-0000-4000-8000-0000000000b1";
const VISIT = "6f1f6c3e-0000-4000-8000-0000000000b2";

const state = vi.hoisted(() => ({
  roles: ["teacher"] as string[],
  calls: [] as { fn: string; args: Record<string, unknown> }[],
  error: null as { code: string; message: string } | null,
}));
vi.mock("@/modules/auth/server/me", () => ({
  fetchMe: async () => ({
    userId: "6f1f6c3e-0000-4000-8000-0000000000b3",
    username: "nurse",
    fullName: "Fake Nurse",
    email: null,
    mustChangePassword: false,
    roles: state.roles,
    school: { id: "6f1f6c3e-0000-4000-8000-0000000000b4", name: "Fake School" },
    settings: {},
    isWarden: false,
    isHealthStaff: true,
  }),
}));
async function fakeRpc(fn: string, args: Record<string, unknown>) {
  state.calls.push({ fn, args });
  if (state.error) return { data: null, error: state.error };
  return { data: VISIT, error: null };
}
vi.mock("@/lib/supabase/server", () => ({ createServerSupabase: async () => ({ rpc: fakeRpc }) }));
vi.mock("@/lib/supabase/admin", () => ({ createAdminSupabase: () => ({ rpc: fakeRpc }) }));

beforeEach(() => {
  state.roles = ["teacher"];
  state.calls = [];
  state.error = null;
});
const send = (url: string, body: unknown, method = "POST") =>
  new NextRequest(`http://localhost${url}`, {
    method,
    body: JSON.stringify(body),
    headers: { "content-type": "application/json" },
  });
const context = (id: string) => ({ params: Promise.resolve({ id }) });

describe("health room helpers", () => {
  it("visit input: complaint, outcome, temperature 30-45; only sent fields go to the database", () => {
    const ok = { studentId: STUDENT, complaint: "Fake fever", outcome: "rest", temperatureC: 38.5 };
    expect(visitCreateSchema.safeParse(ok).success).toBe(true);
    expect(visitCreateSchema.safeParse({ ...ok, temperatureC: 50 }).success).toBe(false);
    expect(visitCreateSchema.safeParse({ ...ok, outcome: "school" }).success).toBe(false);
    expect(visitCreateSchema.safeParse({ ...ok, complaint: "x" }).success).toBe(false);
    expect(visitValues({ outcome: "sent_home", followUp: "Call home" })).toEqual({
      outcome: "sent_home",
      follow_up: "Call home",
    });
    expect(voidSchema.safeParse({ reason: "x" }).success).toBe(false);
  });
  it("night roll call: resting in the health room pre-fills Sick with no detail; an outpass wins", () => {
    const rows = [
      { id: "a", typeId: null, remark: null },
      { id: "b", typeId: null, remark: null },
      { id: "c", typeId: "present", remark: null },
    ];
    const sheet = {
      rows: [
        { student_id: "a", health_rest: true, outpass: null },
        { student_id: "b", health_rest: true, outpass: { id: "o", reason: "Home", return_date: "2026-11-30" } },
        { student_id: "c", health_rest: true, outpass: null },
      ],
    } as never;
    expect(prefillOutpass(rows, sheet)).toEqual([
      { id: "a", typeId: "sick", remark: "Health room" },
      { id: "b", typeId: "on_leave", remark: "Outpass: Home" },
      { id: "c", typeId: "present", remark: null },
    ]);
  });
});

describe("health room API", () => {
  it("a visit from health staff (a teacher by role) reaches the database with the field names", async () => {
    const route = await import("@/app/api/v1/health-visits/route");
    const answer = await route.POST(
      send("/api/v1/health-visits", { studentId: STUDENT, complaint: "Fake fever", outcome: "rest", temperatureC: 38.5 }),
    );
    expect(answer.status).toBe(201);
    expect(state.calls[0]).toMatchObject({
      fn: "health_visit_save",
      args: { p_student: STUDENT, p_values: { complaint: "Fake fever", outcome: "rest", temperature_c: 38.5 } },
    });
  });
  it("anyone not on the list: the database's 42501 becomes 403", async () => {
    const route = await import("@/app/api/v1/health-visits/route");
    state.error = { code: "42501", message: "only the Owner, the Manager or health room staff can open health records" };
    expect((await route.GET(new NextRequest("http://localhost/api/v1/health-visits"))).status).toBe(403);
    const student = await import("@/app/api/v1/students/[id]/health/route");
    expect((await student.GET(new NextRequest(`http://localhost/api/v1/students/${STUDENT}/health`), context(STUDENT))).status).toBe(403);
  });
  it("only the Owner names health staff (the Manager is refused before the database)", async () => {
    const route = await import("@/app/api/v1/health-staff/route");
    state.roles = ["manager"];
    expect((await route.POST(send("/api/v1/health-staff", { userId: STUDENT }))).status).toBe(403);
    state.roles = ["owner"];
    expect((await route.POST(send("/api/v1/health-staff", { userId: STUDENT }))).status).toBe(201);
    expect(state.calls).toHaveLength(1);
  });
  it("void needs a reason; sent to health_visit_void", async () => {
    const route = await import("@/app/api/v1/health-visits/[id]/void/route");
    expect((await route.POST(send(`/api/v1/health-visits/${VISIT}/void`, { reason: "x" }), context(VISIT))).status).toBe(422);
    expect((await route.POST(send(`/api/v1/health-visits/${VISIT}/void`, { reason: "Wrong student" }), context(VISIT))).status).toBe(200);
    expect(state.calls.at(-1)).toMatchObject({ fn: "health_visit_void", args: { p_id: VISIT, p_reason: "Wrong student" } });
  });
});
