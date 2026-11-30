import { teacherSchema } from "@/modules/academics/schemas";
import { deleteHandler, updateHandler } from "@/modules/academics/server/route-factory";

export const dynamic = "force-dynamic";

/** PATCH /api/v1/class-subjects/:id (teacher and optional fields; O, M); DELETE removes it. */
export const PATCH = updateHandler("class_subjects", teacherSchema.partial());
export const DELETE = deleteHandler("class_subjects");
