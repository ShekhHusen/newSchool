import { existsSync, readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

/*
 * D-149 (B7): every API route handler checks who is calling before it does anything. A static
 * scan of src/app/api/**\/route.ts: each exported GET / POST / PUT / PATCH / DELETE must reach
 * a guard — directly or through the helpers it calls (followed across imports):
 *   staff  requireRole / requireApiUser (signed-in staff, role checked)
 *   portal sessionHash (the student / guardian portal session)
 *   secret cronRequestAuthorized / verifyWebhook (SMS worker and daily job (D-158), provider)
 *   dev    isDevelopment (404 in production)
 * A route that is not "staff" must be named below with its reason, so a new route without a
 * guard fails this test. The database still checks every role (D-072); this is the first line.
 */
import { BASE, OTHER, PUBLIC, type Kind } from "./api-route-lists";

const API = "src/app/api";
const posix = (path: string) => path.replace(/\\/g, "/");
function walk(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    return statSync(path).isDirectory() ? walk(path) : name === "route.ts" ? [posix(path)] : [];
  });
}

const virtual = new Map<string, string>();
const texts = new Map<string, string>();
function textOf(file: string): string {
  const fake = virtual.get(file);
  if (fake !== undefined) return fake;
  if (!texts.has(file)) texts.set(file, readFileSync(file, "utf8"));
  return texts.get(file)!;
}

function resolveModule(from: string, spec: string): string | null {
  let base: string;
  if (spec.startsWith("@/")) base = `src/${spec.slice(2)}`;
  else if (spec.startsWith(".")) base = posix(join(from.slice(0, from.lastIndexOf("/")), spec));
  else return null; // a package: not our code
  for (const candidate of [`${base}.ts`, `${base}.tsx`, `${base}/index.ts`]) {
    if (virtual.has(candidate) || existsSync(candidate)) return candidate;
  }
  return null;
}

/** Local name → [module file, exported name] for the value imports of a file. */
const importCache = new Map<string, Map<string, [string, string]>>();
function importsOf(file: string): Map<string, [string, string]> {
  if (!virtual.has(file) && importCache.has(file)) return importCache.get(file)!;
  const map = new Map<string, [string, string]>();
  if (!virtual.has(file)) importCache.set(file, map);
  for (const match of textOf(file).matchAll(/import\s+(type\s+)?\{([^}]*)\}\s+from\s+"([^"]+)"/g)) {
    if (match[1]) continue;
    const target = resolveModule(file, match[3]!);
    if (!target) continue;
    for (const part of match[2]!.split(",")) {
      const item = part.trim().replace(/^type\s+/, "");
      if (!item || part.trim().startsWith("type ")) continue;
      const [name, alias] = item.split(/\s+as\s+/);
      map.set((alias ?? name)!.trim(), [target, name!.trim()]);
    }
  }
  return map;
}

/** The top-level declaration of `name` in a file, up to the next top-level declaration. */
function definitionOf(file: string, name: string): string | null {
  const text = textOf(file);
  const start = new RegExp(`(^|\\n)(export\\s+)?(async\\s+)?(function\\s+${name}\\b|const\\s+${name}\\b)`).exec(text);
  if (!start) return null;
  const from = start.index + start[1]!.length;
  const next = /\n(export |async function |function |const |type |interface |class )/g;
  next.lastIndex = from + 1;
  const end = next.exec(text);
  return text.slice(from, end ? end.index : text.length);
}

