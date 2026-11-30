import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { YearEndPage } from "./year-end-page";

export const metadata = { title: "Year-End · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Year-end rollover (T3.9): Owner and Manager prepare; only the Owner closes the year. */
export default async function YearEndRoute() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return <YearEndPage isOwner={me.roles.includes("owner")} />;
}
