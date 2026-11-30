import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { SubjectsList } from "./subjects-list";

export const metadata = { title: "Subjects · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Subjects (FIELDS §9, D-049): Owner and Manager manage; Accountant and Teacher read. */
export default async function SubjectsPage() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return <SubjectsList canEdit={me.roles.includes("owner") || me.roles.includes("manager")} />;
}
