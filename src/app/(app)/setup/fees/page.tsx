import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { canEditMoney } from "../role";
import { FeesPage } from "./fees-page";

export const metadata = { title: "Classes and Fees · SchoolFlow" };
export const dynamic = "force-dynamic";

export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return <FeesPage canEdit={canEditMoney(me)} />;
}
