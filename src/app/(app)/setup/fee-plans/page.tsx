import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { canEditMoney } from "../role";
import { FeePlansPage } from "./fee-plans-page";

export const metadata = { title: "Student Fee Plans · SchoolFlow" };
export const dynamic = "force-dynamic";

export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return <FeePlansPage canEdit={canEditMoney(me)} />;
}
