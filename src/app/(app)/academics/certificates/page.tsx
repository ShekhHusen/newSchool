import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { CertificatesPage } from "./certificates-page";

export const metadata = { title: "Certificates · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Certificates (T3.7): Owner and Manager; a TC and voiding are Owner only. */
export default async function CertificatesRoute() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return <CertificatesPage isOwner={me.roles.includes("owner")} />;
}
