import { collectionRoutes } from "@/modules/money-setup/server/route-factory";

export const dynamic = "force-dynamic";

/** GET /api/v1/bank-accounts (O, M, A; paged, D-047) · POST (O, A; audited). */
const routes = collectionRoutes("bank_accounts", "bank accounts");
export const GET = routes.GET;
export const POST = routes.POST;
