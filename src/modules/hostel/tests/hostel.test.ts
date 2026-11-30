import { NextRequest } from "next/server";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import {
  allocateSchema,
  bedLabel,
  capacityNote,
  floorLabel,
  genderMismatch,
  hostelToDatabase,
  hostelToForm,
  roomToDatabase,
  wardenSchema,
} from "../schemas";

/*
 * T6.1 (D-133): pure helpers, and the API routes against a fake database: who reaches the
 * database, what is sent, how refusals come back (42501 → 403, BED_TAKEN / GENDER_MISMATCH →
 * 409 with the code). The real role and warden checks are in supabase/tests/hostel.sql.
 */
const SCHOOL = "6f1f6c3e-0000-4000-8000-0000000000d1";
const STUDENT = "6f1f6c3e-0000-4000-8000-0000000000d2";
const BED = "6f1f6c3e-0000-4000-8000-0000000000d3";

const state = vi.hoisted(() => ({
  roles: ["owner"] as string[],
  calls: [] as { fn: string; args: Record<string, unknown> }[],
  error: null as { code: string; message: string } | null,
  answer: {} as Record<string, unknown>,
}));

vi.mock("@/modules/auth/server/me", () => ({
  fetchMe: async () => ({
    userId: "6f1f6c3e-0000-4000-8000-0000000000d4",
    username: "user",
    fullName: "Fake User",
    email: null,
    mustChangePassword: false,
    roles: state.roles,
    school: { id: SCHOOL, name: "Fake School" },
    settings: {},
    isWarden: false,
  }),
}));

async function fakeRpc(fn: string, args: Record<string, unknown>) {
  state.calls.push({ fn, args });
  if (state.error) return { data: null, error: state.error };
  return { data: state.answer[fn] ?? null, error: null };
}
vi.mock("@/lib/supabase/server", () => ({ createServerSupabase: async () => ({ rpc: fakeRpc }) }));
vi.mock("@/lib/supabase/admin", () => ({ createAdminSupabase: () => ({ rpc: fakeRpc }) }));

const context = (id: string) => ({ params: Promise.resolve({ id }) });
const post = (url: string, body: unknown) =>
  new NextRequest(`http://localhost${url}`, {
    method: "POST",
    body: JSON.stringify(body),
    headers: { "content-type": "application/json", "x-forwarded-for": "10.6.6.6" },
  });
const get = (url: string) => new NextRequest(`http://localhost${url}`);

beforeEach(() => {
  vi.stubEnv("TRUSTED_PROXY", "nginx");
  state.roles = ["owner"];
  state.calls = [];
  state.error = null;
  state.answer = {};
});
afterEach(() => {
  vi.restoreAllMocks();
  vi.unstubAllEnvs();
});

describe("hostel helpers", () => {
  it("fees: rupees in the form, paisa in the database; empty room fee = hostel fee", () => {
    expect(hostelToDatabase({ name: "A", monthly_fee: 8000.5 })).toEqual({
      name: "A",
      monthly_fee_paisa: 800050,
    });
    expect(roomToDatabase({ room_no: "1", fee: null })).toEqual({ room_no: "1", fee_paisa: null });
    expect(roomToDatabase({ room_no: "1", fee: 9500 })).toEqual({ room_no: "1", fee_paisa: 950000 });
    expect(hostelToForm({ monthly_fee_paisa: 800000 })).toMatchObject({ monthly_fee: "8000.00" });
  });
  it("capacity note warns when full or over, never blocks", () => {
    expect(capacityNote(1, 2)).toEqual({ text: "1 of 2", warn: false });
    expect(capacityNote(2, 2)).toEqual({ text: "2 of 2 · full", warn: true });
    expect(capacityNote(3, 2)).toEqual({ text: "3 of 2 · over by 1", warn: true });
  });
  it("gender mismatch only for boys / girls hostels and a known gender", () => {
    expect(genderMismatch("boys", "female")).toBe(true);
    expect(genderMismatch("girls", "male")).toBe(true);
    expect(genderMismatch("girls", "other")).toBe(true);
    expect(genderMismatch("boys", "male")).toBe(false);
    expect(genderMismatch("mixed", "female")).toBe(false);
    expect(genderMismatch("boys", null)).toBe(false);
  });
  it("labels", () => {
    expect(floorLabel(0)).toBe("Ground floor");
    expect(floorLabel(2)).toBe("Floor 2");
    expect(bedLabel({ hostel_name: "Everest", room_no: "101", bed_no: "2", floor: 1 })).toBe(
      "Everest · Room 101 · Bed 2 (Floor 1)",
    );
  });
  it("input checks", () => {
    expect(
      allocateSchema.safeParse({ bedId: BED, startDate: "2026-11-27", feeBsYear: 2083, feeBsMonth: 8 })
        .success,
    ).toBe(true);
    expect(
      allocateSchema.safeParse({ bedId: BED, startDate: "27/11", feeBsYear: 2083, feeBsMonth: 13 })
        .success,
    ).toBe(false);
    expect(wardenSchema.safeParse({}).success).toBe(false);
    expect(wardenSchema.safeParse({ employeeId: BED, userId: BED }).success).toBe(false);
  });
});

