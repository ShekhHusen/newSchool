import { readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { MODULES } from "@/config/modules";
import { FOUNDER_READERS, FOUNDER_WRITERS } from "../schemas";

/*
 * D-159 (P2): founder names reach the Owner and the Accountant only. The database masks every
 * other path for the Manager (supabase/tests/founder_names.sql); these checks keep the API and
 * the menu on the same rule, so it is never enforced by the screen alone.
 */
function routeFiles(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    return statSync(path).isDirectory() ? routeFiles(path) : name === "route.ts" ? [path] : [];
  });
}

describe("founder roles (D-127, D-159)", () => {
  it("readers are the Owner and the Accountant, writers the Owner; never the Manager", () => {
    expect([...FOUNDER_READERS]).toEqual(["owner", "accountant"]);
    expect([...FOUNDER_WRITERS]).toEqual(["owner"]);
    expect(FOUNDER_READERS).not.toContain("manager");
    expect(FOUNDER_READERS).not.toContain("teacher");
  });

  it("every founders API handler is guarded by FOUNDER_READERS or the Owner-only writer", () => {
    const files = [
      ...routeFiles("src/app/api/v1/founders"),
      ...routeFiles("src/app/api/v1/founder-entries"),
    ];
    expect(files.length).toBeGreaterThanOrEqual(7);
    for (const file of files) {
      // A Windows checkout (core.autocrlf) has CRLF line endings; the handler regex expects LF.
      const text = readFileSync(file, "utf8").replace(/\r\n/g, "\n");
      const handlers = [
        ...text.matchAll(/export async function (GET|POST|PUT|PATCH|DELETE)\b[\s\S]*?\n}\n/g),
      ];
      expect(handlers.length, file).toBeGreaterThan(0);
      for (const [body, method] of handlers.map((m) => [m[0], m[1]] as const)) {
        const guarded =
          /requireRole\(request, FOUNDER_READERS\)/.test(body) ||
          /requireFounderWriter\(request/.test(body);
        expect(guarded, `${file} ${method}`).toBe(true);
      }
    }
  });

  it("the Founders and the Founders and Payments menu entries are Owner / Accountant only", () => {
    for (const key of ["founders", "founder_payments"]) {
      const entry = MODULES.find((item) => item.key === key);
      expect(entry, key).toBeDefined();
      expect([...(entry?.roles ?? [])].sort(), key).toEqual(["accountant", "owner"]);
    }
  });

  it("the founder statement page refuses other roles on the server", () => {
    const page = readFileSync("src/app/(app)/reports/founder-statement/page.tsx", "utf8");
    expect(page).toContain("FOUNDER_READERS");
  });

  it("the money migrations mask founder names for everyone but the Owner and the Accountant", () => {
    const sql = readFileSync(
      "supabase/migrations/20270114000000_founder_names_hidden_from_manager.sql",
      "utf8",
    );
    for (const fn of [
      "report_documents",
      "ledger_lines",
      "list_entries",
      "list_correction_requests",
      "day_book",
    ]) {
      expect(sql, fn).toMatch(new RegExp(`create (or replace )?function public\\.${fn}\\(`));
    }
    expect(sql).toContain("public.is_owner_or_accountant()");
  });
});
