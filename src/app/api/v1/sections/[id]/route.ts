import { sectionEditSchema } from "@/modules/academics/schemas";
import { deleteHandler, updateHandler } from "@/modules/academics/server/route-factory";

export const dynamic = "force-dynamic";

/** PATCH /api/v1/sections/:id `{ name }` (O, M); DELETE only when unused. */
export const PATCH = updateHandler("sections", sectionEditSchema);
export const DELETE = deleteHandler("sections");
