import { describe, expect, it } from "vitest";
import {
  decodeCursor,
  encodeCursor,
  keysetQuerySchema,
  offsetFor,
  offsetQuerySchema,
  pageCount,
} from "@/lib/paging";

describe("offset paging (D-047)", () => {
  it("defaults to page 1 of 50 rows", () => {
    expect(offsetQuerySchema.parse({})).toEqual({ page: 1, pageSize: 50 });
  });

  it("accepts 25, 50 and 100 only", () => {
    expect(offsetQuerySchema.parse({ page: "3", pageSize: "100" })).toEqual({
      page: 3,
      pageSize: 100,
    });
    for (const pageSize of ["10", "101", "0", "abc"]) {
      expect(offsetQuerySchema.safeParse({ pageSize }).success).toBe(false);
    }
    expect(offsetQuerySchema.safeParse({ page: "0" }).success).toBe(false);
  });

  it("counts pages and offsets", () => {
    expect(pageCount(5000, 50)).toBe(100);
    expect(pageCount(5001, 50)).toBe(101);
    expect(pageCount(0, 50)).toBe(1);
    expect(offsetFor(100, 50)).toBe(4950);
  });
});

describe("keyset paging", () => {
  it("caps the limit at 100", () => {
    expect(keysetQuerySchema.parse({})).toEqual({ limit: 50 });
    expect(keysetQuerySchema.safeParse({ limit: "101" }).success).toBe(false);
  });

  it("round-trips a (date, id) cursor as URL-safe text", () => {
    const cursor = { date: "2026-11-25", id: 4321 };
    const text = encodeCursor(cursor);
    expect(text).toMatch(/^[A-Za-z0-9_-]+$/);
    expect(decodeCursor(text)).toEqual(cursor);
  });

  it("rejects cursors it did not issue", () => {
    expect(decodeCursor("not-a-cursor")).toBeNull();
    expect(decodeCursor(encodeCursor({ date: "2026-11-25", id: 1 }).slice(0, -3))).toBeNull();
    expect(decodeCursor(btoa(JSON.stringify({ date: "yesterday", id: 1 })))).toBeNull();
  });
});
