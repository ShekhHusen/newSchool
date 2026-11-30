import type { NextRequest } from "next/server";
import { portalRead } from "@/modules/portal/server/portal";

export const dynamic = "force-dynamic";

/** GET /api/v1/portal/me (portal session): school, parts shown, the number's children. */
export async function GET(request: NextRequest) {
  return portalRead(request, "portal_me");
}
