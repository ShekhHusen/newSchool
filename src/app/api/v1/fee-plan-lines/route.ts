import { collectionRoutes } from "@/modules/money-setup/server/route-factory";

export const dynamic = "force-dynamic";

/** GET /api/v1/fee-plan-lines (O, M, A; paged, D-047) · POST (O, A; audited). */
const routes = collectionRoutes("student_fee_plan_lines", "fee plan lines");
export const GET = routes.GET;
export const POST = routes.POST;
