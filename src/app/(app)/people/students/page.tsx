import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { StudentsList } from "./students-list";

export const metadata = { title: "Students · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Students (PRD §4: view O/M/A, a Teacher own classes; admission and edit O/M). */
export default async function StudentsPage() {
  const me = await currentMe();
  if (!me) redirect("/login");
  const canEdit = me.roles.includes("owner") || me.roles.includes("manager");
  const canTransport = canEdit || me.roles.includes("accountant");
  return <StudentsList canEdit={canEdit} canTransport={canTransport} status="active" />;
}
