import { cookies, headers } from "next/headers";
import { SESSION_COOKIES } from "../config";
import { sessionCookieOptions } from "../session-limits";
import { secureCookies } from "./request-info";

// D-161: the route guard's access to this request's session-limit cookies (httpOnly,
// set by the server at sign-in) and the prefetch header. Server only. Tests replace this
// module (src/test/setup.ts) because next/headers needs a real Next.js request.

export type RequestSession = { startedAt?: string; lastSeenAt?: string; prefetch: boolean };

export async function readRequestSession(): Promise<RequestSession> {
  const jar = await cookies();
  const head = await headers();
  return {
    startedAt: jar.get(SESSION_COOKIES.startedAt)?.value,
    lastSeenAt: jar.get(SESSION_COOKIES.lastSeenAt)?.value,
    prefetch: head.get("next-router-prefetch") === "1",
  };
}

/** Moves the idle clock (the same cookie and options the middleware set before). */
export async function touchIdleClock(now: number, sessionHours: number): Promise<void> {
  (await cookies()).set(SESSION_COOKIES.lastSeenAt, String(now), sessionCookieOptions(secureCookies(), sessionHours));
}

/** Ends the session clock (with the guard's sign-out of the Supabase session). */
export async function clearSessionClockCookies(): Promise<void> {
  const jar = await cookies();
  jar.delete(SESSION_COOKIES.startedAt);
  jar.delete(SESSION_COOKIES.lastSeenAt);
}
