import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { canEditMoney } from "../role";
import { BanksPage } from "./banks-page";

export const metadata = { title: "Bank Accounts · SchoolFlow" };
export const dynamic = "force-dynamic";

export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return <BanksPage canEdit={canEditMoney(me)} />;
}
