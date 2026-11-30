import { describe, expect, it } from "vitest";
import { decideRoute } from "../route-decision";
import {
  codeSchema,
  startEnrolment,
  TwoFactorError,
  verifyCode,
  type FactorInfo,
  type TwoFactorPorts,
} from "../two-factor-service";

/*
 * T7.4 (D-142): Owner two-factor. The page and API flow (enrol, verify, lockout) over fake
 * Supabase ports, and the middleware order (code before password change when an
 * authenticator exists; password first for a new Owner). The database gate itself is
 * proven in supabase/tests/two_factor.sql.
 */
function ports(options: { factors?: FactorInfo[]; right?: string; lockAfter?: number; locked?: boolean } = {}) {
  const log: string[] = [];
  let factors = [...(options.factors ?? [])];
  let failures = 0;
  const fake: TwoFactorPorts = {
    listFactors: async () => factors,
    enroll: async () => {
      const id = `00000000-0000-4000-8000-00000000000${factors.length + 1}`;
      factors.push({ id, type: "totp", status: "unverified" });
      log.push("enroll");
      return { factorId: id, qrCode: "data:image/svg+xml;utf-8,<svg/>", secret: "JBSWY3DPEHPK3PXP" };
    },
    unenroll: async (id) => {
      factors = factors.filter((factor) => factor.id !== id);
      log.push(`unenroll ${id}`);
    },
    verify: async (id, code) => {
      log.push(`verify ${id}`);
      if (code !== (options.right ?? "123456")) return "wrong";
      factors = factors.map((factor) => (factor.id === id ? { ...factor, status: "verified" } : factor));
      return "ok";
    },
    lockedUntil: async () => (options.locked ? "2026-11-28T10:15:00Z" : null),
    record: async (success, enrolled) => {
      log.push(`record ${success} ${enrolled}`);
      if (success) return null;
      failures += 1;
      return failures >= (options.lockAfter ?? 5) ? "2026-11-28T10:15:00Z" : null;
    },
    signOut: async () => void log.push("signOut"),
  };
  return { fake, log, factors: () => factors };
}

const VERIFIED: FactorInfo = { id: "00000000-0000-4000-8000-0000000000aa", type: "totp", status: "verified" };
const codeOf = async (promise: Promise<unknown>) => promise.then(() => "ok").catch((error: TwoFactorError) => error.code);

describe("two-factor service", () => {
  it("enrol: removes an unfinished setup, makes a new QR code, the right code finishes it (audited as enrolled)", async () => {
    const stale: FactorInfo = { id: "00000000-0000-4000-8000-0000000000bb", type: "totp", status: "unverified" };
    const { fake, log, factors } = ports({ factors: [stale] });
    const enrolment = await startEnrolment(fake, "enroll");
    expect(log.slice(0, 2)).toEqual([`unenroll ${stale.id}`, "enroll"]);
    expect(enrolment.qrCode).toMatch(/^data:image\/svg\+xml/);
    expect(await verifyCode(fake, "enroll", { code: "123456", factorId: enrolment.factorId })).toEqual({ enrolled: true });
    expect(log.at(-1)).toBe("record true true");
    expect(factors().every((factor) => factor.status === "verified")).toBe(true);
  });

  it("enrol is refused when an authenticator exists or the session is done", async () => {
    expect(await codeOf(startEnrolment(ports().fake, "verify"))).toBe("NOT_NEEDED");
    expect(await codeOf(startEnrolment(ports().fake, "ok"))).toBe("NOT_NEEDED");
  });

  it("verify uses the verified authenticator, never one named by the browser", async () => {
    const { fake, log } = ports({ factors: [VERIFIED] });
    await verifyCode(fake, "verify", { code: "123456", factorId: "00000000-0000-4000-8000-0000000000ff" });
    expect(log).toContain(`verify ${VERIFIED.id}`);
    expect(log.at(-1)).toBe("record true false");
  });

  it("an expired setup (unknown factor id) asks to start again", async () => {
    const { fake } = ports();
    expect(await codeOf(verifyCode(fake, "enroll", { code: "123456", factorId: VERIFIED.id }))).toBe("NO_FACTOR");
  });

  it("wrong codes are recorded; the fifth locks the account and ends the session", async () => {
    const { fake, log } = ports({ factors: [VERIFIED] });
    for (let index = 0; index < 4; index += 1) {
      expect(await codeOf(verifyCode(fake, "verify", { code: "000000" }))).toBe("WRONG_CODE");
    }
    expect(log).not.toContain("signOut");
    expect(await codeOf(verifyCode(fake, "verify", { code: "000000" }))).toBe("LOCKED");
    expect(log.filter((entry) => entry === "record false false")).toHaveLength(5);
    expect(log.at(-1)).toBe("signOut");
  });

  it("a locked account cannot try codes at all", async () => {
    const { fake, log } = ports({ factors: [VERIFIED], locked: true });
    expect(await codeOf(verifyCode(fake, "verify", { code: "123456" }))).toBe("LOCKED");
    expect(log).toEqual(["signOut"]);
  });

  it("codes: six digits, spaces from the app removed", () => {
    expect(codeSchema.parse("123 456")).toBe("123456");
    for (const bad of ["12345", "1234567", "12a456", ""]) expect(codeSchema.safeParse(bad).success).toBe(false);
  });
});

describe("middleware order with two-factor", () => {
  const base = { signedIn: true, session: "ok" as const, canOpen: true };
  const at = (path: string, me: { mustChangePassword: boolean; twoFactor: "ok" | "enroll" | "verify" }) =>
    decideRoute({ ...base, path, me });

  it("an Owner at aal1 with an authenticator goes to /two-factor; APIs answer 403", () => {
    const me = { mustChangePassword: false, twoFactor: "verify" as const };
    expect(at("/", me)).toEqual({ kind: "redirect", to: "/two-factor" });
    expect(at("/money-in/fees", me)).toEqual({ kind: "redirect", to: "/two-factor" });
    expect(at("/api/v1/students", me)).toMatchObject({ kind: "api-error", status: 403 });
    expect(at("/two-factor", me)).toEqual({ kind: "next", touch: true });
    expect(at("/api/v1/auth/two-factor/verify", me)).toEqual({ kind: "next", touch: true });
    expect(at("/api/v1/me", me)).toEqual({ kind: "next", touch: true });
  });

  it("the code comes before a forced password change (Supabase needs aal2 to change it)", () => {
    const me = { mustChangePassword: true, twoFactor: "verify" as const };
    expect(at("/change-password", me)).toEqual({ kind: "redirect", to: "/two-factor" });
    expect(at("/two-factor", me)).toEqual({ kind: "next", touch: true });
  });

  it("a new Owner sets the password first, then enrols", () => {
    const first = { mustChangePassword: true, twoFactor: "enroll" as const };
    expect(at("/", first)).toEqual({ kind: "redirect", to: "/change-password" });
    expect(at("/two-factor", first)).toEqual({ kind: "redirect", to: "/change-password" });
    expect(at("/change-password", first)).toEqual({ kind: "next", touch: true });
    const then = { mustChangePassword: false, twoFactor: "enroll" as const };
    expect(at("/", then)).toEqual({ kind: "redirect", to: "/two-factor" });
    expect(at("/change-password", then)).toEqual({ kind: "redirect", to: "/two-factor" });
  });

  it("done: /two-factor goes home; other users are not affected", () => {
    const me = { mustChangePassword: false, twoFactor: "ok" as const };
    expect(at("/two-factor", me)).toEqual({ kind: "redirect", to: "/" });
    expect(at("/attendance", me)).toEqual({ kind: "next", touch: true });
  });
});
