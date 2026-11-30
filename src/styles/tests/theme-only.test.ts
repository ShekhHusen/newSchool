import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

// D-031: colours, the font and font sizes live only in src/styles/theme.css.
const THEME_FILE = join("src", "styles", "theme.css");

function sourceFiles(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return name === "tests" ? [] : sourceFiles(path);
    return /\.(tsx?|css)$/.test(name) && path !== THEME_FILE ? [path] : [];
  });
}

const FORBIDDEN: [label: string, pattern: RegExp][] = [
  ["hex colour", /#(?:[0-9a-fA-F]{8}|[0-9a-fA-F]{6}|[0-9a-fA-F]{3,4})\b/],
  ["rgb/hsl colour", /\b(?:rgba?|hsla?)\(/],
  [
    "named colour",
    /\b(?:white|black|red|green|blue|yellow|orange|amber|gray|grey)\b(?=\s*[;"'`)])/,
  ],
  ["arbitrary Tailwind value", /\b[a-z-]+-\[(?:#|rgb|hsl|\d+px)/],
  ["font-family other than the token", /font-family\s*:(?!\s*var\(--font-ui\))/],
  ["font name", /\b(?:Inter|Arial|Roboto|Helvetica|Segoe UI|Noto|Times New Roman|monospace)\b/],
  ["pixel font size", /font-size\s*:\s*\d+px/],
];

const files = [...sourceFiles("src"), "tailwind.config.ts"];

describe("theme tokens only (D-031)", () => {
  it("scans the source tree", () => {
    expect(files.length).toBeGreaterThan(5);
  });

  it.each(FORBIDDEN)("no %s outside theme.css", (_label, pattern) => {
    const offenders = files.filter((file) => pattern.test(readFileSync(file, "utf8")));
    expect(offenders).toEqual([]);
  });

  it("theme.css has three colour hues and one literal (white)", () => {
    const theme = readFileSync(THEME_FILE, "utf8");
    const hues = theme.match(/--[a-z]+-h:(?=\s*\d+;)/g) ?? []; // hue numbers, not sizes like --row-h
    expect(hues.sort()).toEqual(["--alert-h:", "--neutral-h:", "--primary-h:"]);
    expect(theme.match(/#[0-9a-fA-F]{3,8}\b/g)).toEqual(["#fff"]);
    expect(theme.match(/font-family:/g)).toHaveLength(1);
  });

  it("the guard catches a planted violation", () => {
    const sample = 'const x = "text-[#ff0000]"; const y = "font-family: Arial";';
    expect(FORBIDDEN.some(([, pattern]) => pattern.test(sample))).toBe(true);
  });
});
