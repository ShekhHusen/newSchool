import { describe, expect, it } from "vitest";
import { parseArgs, runBreakGlass, temporaryPassword } from "../break-glass.mjs";

/*
 * T7.4 (D-142) break-glass runbook script: it checks first and touches nothing when the
 * account is not an active Owner or without --yes; with --yes it removes the authenticators,
 * sets a temporary password and records the audited reset (DB part: two_factor.sql).
 */
type Call = [string, ...unknown[]];

function fakeDeps(options: { refuse?: string; factors?: number } = {}) {
  const calls: Call[] = [];
  return {
    calls,
    deps: {
      async check(args: { username: string }) {
        calls.push(["check", args.username]);
        if (options.refuse) throw new Error(options.refuse);
        return { userId: "u-1", username: args.username };
      },
      async listFactors(userId: string) {
        calls.push(["listFactors", userId]);
        return Array.from({ length: options.factors ?? 1 }, (_, index) => ({ id: `f-${index}` }));
      },
      async deleteFactor(userId: string, id: string) {
        calls.push(["deleteFactor", userId, id]);
      },
      async setPassword(userId: string, password: string) {
        calls.push(["setPassword", userId, password]);
      },
      async record(_args: unknown, removed: number) {
        calls.push(["record", removed]);
        return { unlocked: true };
      },
      password: () => "Kp7x-Qm2c-Hr9t-Wd4n",
    },
  };
}

const ARGS = { username: "owner", reference: "TICKET-42", reason: "Owner lost the phone; second Owner abroad.", yes: true };

describe("break-glass script", () => {
  it("needs a username, a reference and a reason", () => {
    expect(parseArgs([]).problems).toHaveLength(3);
    const { args, problems } = parseArgs(["--username", " Owner ", "--reference", "T-1", "--reason", "lost the phone", "--yes"]);
    expect(problems).toEqual([]);
    expect(args).toEqual({ username: "owner", reference: "T-1", reason: "lost the phone", yes: true });
  });

  it("without --yes only checks: nothing in Auth is touched", async () => {
    const { deps, calls } = fakeDeps();
    const result = await runBreakGlass(deps, { ...ARGS, yes: false });
    expect(result.done).toBe(false);
    expect(calls).toEqual([["check", "owner"]]);
  });

  it("a refused account (not an active Owner) stops before Auth is touched", async () => {
    const { deps, calls } = fakeDeps({ refuse: "break-glass is only for an active Owner account" });
    await expect(runBreakGlass(deps, ARGS)).rejects.toThrow("active Owner");
    expect(calls).toEqual([["check", "owner"]]);
  });

  it("with --yes: check, remove every authenticator, temporary password, then the audited record", async () => {
    const { deps, calls } = fakeDeps({ factors: 2 });
    const result = await runBreakGlass(deps, ARGS);
    expect(calls.map((call) => call[0])).toEqual(["check", "listFactors", "deleteFactor", "deleteFactor", "setPassword", "record"]);
    expect(calls.at(-1)).toEqual(["record", 2]);
    expect(result).toMatchObject({ done: true, removedFactors: 2, unlocked: true, password: "Kp7x-Qm2c-Hr9t-Wd4n" });
  });

  it("temporary passwords: 16 random characters in 4 groups, no look-alike characters", () => {
    const seen = new Set<string>();
    for (let index = 0; index < 200; index += 1) {
      const password = temporaryPassword();
      expect(password).toMatch(/^[A-Za-z2-9]{4}(-[A-Za-z2-9]{4}){3}$/);
      expect(password).not.toMatch(/[0O1lI]/);
      seen.add(password);
    }
    expect(seen.size).toBe(200);
  });

  it("the service-role key is read from the maintainer's environment, never from the repo", async () => {
    const { readFileSync } = await import("node:fs");
    const source = readFileSync("scripts/break-glass.mjs", "utf8");
    expect(source).toContain("process.env");
    expect(source).not.toMatch(/eyJ[A-Za-z0-9_-]{20,}/); // no JWT-looking key
    expect(source).not.toContain("--env-file");
  });
});

describe("client bundle secret scan (check:secrets)", () => {
  it("finds a server-only name, its value and a service_role token claim; passes clean files", async () => {
    const { findSecrets } = await import("../check-client-secrets.mjs");
    const env = { SUPABASE_SERVICE_ROLE_KEY: "very-secret-value-123" };
    expect(findSecrets([["a.js", "const url = 'https://x.supabase.co'"]], env)).toEqual([]);
    expect(findSecrets([["b.js", "x=process.env.SUPABASE_SERVICE_ROLE_KEY"]], env)).toEqual(["SUPABASE_SERVICE_ROLE_KEY in b.js"]);
    expect(findSecrets([["c.js", "k='very-secret-value-123'"]], env)).toEqual(["value of SUPABASE_SERVICE_ROLE_KEY in c.js"]);
    expect(findSecrets([["d.js", '{"iss":"supabase","role":"service_role"}']], {})).toEqual(["a service_role JWT in d.js"]);
  });
});

describe("client bundle secret scan: help text naming a variable is fine", () => {
  it("SMS_ENCRYPTION_KEY in a message is not a leak; its value is", async () => {
    const { findSecrets } = await import("../check-client-secrets.mjs");
    const env = { SMS_ENCRYPTION_KEY: "abcdefgh12345678" };
    expect(findSecrets([["e.js", "The server has no SMS_ENCRYPTION_KEY yet"]], env)).toEqual([]);
    expect(findSecrets([["f.js", "abcdefgh12345678"]], env)).toEqual(["value of SMS_ENCRYPTION_KEY in f.js"]);
  });
});
