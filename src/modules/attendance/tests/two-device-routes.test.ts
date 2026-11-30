import { NextRequest } from "next/server";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { nightMarksSchema } from "@/modules/hostel/schemas";
import { marksSaveSchema } from "@/modules/marks/schemas";
import { studentMarksSchema } from "../schemas";

/*
 * D-148 on the API: deviceId is an optional uuid on the three saves (old clients without it
 * keep working), the routes pass it to the database as p_device (null when absent), and
 * the marks answer keeps the conflict reason and the other device's time.
 */
const USER = "6f1f6c3e-0000-4000-8000-0000000000b1";
const SECTION = "6f1f6c3e-0000-4000-8000-0000000000b2";
const STUDENT = "6f1f6c3e-0000-4000-8000-0000000000b3";
const BATCH = "6f1f6c3e-0000-4000-8000-0000000000b4";
const DEVICE = "6f1f6c3e-0000-4000-8000-00000000d0b5";

const state = vi.hoisted(() => ({
  calls: [] as { fn: string; args: Record<string, unknown> }[],
  answer: { applied: 1, skipped: 0, conflicts: [] } as unknown,
}));

vi.mock("@/modules/auth/server/me", () => ({
  fetchMe: async () => ({
    userId: USER,
    username: "teacher",
    fullName: "Fake Teacher",
    email: null,
    mustChangePassword: false,
    roles: ["owner"],
    school: { id: "6f1f6c3e-0000-4000-8000-0000000000b6", name: "Fake School" },
    settings: {},
    isWarden: true,
  }),
}));
async function fakeRpc(fn: string, args: Record<string, unknown>) {
  state.calls.push({ fn, args });
  return { data: state.answer, error: null };
}
vi.mock("@/lib/supabase/server", () => ({ createServerSupabase: async () => ({ rpc: fakeRpc }) }));
vi.mock("@/lib/supabase/admin", () => ({ createAdminSupabase: () => ({ rpc: fakeRpc }) }));

beforeEach(() => {
  state.calls = [];
  state.answer = { applied: 1, skipped: 0, conflicts: [] };
});

const put = (url: string, body: unknown) =>
  new NextRequest(`http://localhost${url}`, {
    method: "PUT",
    body: JSON.stringify(body),
    headers: { "content-type": "application/json" },
  });
const studentBody = (extra: Record<string, unknown> = {}) => ({
  sectionId: SECTION,
  date: "2026-11-29",
  rows: [{ studentId: STUDENT, typeId: SECTION }],
  ...extra,
});
const nightBody = (extra: Record<string, unknown> = {}) => ({
  hostelId: SECTION,
  date: "2026-11-29",
  rows: [{ studentId: STUDENT, status: "present" }],
  ...extra,
});
const marksBody = (extra: Record<string, unknown> = {}) => ({
  batchId: BATCH,
  examSubjectId: SECTION,
  sectionId: null,
  rows: [{ studentId: STUDENT, component: "theory", marks: 40 }],
  ...extra,
});

describe("deviceId in the save schemas", () => {
  it("is optional (clients from before D-148) and must be a uuid", () => {
    for (const [schema, body] of [
      [studentMarksSchema, studentBody],
      [nightMarksSchema, nightBody],
      [marksSaveSchema, marksBody],
    ] as const) {
      expect(schema.safeParse(body()).success).toBe(true);
      const withDevice = schema.safeParse(body({ deviceId: DEVICE }));
      expect(withDevice.success && withDevice.data.deviceId).toBe(DEVICE);
      expect(schema.safeParse(body({ deviceId: "phone-1" })).success).toBe(false);
      expect(schema.safeParse(body({ deviceId: 7 })).success).toBe(false);
    }
  });
});

describe("routes pass the device to the database", () => {
  it("student attendance: p_device on sync and on the plain save; null without it", async () => {
    const route = await import("@/app/api/v1/attendance/students/route");
    expect((await route.PUT(put("/api/v1/attendance/students", studentBody({ batchId: BATCH, deviceId: DEVICE })))).status).toBe(200);
    expect((await route.PUT(put("/api/v1/attendance/students", studentBody({ deviceId: DEVICE })))).status).toBe(200);
    expect((await route.PUT(put("/api/v1/attendance/students", studentBody({ batchId: BATCH })))).status).toBe(200);
    expect(state.calls.map((call) => [call.fn, call.args.p_device])).toEqual([
      ["student_attendance_sync", DEVICE],
      ["student_attendance_save", DEVICE],
      ["student_attendance_sync", null],
    ]);
    expect(state.calls[0]?.args).toMatchObject({ p_actor: USER, p_batch: BATCH, p_section: SECTION });
  });

  it("a bad deviceId is refused before the database (422)", async () => {
    const route = await import("@/app/api/v1/attendance/students/route");
    expect((await route.PUT(put("/api/v1/attendance/students", studentBody({ deviceId: "x" })))).status).toBe(422);
    expect(state.calls).toEqual([]);
  });

  it("night roll call: p_device on sync and save", async () => {
    const route = await import("@/app/api/v1/hostel-night/route");
    await route.PUT(put("/api/v1/hostel-night", nightBody({ batchId: BATCH, deviceId: DEVICE })));
    await route.PUT(put("/api/v1/hostel-night", nightBody()));
    expect(state.calls.map((call) => [call.fn, call.args.p_device])).toEqual([
      ["night_attendance_sync", DEVICE],
      ["night_attendance_save", null],
    ]);
  });

  it("marks: p_device, and the answer keeps the reason and the other device's time", async () => {
    const { saveMarks } = await import("@/modules/marks/server/marks");
    state.answer = {
      applied: 0,
      unchanged: 0,
      conflicts: [
        { student_id: STUDENT, component: "theory", reason: "other_device", client_marked_at: "2026-11-29T03:20:00+00:00" },
      ],
    };
    const parsed = marksSaveSchema.parse(marksBody({ deviceId: DEVICE }));
    const result = await saveMarks({ userId: USER, ip: null } as never, parsed);
    expect(state.calls[0]).toMatchObject({ fn: "marks_save", args: { p_device: DEVICE, p_batch: BATCH } });
    expect(result.conflicts).toEqual([
      expect.objectContaining({
        id: STUDENT,
        component: "theory",
        reason: "other_device",
        client_marked_at: "2026-11-29T03:20:00+00:00",
      }),
    ]);
    await saveMarks({ userId: USER, ip: null } as never, marksSaveSchema.parse(marksBody()));
    expect(state.calls[1]?.args.p_device).toBeNull();
  });
});
