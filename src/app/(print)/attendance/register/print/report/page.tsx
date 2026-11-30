import { redirect } from "next/navigation";
import type { SupabaseClient } from "@supabase/supabase-js";
import { PrintButton } from "@/components/money/print-button";
import { adToBs, formatBs } from "@/lib/dates-bs";
import { createServerSupabase } from "@/lib/supabase/server";
import { fetchMe } from "@/modules/auth/server/me";
import {
  classesCsv,
  classesQuerySchema,
  summaryCsv,
  summaryQuerySchema,
  type ClassReport,
  type Summary,
} from "@/modules/attendance/reports";

export const metadata = { title: "Attendance report · SchoolFlow" };
export const dynamic = "force-dynamic";
const CHUNK = 100;

/** A4 print of the attendance report or the class-wise report, 100 rows per part. */
export default async function ReportPrint({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | undefined>>;
}) {
  const supabase = (await createServerSupabase()) as unknown as SupabaseClient;
  const me = await fetchMe(await createServerSupabase());
  if (!me) redirect("/login");
  const params = await searchParams;
  const part = Math.max(0, Number(params.part) || 0);
  const paging = { p_limit: CHUNK, p_offset: part * CHUNK };
  let title = "Class-wise attendance";
  let lines: (string | number)[][] = [];
  let total = 0;
  if (params.report === "summary") {
    const query = summaryQuerySchema.safeParse(params);
    if (!query.success) return <p>Open this from the Attendance report page.</p>;
    const { data, error } = await supabase.rpc("attendance_summary", {
      p_kind: query.data.kind,
      p_from: query.data.from,
      p_to: query.data.to,
      p_class: null,
      p_section: query.data.sectionId ?? null,
      ...paging,
    });
    if (error || !data) return <p>You cannot print this report.</p>;
    title = query.data.kind === "student" ? "Student attendance report" : "Staff attendance report";
    lines = summaryCsv((data as Summary).rows).map((row) => row.map((cell) => cell ?? ""));
    total = (data as Summary).total;
  } else {
    const query = classesQuerySchema.safeParse(params);
    if (!query.success) return <p>Open this from the Class-wise page.</p>;
    const { data, error } = await supabase.rpc("class_attendance_report", {
      p_from: query.data.from,
      p_to: query.data.to,
      ...paging,
    });
    if (error || !data) return <p>You cannot print this report.</p>;
    lines = classesCsv((data as ClassReport).rows).map((row) => row.map((cell) => cell ?? ""));
    total = (data as ClassReport).total;
  }
  const [head, ...body] = lines;
  const from = params.from ?? "";
  const to = params.to ?? "";
  return (
    <div className="text-sm">
      <PrintButton />
      <h1 className="text-base font-semibold">
        {me.school.name} · {title}
      </h1>
      <p className="mb-2">
        {formatBs(adToBs(from))} to {formatBs(adToBs(to))} · part {part + 1} of{" "}
        {Math.max(1, Math.ceil(total / CHUNK))}
      </p>
      <table className="w-full border-collapse">
        <thead>
          <tr>
            {head?.map((cell) => (
              <th key={String(cell)} className="border border-line-strong px-1 text-left">
                {cell}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {body.map((row, index) => (
            <tr key={index}>
              {row.map((cell, column) => (
                <td key={column} className="border border-line-strong px-1">
                  {cell}
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
