import { PLACEHOLDER_EMAIL_DOMAIN } from "./config";

/** Usernames: lowercase letters, digits, dot, dash, underscore; 2-50 (matches the DB check). */
export const USERNAME_PATTERN = /^[a-z0-9][a-z0-9._-]{1,49}$/;

/** Trimmed and lowercased: usernames and emails are case-insensitive. */
export function normalizeIdentifier(raw: string): string {
  return raw.trim().toLowerCase();
}

/** ARCHITECTURE §19: an identifier with "@" is an email, otherwise a username. */
export function isEmailIdentifier(identifier: string): boolean {
  return identifier.includes("@");
}

/**
 * Lockout key: the account when known (username and email share one counter),
 * otherwise the typed identifier, so unknown names lock exactly like real ones.
 */
export function lockKey(userId: string | null, identifier: string): string {
  return userId ? `user:${userId}` : `id:${normalizeIdentifier(identifier)}`;
}

/**
 * Supabase Auth login address for a user without a real email (D-074), e.g.
 * `ram.3f2a9c01b7d4@no-email.schoolflow.invalid`. The 12 hex characters of the
 * school id keep it unique across schools; the local part stays within 64 chars.
 */
export function placeholderEmail(username: string, schoolId: string): string {
  const name = normalizeIdentifier(username);
  if (!USERNAME_PATTERN.test(name)) throw new Error("Username is not valid.");
  const school = schoolId.replace(/-/g, "").toLowerCase().slice(0, 12);
  if (!/^[0-9a-f]{12}$/.test(school)) throw new Error("School id is not valid.");
  return `${name}.${school}@${PLACEHOLDER_EMAIL_DOMAIN}`;
}

export function isPlaceholderEmail(email: string | null | undefined): boolean {
  return Boolean(email && email.toLowerCase().endsWith(`@${PLACEHOLDER_EMAIL_DOMAIN}`));
}

/** Only same-site paths are allowed after login (no open redirect). */
export function safeNextPath(next: string | null | undefined): string {
  if (!next || !next.startsWith("/") || next.startsWith("//") || next.startsWith("/\\")) return "/";
  if (next.startsWith("/login") || next.startsWith("/api/")) return "/";
  return next;
}
