// Shared by api-route-guards.test.ts (static scan) and api-route-sweep.test.ts (D-161
// runtime sweep): the API routes that are NOT guarded by a staff sign-in, and why.
export type Kind = "staff" | "portal" | "secret" | "dev";
export const BASE: Record<string, Kind> = {
  requireRole: "staff",
  requireApiUser: "staff",
  sessionHash: "portal",
  cronRequestAuthorized: "secret",
  verifyWebhook: "secret",
  isDevelopment: "dev",
};

/** Routes guarded by something other than a staff sign-in, and why. Paths from src/app/api. */
export const OTHER: Record<string, { kind: Kind; why: string }> = {
  "v1/sms/worker/route.ts": { kind: "secret", why: "scheduled job; Vercel Bearer or X-Cron-Secret (D-158)" },
  "v1/maintenance/daily/route.ts": { kind: "secret", why: "daily job (D-154); Vercel Bearer or X-Cron-Secret (D-158)" },
  "v1/webhooks/sms/[hook]/route.ts": { kind: "secret", why: "SMS provider report; signed" },
  "v1/portal/me/route.ts": { kind: "portal", why: "portal session" },
  "v1/portal/attendance/route.ts": { kind: "portal", why: "portal session" },
  "v1/portal/dues/route.ts": { kind: "portal", why: "portal session" },
  "v1/portal/events/route.ts": { kind: "portal", why: "portal session" },
  "v1/portal/receipts/route.ts": { kind: "portal", why: "portal session" },
  "v1/portal/results/route.ts": { kind: "portal", why: "portal session" },
  "v1/portal/results/[id]/route.ts": { kind: "portal", why: "portal session" },
  "dev/demo-contacts/route.ts": { kind: "dev", why: "development only" },
  "dev/demo-contacts/[id]/route.ts": { kind: "dev", why: "development only" },
  "dev/demo-entries/route.ts": { kind: "dev", why: "development only" },
  "dev/demo-parties/route.ts": { kind: "dev", why: "development only" },
  "dev/echo/route.ts": { kind: "dev", why: "development only" },
};
/** Reached with no sign-in on purpose (signing in itself, or no data at all). */
export const PUBLIC: Record<string, string> = {
  "health/route.ts": "uptime check; no data",
  "v1/auth/login/route.ts": "signing in",
  "v1/auth/logout/route.ts": "signing out ends whatever session there is",
  "v1/auth/forgot-password/route.ts": "reset link by email; same answer for every input",
  "v1/auth/confirm/route.ts": "email link landing",
  "v1/portal/otp/request/route.ts": "portal sign-in (rate-limited)",
  "v1/portal/otp/verify/route.ts": "portal sign-in (rate-limited)",
  "v1/portal/logout/route.ts": "portal sign-out clears the cookie",
};

