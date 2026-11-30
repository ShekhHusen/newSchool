import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { Organization } from "./organization";

export const metadata = { title: "Organization · SchoolFlow" };
export const dynamic = "force-dynamic";

/** School profile and years (PRD §4: Owner edits, Manager views). */
export default async function OrganizationPage() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return <Organization canEdit={me.roles.includes("owner")} />;
}
