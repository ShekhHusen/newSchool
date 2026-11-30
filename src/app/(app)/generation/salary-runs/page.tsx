import { Suspense } from "react";
import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { canEditMoney } from "../../setup/role";
import { SalaryRunsPage } from "./salary-runs-page";

export const metadata = { title: "Salary Runs · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Salary runs (PRD §4): O/A calculate, verify and pay; M views; the Owner approves when the setting is on. */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return (
    <Suspense>
      <SalaryRunsPage canEdit={canEditMoney(me)} isOwner={me.roles.includes("owner")} />
    </Suspense>
  );
}
