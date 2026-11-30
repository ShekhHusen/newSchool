import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { canEditMoney } from "../../setup/role";
import { SuppliersPage } from "./suppliers-page";

export const metadata = { title: "Suppliers · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Suppliers (FIELDS Masters §29): O/A edit, M views (PRD §4). */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return <SuppliersPage canEdit={canEditMoney(me)} />;
}
