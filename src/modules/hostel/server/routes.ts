import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { notFound } from "@/modules/money/server/money";
import { configuredValues } from "@/modules/purchasing/server/configured";
import { idOf, type Context } from "@/modules/purchasing/server/routes";
import type { FieldValue } from "@/modules/form-config/field-config";
import { HOSTEL_EDITORS, archiveSchema, hostelToDatabase, roomToDatabase } from "../schemas";
import { NO_STORE, hostelErrorResponse, write } from "./db";

/*
 * Shared route bodies for the hostel masters (T6.1): create / edit through the Configure
 * screen fields, archive / restore and delete (only when never used). Owner and Manager;
 * the database checks the actor's role again.
 */
export type Kind = "hostel" | "room" | "bed";

const SCREEN = { hostel: "hostels", room: "hostel_rooms" } as const;
const TO_DB = { hostel: hostelToDatabase, room: roomToDatabase } as const;

/** POST (create) or PATCH (edit) a hostel or a room; `parent` = the hostel of a new room. */
export async function saveMaster(
  request: NextRequest,
  kind: "hostel" | "room",
  id: string | null,
  parent: string | null,
): Promise<NextResponse> {
  const auth = await requireRole(request, HOSTEL_EDITORS);
  if (auth.response) return auth.response;
  const body = await configuredValues(
    SCREEN[kind],
    auth.me.roles,
    await request.json().catch(() => null),
    id !== null,
  );
  if (body.response) return body.response;
  const values: Record<string, FieldValue> = TO_DB[kind](body.values);
  try {
    const saved = await write<string>(kind === "hostel" ? "hostel_save" : "hostel_room_save", {
      p_actor: auth.actor.userId,
      p_id: id,
      ...(kind === "room" ? { p_hostel: parent } : {}),
      p_values: values,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json(
      { data: { id: saved } },
      { status: id ? 200 : 201, headers: NO_STORE },
    );
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}

/** POST …/archive `{ active }`: archive or restore. */
export async function archiveMaster(request: NextRequest, context: Context, kind: Kind) {
  const auth = await requireRole(request, HOSTEL_EDITORS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound(kind);
  const body = archiveSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    await write("hostel_set_active", {
      p_actor: auth.actor.userId,
      p_kind: kind,
      p_id: id,
      p_active: body.data.active,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { saved: true } }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}

/** DELETE: only a hostel / room / bed no student ever used; else 409 IN_USE (archive it). */
export async function deleteMaster(request: NextRequest, context: Context, kind: Kind) {
  const auth = await requireRole(request, HOSTEL_EDITORS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound(kind);
  try {
    await write("hostel_delete", {
      p_actor: auth.actor.userId,
      p_kind: kind,
      p_id: id,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { deleted: true } }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
