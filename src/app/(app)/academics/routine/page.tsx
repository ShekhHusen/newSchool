import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { RoutinePage } from "./routine-page";

export const metadata = { title: "Class Routine · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Class routine (T3.8): everyone reads; Owner and Manager edit. */
export default async function RoutineRoute() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return <RoutinePage canEdit={me.roles.includes("owner") || me.roles.includes("manager")} />;
}
