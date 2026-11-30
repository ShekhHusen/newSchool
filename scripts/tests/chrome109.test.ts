import { existsSync, readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

// T1.21 / AGENT.md §5: the school's old PCs run Chrome 109. This static check scans our
// source (and, when `pnpm build` has run, the built CSS) for CSS and JS features newer
// than Chrome 109. It does not replace opening the app in Chrome 109 on a real PC.

/** Forward slashes on every OS, so "/tests/" filters work on Windows too (D-149, B1). */
const toPosix = (path: string) => path.replace(/\\/g, "/");

function files(dir: string, pattern: RegExp): string[] {
  if (!existsSync(dir)) return [];
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return files(path, pattern);
    return pattern.test(name) ? [toPosix(path)] : [];
  });
}

const SOURCE = files("src", /\.(ts|tsx|css)$/).filter((path) => !path.includes("/tests/"));
const BUILT_CSS = files(".next/static/css", /\.css$/);
const BUILT_JS = files(".next/static/chunks", /\.js$/);
/** Served as they are, never built: the service worker and the offline page's CSS (D-149). */
const PUBLIC_CSS = files("public", /\.css$/);
const PUBLIC_JS = files("public", /\.js$/);

/** CSS features Chrome 109 lacks or that AGENT.md §5 rules out. */
const CSS_BANNED: [string, RegExp][] = [
  [":has()", /:has\(/],
  ["container queries", /@container\b|container-type\s*:/],
  ["color-mix()", /color-mix\(/],
  ["oklch()", /oklch\(/],
  ["subgrid", /\bsubgrid\b/],
];
const JS_BANNED: [string, RegExp][] = [
  ["Object.groupBy", /Object\.groupBy\(/],
  ["Map.groupBy", /Map\.groupBy\(/],
  ["Array.prototype.toSorted", /\.toSorted\(/],
  ["Array.prototype.toReversed", /\.toReversed\(/],
  ["Array.prototype.toSpliced", /\.toSpliced\(/],
  ["Array.prototype.with", /\.with\(\s*\d/],
  ["Promise.withResolvers", /Promise\.withResolvers\(/],
  ["Array.fromAsync", /Array\.fromAsync\(/],
  [
    "Set methods (intersection, difference…)",
    /\.(intersection|symmetricDifference|isSubsetOf|isSupersetOf|isDisjointFrom)\(/,
  ],
  ["String.prototype.isWellFormed", /\.isWellFormed\(/],
];

function offenders(paths: string[], rules: [string, RegExp][]) {
  const found: string[] = [];
  for (const path of paths) {
    const text = readFileSync(path, "utf8");
    for (const [name, rule] of rules) if (rule.test(text)) found.push(`${path}: ${name}`);
  }
  return found;
}

describe("Chrome 109 compatibility (static scan)", () => {
  it("scans real source files with forward-slash paths and leaves out only test files", () => {
    expect(SOURCE.length).toBeGreaterThan(100);
    expect(SOURCE.every((path) => !path.includes("\\"))).toBe(true);
    expect(SOURCE.some((path) => path.includes("/tests/"))).toBe(false);
    expect(SOURCE).toContain("src/styles/globals.css");
  });

  it("source CSS and class names avoid newer CSS", () => {
    expect(offenders(SOURCE, CSS_BANNED)).toEqual([]);
  });

  it("public files (offline.css, sw.js) avoid newer CSS and JS", () => {
    expect(PUBLIC_CSS).toContain("public/offline.css");
    expect(PUBLIC_JS).toContain("public/sw.js");
    expect(offenders(PUBLIC_CSS, CSS_BANNED)).toEqual([]);
    expect(offenders(PUBLIC_JS, JS_BANNED)).toEqual([]);
  });

  it("source code avoids JS APIs newer than Chrome 109", () => {
    const code = SOURCE.filter((path) => !path.endsWith(".css"));
    expect(offenders(code, JS_BANNED)).toEqual([]);
  });

  it("no native CSS nesting in our stylesheets", () => {
    const css = SOURCE.filter((path) => path.endsWith(".css"));
    // A selector block opened inside another block (`a { b { … } }`), outside @media/@supports/@layer.
    const nested = css.filter((path) =>
      /\{[^{}]*\n\s*[.#&:a-z][^{};]*\{/i.test(
        readFileSync(path, "utf8").replace(
          /@(media|supports|layer|tailwind|font-face)[^{]*\{/g,
          "",
        ),
      ),
    );
    expect(nested).toEqual([]);
  });

  it("built CSS (after pnpm build) avoids newer CSS", () => {
    expect(offenders(BUILT_CSS, CSS_BANNED)).toEqual([]);
  });

  it("built JS (after pnpm build, dependencies included) avoids JS APIs newer than Chrome 109", () => {
    const unique = JS_BANNED.filter(([name]) => !name.includes(".with") && !name.startsWith("Set"));
    expect(offenders(BUILT_JS, unique)).toEqual([]);
  });

  it("the build targets Chrome 109 and Tailwind stays on v3.4", () => {
    const pkg = JSON.parse(readFileSync("package.json", "utf8")) as {
      browserslist: string[];
      devDependencies: Record<string, string>;
    };
    expect(pkg.browserslist).toContain("chrome >= 109");
    expect(pkg.devDependencies.tailwindcss).toMatch(/^~3\.4\./);
  });
});
