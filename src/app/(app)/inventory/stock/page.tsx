import { Suspense } from "react";
import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { canEditMoney } from "../../setup/role";
import { StockPage } from "./stock-page";

export const metadata = { title: "Stock · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Stock as of today, stock ledger, opening stock and adjustments (FR-30, FR-33). */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return (
    <Suspense>
      <StockPage canEdit={canEditMoney(me)} />
    </Suspense>
  );
}
