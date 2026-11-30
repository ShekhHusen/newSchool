import type { NextResponse } from "next/server";
import type { Role } from "@/lib/roles";
import { requireApiUser } from "@/modules/auth/server/guard";
import { clientIp } from "@/modules/auth/server/request-info";
import type { Me } from "@/modules/auth/schemas";

/** PRD §4: employees view O/M/A, create/edit O/M; login link O. The database checks again. */
export async function requireEmployeeRole(
  request: Request,
  roles: readonly Role[],
): Promise<
  | { me: Me; actor: { userId: string; schoolId: string; ip: string }; response?: never }
  | { me?: never; actor?: never; response: NextResponse }
> {
  const guard = await requireApiUser({ roles });
  if (guard.response) return { response: guard.response };
  return {
    me: guard.me,
    actor: { userId: guard.me.userId, schoolId: guard.me.school.id, ip: clientIp(request.headers) },
  };
}

export const EDITORS: readonly Role[] = ["owner", "manager"];
export const VIEWERS: readonly Role[] = ["owner", "manager", "accountant"];
