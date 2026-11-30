import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { CutoverPage } from "./cutover-page";

export const metadata = { title: "Cut-over · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Cut-over to SchoolFlow (T7.3, D-141): Owner and Accountant. */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return <CutoverPage isOwner={me.roles.includes("owner")} />;
}
