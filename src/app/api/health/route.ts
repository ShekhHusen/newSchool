import { NextResponse } from "next/server";
import { createServerSupabase } from "@/lib/supabase/server";
import { trustedProxyMode } from "@/modules/auth/server/request-info";

export const dynamic = "force-dynamic";

/** GET /api/health: app is up and the database answers. Never cached. */
export async function GET() {
  const headers = { "Cache-Control": "no-store" };
  // D-152: without TRUSTED_PROXY every client is "unknown", so the login lockout cannot
  // tell people apart. The daily health check fails until it is set.
  if (process.env.NODE_ENV === "production" && trustedProxyMode() === "none") {
    return NextResponse.json(
      { error: { code: "INTERNAL", message: "TRUSTED_PROXY is not set." } },
      { status: 503, headers },
    );
  }
  try {
    const supabase = await createServerSupabase();
    const { data, error } = await supabase.rpc("health_check");
    if (error || data !== "ok") throw new Error(error?.message ?? "unexpected reply");
    return NextResponse.json({ data: { status: "ok", db: "ok" } }, { headers });
  } catch (cause) {
    console.error("health check failed", cause);
    return NextResponse.json(
      { error: { code: "INTERNAL", message: "Database is not reachable." } },
      { status: 503, headers },
    );
  }
}
