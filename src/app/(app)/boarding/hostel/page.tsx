import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { HostelPage } from "./hostel-page";

export const metadata = { title: "Hostel · SchoolFlow" };
export const dynamic = "force-dynamic";

/**
 * Hostel (T6.1, D-133): Owner and Manager set up and allocate; the Accountant views (fee and
 * allocation); a warden sees only their own hostel's students. The database checks each read.
 */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  const canEdit = me.roles.includes("owner") || me.roles.includes("manager");
  const office = canEdit || me.roles.includes("accountant");
  // T6.2: the night roll call is for the Owner, the Manager and wardens (not the Accountant).
  return <HostelPage canEdit={canEdit} office={office} night={canEdit || me.isWarden} />;
}
