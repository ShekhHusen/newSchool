import { COMMON_PASSWORDS } from "./common-passwords";

export const PASSWORD_MIN = 10;
/** Supabase Auth hashes with bcrypt, which reads at most 72 bytes. */
export const PASSWORD_MAX = 72;

export const PASSWORD_RULES = [
  `At least ${PASSWORD_MIN} characters`,
  "Not a common password",
  "Does not contain your username",
] as const;

/**
 * Problems with a new password (SECURITY §2), in plain English; empty when it is fine.
 * `username` and `email` are the user's own, to refuse passwords built from them.
 */
export function passwordProblems(
  password: string,
  context: { username?: string | null; email?: string | null } = {},
): string[] {
  const problems: string[] = [];
  const lower = password.toLowerCase();
  if (password.length < PASSWORD_MIN) problems.push(`Use at least ${PASSWORD_MIN} characters.`);
  if (new TextEncoder().encode(password).length > PASSWORD_MAX) {
    problems.push(`Use at most ${PASSWORD_MAX} characters.`);
  }
  if (password.trim() !== password) problems.push("Do not start or end with a space.");
  if (COMMON_PASSWORDS.has(lower) || /^(.)\1+$/.test(password)) {
    problems.push("This password is too common. Choose another.");
  }
  const username = context.username?.toLowerCase();
  const emailName = context.email?.toLowerCase().split("@")[0];
  if (
    (username && username.length >= 3 && lower.includes(username)) ||
    (emailName && emailName.length >= 3 && lower.includes(emailName))
  ) {
    problems.push("Do not use your username or email in the password.");
  }
  return problems;
}
