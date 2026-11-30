import { itemRoutes } from "@/modules/money-setup/server/route-factory";

export const dynamic = "force-dynamic";

/** PATCH /api/v1/fee-plan-lines/:id (O, A) · DELETE (lines and concessions only; else 409). */
const routes = itemRoutes("student_fee_plan_lines");
export const PATCH = routes.PATCH;
export const DELETE = routes.DELETE;
