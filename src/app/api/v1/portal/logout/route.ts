import { NextResponse, type NextRequest } from "next/server";
import { NO_STORE, call, clearCookie, sessionHash } from "@/modules/portal/server/portal";

export const dynamic = "force-dynamic";

/** POST /api/v1/portal/logout: ends this portal session and clears the cookie. */
export async function POST(request: NextRequest) {
  const hash = sessionHash(request);
  if (hash) await call("portal_logout", { p_token_hash: hash }).catch(() => undefined);
  return clearCookie(NextResponse.json({ data: { signedOut: true } }, { headers: NO_STORE }));
}
