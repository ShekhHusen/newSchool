import { redirect } from "next/navigation";
import { Suspense } from "react";
import { currentMe } from "@/modules/auth/server/current-me";
import { SummaryPage } from "./summary-page";

export const metadata = { title: "Attendance Report · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Attendance report per student or employee (FR-43); opens on Today (D-046). */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return (
    <Suspense>
      <SummaryPage office={me.roles.some((role) => role !== "teacher")} />
    </Suspense>
  );
}
