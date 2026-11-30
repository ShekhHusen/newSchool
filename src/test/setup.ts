import { vi } from "vitest";

// D-161: the route guard reads this request's session-limit cookies through
// src/modules/auth/server/request-state.ts, which needs a real Next.js request
// (next/headers). Route tests run outside one, so every test file gets this double: a
// session that started and was seen just now, no prefetch. A test may set another state
// with `testSession.set({...})` and read `testSession.touched` / `testSession.cleared`.
type State = { startedAt?: string; lastSeenAt?: string; prefetch: boolean };

const holder = globalThis as unknown as {
  __sfTestSession?: { state: State | null; touched: number; cleared: number };
};
holder.__sfTestSession = { state: null, touched: 0, cleared: 0 };

vi.mock("@/modules/auth/server/request-state", () => {
  const box = () => holder.__sfTestSession!;
  const fresh = (): State => ({ startedAt: String(Date.now()), lastSeenAt: String(Date.now()), prefetch: false });
  return {
    readRequestSession: async () => box().state ?? fresh(),
    touchIdleClock: async () => {
      box().touched += 1;
    },
    clearSessionClockCookies: async () => {
      box().cleared += 1;
    },
  };
});
