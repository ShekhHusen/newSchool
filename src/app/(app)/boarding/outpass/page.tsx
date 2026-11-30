import { Suspense } from "react";
import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { OutpassPage } from "./outpass-page";

export const metadata = { title: "Outpass and Guardian Visits · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Outpass and guardian visits (T6.4, D-136): Owner, Manager and wardens; the database checks each hostel. */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return (
    <Suspense>
      <OutpassPage />
    </Suspense>
  );
}
