import { Suspense } from "react";
import { redirect } from "next/navigation";
import { createServerSupabase } from "@/lib/supabase/server";
import { currentMe } from "@/modules/auth/server/current-me";
import { getSettings } from "@/modules/organization/server/settings";
import { canEditMoney } from "../../setup/role";
import { PurchasesPage } from "./purchases-page";

export const metadata = { title: "Purchases · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Purchases (FR-31, FIELDS Entries §5): O/A post, M views the register. */
export default async function Page() {
  const supabase = await createServerSupabase();
  const me = await currentMe();
  if (!me) redirect("/login");
  const { values } = await getSettings(supabase);
  return (
    <Suspense>
      <PurchasesPage
        canEdit={canEditMoney(me)}
        vatEnabled={values.vat_enabled}
        vatRate={values.vat_rate_percent}
      />
    </Suspense>
  );
}
