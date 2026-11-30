import { Suspense } from "react";
import { redirect } from "next/navigation";
import { createServerSupabase } from "@/lib/supabase/server";
import { currentMe } from "@/modules/auth/server/current-me";
import { getSettings } from "@/modules/organization/server/settings";
import { canEditMoney } from "../../setup/role";
import { CorrectionsPage } from "./corrections-page";

export const metadata = { title: "Reverse and Adjust · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Reverse or adjust any posted entry with a reason (FR-19, T1.16); Owner approval (D-027). */
export default async function Page() {
  const supabase = await createServerSupabase();
  const me = await currentMe();
  if (!me) redirect("/login");
  const { values } = await getSettings(supabase);
  return (
    <Suspense>
      <CorrectionsPage
        canEdit={canEditMoney(me)}
        isOwner={me.roles.includes("owner")}
        approvalOn={values.owner_approval_reversals_salary}
      />
    </Suspense>
  );
}
