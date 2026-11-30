import { describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";
import {
  DEMO_SCHOOL_ID,
  DEMO_USERS,
  checkSeedEnv,
  planDemoAccessRows,
  planDemoUsers,
  seedRefusal,
} from "../demo-users.mjs";

const REF = "abcdefghijklmnopqrst";
const goodEnv = {
  NEXT_PUBLIC_SUPABASE_URL: `https://${REF}.supabase.co`,
  SUPABASE_SERVICE_ROLE_KEY: "service-key-placeholder",
  SEED_DEMO_PASSWORD: "a-long-demo-pass",
};

describe("demo users (AGENT.md §6, D-065)", () => {
  it("are the four roles at demo.school with usernames", () => {
    expect(DEMO_USERS.map((user) => [user.username, user.role])).toEqual([
      ["owner", "owner"],
      ["manager", "manager"],
      ["accountant", "accountant"],
      ["teacher", "teacher"],
    ]);
    expect(DEMO_USERS.every((user) => user.email === `${user.username}@demo.school`)).toBe(true);
  });
});

describe("checkSeedEnv", () => {
  it("accepts a complete dev setup", () => {
    expect(checkSeedEnv(goodEnv, REF)).toMatchObject({ url: goodEnv.NEXT_PUBLIC_SUPABASE_URL });
  });

  it.each([
    [{ ...goodEnv, SEED_DEMO_PASSWORD: "" }, /at least 12/],
    [{ ...goodEnv, SEED_DEMO_PASSWORD: "short" }, /at least 12/],
    [{ ...goodEnv, SUPABASE_SERVICE_ROLE_KEY: "" }, /SERVICE_ROLE_KEY is missing/],
    [{ ...goodEnv, NEXT_PUBLIC_SUPABASE_URL: "" }, /SUPABASE_URL is missing/],
    [{ ...goodEnv, NODE_ENV: "production" }, /production/],
  ])("refuses a bad setup (%#)", (env, message) => {
    expect(() => checkSeedEnv(env, REF)).toThrow(message);
  });

  it("refuses when .env.local and the linked project differ", () => {
    expect(() => checkSeedEnv(goodEnv, "zzzzzzzzzzzzzzzzzzzz")).toThrow(
      /does not point at the linked/,
    );
    expect(() => checkSeedEnv(goodEnv, null)).toThrow(/No linked project/);
  });

  it("never puts the password or key in an error message", () => {
    const env = {
      ...goodEnv,
      SUPABASE_SERVICE_ROLE_KEY: "secret-key-xyz",
      SEED_DEMO_PASSWORD: "tiny",
    };
    try {
      checkSeedEnv(env, REF);
    } catch (error) {
      expect(String(error)).not.toMatch(/secret-key-xyz|tiny/);
    }
  });
});

describe("planDemoUsers (running twice changes nothing)", () => {
  it("creates all four in an empty project", () => {
    expect(planDemoUsers([]).map((user) => user.action)).toEqual([
      "create",
      "create",
      "create",
      "create",
    ]);
  });

  it("updates existing users by email, ignoring case and other users", () => {
    const plan = planDemoUsers([
      { id: "u1", email: "Owner@Demo.School" },
      { id: "u2", email: "teacher@demo.school" },
      { id: "u9", email: "someone@else.test" },
      { id: "u0", email: null },
    ]);
    expect(plan.map((user) => [user.username, user.action])).toEqual([
      ["owner", "update"],
      ["manager", "create"],
      ["accountant", "create"],
      ["teacher", "update"],
    ]);
    expect(plan.find((user) => user.username === "owner")).toMatchObject({ id: "u1" });
  });

  it("a second run after the first creates nobody", () => {
    const afterFirstRun = DEMO_USERS.map((user, index) => ({
      id: `id-${index}`,
      email: user.email,
    }));
    expect(planDemoUsers(afterFirstRun).every((user) => user.action === "update")).toBe(true);
  });
});

describe("planDemoAccessRows (T1.1 profiles and roles)", () => {
  const authUsers = [
    { id: "u1", email: "owner@demo.school" },
    { id: "u2", email: "Manager@Demo.School" },
    { id: "u3", email: "accountant@demo.school" },
    { id: "u4", email: "teacher@demo.school" },
    { id: "u9", email: "someone@else.test" },
  ];

  it("puts each demo user in the demo school with one role", () => {
    const { profiles, roles } = planDemoAccessRows(authUsers);
    expect(profiles.map((row) => [row.user_id, row.username, row.school_id])).toEqual([
      ["u1", "owner", DEMO_SCHOOL_ID],
      ["u2", "manager", DEMO_SCHOOL_ID],
      ["u3", "accountant", DEMO_SCHOOL_ID],
      ["u4", "teacher", DEMO_SCHOOL_ID],
    ]);
    expect(roles.map((row) => [row.user_id, row.role])).toEqual([
      ["u1", "owner"],
      ["u2", "manager"],
      ["u3", "accountant"],
      ["u4", "teacher"],
    ]);
  });

  it("refuses when a demo login is missing", () => {
    expect(() => planDemoAccessRows(authUsers.slice(1))).toThrow(/owner@demo.school is missing/);
  });

  it("uses the school id that supabase/seed.sql inserts", () => {
    expect(readFileSync("supabase/seed.sql", "utf8")).toContain(`'${DEMO_SCHOOL_ID}'`);
  });
});

describe("seedRefusal (D-156)", () => {
  const dev = { isProduction: false, otherSchools: 0 };
  const ok = { nodeEnv: "development", guard: dev, linkedRef: REF, typedRef: REF };

  it("lets a development project through when the ref is typed exactly", () => {
    expect(seedRefusal(ok)).toBeNull();
    expect(seedRefusal({ ...ok, typedRef: `  ${REF}\n` })).toBeNull();
  });

  it("refuses NODE_ENV production", () => {
    expect(seedRefusal({ ...ok, nodeEnv: "production" })).toMatch(/production/);
  });

  it("refuses a project marked as production", () => {
    expect(seedRefusal({ ...ok, guard: { isProduction: true, otherSchools: 0 } })).toMatch(
      /marked as production/,
    );
  });

  it("refuses a project with any school besides the demo school", () => {
    expect(seedRefusal({ ...ok, guard: { isProduction: false, otherSchools: 1 } })).toMatch(
      /1 school\(s\) besides the demo school/,
    );
  });

  it("refuses when the database cannot answer (fails closed)", () => {
    expect(seedRefusal({ ...ok, guard: null })).toMatch(/Could not ask the database/);
  });

  it("refuses a wrong, empty or missing typed ref, and no link", () => {
    expect(seedRefusal({ ...ok, typedRef: "otherref" })).toMatch(/does not match/);
    expect(seedRefusal({ ...ok, typedRef: "" })).toMatch(/does not match/);
    expect(seedRefusal({ ...ok, typedRef: null })).toMatch(/does not match/);
    expect(seedRefusal({ ...ok, linkedRef: null })).toMatch(/No linked project/);
  });

  it("never puts a key or password in its messages", () => {
    const secrets = [goodEnv.SUPABASE_SERVICE_ROLE_KEY, goodEnv.SEED_DEMO_PASSWORD];
    const cases = [
      { ...ok, nodeEnv: "production" },
      { ...ok, guard: null },
      { ...ok, guard: { isProduction: true } },
      { ...ok, guard: { otherSchools: 2 } },
      { ...ok, typedRef: "x" },
    ];
    for (const input of cases) {
      const message = seedRefusal(input) ?? "";
      for (const secret of secrets) expect(message).not.toContain(secret);
    }
  });

  it("db:reset asks before it wipes; db:seed asks too", () => {
    const pkg = JSON.parse(readFileSync("package.json", "utf8")) as {
      scripts: Record<string, string>;
    };
    expect(pkg.scripts["db:reset"]).toMatch(
      /^node --env-file=\.env\.local scripts\/dev-project-guard\.mjs && supabase db reset/,
    );
    expect(readFileSync("scripts/seed-demo-users.mjs", "utf8")).toContain(
      "await confirmDevProject(process.env)",
    );
  });
});
