import type { NextRequest } from "next/server";
import type { Context } from "@/modules/purchasing/server/routes";
import { deleteMaster } from "@/modules/hostel/server/routes";

export const dynamic = "force-dynamic";

/** DELETE /api/v1/hostel-beds/:id (O, M): only a bed no student ever used; else 409 IN_USE. */
export async function DELETE(request: NextRequest, context: Context) {
  return deleteMaster(request, context, "bed");
}
