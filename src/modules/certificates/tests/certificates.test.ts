import { NextRequest } from "next/server";
import { describe, expect, it, vi } from "vitest";
import { canOpenPath } from "@/config/modules";
import { tcExtraSchema, voidSchema } from "../schemas";

const me = vi.hoisted(() => ({ roles: ["teacher"] as string[] }));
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

const ID = "6f1f6c3e-0000-4000-8000-000000000001";
const post = (url: string, body: unknown) =>
  new NextRequest(`http://localhost${url}`, { method: "POST", body: JSON.stringify(body) });
const tcBody = {
  student_id: ID,
  issued_on: "2026-11-26",
  date_of_leaving: "2026-11-26",
  reason: "Moved",
  confirm: "S-1",
};

describe("T3.7 certificates", () => {
  it.each([["teacher"], ["accountant"]])("%s gets 403 on every certificate route", async (role) => {
    me.roles = [role];
    const list = await import("@/app/api/v1/certificates/route");
    const tc = await import("@/app/api/v1/certificates/tc/route");
    const voidRoute = await import("@/app/api/v1/certificates/[id]/void/route");
    const responses = await Promise.all([
      list.GET(new NextRequest("http://localhost/api/v1/certificates")),
      list.POST(post("/api/v1/certificates", { student_id: ID, issued_on: "2026-11-26" })),
      tc.POST(post("/api/v1/certificates/tc", tcBody)),
      voidRoute.POST(post(`/api/v1/certificates/${ID}/void`, { reason: "typo" }), {
        params: Promise.resolve({ id: ID }),
      }),
    ]);
    expect(responses.map((response) => response.status)).toEqual([403, 403, 403, 403]);
  });

  it("Manager cannot issue a TC or void (Owner only)", async () => {
    me.roles = ["manager"];
    const tc = await import("@/app/api/v1/certificates/tc/route");
    const voidRoute = await import("@/app/api/v1/certificates/[id]/void/route");
    expect((await tc.POST(post("/api/v1/certificates/tc", tcBody))).status).toBe(403);
    expect(
      (
        await voidRoute.POST(post(`/api/v1/certificates/${ID}/void`, { reason: "typo" }), {
          params: Promise.resolve({ id: ID }),
        })
      ).status,
    ).toBe(403);
  });

  it("the TC dues lookup is Owner and Manager only", async () => {
    me.roles = ["teacher"];
    const dues = await import("@/app/api/v1/certificates/tc/dues/route");
    expect((await dues.GET(new NextRequest(`http://localhost/api/v1/certificates/tc/dues?studentId=${ID}`))).status).toBe(403);
  });

  it("TC needs the typed confirmation and a reason", () => {
    expect(tcExtraSchema.safeParse({ ...tcBody, confirm: "" }).success).toBe(false);
    expect(tcExtraSchema.safeParse({ ...tcBody, reason: "x" }).success).toBe(false);
    expect(voidSchema.safeParse({ reason: "" }).success).toBe(false);
    expect(tcExtraSchema.parse(tcBody).issue_anyway).toBe(false);
  });

  it("pages and prints are Owner and Manager only", () => {
    for (const path of ["/academics/certificates", `/academics/certificates/${ID}`]) {
      expect(canOpenPath(path, ["teacher"]), path).toBe(false);
      expect(canOpenPath(path, ["accountant"]), path).toBe(false);
      expect(canOpenPath(path, ["manager"]), path).toBe(true);
    }
  });
});
