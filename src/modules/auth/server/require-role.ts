import type { NextResponse } from "next/server";
import type { Role } from "@/lib/roles";
import type { GuardOptions } from "../api-guard-decision";
import type { Me } from "../schemas";
import { requireApiUser } from "./guard";
import { clientIp } from "./request-info";

/** The signed-in user who calls a service-role function (the database checks the role again). */
export type Actor = { userId: string; schoolId: string; ip: string };

/**
 * Route guard for modules after T1.7: one of `roles` (convenience and clear errors,
 * SECURITY §3), plus the actor passed to the service-role functions.
 */
export async function requireRole(
  request: Request,
  roles?: readonly Role[],
  /** D-161: only for a path on the middleware's allow lists (`openWhile`). */
  extra?: Pick<GuardOptions, "openWhile">,
): Promise<
  { me: Me; actor: Actor; response?: never } | { me?: never; actor?: never; response: NextResponse }
> {
  const guard = await requireApiUser({ ...(roles ? { roles } : {}), ...(extra ?? {}) });
  if (guard.response) return { response: guard.response };
  return {
    me: guard.me,
    actor: { userId: guard.me.userId, schoolId: guard.me.school.id, ip: clientIp(request.headers) },
  };
}
