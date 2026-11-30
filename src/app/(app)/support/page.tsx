import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { SupportPage } from "./support-page";

export const metadata = { title: "Support Requests · SchoolFlow" };
export const dynamic = "force-dynamic";

/** T7.7 (D-145): problems reported during go-live support; the Owner sees all, others their own. */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return <SupportPage />;
}
