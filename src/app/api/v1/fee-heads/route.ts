import { collectionRoutes } from "@/modules/money-setup/server/route-factory";

export const dynamic = "force-dynamic";

/** GET /api/v1/fee-heads (O, M, A; paged, D-047) · POST (O, A; audited). */
const routes = collectionRoutes("fee_heads", "fee heads");
export const GET = routes.GET;
export const POST = routes.POST;
