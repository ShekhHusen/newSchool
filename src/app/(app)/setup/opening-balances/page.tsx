import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { OpeningBalances } from "./opening-balances";

export const metadata = { title: "Opening Balances · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Opening balances (T1.11, FR-20): Owner and Accountant post; Manager views. */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return (
    <OpeningBalances canPost={me.roles.includes("owner") || me.roles.includes("accountant")} />
  );
}
