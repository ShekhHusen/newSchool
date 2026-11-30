// Fixed auth limits (ARCHITECTURE §19, SECURITY §2). The school-adjustable ones (failed
// attempts, attempt window, lock time, session length, idle logout) are settings since
// T1.4: src/config/settings.ts (login_*, session_*).
export const AUTH_LIMITS = {
  /** After this many failures from one IP in the window, each login answer is slowed. */
  ipSlowAfter: 10,
  ipDelayStepMs: 500,
  ipDelayMaxMs: 5_000,
  /**
   * D-153: an IP the account signed in from in the last `knownPlaceDays` days is a
   * "known place" (the school's Wi-Fi): its (account, IP) lock comes after
   * `knownPlaceMaxFailures` instead of login_max_failures, and it skips the soft wait.
   */
  knownPlaceMaxFailures: 10,
  knownPlaceDays: 30,
  /** D-153 soft account limit: the wait doubles from 1 s up to this many seconds. */
  softWaitMaxSeconds: 60,
  /** Every login and forgot-password answer takes at least this long (no timing hints). */
  minResponseMs: 700,
  forgotPerAccount: 3,
  forgotPerIp: 10,
  forgotWindowMinutes: 60,
  /** While the user is active the browser tells the server at most this often. */
  heartbeatMinutes: 5,
} as const;

/**
 * Login address for users without a real email (ARCHITECTURE §19, D-074). `.invalid`
 * is reserved (RFC 2606) and can never receive mail. Never shown in the UI.
 */
export const PLACEHOLDER_EMAIL_DOMAIN = "no-email.schoolflow.invalid";

export const SESSION_COOKIES = {
  startedAt: "sf_session_started",
  lastSeenAt: "sf_session_seen",
} as const;
