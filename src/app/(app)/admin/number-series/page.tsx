import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { NumberSeriesPage } from "./number-series-page";
import { SymbolPatternCard } from "./symbol-pattern-card";

export const metadata = { title: "Number Series · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Number series (D-048): Owner and Accountant design; Manager views. Symbol pattern: O/M (D-107). */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  const academic = me.roles.includes("owner") || me.roles.includes("manager");
  return (
    <div className="flex flex-col gap-6">
      <NumberSeriesPage canEdit={me.roles.includes("owner") || me.roles.includes("accountant")} />
      {academic && <SymbolPatternCard />}
    </div>
  );
}
