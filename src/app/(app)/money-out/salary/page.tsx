import { Suspense } from "react";
import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { canEditMoney } from "../../setup/role";
import { SalaryPage } from "./salary-page";

export const metadata = { title: "Employees and Salary · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Employees and Salary (PRD §4): O/A edit structures, advances, one-time items; M views. */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return (
    <Suspense>
      <SalaryPage canEdit={canEditMoney(me)} />
    </Suspense>
  );
}
