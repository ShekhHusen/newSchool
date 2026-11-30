import { describe, expect, it } from "vitest";
import {
  isEmailIdentifier,
  isPlaceholderEmail,
  lockKey,
  normalizeIdentifier,
  placeholderEmail,
  safeNextPath,
} from "../identifier";

describe("identifier (ARCHITECTURE §19)", () => {
  it("lowercases and trims", () => {
    expect(normalizeIdentifier("  Teacher ")).toBe("teacher");
    expect(normalizeIdentifier("Owner@Demo.School")).toBe("owner@demo.school");
  });

  it("treats input with @ as an email", () => {
    expect(isEmailIdentifier("owner@demo.school")).toBe(true);
    expect(isEmailIdentifier("owner")).toBe(false);
  });

  it("uses one lock key per account for username and email", () => {
    expect(lockKey("u1", "owner")).toBe("user:u1");
    expect(lockKey("u1", "owner@demo.school")).toBe("user:u1");
    expect(lockKey(null, " NoBody ")).toBe("id:nobody");
  });
});

describe("placeholder email (D-074)", () => {
  const school = "d0000000-0000-4000-8000-000000000001";

  it("has the fixed format on a domain that never receives mail", () => {
    expect(placeholderEmail("Ram.Thapa", school)).toBe(
      "ram.thapa.d00000000000@no-email.schoolflow.invalid",
    );
  });

  it("keeps the local part within 64 characters for the longest username", () => {
    const email = placeholderEmail(`a${"b".repeat(49)}`, school);
    expect(email.split("@")[0]!.length).toBeLessThanOrEqual(64);
  });

  it("differs between schools", () => {
    expect(placeholderEmail("ram", school)).not.toBe(
      placeholderEmail("ram", "e0000000-0000-4000-8000-000000000001"),
    );
  });

  it("refuses bad usernames and school ids", () => {
    expect(() => placeholderEmail("a", school)).toThrow(/Username/);
    expect(() => placeholderEmail("ram sharma", school)).toThrow(/Username/);
    expect(() => placeholderEmail("ram", "not-a-uuid")).toThrow(/School/);
  });

  it("is recognised, real emails are not", () => {
    expect(isPlaceholderEmail(placeholderEmail("ram", school))).toBe(true);
    expect(isPlaceholderEmail("owner@demo.school")).toBe(false);
    expect(isPlaceholderEmail(null)).toBe(false);
  });
});

describe("safeNextPath (no open redirect)", () => {
  it.each([
    ["/people/students", "/people/students"],
    [null, "/"],
    ["https://evil.test", "/"],
    ["//evil.test", "/"],
    ["/\\evil.test", "/"],
    ["/login", "/"],
    ["/api/v1/me", "/"],
  ])("%s -> %s", (input, expected) => {
    expect(safeNextPath(input)).toBe(expected);
  });
});