const KEYWORDS = new Set(["if", "for", "while", "switch", "return", "function", "catch", "typeof", "await", "new"]);
function callsIn(segment: string): Set<string> {
  const names = new Set<string>();
  for (const match of segment.matchAll(/\b([A-Za-z_$][\w$]*)\s*(?:<[^<>()]*>)?\s*\(/g)) names.add(match[1]!);
  for (const match of segment.matchAll(/\b([A-Za-z_$][\w$]*)\.(?:GET|POST|PUT|PATCH|DELETE)\b/g)) names.add(match[1]!);
  for (const match of segment.matchAll(/=\s*([A-Za-z_$][\w$]*)\s*;/g)) names.add(match[1]!);
  for (const keyword of KEYWORDS) names.delete(keyword);
  return names;
}

const memo = new Map<string, Set<Kind>>();
function kindsOf(file: string, name: string, depth = 0): Set<Kind> {
  if (BASE[name]) return new Set([BASE[name]]);
  const key = `${file}#${name}`;
  if (memo.has(key)) return memo.get(key)!;
  memo.set(key, new Set()); // cycles end here
  const found = new Set<Kind>();
  if (depth < 10) {
    const local = definitionOf(file, name);
    if (local) {
      for (const call of callsIn(local)) if (call !== name) kindsOf(file, call, depth + 1).forEach((k) => found.add(k));
    } else {
      const imported = importsOf(file).get(name);
      if (imported) kindsOf(imported[0], imported[1], depth + 1).forEach((k) => found.add(k));
    }
  }
  memo.set(key, found);
  return found;
}

/** Each exported handler of a route file and the guards it reaches. */
function handlers(file: string): { method: string; kinds: Set<Kind> }[] {
  const text = textOf(file);
  const starts = [...text.matchAll(/export\s+(?:async\s+function|const)\s+(GET|POST|PUT|PATCH|DELETE)\b/g)];
  return starts.map((match, index) => {
    const end = index + 1 < starts.length ? starts[index + 1]!.index : text.length;
    const segment = text.slice(match.index, end);
    const kinds = new Set<Kind>();
    for (const call of callsIn(segment)) kindsOf(file, call).forEach((k) => kinds.add(k));
    return { method: match[1]!, kinds };
  });
}

const routes = walk(API);
const relative = (file: string) => file.slice(API.length + 1);

describe("API route guards (D-149 B7)", () => {
  it("scans every route file", () => {
    expect(routes.length).toBeGreaterThan(300);
    expect(routes.every((file) => !file.includes("\\"))).toBe(true);
  });

  it("every staff route handler reaches requireRole or requireApiUser", () => {
    const missing = routes
      .filter((file) => !OTHER[relative(file)] && !PUBLIC[relative(file)])
      .flatMap((file) =>
        handlers(file)
          .filter((handler) => !handler.kinds.has("staff"))
          .map((handler) => `${relative(file)} ${handler.method}`),
      );
    expect(missing).toEqual([]);
  });

  it("portal, secret and development routes reach their own guard", () => {
    const wrong = Object.entries(OTHER).flatMap(([path, { kind }]) =>
      handlers(`${API}/${path}`)
        .filter((handler) => !handler.kinds.has(kind))
        .map((handler) => `${path} ${handler.method} (needs ${kind})`),
    );
    expect(wrong).toEqual([]);
  });

  it("every listed exception still exists and has handlers (no stale allow-list)", () => {
    for (const path of [...Object.keys(OTHER), ...Object.keys(PUBLIC)]) {
      expect(existsSync(`${API}/${path}`), path).toBe(true);
      expect(handlers(`${API}/${path}`).length, path).toBeGreaterThan(0);
    }
  });

  it("the scan catches a new route without a guard, and follows a guard through a helper", () => {
    virtual.set(
      "src/app/api/v1/zz-fake/route.ts",
      'import { NextResponse } from "next/server";\nexport async function GET() {\n  return NextResponse.json({ data: 1 });\n}\n',
    );
    virtual.set("src/modules/zz-fake/server/helper.ts", 'import { requireRole } from "@/modules/auth/server/require-role";\nexport async function guarded(request: Request) {\n  return requireRole(request as never, ["owner"]);\n}\n');
    virtual.set(
      "src/app/api/v1/zz-fake2/route.ts",
      'import { guarded } from "@/modules/zz-fake/server/helper";\nexport const POST = (request: Request) => guarded(request);\n',
    );
    expect(handlers("src/app/api/v1/zz-fake/route.ts")[0]!.kinds.has("staff")).toBe(false);
    expect(handlers("src/app/api/v1/zz-fake2/route.ts")[0]!.kinds.has("staff")).toBe(true);
    virtual.clear();
  });
});
