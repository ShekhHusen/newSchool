import type { NextRequest } from "next/server";
import type { Context } from "@/modules/purchasing/server/routes";
import { archiveMaster } from "@/modules/hostel/server/routes";

export const dynamic = "force-dynamic";

/** POST /api/v1/hostel-rooms/:id/archive `{ active }` (O, M): archive or restore; audited. */
export async function POST(request: NextRequest, context: Context) {
  return archiveMaster(request, context, "room");
}
