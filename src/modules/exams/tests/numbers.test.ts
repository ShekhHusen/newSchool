import { NextRequest } from "next/server";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { canOpenPath } from "@/config/modules";
import { formatSymbolNo } from "@/modules/grading/symbol";
import {
  cardPages,
  rollAutoSchema,
  rollSetSchema,
  symbolGenerateSchema,
  symbolSetSchema,
} from "../numbers";

const me = vi.hoisted(() => ({ roles: ["teacher"] as string[] }));
vi.mock("@/modules/auth/server/me", () => ({
  fetchMe: async () => ({
    userId: "u1",
    username: "teacher",
    fullName: "Fake Teacher",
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
const req = (url: string, body?: unknown) =>
  new NextRequest(`http://localhost${url}`, {
    method: body === undefined ? "GET" : "POST",
    body: body === undefined ? undefined : JSON.stringify(body),
  });
const ctx = { params: Promise.resolve({ id: ID }) };

describe("T3.3 API: Teacher and Accountant get 403 before any database call", () => {
  beforeEach(() => {
    me.roles = ["teacher"];
  });

  it.each([["teacher"], ["accountant"]])("%s is refused on every route", async (role) => {
    me.roles = [role];
    const rolls = await import("@/app/api/v1/roll-numbers/route");
    const auto = await import("@/app/api/v1/roll-numbers/auto-assign/route");
    const symbols = await import("@/app/api/v1/exams/[id]/symbols/route");
    const generate = await import("@/app/api/v1/exams/[id]/symbols/generate/route");
    const status = await import("@/app/api/v1/exams/[id]/status/route");
    const instructions = await import("@/app/api/v1/grading/admit-card-instructions/route");
    const responses = await Promise.all([
      rolls.GET(req(`/api/v1/roll-numbers?yearId=${ID}&classId=${ID}`)),
      rolls.PUT(req("/api/v1/roll-numbers", { yearId: ID, studentId: ID, rollNo: 1 })),
      auto.POST(req("/api/v1/roll-numbers/auto-assign", { yearId: ID, classId: ID, sectionId: null })),
      symbols.GET(req(`/api/v1/exams/${ID}/symbols`), ctx),
      symbols.PUT(req(`/api/v1/exams/${ID}/symbols`, { studentId: ID, symbolNo: "X1" }), ctx),
      generate.POST(req(`/api/v1/exams/${ID}/symbols/generate`, { mode: "all" }), ctx),
      status.POST(req(`/api/v1/exams/${ID}/status`, { status: "open" }), ctx),
      instructions.PUT(req("/api/v1/grading/admit-card-instructions", { text: "x" })),
    ]);
    expect(responses.map((response) => response.status)).toEqual(Array(8).fill(403));
  });

  it("pages: Teacher and Accountant cannot open roll numbers, symbols or admit cards", () => {
    for (const path of [
      "/academics/roll-numbers",
      `/academics/exams/${ID}/symbols`,
      `/academics/exams/${ID}/admit-cards`,
    ]) {
      expect(canOpenPath(path, ["teacher"]), path).toBe(false);
      expect(canOpenPath(path, ["accountant"]), path).toBe(false);
      expect(canOpenPath(path, ["manager"]), path).toBe(true);
    }
  });
});

describe("bodies", () => {
  it("roll: whole number 1-9999 or null to clear", () => {
    expect(rollSetSchema.safeParse({ yearId: ID, studentId: ID, rollNo: 0 }).success).toBe(false);
    expect(rollSetSchema.safeParse({ yearId: ID, studentId: ID, rollNo: 1.5 }).success).toBe(false);
    expect(rollSetSchema.parse({ yearId: ID, studentId: ID, rollNo: null }).rollNo).toBeNull();
    expect(rollAutoSchema.safeParse({ yearId: ID, classId: ID, sectionId: null }).success).toBe(true);
  });

  it("symbol: letters, digits, - or /; generate modes", () => {
    expect(symbolSetSchema.parse({ studentId: ID, symbolNo: " 08308-05/1 " }).symbolNo).toBe(
      "08308-05/1",
    );
    expect(symbolSetSchema.safeParse({ studentId: ID, symbolNo: "a b" }).success).toBe(false);
    expect(symbolSetSchema.safeParse({ studentId: ID, symbolNo: "x".repeat(31) }).success).toBe(
      false,
    );
    expect(symbolGenerateSchema.safeParse({ mode: "some" }).success).toBe(false);
  });
});

describe("admit card pages and symbol preview", () => {
  it("1 or 2 cards per A4 page", () => {
    expect(cardPages([1, 2, 3], 2)).toEqual([[1, 2], [3]]);
    expect(cardPages([1, 2, 3], 1)).toEqual([[1], [2], [3]]);
    expect(cardPages([], 2)).toEqual([]);
  });

  it("the preview keeps the last digits like the database (2083 -> 083, roll 1234 in 3 -> 234)", () => {
    const sample = { yearBs: 2083, month: 8, day: 5, classCode: "05", roll: 1234, serial: 1 };
    expect(formatSymbolNo([{ type: "year" }, { type: "roll", digits: 3 }], sample)).toBe("083234");
  });
});
