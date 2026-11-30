import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { AccountAccess } from "./account-access";

export const metadata = { title: "Account Access · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Account Access (PRD §4: Owner only; the middleware shows 403 to others). */
export default async function AccountAccessPage() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return <AccountAccess currentUserId={me.userId} />;
}
