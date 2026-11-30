import { describe, expect, it } from "vitest";
import { passwordProblems } from "@/modules/auth/password-policy";
import {
  AccountError,
  createAccount,
  resetPassword,
  setAccountStatus,
  updateAccount,
  type AccountDeps,
  type Actor,
} from "../account-service";
import { createAccountSchema, needsSecondOwner, updateAccountSchema } from "../schemas";
import { generateTemporaryPassword } from "../temp-password";

const actor: Actor = {
  userId: "owner-1",
  schoolId: "d0000000-0000-4000-8000-000000000001",
  ip: "203.0.113.1",
};

function fakeDeps(
  overrides: { dbCreateFails?: boolean; unbanFails?: boolean; banFails?: boolean } = {},
) {
  const calls: string[] = [];
  const profiles = new Map([
    ["u-old", { username: "ram", email: null as string | null, phone: "980" }],
  ]);
  const deps: AccountDeps = {
    auth: {
      createUser: async ({ email }) => {
        calls.push(`auth.create ${email}`);
        return "u-new";
      },
      deleteUser: async (id) => void calls.push(`auth.delete ${id}`),
      setPassword: async (id) => void calls.push(`auth.password ${id}`),
      setEmail: async (id, email) => void calls.push(`auth.email ${id} ${email}`),
      setBanned: async (id, banned) => {
        calls.push(`auth.ban ${id} ${banned}`);
        if (banned && overrides.banFails) throw new Error("auth down");
        if (!banned && overrides.unbanFails) throw new Error("auth down");
      },
      removeTwoFactor: async () => 1,
    },
    db: {
      create: async (_a, id) => {
        calls.push(`db.create ${id}`);
        if (overrides.dbCreateFails)
          throw new AccountError("conflict", "This username is already used in the school.");
      },
      update: async (_a, id, input) => void calls.push(`db.update ${id} phone=${input.phone}`),
      current: async (_a, id) => profiles.get(id) ?? null,
      setStatus: async (_a, id, status) => void calls.push(`db.status ${id} ${status}`),
      markPasswordReset: async (_a, id) => void calls.push(`db.reset ${id}`),
      unlock: async () => true,
      markTwoFactorReset: async () => undefined,
    },
    newPassword: () => "Temp-Pass-0001",
    log: (message) => calls.push(`log ${message}`),
  };
  return { deps, calls };
}

const accountant = createAccountSchema.parse({
  username: " Hari.KC ",
  fullName: "Hari KC",
  email: "",
  phone: "",
  roles: ["accountant"],
});

describe("temporary password (FR-9)", () => {
  it("is 12 characters in three groups, without look-alike characters, and passes the policy", () => {
    for (let i = 0; i < 200; i++) {
      const password = generateTemporaryPassword();
      expect(password).toMatch(/^[a-km-np-zA-HJ-NP-Z2-9]{4}(-[a-km-np-zA-HJ-NP-Z2-9]{4}){2}$/);
      expect(passwordProblems(password)).toEqual([]);
    }
  });

  it("differs every time", () => {
    const seen = new Set(Array.from({ length: 500 }, () => generateTemporaryPassword()));
    expect(seen.size).toBe(500);
  });
});

describe("account input", () => {
  it("lowercases the username and turns empty email/phone into null", () => {
    expect(accountant).toEqual({
      username: "hari.kc",
      fullName: "Hari KC",
      email: null,
      phone: null,
      roles: ["accountant"],
    });
  });

  it("needs a real email for an Owner (FR-8)", () => {
    const result = createAccountSchema.safeParse({
      username: "o2",
      fullName: "O",
      roles: ["owner"],
    });
    expect(result.error?.issues.map((issue) => issue.message)).toContain(
      "An Owner needs a real email.",
    );
    expect(
      updateAccountSchema.safeParse({
        fullName: "O",
        email: "o@x.np",
        roles: ["owner", "accountant"],
      }).success,
    ).toBe(true);
  });

  it("refuses bad usernames and an empty role list", () => {
    for (const body of [
      { username: "ram sharma", fullName: "R", roles: ["teacher"] },
      { username: "r", fullName: "R", roles: ["teacher"] },
      { username: "ram", fullName: "R", roles: [] },
      { username: "ram", fullName: "R", roles: ["admin"] },
    ]) {
      expect(createAccountSchema.safeParse(body).success).toBe(false);
    }
  });

  it("warns below two active Owners", () => {
    expect(needsSecondOwner(1)).toBe(true);
    expect(needsSecondOwner(2)).toBe(false);
  });
});

