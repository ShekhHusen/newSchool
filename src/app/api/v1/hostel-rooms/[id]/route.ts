import type { NextRequest } from "next/server";
import { notFound } from "@/modules/money/server/money";
import { idOf, type Context } from "@/modules/purchasing/server/routes";
import { deleteMaster, saveMaster } from "@/modules/hostel/server/routes";

export const dynamic = "force-dynamic";

/** PATCH /api/v1/hostel-rooms/:id (O, M): a raised capacity adds the missing beds; audited. */
export async function PATCH(request: NextRequest, context: Context) {
  const id = await idOf(context);
  if (!id) return notFound("room");
  return saveMaster(request, "room", id, null);
}

/** DELETE /api/v1/hostel-rooms/:id (O, M): only a room no student ever used; else 409 IN_USE. */
export async function DELETE(request: NextRequest, context: Context) {
  return deleteMaster(request, context, "room");
}
