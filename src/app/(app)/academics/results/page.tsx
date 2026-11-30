import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { ResultsPage } from "./results-page";

export const metadata = { title: "Results · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Verification and results (T3.5): Owner and Manager. Figures come from the database only. */
export default async function ResultsRoute() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return <ResultsPage isOwner={me.roles.includes("owner")} />;
}
