import { describe, expect, it } from "vitest";
import { classList, fallbackConfirmLine, fallbackResultLine } from "../dues-fallback";

const one = [{ id: "1", name: "Class 1" }];
const many = Array.from({ length: 7 }, (_, index) => ({ id: String(index), name: `Class ${index + 1}` }));

describe("dues fallback wording (D-162)", () => {
  it("says nothing when no class falls back", () => {
    expect(fallbackConfirmLine([], "2083")).toBeNull();
    expect(fallbackResultLine([], "2083")).toBeNull();
  });

  it("names the count, the year and the classes in the confirmation", () => {
    expect(fallbackConfirmLine(one, "2083")).toBe(
      "1 class will use last year's fees (2083) because this year has no fee lines for them yet: Class 1. Run New-Year Setup to set this year's fees.",
    );
    expect(fallbackConfirmLine(many, "2083")).toContain("7 classes will use last year's fees (2083)");
  });

  it("shortens a long list", () => {
    expect(classList(many)).toBe("Class 1, Class 2, Class 3, Class 4, Class 5 and 2 more");
    expect(classList(many, 20)).toBe(many.map((item) => item.name).join(", "));
  });

  it("lists the classes in the result", () => {
    expect(fallbackResultLine(one, "2083")).toBe("Billed from last year's fees (2083): Class 1.");
    expect(fallbackResultLine(one, null)).toBe("Billed from last year's fees: Class 1.");
  });
});
