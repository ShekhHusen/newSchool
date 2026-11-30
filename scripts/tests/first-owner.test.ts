import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { parseArgs, runFirstOwner } from "../first-owner.mjs";

/* T7.7 (D-145): the production bootstrap script (database part: bootstrap_school.sql). */
const ARGV = ["--school", "Fake Hills Boarding School", "--username", "FirstOwner", "--name", "First Owner", "--email", "Owner@School-Fake.test"];

function fakeDeps(refuse?: string) {
  const calls: string[] = [];
  return {
    calls,
    deps: {
      createLogin: async ({ email }: { email: string }) => (calls.push(`create ${email}`), "u-1"),
      deleteLogin: async (id: string) => void calls.push(`delete ${id}`),
      bootstrap: async () => {
        calls.push("bootstrap");
        if (refuse) throw new Error(refuse);
        return { schoolId: "s-1" };
      },
      password: () => "Kp7x-Qm2c-Hr9t-Wd4n",
    },
  };
}

describe("first Owner script", () => {
  it("needs the school, a valid username, the name and a real email", () => {
    expect(parseArgs([]).problems).toHaveLength(4);
    const { args, problems } = parseArgs(ARGV);
    expect(problems).toEqual([]);
    expect(args).toMatchObject({ username: "firstowner", email: "owner@school-fake.test", yes: false });
    expect(parseArgs([...ARGV.slice(0, 6), "--email", "owner@demo.school"]).problems).toHaveLength(1);
  });
  it("without --yes nothing is touched", async () => {
    const { deps, calls } = fakeDeps();
    expect((await runFirstOwner(deps, parseArgs(ARGV).args)).done).toBe(false);
    expect(calls).toEqual([]);
  });
  it("with --yes: the login, then the school; the temporary password is returned once", async () => {
    const { deps, calls } = fakeDeps();
    const result = await runFirstOwner(deps, parseArgs([...ARGV, "--yes"]).args);
    expect(calls).toEqual(["create owner@school-fake.test", "bootstrap"]);
    expect(result).toMatchObject({ done: true, schoolId: "s-1", password: "Kp7x-Qm2c-Hr9t-Wd4n" });
  });
  it("when the database refuses (a school exists), the new login is deleted again", async () => {
    const { deps, calls } = fakeDeps("this project already has a school");
    await expect(runFirstOwner(deps, parseArgs([...ARGV, "--yes"]).args)).rejects.toThrow("already has a school");
    expect(calls).toEqual(["create owner@school-fake.test", "bootstrap", "delete u-1"]);
  });
  it("keys come from the maintainer's environment only", () => {
    const source = readFileSync("scripts/first-owner.mjs", "utf8");
    expect(source).toContain("process.env.FIRST_OWNER_SERVICE_ROLE_KEY");
    expect(source).not.toMatch(/eyJ[A-Za-z0-9_-]{20,}/);
  });
});
