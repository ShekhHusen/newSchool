export type SessionState = "ok" | "missing" | "expired" | "idle";

/**
 * Decides whether a signed-in browser session may continue (SECURITY §2): the
 * settings session_max_hours (12) and session_idle_minutes (60). Times are epoch ms
 * from the session cookies; a missing or unreadable value ends the session.
 */
export function sessionState(
  startedAt: string | undefined,
  lastSeenAt: string | undefined,
  now: number,
  limits: { sessionHours: number; idleMinutes: number },
): SessionState {
  const started = Number(startedAt);
  const seen = Number(lastSeenAt);
  if (!startedAt || !lastSeenAt || !Number.isFinite(started) || !Number.isFinite(seen)) {
    return "missing";
  }
  if (now - started > limits.sessionHours * 3_600_000 || started > now + 60_000) return "expired";
  if (now - seen > limits.idleMinutes * 60_000) return "idle";
  return "ok";
}

/** Cookie options for the session-limit cookies (httpOnly; the browser cannot read them). */
export function sessionCookieOptions(secure: boolean, sessionHours: number) {
  return {
    httpOnly: true,
    sameSite: "lax" as const,
    secure,
    path: "/",
    maxAge: sessionHours * 3_600,
  };
}
