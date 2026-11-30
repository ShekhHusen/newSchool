import { createHash, timingSafeEqual } from "node:crypto";

// Scheduled jobs (D-158): who may run the SMS worker and the daily maintenance.
// - Vercel Cron sends GET with `Authorization: Bearer <CRON_SECRET>` (Vercel's own
//   environment variable for all crons of the project).
// - An external cron (cron-job.org, GitHub Actions) or the VPS timer sends POST with
//   `X-Cron-Secret: <the job's own secret>` (SMS_CRON_SECRET, MAINTENANCE_CRON_SECRET).
// Both compare in constant time; a secret shorter than 32 characters never matches.

type Env = Record<string, string | undefined>;

export const MIN_CRON_SECRET_LENGTH = 32;

/** Constant-time equality of two strings (hashed first, so lengths do not leak). */
export function sameSecret(given: string | null | undefined, expected: string): boolean {
  if (!given) return false;
  const a = createHash("sha256").update(given).digest();
  const b = createHash("sha256").update(expected).digest();
  return timingSafeEqual(a, b);
}

function strongEnough(secret: string | undefined): secret is string {
  return typeof secret === "string" && secret.length >= MIN_CRON_SECRET_LENGTH;
}

/** The token of `Authorization: Bearer <token>`, or null. */
export function bearerToken(header: string | null): string | null {
  const match = /^Bearer\s+(\S+)\s*$/.exec(header ?? "");
  return match?.[1] ?? null;
}

/**
 * True when the request may run the job. GET needs the Vercel Bearer token
 * (CRON_SECRET); POST needs X-Cron-Secret equal to `postSecretName` in the environment.
 * Any other method, header combination or a short secret is refused.
 */
export function cronRequestAuthorized(
  request: { method: string; headers: Headers },
  postSecretName: "SMS_CRON_SECRET" | "MAINTENANCE_CRON_SECRET",
  env: Env = process.env,
): boolean {
  if (request.method === "GET") {
    const secret = env.CRON_SECRET;
    return (
      strongEnough(secret) && sameSecret(bearerToken(request.headers.get("authorization")), secret)
    );
  }
  if (request.method === "POST") {
    const secret = env[postSecretName];
    return strongEnough(secret) && sameSecret(request.headers.get("x-cron-secret"), secret);
  }
  return false;
}
