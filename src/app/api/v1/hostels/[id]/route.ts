import type { NextRequest } from "next/server";
import { notFound } from "@/modules/money/server/money";
import { idOf, type Context } from "@/modules/purchasing/server/routes";
import { deleteMaster, saveMaster } from "@/modules/hostel/server/routes";

export const dynamic = "force-dynamic";

/** PATCH /api/v1/hostels/:id (O, M): only the sent fields; audited. */
export async function PATCH(request: NextRequest, context: Context) {
  const id = await idOf(context);
  if (!id) return notFound("hostel");
  return saveMaster(request, "hostel", id, null);
}

/** DELETE /api/v1/hostels/:id (O, M): only a hostel no student ever used; else 409 IN_USE. */
export async function DELETE(request: NextRequest, context: Context) {
  return deleteMaster(request, context, "hostel");
}
