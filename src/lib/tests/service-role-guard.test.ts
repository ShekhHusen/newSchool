import { readFileSync } from "node:fs";
import { ESLint } from "eslint";
import { beforeAll, describe, expect, it } from "vitest";

// Proves the lint rules that keep the service-role key out of client code (T0.2).
const eslint = new ESLint();

async function ruleIdsFor(code: string, filePath: string) {
  const [result] = await eslint.lintText(code, { filePath });
  return (result?.messages ?? []).map((message) => message.ruleId);
}

const importAdmin =
  'import { createAdminSupabase } from "@/lib/supabase/admin";\nexport const a = createAdminSupabase;\n';

describe("service-role key guard", () => {
  // The first lint run loads the whole Next.js config, which is slow.
  beforeAll(() => ruleIdsFor("", "src/warm-up.ts"), 60_000);

  it("blocks the admin client in a client component", async () => {
    const code = `"use client";\n${importAdmin}`;
    expect(await ruleIdsFor(code, "src/components/ui/example.tsx")).toContain(
      "no-restricted-imports",
    );
  });

  it("blocks the admin client through a relative path", async () => {
    const code =
      'import { createAdminSupabase } from "../../lib/supabase/admin";\nexport const a = createAdminSupabase;\n';
    expect(await ruleIdsFor(code, "src/modules/students/components/form.tsx")).toContain(
      "no-restricted-imports",
    );
  });

  it("blocks reading the key outside admin.ts", async () => {
    const code = "export const key = process.env.SUPABASE_SERVICE_ROLE_KEY;\n";
    expect(await ruleIdsFor(code, "src/lib/format.ts")).toContain("no-restricted-syntax");
  });

  it("allows the admin client in a route handler and module server code", async () => {
    expect(await ruleIdsFor(importAdmin, "src/app/api/v1/users/route.ts")).not.toContain(
      "no-restricted-imports",
    );
    expect(await ruleIdsFor(importAdmin, "src/modules/users/server/create-user.ts")).not.toContain(
      "no-restricted-imports",
    );
  });

  it("never exposes the key with a NEXT_PUBLIC_ prefix", () => {
    expect(readFileSync(".env.example", "utf8")).not.toMatch(/NEXT_PUBLIC_\w*SERVICE_ROLE/);
  });
});
