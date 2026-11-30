import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

// Hosted Supabase gives an Owner (or anyone with an authenticator) no school unless the
// token is at aal2 (T7.4, D-142). A DB test token without "aal" passes nowhere, so every
// token a test builds must say its "aal". The two-factor gate tests set aal1 / aal2 per
// check and are left to themselves.
const dir = "supabase/tests";
const ownAal = new Set(["two_factor.sql", "bootstrap_school.sql"]);

const files = [
  ...readdirSync(dir).filter((name) => name.endsWith(".sql")),
  ...readdirSync(join(dir, "perf"))
    .filter((name) => name.endsWith(".sql"))
    .map((name) => `perf/${name}`),
].filter((name) => !ownAal.has(name));

type Token = { file: string; line: number; text: string };

function tokensOf(file: string): Token[] {
  const lines = readFileSync(join(dir, file), "utf8").split(/\r?\n/);
  const found: Token[] = [];
  lines.forEach((text, index) => {
    // json_build_object('sub', ...) / jsonb_build_object('sub', ...): the claims object.
    for (const match of text.matchAll(/jsonb?_build_object\(\s*'sub'[^()]*\)/g)) {
      found.push({ file, line: index + 1, text: match[0] });
    }
    // A literal token such as '{"sub":"...","role":"authenticated"}'.
    for (const match of text.matchAll(/'\{[^']*"sub"[^']*\}'/g)) {
      found.push({ file, line: index + 1, text: match[0] });
    }
  });
  return found;
}

const tokens = files.flatMap(tokensOf);

describe("DB test tokens", () => {
  it("are found (the scan is not empty)", () => {
    expect(tokens.length).toBeGreaterThan(70);
  });

  it("all say their aal", () => {
    const missing = tokens
      .filter((t) => !/'aal'|"aal"/.test(t.text))
      .map((t) => `${t.file}:${t.line} ${t.text}`);
    expect(missing).toEqual([]);
  });

  it("never make a login with a real demo email (it exists on the hosted project)", () => {
    const demo = /insert into auth\.users[^;]*'(owner|manager|accountant|teacher)@demo\.school'/i;
    const clashes = [...files, "two_factor.sql", "bootstrap_school.sql"].filter((file) =>
      demo.test(readFileSync(join(dir, file), "utf8")),
    );
    expect(clashes).toEqual([]);
  });

  it("the local auth shim does not default a token to aal2", () => {
    const shim = readFileSync(join(dir, "support/local-auth-shim.sql"), "utf8");
    const jwt = shim.match(/create or replace function auth\.jwt\(\)[\s\S]*?\$\$;/)?.[0] ?? "";
    expect(jwt).not.toBe("");
    expect(jwt).not.toMatch(/aal/);
  });
});