describe("createAccount", () => {
  it("uses the placeholder login address when there is no email (D-074)", async () => {
    const { deps, calls } = fakeDeps();
    const result = await createAccount(deps, actor, accountant);
    expect(result).toEqual({ userId: "u-new", temporaryPassword: "Temp-Pass-0001" });
    expect(calls).toEqual([
      "auth.create hari.kc.d00000000000@no-email.schoolflow.invalid",
      "db.create u-new",
    ]);
  });

  it("uses the real email when given", async () => {
    const { deps, calls } = fakeDeps();
    await createAccount(deps, actor, { ...accountant, email: "hari@demo.school" });
    expect(calls[0]).toBe("auth.create hari@demo.school");
  });

  it("deletes the new login again when the database refuses", async () => {
    const { deps, calls } = fakeDeps({ dbCreateFails: true });
    await expect(createAccount(deps, actor, accountant)).rejects.toThrow(/already used/);
    expect(calls).toEqual([
      "auth.create hari.kc.d00000000000@no-email.schoolflow.invalid",
      "db.create u-new",
      "auth.delete u-new",
    ]);
  });
});

describe("updateAccount", () => {
  it("moves the login address from the placeholder to a new real email", async () => {
    const { deps, calls } = fakeDeps();
    await updateAccount(deps, actor, "u-old", {
      fullName: "Ram",
      email: "ram@demo.school",
      phone: null,
      roles: ["teacher"],
    });
    expect(calls).toEqual(["auth.email u-old ram@demo.school", "db.update u-old phone=null"]);
  });

  it("keeps a hidden phone (undefined) and does not touch the login address", async () => {
    const { deps, calls } = fakeDeps();
    await updateAccount(deps, actor, "u-old", { fullName: "Ram", email: null, roles: ["teacher"] });
    expect(calls).toEqual(["db.update u-old phone=980"]);
  });

  it("answers not found for a user of another school", async () => {
    const { deps } = fakeDeps();
    await expect(
      updateAccount(deps, actor, "u-other", { fullName: "X", email: null, roles: ["teacher"] }),
    ).rejects.toMatchObject({ kind: "not_found" });
  });
});

describe("resetPassword and status", () => {
  it("marks the forced change before setting the temporary password", async () => {
    const { deps, calls } = fakeDeps();
    expect(await resetPassword(deps, actor, "u-old")).toEqual({
      temporaryPassword: "Temp-Pass-0001",
    });
    expect(calls).toEqual(["db.reset u-old", "auth.password u-old"]);
  });

  it("deactivates in the database first; a failed ban is only logged", async () => {
    const { deps, calls } = fakeDeps({ banFails: true });
    await setAccountStatus(deps, actor, "u-old", "inactive");
    expect(calls.slice(0, 2)).toEqual(["db.status u-old inactive", "auth.ban u-old true"]);
    expect(calls[2]).toMatch(/^log ban of u-old failed/);
  });

  it("tells the Owner to retry when the ban cannot be lifted", async () => {
    const { deps } = fakeDeps({ unbanFails: true });
    await expect(setAccountStatus(deps, actor, "u-old", "active")).rejects.toMatchObject({
      kind: "auth_service",
    });
  });
});
