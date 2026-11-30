import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { ClassesPage } from "./classes-page";

export const metadata = { title: "Classes · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Classes, sections, class teachers and class subjects (FIELDS §7-12). O/M manage; A/T read. */
export default async function ClassesRoute() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return <ClassesPage canEdit={me.roles.includes("owner") || me.roles.includes("manager")} />;
}
