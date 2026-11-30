import { Suspense } from "react";
import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { MessLaundryPage } from "./mess-laundry-page";

export const metadata = { title: "Mess and Laundry · SchoolFlow" };
export const dynamic = "force-dynamic";

/**
 * Mess and Laundry (T6.3, D-135): plans and the Mess Fee (O, M edit; A view), the weekly menu
 * (O, M edit; office and wardens view), the laundry log (O, M any hostel; a warden own).
 */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  const canEdit = me.roles.includes("owner") || me.roles.includes("manager");
  const office = canEdit || me.roles.includes("accountant");
  return (
    <Suspense>
      <MessLaundryPage canEdit={canEdit} office={office} laundry={canEdit || me.isWarden} />
    </Suspense>
  );
}
