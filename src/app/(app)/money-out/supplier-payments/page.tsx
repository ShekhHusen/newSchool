import { Suspense } from "react";
import { redirect } from "next/navigation";
import { createServerSupabase } from "@/lib/supabase/server";
import { currentMe } from "@/modules/auth/server/current-me";
import { getSettings } from "@/modules/organization/server/settings";
import { canEditMoney } from "../../setup/role";
import { SupplierPayments } from "./supplier-payments";

export const metadata = { title: "Supplier Payments · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Supplier payments (FIELDS Entries §6, D-053): O/A post, M views the register. */
export default async function Page() {
  const supabase = await createServerSupabase();
  const me = await currentMe();
  if (!me) redirect("/login");
  const { values } = await getSettings(supabase);
  return (
    <Suspense>
      <SupplierPayments canEdit={canEditMoney(me)} tdsEnabled={values.tds_enabled} />
    </Suspense>
  );
}
