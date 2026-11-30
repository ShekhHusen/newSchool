import { deleteHandler, updateHandler } from "@/modules/academics/server/route-factory";

export const dynamic = "force-dynamic";

/** PATCH /api/v1/subjects/:id (O, M); DELETE only when unused, else 409 (archive). */
export const PATCH = updateHandler("subjects");
export const DELETE = deleteHandler("subjects");
