import { describe, expect, it } from "vitest";
import { AUTH_LIMITS } from "../config";
import { type ForgotDeps, requestPasswordReset } from "../forgot-service";

function deps(overrides: Partial<ForgotDeps> = {}) {
  const sent: string[] = [];
  const sleeps: number[] = [];
  const accounts = {
    owner: { userId: "u1", loginEmail: "owner@demo.school", hasRealEmail: true, isActive: true },
    clerk: {
      userId: "u2",
      loginEmail: "u-clerk.x@no-email.schoolflow.invalid",
      hasRealEmail: false,
      isActive: true,
    },
    gone: { userId: "u3", loginEmail: "gone@demo.school", hasRealEmail: true, isActive: false },
  } as const;
  const value: ForgotDeps = {
    resolve: async (identifier) => accounts[identifier as keyof typeof accounts] ?? null,
    allow: async () => true,
    sendResetEmail: async (email) => {
      sent.push(email);
    },
    sleep: async (ms) => {
      sleeps.push(ms);
    },
    now: () => 0,
    ...overrides,
  };
  return { value, sent, sleeps };
}

describe("requestPasswordReset (same reply for every input)", () => {
  it("sends only to an active user with a real email", async () => {
    const world = deps();
    for (const id of ["owner", "clerk", "gone", "nobody"]) {
      await requestPasswordReset(world.value, { identifier: id, ip: "x" });
    }
    expect(world.sent).toEqual(["owner@demo.school"]);
  });

  it("sends nothing over the rate limit", async () => {
    const world = deps({ allow: async () => false });
    expect(await requestPasswordReset(world.value, { identifier: "owner", ip: "x" })).toBe(false);
    expect(world.sent).toEqual([]);
  });

  it("swallows mail errors and pads every answer to the same minimum time", async () => {
    const world = deps({
      sendResetEmail: async () => {
        throw new Error("smtp down");
      },
    });
    await expect(requestPasswordReset(world.value, { identifier: "owner", ip: "x" })).resolves.toBe(
      false,
    );
    await requestPasswordReset(world.value, { identifier: "nobody", ip: "x" });
    expect(world.sleeps).toEqual([AUTH_LIMITS.minResponseMs, AUTH_LIMITS.minResponseMs]);
  });
});
