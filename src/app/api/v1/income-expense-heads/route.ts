import { collectionRoutes } from "@/modules/money-setup/server/route-factory";

export const dynamic = "force-dynamic";

/** GET /api/v1/income-expense-heads (O, M, A; paged, D-047) · POST (O, A; audited). */
const routes = collectionRoutes("income_expense_heads", "heads");
export const GET = routes.GET;
export const POST = routes.POST;
