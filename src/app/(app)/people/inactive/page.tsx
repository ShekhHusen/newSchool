import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { EmployeesList } from "../employees/employees-list";
import { StudentsList } from "../students/students-list";

export const metadata = { title: "Inactive lists · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Inactive lists (O/M/A): students (left, TC, passed out; re-admit here) and employees. */
export default async function InactivePage() {
  const me = await currentMe();
  if (!me) redirect("/login");
  const canEdit = me.roles.includes("owner") || me.roles.includes("manager");
  return (
    <div className="flex flex-col gap-8">
      <StudentsList canEdit={canEdit} status="inactive" />
      <EmployeesList
        canEdit={canEdit}
        canLinkLogin={me.roles.includes("owner")}
        canEditPrivate={me.roles.includes("owner")}
        status="inactive"
      />
    </div>
  );
}
