import { classSubjectLinkSchema } from "@/modules/academics/schemas";
import { createHandler } from "@/modules/academics/server/route-factory";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/class-subjects `{ class_id, subject_id, teacher_employee_id, …optional }`
 * (O, M). Optional fields follow the class_subjects Configure screen (D-049).
 */
export const POST = createHandler("class_subjects", classSubjectLinkSchema);
