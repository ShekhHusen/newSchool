import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { TransportPage } from "./transport-page";

export const metadata = { title: "Transport · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Transport routes and stops (FIELDS Masters §32-33, D-050): Owner and Manager edit; Accountant views. */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return <TransportPage canEdit={me.roles.includes("owner") || me.roles.includes("manager")} />;
}
