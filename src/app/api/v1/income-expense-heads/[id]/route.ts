import { itemRoutes } from "@/modules/money-setup/server/route-factory";

export const dynamic = "force-dynamic";

/** PATCH /api/v1/income-expense-heads/:id (O, A) · DELETE (lines and concessions only; else 409). */
const routes = itemRoutes("income_expense_heads");
export const PATCH = routes.PATCH;
export const DELETE = routes.DELETE;
