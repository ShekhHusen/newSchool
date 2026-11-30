import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { NewYearPage } from "./new-year-page";

export const metadata = { title: "New-Year Setup · SchoolFlow" };
export const dynamic = "force-dynamic";

/** New-year setup copy (T3.9b): fees for Owner/Accountant, academic setup for Owner/Manager. */
export default async function NewYearRoute() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return <NewYearPage roles={me.roles} />;
}
