import { Suspense } from "react";
import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { EMPLOYEE_LEDGER_READERS } from "@/modules/reports/registry";
import { EmployeeLedger } from "./employee-ledger";

export const metadata = { title: "Employee ledger · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Employee (teacher) ledger (O, A only; T4.5, D-127): advances, salary credited, recoveries, payments. */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  if (!me.roles.some((role) => (EMPLOYEE_LEDGER_READERS as readonly string[]).includes(role)))
    redirect("/forbidden");
  return (
    <Suspense>
      <EmployeeLedger />
    </Suspense>
  );
}
