import type { NextResponse } from "next/server";
import { apiError } from "@/lib/errors";
import { requireApiUser } from "@/modules/auth/server/guard";
import { clientIp } from "@/modules/auth/server/request-info";
import { AccountError, type AccountDeps, type Actor } from "../account-service";
import { accountsDb } from "./accounts-db";
import { authAdmin } from "./auth-admin";

export const accountDeps: AccountDeps = {
  auth: authAdmin,
  db: accountsDb,
  log: (message) => console.error(message),
};

/** Owner only (PRD §4: users, roles, account access). The database checks again. */
export async function requireOwner(
  request: Request,
): Promise<{ actor: Actor; response?: never } | { actor?: never; response: NextResponse }> {
  const guard = await requireApiUser({ roles: ["owner"] });
  if (guard.response) return { response: guard.response };
  return {
    actor: {
      userId: guard.me.userId,
      schoolId: guard.me.school.id,
      ip: clientIp(request.headers),
    },
  };
}

/** AccountError → API error; anything else → 500 with a plain message. */
export function accountErrorResponse(cause: unknown): NextResponse {
  if (cause instanceof AccountError) {
    switch (cause.kind) {
      case "forbidden":
        return apiError("FORBIDDEN", cause.message);
      case "not_found":
        return apiError("NOT_FOUND", cause.message);
      case "conflict":
        return apiError("CONFLICT", cause.message);
      case "invalid":
        return apiError("VALIDATION_ERROR", cause.message);
      case "auth_service":
        return apiError("INTERNAL", cause.message, undefined, 502);
    }
  }
  console.error("account action failed", cause instanceof Error ? cause.message : cause);
  return apiError("INTERNAL", "Could not complete this. Try again.");
}
