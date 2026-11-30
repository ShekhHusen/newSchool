import { Suspense } from "react";
import { notFound, redirect } from "next/navigation";
import { ReportView } from "@/components/reports/report-view";
import { currentMe } from "@/modules/auth/server/current-me";
import { reportByName } from "@/modules/reports/registry";

export const dynamic = "force-dynamic";

type Props = { params: Promise<{ name: string }> };

export async function generateMetadata({ params }: Props) {
  const report = reportByName((await params).name);
  return { title: `${report?.title ?? "Report"} · SchoolFlow` };
}

/** One report of PRD §8 (T4.4a): roles per report; the API and the database check again. */
export default async function Page({ params }: Props) {
  const report = reportByName((await params).name);
  if (!report) notFound();
  const me = await currentMe();
  if (!me) redirect("/login");
  if (!me.roles.some((role) => report.roles.includes(role))) redirect("/forbidden");
  return (
    <Suspense>
      <ReportView name={report.name} />
    </Suspense>
  );
}
