import { describe, expect, it } from "vitest";
import { sessionState } from "../session-limits";

const HOUR = 3_600_000;
const t0 = Date.UTC(2026, 10, 25, 3, 0, 0);
const at = (ms: number) => String(ms);
const limits = { sessionHours: 12, idleMinutes: 60 };

describe("sessionState (12 h absolute, 60 min idle)", () => {
  it("is ok for an active session", () => {
    expect(sessionState(at(t0), at(t0 + 5 * HOUR), t0 + 5.5 * HOUR, limits)).toBe("ok");
  });

  it("ends after 60 minutes without activity", () => {
    expect(sessionState(at(t0), at(t0), t0 + 60 * 60_000, limits)).toBe("ok");
    expect(sessionState(at(t0), at(t0), t0 + 61 * 60_000, limits)).toBe("idle");
  });

  it("ends 12 hours after sign-in even when active", () => {
    expect(sessionState(at(t0), at(t0 + 12 * HOUR), t0 + 12 * HOUR, limits)).toBe("ok");
    expect(sessionState(at(t0), at(t0 + 12 * HOUR), t0 + 12 * HOUR + 1, limits)).toBe("expired");
  });

  it("ends when the clock cookies are missing, broken or in the future", () => {
    expect(sessionState(undefined, at(t0), t0, limits)).toBe("missing");
    expect(sessionState(at(t0), "abc", t0, limits)).toBe("missing");
    expect(sessionState(at(t0 + HOUR), at(t0 + HOUR), t0, limits)).toBe("expired");
  });
});
