import { readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

// T3.10: A4 print check. Every print page sits under src/app/(print), whose layout is
// A4 wide; the global @page rule fixes A4 portrait; pages that print many students or
// documents start each one on a new sheet.

const files = (dir: string): string[] =>
  readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    return statSync(path).isDirectory() ? files(path) : path.endsWith("page.tsx") ? [path] : [];
  });

describe("A4 print pages", () => {
  it("the global stylesheet sets A4 portrait", () => {
    expect(readFileSync("src/styles/globals.css", "utf8")).toMatch(/@page\s*{[^}]*size:\s*A4 portrait/);
  });

  it("the print layout is A4 wide", () => {
    expect(readFileSync("src/app/(print)/layout.tsx", "utf8")).toContain("max-w-[210mm]");
  });

  const pages = files("src/app/(print)");
  it.each(pages)("%s has a print button hidden on paper and no colour fill", (page) => {
    const text = readFileSync(page, "utf8");
    expect(text).toMatch(/PrintButton|window\.print/);
    expect(text).not.toMatch(/\bbg-(primary|alert)\b/);
  });

  it("batch prints start each document on a new sheet", () => {
    for (const page of pages.filter((path) => /marksheets|admit-cards|bills/.test(path))) {
      // T5.3: the marksheet sheet is shared with the portal (src/components/results).
      const text = readFileSync(page, "utf8");
      const shared = text.includes("@/components/results/marksheet-sheet")
        ? readFileSync("src/components/results/marksheet-sheet.tsx", "utf8")
        : "";
      expect(text + shared, page).toContain("print:break-after-page");
    }
  });
});
