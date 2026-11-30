import { archiveHandler } from "@/modules/academics/server/route-factory";

export const dynamic = "force-dynamic";

/** POST /api/v1/classes/:id/archive `{ archived }` (O, M). */
export const POST = archiveHandler("classes");
