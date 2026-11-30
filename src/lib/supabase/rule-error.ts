import { AccountError } from "@/modules/accounts/account-service";

/** A Postgres error as supabase-js returns it. */
export type PgError = { code?: string; message: string };

const sentence = (text: string) => `${text.charAt(0).toUpperCase()}${text.slice(1)}.`;

/**
 * Database rule error → AccountError, so `accountErrorResponse` returns the right API
 * error. Rule messages from our functions are written for the user and shown as they are.
 * - 42501 role refused · P0002 not found · 23505 duplicate · 23514 rule (409) · 22023 input (422)
 * - P0001 with a "DAY_CLOSED:" / "CLOSED_PERIOD:" prefix → 409 with that message
 */
export function ruleError(
  error: PgError,
  words: { notFound: string; duplicate?: string; forbidden?: string },
): Error {
  switch (error.code) {
    case "42501":
      return new AccountError(
        "forbidden",
        words.forbidden ?? "You do not have permission for this.",
      );
    case "P0002":
      return new AccountError("not_found", words.notFound);
    case "23505":
      return new AccountError("conflict", words.duplicate ?? "This is already used.");
    case "23514":
    case "P0001":
      return new AccountError("conflict", sentence(error.message.replace(/^[A-Z_]+: /, "")));
    case "22023":
    case "22P02":
    case "23502":
    case "22003":
      return new AccountError(
        "invalid",
        error.code === "22023" ? sentence(error.message) : "Some values are not valid.",
      );
    default:
      return new Error(`database call failed: ${error.message}`);
  }
}
