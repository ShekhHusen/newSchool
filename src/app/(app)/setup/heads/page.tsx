import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { canEditMoney } from "../role";
import { HeadsPage } from "./heads-page";

export const metadata = { title: "Income and Expense Heads · SchoolFlow" };
export const dynamic = "force-dynamic";

export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return <HeadsPage canEdit={canEditMoney(me)} />;
}
