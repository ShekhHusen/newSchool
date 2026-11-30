import { describe, expect, it } from "vitest";
import { canOpenPath } from "@/config/modules";
import { decideRoute } from "../route-decision";

const active = { mustChangePassword: false };
const base = { signedIn: true, session: "ok" as const, me: active, canOpen: true };

describe("decideRoute (middleware)", () => {
  it("lets anyone open the login screens and public endpoints", () => {
    for (const path of ["/login", "/forgot-password", "/api/health", "/api/v1/auth/login"]) {
      expect(decideRoute({ ...base, path, signedIn: false, me: null })).toEqual({
        kind: "next",
        touch: false,
      });
    }
  });

  it("lets the SMS worker and delivery webhook through without a session (they check their own secret)", () => {
    for (const path of [
      "/api/v1/sms/worker",
      "/api/v1/webhooks/sms/5a1b2c3d-0000-4000-8000-000000000000",
      "/api/v1/maintenance/daily",
    ]) {
      expect(decideRoute({ ...base, path, signedIn: false, me: null })).toEqual({
        kind: "next",
        touch: false,
      });
    }
    expect(
      decideRoute({ ...base, path: "/api/v1/sms/process", signedIn: false, me: null }),
    ).toMatchObject({ kind: "api-error", status: 401 });
  });

  it("opens the parent portal without a staff session, but not the Owner's portal settings", () => {
    for (const path of [
      "/portal",
      "/portal/home",
      "/api/v1/portal/me",
      "/api/v1/portal/otp/request",
    ]) {
      expect(decideRoute({ ...base, path, signedIn: false, me: null })).toEqual({
        kind: "next",
        touch: false,
      });
    }
    expect(
      decideRoute({ ...base, path: "/api/v1/portal-settings", signedIn: false, me: null }),
    ).toMatchObject({ kind: "api-error", status: 401 });
    expect(decideRoute({ ...base, path: "/portalx", signedIn: false, me: null })).toMatchObject({
      kind: "redirect",
    });
  });

  it("sends a signed-out visitor to login with the page to return to", () => {
    expect(decideRoute({ ...base, path: "/people/students", signedIn: false, me: null })).toEqual({
      kind: "redirect",
      to: "/login?next=%2Fpeople%2Fstudents",
    });
    expect(decideRoute({ ...base, path: "/api/v1/me", signedIn: false, me: null })).toMatchObject({
      kind: "api-error",
      status: 401,
    });
  });

  it("ends idle, expired and inactive sessions", () => {
    expect(decideRoute({ ...base, path: "/", session: "idle" })).toMatchObject({
      kind: "end-session",
      reason: "idle",
    });
    expect(decideRoute({ ...base, path: "/", session: "missing" })).toMatchObject({
      reason: "expired",
    });
    expect(decideRoute({ ...base, path: "/api/v1/me", me: null })).toMatchObject({
      kind: "end-session",
      api: true,
      reason: "inactive",
    });
  });

  it("opens nothing but the password screen while the password must be changed", () => {
    const me = { mustChangePassword: true };
    expect(decideRoute({ ...base, me, path: "/" })).toEqual({
      kind: "redirect",
      to: "/change-password",
    });
    expect(decideRoute({ ...base, me, path: "/api/v1/modules" })).toMatchObject({
      status: 403,
      code: "FORBIDDEN",
    });
    for (const path of ["/change-password", "/api/v1/auth/change-password", "/api/v1/me"]) {
      expect(decideRoute({ ...base, me, path })).toEqual({ kind: "next", touch: true });
    }
    expect(decideRoute({ ...base, path: "/change-password" })).toEqual({
      kind: "redirect",
      to: "/",
    });
  });

  it("shows 403 for a page of a module the roles cannot open", () => {
    expect(decideRoute({ ...base, path: "/admin/account-access", canOpen: false })).toEqual({
      kind: "forbidden",
    });
  });

  it("does not sign anyone out when the database did not answer", () => {
    expect(decideRoute({ ...base, path: "/", me: "unknown" })).toEqual({
      kind: "next",
      touch: false,
    });
  });

  it("moves a signed-in user away from the login page", () => {
    expect(decideRoute({ ...base, path: "/login" })).toEqual({ kind: "redirect", to: "/" });
  });
});

describe("canOpenPath (module registry)", () => {
  it("blocks Owner-only pages for a Teacher, also below the module path", () => {
    expect(canOpenPath("/admin/account-access", ["teacher"])).toBe(false);
    expect(canOpenPath("/admin/audit/123", ["teacher", "manager"])).toBe(false);
    expect(canOpenPath("/admin/account-access", ["owner"])).toBe(true);
  });

  it("follows the role matrix for other modules", () => {
    expect(canOpenPath("/boarding/hostel", ["teacher"])).toBe(false);
    expect(canOpenPath("/boarding/hostel", ["accountant"])).toBe(true);
    expect(canOpenPath("/", ["teacher"])).toBe(true);
  });

  it("leaves pages outside the registry to the page itself", () => {
    expect(canOpenPath("/forbidden", ["teacher"])).toBe(true);
    expect(canOpenPath("/dev/list-demo", ["teacher"])).toBe(true);
  });
});
