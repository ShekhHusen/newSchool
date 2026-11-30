import { NextResponse } from "next/server";
import { accessOf, menuDataFor } from "@/config/modules";
import { requireApiUser } from "@/modules/auth/server/guard";

export const dynamic = "force-dynamic";

/** GET /api/v1/modules: the menu registry for the caller's roles (D-064). */
export async function GET() {
  const guard = await requireApiUser();
  if (guard.response) return guard.response;
  return NextResponse.json(
    { data: { groups: menuDataFor(accessOf(guard.me)) } },
    { headers: { "Cache-Control": "no-store" } },
  );
}
