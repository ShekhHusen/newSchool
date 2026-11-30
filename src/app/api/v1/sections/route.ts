import { sectionSchema } from "@/modules/academics/schemas";
import { createHandler } from "@/modules/academics/server/route-factory";

export const dynamic = "force-dynamic";

/** POST /api/v1/sections `{ class_id, name }` (O, M). Sections are listed in the class detail. */
export const POST = createHandler("sections", sectionSchema);