describe("hostel API", () => {
  it("allocate: Owner reaches the database with the actor and every field", async () => {
    const route = await import("@/app/api/v1/students/[id]/hostel/route");
    state.answer.hostel_allocate = { id: "a1", unchanged: false };
    const response = await route.POST(
      post(`/api/v1/students/${STUDENT}/hostel`, {
        bedId: BED,
        startDate: "2026-11-27",
        feeBsYear: 2083,
        feeBsMonth: 8,
      }),
      context(STUDENT),
    );
    expect(response.status).toBe(200);
    expect(state.calls[0]).toMatchObject({
      fn: "hostel_allocate",
      args: {
        p_student: STUDENT,
        p_bed: BED,
        p_start_date: "2026-11-27",
        p_fee_bs_year: 2083,
        p_fee_bs_month: 8,
        p_confirm_gender: false,
        p_ip: "10.6.6.6",
      },
    });
  });
  it("allocate: Accountant and Teacher are refused before the database", async () => {
    const route = await import("@/app/api/v1/students/[id]/hostel/route");
    for (const role of ["accountant", "teacher"]) {
      state.roles = [role];
      const response = await route.POST(
        post(`/api/v1/students/${STUDENT}/hostel`, {
          bedId: BED,
          startDate: "2026-11-27",
          feeBsYear: 2083,
          feeBsMonth: 8,
        }),
        context(STUDENT),
      );
      expect(response.status).toBe(403);
    }
    expect(state.calls).toHaveLength(0);
  });
  it("refusals: GENDER_MISMATCH and BED_TAKEN are 409 with the code", async () => {
    const route = await import("@/app/api/v1/students/[id]/hostel/route");
    for (const code of ["GENDER_MISMATCH", "BED_TAKEN"]) {
      state.error = { code: "P0001", message: `${code}: fake refusal text` };
      const response = await route.POST(
        post(`/api/v1/students/${STUDENT}/hostel`, {
          bedId: BED,
          startDate: "2026-11-27",
          feeBsYear: 2083,
          feeBsMonth: 8,
        }),
        context(STUDENT),
      );
      const body = await response.json();
      expect(response.status).toBe(409);
      expect(body.error.details).toEqual([{ path: "code", issue: code }]);
      expect(body.error.message).toBe("Fake refusal text.");
    }
  });
  it("a plain teacher reaches the read, and the database's 42501 becomes 403", async () => {
    const route = await import("@/app/api/v1/hostel-occupancy/route");
    state.roles = ["teacher"];
    state.error = { code: "42501", message: "not allowed for your role" };
    const response = await route.GET(get("/api/v1/hostel-occupancy"));
    expect(response.status).toBe(403);
    expect(state.calls[0]?.fn).toBe("hostel_occupancy");
  });
  it("occupancy: filters go to the database; options=1 answers vacant beds as options", async () => {
    const route = await import("@/app/api/v1/hostel-occupancy/route");
    state.answer.hostel_occupancy = {
      total: 1,
      occupied: 0,
      vacant: 1,
      rows: [{ bed_id: BED, hostel_name: "Everest", room_no: "101", bed_no: "1", floor: 1 }],
    };
    await route.GET(get(`/api/v1/hostel-occupancy?hostelId=${BED}&floor=1&vacant=1&q=10&page=2`));
    expect(state.calls[0]?.args).toMatchObject({
      p_hostel: BED,
      p_floor: 1,
      p_vacant_only: true,
      p_q: "10",
      p_limit: 50,
      p_offset: 50,
    });
    const options = await (await route.GET(get("/api/v1/hostel-occupancy?options=1&q=1"))).json();
    expect(state.calls[1]?.args).toMatchObject({ p_vacant_only: true, p_limit: 20, p_offset: 0 });
    expect(options.data.rows).toEqual([
      { value: BED, label: "Everest · Room 101 · Bed 1 (Floor 1)" },
    ]);
  });
  it("vacate: Owner / Manager only, the date is required", async () => {
    const route = await import("@/app/api/v1/students/[id]/hostel/vacate/route");
    state.roles = ["manager"];
    expect(
      (await route.POST(post(`/api/v1/students/${STUDENT}/hostel/vacate`, {}), context(STUDENT)))
        .status,
    ).toBe(422);
    state.answer.hostel_vacate = { id: "a1" };
    const ok = await route.POST(
      post(`/api/v1/students/${STUDENT}/hostel/vacate`, { endDate: "2026-11-30" }),
      context(STUDENT),
    );
    expect(ok.status).toBe(200);
    expect(state.calls.at(-1)).toMatchObject({
      fn: "hostel_vacate",
      args: { p_student: STUDENT, p_end_date: "2026-11-30" },
    });
    state.roles = ["accountant"];
    expect(
      (
        await route.POST(
          post(`/api/v1/students/${STUDENT}/hostel/vacate`, { endDate: "2026-11-30" }),
          context(STUDENT),
        )
      ).status,
    ).toBe(403);
  });
});
