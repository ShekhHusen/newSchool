import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { canEditMoney } from "../../setup/role";
import { ItemsPage } from "./items-page";

export const metadata = { title: "Items · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Items and sizes (FR-30, FIELDS Masters §30-31): O/A edit, M views. */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return <ItemsPage canEdit={canEditMoney(me)} />;
}
