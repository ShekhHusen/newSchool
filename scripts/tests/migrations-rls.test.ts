import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

// SECURITY §3: RLS on every table, no exceptions. This static check runs in `pnpm test`;
// supabase/tests/rls_platform.sql proves the same against a real database.
const dir = "supabase/migrations";
const sql = readdirSync(dir)
  .filter((name) => name.endsWith(".sql"))
  .map((name) => readFileSync(join(dir, name), "utf8"))
  .join("\n")
  .toLowerCase();

const created = [...sql.matchAll(/create table (?:if not exists )?public\.(\w+)/g)].map(
  (match) => match[1],
);

describe("migrations", () => {
  it("create the T1.1 platform tables", () => {
    expect(created).toEqual(
      expect.arrayContaining([
        "schools",
        "profiles",
        "user_roles",
        "audit_logs",
        "academic_years",
        "fiscal_years",
      ]),
    );
  });

  it.each(created)("enable row level security on %s", (table) => {
    expect(sql).toContain(`alter table public.${table} enable row level security`);
  });

  it("never disable row level security", () => {
    expect(sql).not.toMatch(/disable row level security/);
  });

  it("keep audit_logs insert-only with a trigger for every role", () => {
    expect(sql).toMatch(/before update or delete on public\.audit_logs/);
    expect(sql).toMatch(/before truncate on public\.audit_logs/);
  });

  it("close new functions to anon and authenticated by default (D-072)", () => {
    expect(sql).toMatch(
      /alter default privileges for role postgres in schema public\s+revoke execute on functions from anon, authenticated/,
    );
  });
});
