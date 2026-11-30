import { redirect } from "next/navigation";
import type { SupabaseClient } from "@supabase/supabase-js";
import { PrintButton } from "@/components/money/print-button";
import { adToBs, formatBs, todayAd } from "@/lib/dates-bs";
import { createServerSupabase } from "@/lib/supabase/server";
import { fetchMe } from "@/modules/auth/server/me";
import { outpassStatusLabel, type OutpassList } from "@/modules/outpass/schemas";

export const metadata = { title: "Outpass list · SchoolFlow" };
export const dynamic = "force-dynamic";
const CHUNK = 100;
const DATE = /^\d{4}-\d{2}-\d{2}$/;
const STATUSES = ["requested", "approved", "out", "overdue", "returned", "rejected", "cancelled", "expired"];
const bs = (ad: string) => formatBs(adToBs(ad), "D MMM YYYY");

/** A4 portrait outpass list (T6.4) with the screen's filters, 100 per part. */
export default async function OutpassListPrint({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | undefined>>;
}) {
  const supabase = await createServerSupabase();
  const me = await fetchMe(supabase);
  if (!me) redirect("/login");
  const params = await searchParams;
  const today = todayAd();
  const from = DATE.test(params.from ?? "") ? (params.from as string) : today;
  const to = DATE.test(params.to ?? "") ? (params.to as string) : today;
  const filter: Record<string, string> = {};
  if (/^[0-9a-f-]{36}$/i.test(params.hostelId ?? "")) filter.hostelId = params.hostelId as string;
  if (STATUSES.includes(params.status ?? "")) filter.status = params.status as string;
  const part = Math.max(0, Number(params.part) || 0);
  const { data, error } = await (supabase as unknown as SupabaseClient).rpc("outpass_list", {
    p_from: from,
    p_to: to,
    p_filter: filter,
    p_limit: CHUNK,
    p_offset: part * CHUNK,
  });
  if (error || !data) return <p>You cannot print this outpass list.</p>;
  const list = data as OutpassList;
  const parts = Math.max(1, Math.ceil(list.total / CHUNK));
  const cell = "border border-line-strong px-1 py-0.5";
  return (
    <div className="flex flex-col gap-2 text-xs">
      <PrintButton />
      <header className="border-b border-line-strong pb-1">
        <h1 className="text-base font-semibold">{me.school.name}</h1>
        <p className="text-sm font-medium">
          Outpasses · {bs(from)}
          {from !== to ? ` to ${bs(to)}` : ""} and every open one
        </p>
        <p>
          {list.totals.requested} waiting · {list.totals.out} out ({list.totals.overdue} past the return date) ·{" "}
          {list.totals.returned} returned ({list.totals.late} late){parts > 1 ? ` · Part ${part + 1} of ${parts}` : ""}
        </p>
      </header>
      <table className="w-full border-collapse">
        <thead>
          <tr>
            <th className={`${cell} text-left`}>#</th>
            <th className={`${cell} text-left`}>Student</th>
            <th className={`${cell} text-left`}>Hostel</th>
            <th className={`${cell} text-left`}>Away</th>
            <th className={`${cell} text-left`}>Reason</th>
            <th className={`${cell} text-left`}>Status</th>
          </tr>
        </thead>
        <tbody>
          {list.rows.map((row, index) => (
            <tr key={row.id}>
              <td className={cell}>{part * CHUNK + index + 1}</td>
              <td className={cell}>
                {row.full_name} ({row.student_no})
              </td>
              <td className={cell}>{row.hostel_name}</td>
              <td className={cell}>
                {bs(row.out_date)} to {bs(row.return_date)}
              </td>
              <td className={cell}>{row.reason}</td>
              <td className={cell}>
                {row.overdue ? "Out, past the return date" : outpassStatusLabel(row.status)}
                {row.status === "returned" && row.late ? " (late)" : ""}
              </td>
            </tr>
          ))}
        </tbody>
      </table>
      {parts > 1 && (
        <p className="print:hidden">
          Parts:{" "}
          {Array.from({ length: parts }, (_, index) => (
            <a
              key={index}
              className="mr-2 text-primary underline"
              href={`?${new URLSearchParams({ from, to, ...filter, part: String(index) }).toString()}`}
            >
              {index + 1}
            </a>
          ))}
        </p>
      )}
      <footer className="mt-4">Printed on {formatBs(adToBs(today), "D MMM YYYY")}</footer>
    </div>
  );
}
