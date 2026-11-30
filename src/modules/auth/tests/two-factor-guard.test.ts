import { beforeEach, describe, expect, it, vi } from "vitest";

/* T7.4 (D-142): the route guard refuses every API while the session still needs two-factor. */
const me = vi.hoisted(() => ({
  current: {
    userId: "u-1",
    username: "owner",
    fullName: "Owner",
    email: "owner@demo.school",
    mustChangePassword: false,
    twoFactor: "verify" as "ok" | "enroll" | "verify",
    roles: ["owner"],
    school: { id: "s-1", name: "Demo" },
    currentFiscalYear: null,
    currentAcademicYear: null,
    settings: {},
    isWarden: false,
    isHealthStaff: false,
  },
}));
vi.mock("@/modules/auth/server/me", () => ({ fetchMe: async () => me.current }));
vi.mock("@/lib/supabase/server", () => ({ createServerSupabase: async () => ({}) }));

const { requireApiUser } = await import("../server/guard");
const status = async (options: Parameters<typeof requireApiUser>[0] = {}) =>
  (await requireApiUser(options)).response?.status ?? 200;

describe("requireApiUser with two-factor", () => {
  beforeEach(() => {
    me.current = { ...me.current, mustChangePassword: false, twoFactor: "verify" };
  });
  it("verify / enroll pending: 403 for every role-guarded API, even the Owner's", async () => {
    expect(await status({ roles: ["owner"] })).toBe(403);
    me.current.twoFactor = "enroll";
    expect(await status()).toBe(403);
  });
  it("the two-factor routes themselves pass", async () => {
    // D-161: their options as in two-factor-routes.ts (on the middleware's TWO_FACTOR_ALLOWED).
    expect(await status({ allowTwoFactorPending: true, openWhile: { twoFactor: true } })).toBe(200);
  });
  it("a new Owner may change the temporary password before enrolling, not before verifying", async () => {
    // D-161: the change-password route's options (on the middleware's MUST_CHANGE_ALLOWED).
    const changePassword = { allowMustChangePassword: true, openWhile: { passwordChange: true } };
    me.current = { ...me.current, mustChangePassword: true, twoFactor: "enroll" };
    expect(await status(changePassword)).toBe(200);
    me.current.twoFactor = "verify";
    expect(await status(changePassword)).toBe(403);
  });
  it("done (aal2): normal role checks", async () => {
    me.current.twoFactor = "ok";
    expect(await status({ roles: ["owner"] })).toBe(200);
    expect(await status({ roles: ["teacher"] })).toBe(403);
  });
});
