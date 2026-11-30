import type { NextResponse } from "next/server";
import { SESSION_COOKIES } from "../config";
import { sessionCookieOptions } from "../session-limits";
import { secureCookies } from "./request-info";

/** Starts the 12-hour and idle clocks (after a password login or a reset link). */
export function startSessionClock(response: NextResponse, sessionHours: number, now = Date.now()) {
  const options = sessionCookieOptions(secureCookies(), sessionHours);
  response.cookies.set(SESSION_COOKIES.startedAt, String(now), options);
  response.cookies.set(SESSION_COOKIES.lastSeenAt, String(now), options);
}

export function clearSessionClock(response: NextResponse) {
  response.cookies.delete(SESSION_COOKIES.startedAt);
  response.cookies.delete(SESSION_COOKIES.lastSeenAt);
}
