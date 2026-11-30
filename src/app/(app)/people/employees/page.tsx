import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { EmployeesList } from "./employees-list";

export const metadata = { title: "Employees · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Employees (PRD §4: view O/M/A, create/edit O/M; the middleware shows 403 to a Teacher). */
export default async function EmployeesPage() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return (
    <EmployeesList
      canEdit={me.roles.includes("owner") || me.roles.includes("manager")}
      canLinkLogin={me.roles.includes("owner")}
      canEditPrivate={me.roles.includes("owner")}
      status="active"
    />
  );
}
