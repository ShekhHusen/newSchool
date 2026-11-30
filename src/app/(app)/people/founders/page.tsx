import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { FoundersPage } from "./founders-page";

export const metadata = { title: "Founders · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Founders (FIELDS Masters §19, FR-6): the Owner edits; the Accountant views (not the Manager, D-127). */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return <FoundersPage canEdit={me.roles.includes("owner")} />;
}
