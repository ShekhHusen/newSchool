import { redirect } from "next/navigation";
import { Suspense } from "react";
import { currentMe } from "@/modules/auth/server/current-me";
import { LeavePage } from "./leave-page";

export const metadata = { title: "Leave Applications · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Academics > Leave Applications (FR-44): everyone applies; O/M decide. */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  const has = (role: string) => me.roles.some((item) => item === role);
  return (
    <Suspense>
      <LeavePage
        canDecide={has("owner") || has("manager")}
        office={has("owner") || has("manager") || has("accountant")}
      />
    </Suspense>
  );
}
