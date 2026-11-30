import { describe, expect, it } from "vitest";
import { DEFAULT_SETTINGS } from "@/config/settings";
import { AUTH_LIMITS } from "../config";
import { type LoginDeps, ipDelayMs, performLogin } from "../login-service";
import { AUTH_MESSAGES } from "../messages";

type Account = { userId: string; email: string; password: string; active: boolean };

/** In-memory stand-in for the DB functions and Supabase Auth, with the same rules. */
function fakeWorld(accounts: Account[]) {
  const failures = new Map<string, number>();
  const locks = new Map<string, number>();
  const signIns: string[] = [];
  const sleeps: number[] = [];
  let clock = 1_000_000;
  let ipFailures = 0;
  const control = { waitSeconds: 0, ipFailures: null as number | null };
  const records: { key: string; throttled?: boolean; blocked: boolean }[] = [];

  const deps: LoginDeps = {
    async resolve(identifier) {
      const account = accounts.find(
        (item) => item.email === identifier || item.email.split("@")[0] === identifier,
      );
      return account
        ? {
            userId: account.userId,
            loginEmail: account.email,
            hasRealEmail: true,
            isActive: account.active,
          }
        : null;
    },
    async gate(key) {
      const until = locks.get(key);
      return {
        lockedUntil: until && until > clock ? String(until) : null,
        waitSeconds: control.waitSeconds,
        ipFailures: control.ipFailures ?? ipFailures,
      };
    },
    async record({ key, success, blocked, throttled }) {
      records.push({ key, blocked, throttled });
      if (throttled) return { lockedUntil: null };
      if (blocked) return { lockedUntil: String(locks.get(key)) };
      if (success) {
        failures.set(key, 0);
        return { lockedUntil: null };
      }
      ipFailures += 1;
      const count = (failures.get(key) ?? 0) + 1;
      failures.set(key, count);
      if (count >= DEFAULT_SETTINGS.login_max_failures) {
        locks.set(key, clock + DEFAULT_SETTINGS.login_lock_minutes * 60_000);
        failures.set(key, 0);
        return { lockedUntil: String(locks.get(key)) };
      }
      return { lockedUntil: null };
    },
    async signIn(email, password) {
      signIns.push(email);
      return accounts.some((item) => item.email === email && item.password === password);
    },
    async sleep(ms) {
      sleeps.push(ms);
      clock += ms;
    },
    now: () => clock,
  };
  return {
    deps,
    signIns,
    sleeps,
    control,
    records,
    advance: (ms: number) => (clock += ms),
    login: (identifier: string, password: string, ip = "203.0.113.9") =>
      performLogin(deps, { identifier, password, ip }),
  };
}

const teacher = {
  userId: "u-teacher",
  email: "teacher@demo.school",
  password: "right-password-1",
  active: true,
};

describe("performLogin", () => {
  it("signs in with the username and with the email", async () => {
    const world = fakeWorld([teacher]);
    expect(await world.login("Teacher", teacher.password)).toEqual({
      ok: true,
      userId: "u-teacher",
    });
    expect(await world.login("TEACHER@demo.school ", teacher.password)).toMatchObject({ ok: true });
  });

  it("gives one message for a wrong password, an unknown name and an inactive user", async () => {
    const world = fakeWorld([
      teacher,
      { ...teacher, userId: "u-old", email: "old@demo.school", active: false },
    ]);
    const wrong = await world.login("teacher", "nope");
    const unknown = await world.login("nobody", "nope");
    const inactive = await world.login("old", teacher.password);
    expect(wrong).toEqual({ ok: false, reason: "failed", message: AUTH_MESSAGES.loginFailed });
    expect(unknown).toEqual(wrong);
    expect(inactive).toEqual(wrong);
    expect(world.signIns).not.toContain("old@demo.school");
  });

  it("locks on the 5th failure and refuses the right password during the lock", async () => {
    const world = fakeWorld([teacher]);
    for (let i = 1; i <= 4; i++) {
      expect(await world.login("teacher", "wrong")).toMatchObject({ reason: "failed" });
    }
    expect(await world.login("teacher", "wrong")).toMatchObject({
      reason: "locked",
      message: AUTH_MESSAGES.locked,
    });
    const signInsBefore = world.signIns.length;
    expect(await world.login("teacher", teacher.password)).toMatchObject({ reason: "locked" });
    expect(await world.login("teacher@demo.school", teacher.password)).toMatchObject({
      reason: "locked",
    });
    expect(world.signIns.length).toBe(signInsBefore);
  });

  it("opens again when the 15-minute lock has passed", async () => {
    const world = fakeWorld([teacher]);
    for (let i = 0; i < 5; i++) await world.login("teacher", "wrong");
    world.advance(DEFAULT_SETTINGS.login_lock_minutes * 60_000 + 1);
    expect(await world.login("teacher", teacher.password)).toMatchObject({ ok: true });
  });

  it("locks unknown names the same way", async () => {
    const world = fakeWorld([teacher]);
    for (let i = 0; i < 4; i++) await world.login("ghost", "x");
    expect(await world.login("ghost", "x")).toMatchObject({ reason: "locked" });
  });

  it("inside the soft wait: 'Wait N seconds', no password check, recorded as throttled", async () => {
    const world = fakeWorld([teacher]);
    world.control.waitSeconds = 32;
    const real = await world.login("teacher", teacher.password);
    const unknown = await world.login("ghost", "x");
    expect(real).toEqual({
      ok: false,
      reason: "wait",
      message: "Too many attempts. Wait 32 seconds and try again.",
    });
    expect(unknown).toEqual(real);
    expect(world.signIns).toHaveLength(0);
    expect(world.records.every((item) => item.throttled === true && !item.blocked)).toBe(true);
    world.control.waitSeconds = 1;
    expect(await world.login("teacher", "x")).toMatchObject({
      message: "Too many attempts. Wait 1 second and try again.",
    });
  });

  it("after the wait the password is checked again", async () => {
    const world = fakeWorld([teacher]);
    world.control.waitSeconds = 4;
    await world.login("teacher", teacher.password);
    world.control.waitSeconds = 0;
    expect(await world.login("teacher", teacher.password)).toMatchObject({ ok: true });
  });

  it("an 'unknown' IP is never slowed by the IP counter", async () => {
    const world = fakeWorld([teacher]);
    world.control.ipFailures = 1_000;
    await world.login("teacher", "x", "unknown");
    expect(world.sleeps).toEqual([AUTH_LIMITS.minResponseMs]);
    await world.login("teacher", "x", "203.0.113.9");
    expect(world.sleeps).toContain(AUTH_LIMITS.ipDelayMaxMs);
  });

  it("always takes at least the minimum response time", async () => {
    const world = fakeWorld([teacher]);
    await world.login("nobody", "x");
    expect(world.sleeps.at(-1)).toBe(AUTH_LIMITS.minResponseMs);
  });
});

describe("ipDelayMs", () => {
  it("slows an IP only after many failures, up to a cap", () => {
    expect(ipDelayMs(AUTH_LIMITS.ipSlowAfter)).toBe(0);
    expect(ipDelayMs(AUTH_LIMITS.ipSlowAfter + 2)).toBe(2 * AUTH_LIMITS.ipDelayStepMs);
    expect(ipDelayMs(1_000)).toBe(AUTH_LIMITS.ipDelayMaxMs);
    expect(ipDelayMs(1_000, AUTH_LIMITS, "unknown")).toBe(0);
  });
});
