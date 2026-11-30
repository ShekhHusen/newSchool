import { collectionRoutes } from "@/modules/money-setup/server/route-factory";

export const dynamic = "force-dynamic";

/** GET /api/v1/concessions (O, M, A; paged, D-047) · POST (O, A; audited). */
const routes = collectionRoutes("concessions", "concessions");
export const GET = routes.GET;
export const POST = routes.POST;
