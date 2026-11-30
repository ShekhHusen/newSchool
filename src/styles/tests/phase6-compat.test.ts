import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

/*
 * T6.6 (D-138): Phase 6 code (hostel, night roll call, mess and laundry, outpass and visits,
 * health room) works in Chrome 109, uses only the theme (no hex colours or fonts), is English
 * only, and every Phase 6 API route checks the signed-in user before the database (the
 * database checks the role and the hostel again). Real-device checks are the owner's.
 */
const ROOTS = [
  "src/modules/hostel",
  "src/modules/mess",
  "src/modules/outpass",
  "src/modules/health",
  "src/app/(app)/boarding",
  "src/app/(print)/boarding",
];
const API = [
  "hostels",
  "hostel-rooms",
  "hostel-beds",
  "hostel-wardens",
  "hostel-occupancy",
  "hostel-night",
  "mess-plans",
  "mess-students",
  "mess-menu",
  "laundry",
  "hostel-students",
  "outpasses",
  "guardian-visits",
  "health-visits",
  "health-staff",
  "health",
  "students/[id]/hostel",
  "students/[id]/mess",
  "students/[id]/health",
].map((dir) => `src/app/api/v1/${dir}`);

function files(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return name === "tests" ? [] : files(path);
    return /\.(ts|tsx|css)$/.test(name) ? [path] : [];
  });
}

const FORBIDDEN: [string, RegExp][] = [
  ["Object.groupBy", /Object\.groupBy|Map\.groupBy/],
  ["toSorted / toReversed / toSpliced", /\.(toSorted|toReversed|toSpliced)\(/],
  ["Promise.withResolvers", /Promise\.withResolvers/],
  ["Array.fromAsync", /Array\.fromAsync/],
  ["structuredClone", /structuredClone\(/],
  [":has()", /:has\(/],
  ["container queries", /@container|\bcontainer-type\b|\b@\[/],
  ["color-mix / oklch", /color-mix\(|oklch\(/],
  ["subgrid", /\bsubgrid\b/],
  ["hex colour", /#[0-9a-fA-F]{3,8}\b(?![\w-])/],
  ["font family", /font-family|fontFamily/],
  ["Devanagari (English-only UI)", /[ऀ-ॿ]/],
  ["dangerouslySetInnerHTML", /dangerouslySetInnerHTML/],
];

describe("Phase 6 code works in Chrome 109, uses only the theme, English only", () => {
  const all = [...ROOTS, ...API].flatMap(files);
  it("finds the Phase 6 files", () => {
    expect(all.length).toBeGreaterThan(60);
  });
  it.each(FORBIDDEN)("no %s", (_label, pattern) => {
    expect(all.filter((path) => pattern.test(readFileSync(path, "utf8")))).toEqual([]);
  });
});

describe("Phase 6 API routes", () => {
  const routes = API.flatMap(files).filter((path) => path.endsWith("route.ts"));
  it("there are Phase 6 routes", () => {
    expect(routes.length).toBeGreaterThan(25);
  });
  it("every handler checks the signed-in user first (requireRole) and never trusts an actor from the body", () => {
    const missing = routes.filter((path) => {
      const source = readFileSync(path, "utf8");
      const handlers = source.match(/export async function (GET|POST|PUT|PATCH|DELETE)/g) ?? [];
      const guarded = source.match(/requireRole\(request/g) ?? [];
      const delegated = /saveMaster|archiveMaster|deleteMaster/.test(source);
      return !delegated && guarded.length < handlers.length;
    });
    expect(missing).toEqual([]);
    const actorFromBody = routes.filter((path) => /p_actor:\s*body/.test(readFileSync(path, "utf8")));
    expect(actorFromBody).toEqual([]);
  });
  it("answers are never cached (no-store) on the health and night routes", () => {
    const sensitive = routes.filter((path) => /health|hostel-night/.test(path));
    expect(sensitive.length).toBeGreaterThan(5);
    expect(sensitive.filter((path) => !readFileSync(path, "utf8").includes("NO_STORE"))).toEqual([]);
  });
});
