import { notFound, redirect } from "next/navigation";
import { formatCell } from "@/components/reports/format-cell";
import { PrintButton } from "@/components/money/print-button";
import { todayAd } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import { createServerSupabase } from "@/lib/supabase/server";
import { fetchMe } from "@/modules/auth/server/me";
import { reportByName } from "@/modules/reports/registry";
import { filterFor, reportQuerySchema } from "@/modules/reports/schemas";
import { rangeOf, readReport } from "@/modules/reports/server/run";
import { showBs } from "@/app/(app)/people/students/student-labels";

export const dynamic = "force-dynamic";
const CHUNK = 100;

type Props = {
  params: Promise<{ name: string }>;
  searchParams: Promise<Record<string, string | undefined>>;
};

/** A4 portrait print of one report (T4.4a), 100 rows per part; dark lines, no fills. */
export default async function ReportPrint({ params, searchParams }: Props) {
  const report = reportByName((await params).name);
  if (!report) notFound();
  const me = await fetchMe(await createServerSupabase());
  if (!me) redirect("/login");
  if (!me.roles.some((role) => report.roles.includes(role))) redirect("/forbidden");
  const search = await searchParams;
  const query = reportQuerySchema.safeParse(search);
  if (!query.success) return <p>The filter of this print is not valid.</p>;
  const range = rangeOf(query.data);
  const filter = filterFor(report, query.data);
  if (report.requires && !filter[report.requires]) {
    return <p>Choose the student or employee on the report page first.</p>;
  }
  const part = Math.max(0, Number(search.part) || 0);
  let data;
  try {
    data = await readReport(report, range, filter, CHUNK, part * CHUNK);
  } catch {
    return <p>You cannot print this report.</p>;
  }
  const parts = Math.max(1, Math.ceil(data.total / CHUNK));
  const cell = "border border-line-strong px-1 py-0.5";
  const partHref = (index: number) => {
    const next = new URLSearchParams(
      Object.entries(search).filter((entry): entry is [string, string] => entry[1] !== undefined),
    );
    next.set("part", String(index));
    return `?${next.toString()}`;
  };
  const banks = (data.meta?.banks ?? []) as {
    name: string;
    opening_paisa: number;
    closing_paisa: number;
  }[];
  const who = data.meta?.full_name
    ? `${String(data.meta.full_name)} (${String(data.meta.student_no ?? data.meta.code ?? "")})`
    : null;

  return (
    <div className="flex flex-col gap-2 text-xs">
      <PrintButton />
      <header className="border-b border-line-strong pb-1">
        <h1 className="text-base font-semibold">{me.school.name}</h1>
        <p className="text-sm font-medium">
          {report.title}
          {who ? ` · ${who}` : ""}
        </p>
        <p>
          {report.dateMode === "as_of"
            ? `As of ${showBs(range.to)}`
            : `${showBs(range.from)} to ${showBs(range.to)}`}
          {parts > 1 ? ` · Part ${part + 1} of ${parts}` : ""} · Prepared by {me.fullName}
        </p>
      </header>
      <table className="w-full border-collapse">
        <thead>
          <tr>
            {report.columns.map((column) => (
              <th
                key={column.key}
                className={`${cell} ${column.kind === "money" || column.kind === "count" || column.kind === "pct" ? "text-right" : "text-left"}`}
              >
                {column.header}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {data.rows.map((row, index) => (
            <tr key={index}>
              {report.columns.map((column) => (
                <td
                  key={column.key}
                  className={`${cell} ${column.kind === "money" || column.kind === "count" || column.kind === "pct" ? "text-right" : ""}`}
                >
                  {formatCell(column.kind, column.get(row), true)}
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
      <table className="ml-auto border-collapse">
        <tbody>
          {report.totals.map((total) => (
            <tr key={total.key}>
              <td className={cell}>{total.label} (whole filter)</td>
              <td className={`${cell} text-right font-semibold`}>
                {formatCell(total.kind, (data.totals[total.key] as number | undefined) ?? 0, true)}
              </td>
            </tr>
          ))}
          {banks.map((bank) => (
            <tr key={bank.name}>
              <td className={cell}>{bank.name} opening · closing</td>
              <td className={`${cell} text-right font-semibold`}>
                {formatRs(bank.opening_paisa)} · {formatRs(bank.closing_paisa)}
              </td>
            </tr>
          ))}
        </tbody>
      </table>
      {parts > 1 && (
        <p className="print:hidden">
          Parts:{" "}
          {Array.from({ length: parts }, (_, index) => (
            <a key={index} className="mr-2 text-primary underline" href={partHref(index)}>
              {index + 1}
            </a>
          ))}
        </p>
      )}
      <footer className="mt-4 flex justify-between pt-6">
        <span>Printed on {showBs(todayAd())}</span>
        <span className="border-t border-line-strong px-6">Signature</span>
      </footer>
    </div>
  );
}
