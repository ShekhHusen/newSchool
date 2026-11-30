import { Suspense } from "react";
import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { FounderEntries } from "./founder-entries";

export const metadata = { title: "Founders and Payments · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Founder capital in and withdrawals (FR-6): the Owner posts and reverses; the Accountant views (T4.5, D-127). */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return (
    <Suspense>
      <FounderEntries
        canPost={me.roles.includes("owner")}
        canReverse={me.roles.includes("owner")}
      />
    </Suspense>
  );
}
