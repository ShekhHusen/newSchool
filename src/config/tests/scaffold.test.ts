import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

// Guards for project-wide choices that must not drift (D-002, D-010).
const readJson = (path: string) => JSON.parse(readFileSync(path, "utf8"));
const pkg = readJson("package.json");
const tsconfig = readJson("tsconfig.json");

describe("scaffold guards", () => {
  it("keeps Tailwind CSS on 3.4 (D-010)", () => {
    expect(pkg.devDependencies.tailwindcss).toMatch(/^~3\.4\./);
  });

  it("keeps TypeScript strict mode on (D-002)", () => {
    expect(tsconfig.compilerOptions.strict).toBe(true);
  });

  it("targets Chrome 109 for old Windows 7 PCs (D-010)", () => {
    expect(pkg.browserslist).toContain("chrome >= 109");
  });
});
