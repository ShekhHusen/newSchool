import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { DuesPage } from "./dues-page";

export const metadata = { title: "Dues · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Dues generation (PRD §4: Owner and Accountant run it; Manager views the runs). */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return <DuesPage canRun={me.roles.includes("owner") || me.roles.includes("accountant")} />;
}
