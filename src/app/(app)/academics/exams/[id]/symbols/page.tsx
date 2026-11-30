import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { SymbolsPage } from "./symbols-page";

export const metadata = { title: "Symbol numbers · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Symbol numbers and admit cards of one exam (T3.3): Owner and Manager. */
export default async function SymbolsRoute({ params }: { params: Promise<{ id: string }> }) {
  const me = await currentMe();
  if (!me) redirect("/login");
  return <SymbolsPage examId={(await params).id} isOwner={me.roles.includes("owner")} />;
}
