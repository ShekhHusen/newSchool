import { NextRequest } from "next/server";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { enqueue, requestFor, waitingMarks, type NewSave } from "@/modules/attendance/offline/queue";
import { reportByName } from "@/modules/reports/registry";
import { filterFor, reportQuerySchema } from "@/modules/reports/schemas";
import { nightMarksSchema, nightStatusLabel } from "../schemas";

/*
 * T6.2 (D-134): the night roll call in the offline queue (kind "night", one batch per
 * hostel and night, sent to /api/v1/hostel-night), the API (batch → sync, else save; the
 * database's refusals), and the report filter. Who may mark which hostel is proven in
 * supabase/tests/night_attendance.sql.
 */
const USER = "6f1f6c3e-0000-4000-8000-0000000000e1";
const HOSTEL = "6f1f6c3e-0000-4000-8000-0000000000e2";
const STUDENT = "6f1f6c3e-0000-4000-8000-0000000000e3";
const BATCH = "6f1f6c3e-0000-4000-8000-0000000000e4";

const state = vi.hoisted(() => ({
  roles: ["teacher"] as string[],
  calls: [] as { fn: string; args: Record<string, unknown> }[],
  error: null as { code: string; message: string } | null,
}));

vi.mock("@/modules/auth/server/me", () => ({
  fetchMe: async () => ({
    userId: USER,
    username: "warden",
    fullName: "Fake Warden",
    email: null,
    mustChangePassword: false,
    roles: state.roles,
    school: { id: "6f1f6c3e-0000-4000-8000-0000000000e5", name: "Fake School" },
    settings: {},
    isWarden: true,
  }),
}));
async function fakeRpc(fn: string, args: Record<string, unknown>) {
  state.calls.push({ fn, args });
  if (state.error) return { data: null, error: state.error };
  return { data: { applied: 1, skipped: 0, conflicts: [] }, error: null };
}
vi.mock("@/lib/supabase/server", () => ({ createServerSupabase: async () => ({ rpc: fakeRpc }) }));
vi.mock("@/lib/supabase/admin", () => ({ createAdminSupabase: () => ({ rpc: fakeRpc }) }));

beforeEach(() => {
  state.roles = ["teacher"];
  state.calls = [];
  state.error = null;
});

const save = (status: string, at = "2026-11-27T15:00:00.000Z"): NewSave => ({
  batchId: BATCH,
  userId: USER,
  kind: "night",
  sectionId: HOSTEL,
  label: "Everest Block",
  date: "2026-11-27",
  rows: [{ id: STUDENT, typeId: status, remark: null, clientMarkedAt: at }],
});
const put = (body: unknown) =>
  new NextRequest("http://localhost/api/v1/hostel-night", {
    method: "PUT",
    body: JSON.stringify(body),
    headers: { "content-type": "application/json" },
  });
const body = (extra: Record<string, unknown> = {}) => ({
  hostelId: HOSTEL,
  date: "2026-11-27",
  rows: [{ studentId: STUDENT, status: "absent", remark: "Not back by 9 PM" }],
  ...extra,
});

describe("night roll call in the offline queue", () => {
  it("is sent to /api/v1/hostel-night with the hostel, the night and each status", () => {
    const [item] = enqueue([], save("sick"), 1);
    expect(item && requestFor(item)).toEqual({
      url: "/api/v1/hostel-night",
      body: {
        batchId: BATCH,
        hostelId: HOSTEL,
        date: "2026-11-27",
        rows: [
          { studentId: STUDENT, status: "sick", remark: null, clientMarkedAt: "2026-11-27T15:00:00.000Z" },
        ],
      },
    });
  });
  it("a second save of the same hostel and night merges into one batch; marks stay on screen", () => {
    const first = enqueue([], save("absent"), 1);
    const second = enqueue(first, { ...save("present"), batchId: "other" }, 2);
    expect(second).toHaveLength(1);
    expect(second[0]?.rows[0]?.typeId).toBe("present");
    expect(waitingMarks(second, USER, HOSTEL, "2026-11-27").map((row) => row.typeId)).toEqual([
      "present",
    ]);
    expect(waitingMarks(second, "someone-else", HOSTEL, "2026-11-27")).toEqual([]);
  });
});

describe("night roll call API", () => {
  it("with batchId: the deduped sync; without: the plain save; the actor comes from the session", async () => {
    const route = await import("@/app/api/v1/hostel-night/route");
    expect((await route.PUT(put(body({ batchId: BATCH })))).status).toBe(200);
    expect((await route.PUT(put(body()))).status).toBe(200);
    expect(state.calls.map((call) => call.fn)).toEqual(["night_attendance_sync", "night_attendance_save"]);
    expect(state.calls[0]?.args).toMatchObject({
      p_actor: USER,
      p_batch: BATCH,
      p_hostel: HOSTEL,
      p_rows: [{ student_id: STUDENT, status: "absent", remark: "Not back by 9 PM", client_marked_at: null }],
    });
  });
  it("another hostel's warden / the Accountant: the database's 42501 becomes 403", async () => {
    const route = await import("@/app/api/v1/hostel-night/route");
    state.error = { code: "42501", message: "only the Owner, the Manager or this hostel's warden can mark it" };
    expect((await route.PUT(put(body()))).status).toBe(403);
    state.roles = ["accountant"];
    expect((await route.PUT(put(body()))).status).toBe(403);
  });
  it("a future night or an old night for a warden is 422 from the database", async () => {
    const route = await import("@/app/api/v1/hostel-night/route");
    state.error = { code: "22023", message: "a night roll call cannot be marked for a future date" };
    const response = await route.PUT(put(body()));
    expect(response.status).toBe(422);
    expect((await response.json()).error.message).toBe(
      "A night roll call cannot be marked for a future date.",
    );
  });
  it("input: only the four statuses, remark up to 200, 1-500 rows", () => {
    expect(nightMarksSchema.safeParse(body()).success).toBe(true);
    expect(
      nightMarksSchema.safeParse(body({ rows: [{ studentId: STUDENT, status: "late" }] })).success,
    ).toBe(false);
    expect(
      nightMarksSchema.safeParse(
        body({ rows: [{ studentId: STUDENT, status: "sick", remark: "x".repeat(201) }] }),
      ).success,
    ).toBe(false);
    expect(nightMarksSchema.safeParse(body({ rows: [] })).success).toBe(false);
    expect(nightStatusLabel("on_leave")).toBe("On leave");
  });
});

describe("night attendance report", () => {
  it("is in the report framework for Owner and Manager with the hostel filter and search", () => {
    const report = reportByName("night-attendance");
    expect(report?.roles).toEqual(["owner", "manager"]);
    expect(report?.fn).toBe("report_night_attendance");
    const query = reportQuerySchema.parse({ hostelId: HOSTEL, q: "Ana", classId: HOSTEL });
    expect(report && filterFor(report, query)).toEqual({ q: "Ana", hostelId: HOSTEL });
  });
});
