import { Suspense } from "react";
import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { FOUNDER_READERS } from "@/modules/founders/schemas";
import { FounderStatement } from "./founder-statement";

export const metadata = { title: "Founder statement · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Founder statement (O, A only; T4.5, D-127): capital in, withdrawals, reversals and the balance held. */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  if (!me.roles.some((role) => (FOUNDER_READERS as readonly string[]).includes(role)))
    redirect("/forbidden");
  return (
    <Suspense>
      <FounderStatement />
    </Suspense>
  );
}
