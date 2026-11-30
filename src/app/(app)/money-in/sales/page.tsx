import { Suspense } from "react";
import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { canEditMoney } from "../../setup/role";
import { SalesPage } from "./sales-page";

export const metadata = { title: "Sales · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Sales (FR-32, FIELDS Entries §7): O/A sell, M views the register. */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return (
    <Suspense>
      <SalesPage canEdit={canEditMoney(me)} />
    </Suspense>
  );
}
