import { redirect } from "next/navigation";
import type { SupabaseClient } from "@supabase/supabase-js";
import { PrintButton } from "@/components/money/print-button";
import { adToBs, formatBs, todayAd } from "@/lib/dates-bs";
import { createServerSupabase } from "@/lib/supabase/server";
import { fetchMe } from "@/modules/auth/server/me";
import type { LaundryList } from "@/modules/mess/schemas";

export const metadata = { title: "Laundry list · SchoolFlow" };
export const dynamic = "force-dynamic";
const CHUNK = 100;
const UUID = /^[0-9a-f-]{36}$/i;
const DATE = /^\d{4}-\d{2}-\d{2}$/;
const bs = (ad: string) => formatBs(adToBs(ad), "D MMM YYYY");

/** A4 portrait laundry list (T6.3): the same filters as the screen, 100 entries per part. */
export default async function LaundryPrint({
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
  if (UUID.test(params.hostelId ?? "")) filter.hostelId = params.hostelId as string;
  if (["given", "returned", "cancelled"].includes(params.status ?? "")) filter.status = params.status as string;
  const part = Math.max(0, Number(params.part) || 0);
  const { data, error } = await (supabase as unknown as SupabaseClient).rpc("laundry_list", {
    p_from: from,
    p_to: to,
    p_filter: filter,
    p_limit: CHUNK,
    p_offset: part * CHUNK,
  });
  if (error || !data) return <p>You cannot print this laundry list.</p>;
  const list = data as LaundryList;
  const parts = Math.max(1, Math.ceil(list.total / CHUNK));
  const cell = "border border-line-strong px-1 py-0.5";
  const link = (index: number) => {
    const next = new URLSearchParams({ from, to, ...filter, part: String(index) });
    return `?${next.toString()}`;
  };
  return (
    <div className="flex flex-col gap-2 text-xs">
      <PrintButton />
      <header className="border-b border-line-strong pb-1">
        <h1 className="text-base font-semibold">{me.school.name}</h1>
        <p className="text-sm font-medium">
          Laundry list · {bs(from)}
          {from !== to ? ` to ${bs(to)}` : ""}
        </p>
        <p>
          {list.totals.given} with the laundry ({list.totals.items_out} items) · {list.totals.returned} returned ·{" "}
          {list.totals.with_issue} with missing or damaged items{parts > 1 ? ` · Part ${part + 1} of ${parts}` : ""}
        </p>
      </header>
      <table className="w-full border-collapse">
        <thead>
          <tr>
            <th className={`${cell} text-left`}>#</th>
            <th className={`${cell} text-left`}>Given</th>
            <th className={`${cell} text-left`}>Student</th>
            <th className={`${cell} text-left`}>Hostel</th>
            <th className={`${cell} text-right`}>Items</th>
            <th className={`${cell} text-left`}>Returned</th>
            <th className={`${cell} text-left`}>Note</th>
          </tr>
        </thead>
        <tbody>
          {list.rows.map((row, index) => (
            <tr key={row.id}>
              <td className={cell}>{part * CHUNK + index + 1}</td>
              <td className={cell}>{bs(row.given_on)}</td>
              <td className={cell}>
                {row.full_name} ({row.student_no})
              </td>
              <td className={cell}>{row.hostel_name}</td>
              <td className={`${cell} text-right`}>{row.items_count}</td>
              <td className={cell}>
                {row.status === "returned"
                  ? `${bs(row.returned_on ?? row.given_on)} · ${row.returned_count} back`
                  : row.status === "cancelled"
                    ? "Cancelled"
                    : ""}
              </td>
              <td className={cell}>{[row.note, row.issue, row.cancel_reason].filter(Boolean).join(" · ")}</td>
            </tr>
          ))}
        </tbody>
      </table>
      {parts > 1 && (
        <p className="print:hidden">
          Parts:{" "}
          {Array.from({ length: parts }, (_, index) => (
            <a key={index} className="mr-2 text-primary underline" href={link(index)}>
              {index + 1}
            </a>
          ))}
        </p>
      )}
      <footer className="mt-4">Printed on {formatBs(adToBs(today), "D MMM YYYY")}</footer>
    </div>
  );
}
