import { Suspense } from "react";
import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { RemindersPage } from "./reminders-page";

export const metadata = { title: "Collection Reminders · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Collection reminders (FR-21, D-124): O, M, A; the template is edited by O and A. */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return (
    <Suspense>
      <RemindersPage
        canEditTemplate={me.roles.includes("owner") || me.roles.includes("accountant")}
      />
    </Suspense>
  );
}
