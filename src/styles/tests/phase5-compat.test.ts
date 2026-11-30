import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

/*
 * T5.4: Chrome 109 / old Windows 7 PCs and small phones (AGENT.md compatibility rules).
 * Phase 5 screens and modules must not use JS or CSS newer than Chrome 109 and must not
 * hard-code colours or fonts. (The real-device check is the owner's, see the HANDOFF note.)
 */
const ROOTS = [
  "src/modules/sms",
  "src/modules/portal",
  "src/app/(portal)",
  "src/app/(app)/admin/sms",
  "src/app/(app)/admin/portal",
  "src/app/(app)/communication",
  "src/app/(app)/dev/sms-outbox",
  "src/app/(app)/money-in/reminders",
  "src/components/results",
];

function files(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return name === "tests" ? [] : files(path);
    return /\.(ts|tsx|css)$/.test(name) ? [path] : [];
  });
}

const FORBIDDEN: [string, RegExp][] = [
  ["Object.groupBy", /Object\.groupBy|Map\.groupBy/],
  ["toSorted / toReversed / toSpliced / with()", /\.(toSorted|toReversed|toSpliced)\(/],
  ["Promise.withResolvers", /Promise\.withResolvers/],
  ["Array.fromAsync", /Array\.fromAsync/],
  ["structuredClone in the browser", /structuredClone\(/],
  [":has()", /:has\(/],
  ["container queries", /@container|\bcontainer-type\b|\b@\[/],
  ["color-mix / oklch", /color-mix\(|oklch\(/],
  ["subgrid", /\bsubgrid\b/],
  ["hex colour", /#[0-9a-fA-F]{3,8}\b(?![\w-])/],
];

describe("Phase 5 code works in Chrome 109 and uses only the theme", () => {
  const all = ROOTS.flatMap(files);
  it("finds the Phase 5 files", () => {
    expect(all.length).toBeGreaterThan(30);
  });
  it.each(FORBIDDEN)("no %s", (_label, pattern) => {
    const hits = all.filter((path) => pattern.test(readFileSync(path, "utf8")));
    expect(hits).toEqual([]);
  });
  it("portal pages are phone first: one column, no fixed widths over a phone screen", () => {
    const portal = files("src/app/(portal)")
      .map((path) => readFileSync(path, "utf8"))
      .join("\n");
    expect(portal).not.toMatch(/\bw-\[(\d{4,}|[4-9]\d\d)px\]|\bmin-w-\[(\d{4,}|[4-9]\d\d)px\]/);
    expect(portal).toContain("max-w-3xl");
  });
});
