import { redirect } from "next/navigation";
import type { SupabaseClient } from "@supabase/supabase-js";
import { PrintButton } from "@/components/money/print-button";
import { BS_MONTHS_EN, adToBs, formatBs, todayAd } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import { createServerSupabase } from "@/lib/supabase/server";
import { fetchMe } from "@/modules/auth/server/me";

export const metadata = { title: "Route list · SchoolFlow" };
export const dynamic = "force-dynamic";
const CHUNK = 100;

type RouteList = {
  route: {
    name: string;
    vehicle_no: string | null;
    driver_name: string | null;
    driver_phone: string | null;
    capacity: number | null;
  };
  school: { name: string; address: string | null };
  total: number;
  fee_total_paisa: number;
  rows: {
    student_id: string;
    student_no: string;
    full_name: string;
    class_name: string;
    section_name: string | null;
    stop_name: string;
    fee_paisa: number;
    start_bs_year: number;
    start_bs_month: number;
    guardian_phone: string | null;
  }[];
};

/** A4 portrait route list for the driver and office: students by stop, 100 per part. */
export default async function RouteListPrint({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | undefined>>;
}) {
  const supabase = await createServerSupabase();
  const me = await fetchMe(supabase);
  if (!me) redirect("/login");
  const params = await searchParams;
  const routeId = /^[0-9a-f-]{36}$/i.test(params.route ?? "") ? params.route : null;
  if (!routeId) return <p>Choose the route on Setup &gt; Transport.</p>;
  const part = Math.max(0, Number(params.part) || 0);
  const { data, error } = await (supabase as unknown as SupabaseClient).rpc("route_students", {
    p_route: routeId,
    p_stop: null,
    p_limit: CHUNK,
    p_offset: part * CHUNK,
  });
  if (error || !data) return <p>You cannot print this route list.</p>;
  const list = data as RouteList;
  const parts = Math.max(1, Math.ceil(list.total / CHUNK));
  const cell = "border border-line-strong px-1 py-0.5";
  const { route } = list;

  return (
    <div className="flex flex-col gap-2 text-xs">
      <PrintButton />
      <header className="border-b border-line-strong pb-1">
        <h1 className="text-base font-semibold">{list.school.name}</h1>
        <p className="text-sm font-medium">Route list · {route.name}</p>
        <p>
          {[
            route.vehicle_no && `Vehicle ${route.vehicle_no}`,
            route.driver_name &&
              `Driver ${route.driver_name}${route.driver_phone ? ` (${route.driver_phone})` : ""}`,
            `${list.total} students${route.capacity ? ` for ${route.capacity} seats` : ""}`,
            parts > 1 ? `Part ${part + 1} of ${parts}` : "",
          ]
            .filter(Boolean)
            .join(" · ")}
        </p>
      </header>
      <table className="w-full border-collapse">
        <thead>
          <tr>
            <th className={`${cell} text-left`}>#</th>
            <th className={`${cell} text-left`}>Stop</th>
            <th className={`${cell} text-left`}>Student</th>
            <th className={`${cell} text-left`}>Class</th>
            <th className={`${cell} text-left`}>Guardian phone</th>
            <th className={`${cell} text-left`}>Fee from</th>
            <th className={`${cell} text-right`}>Fee</th>
          </tr>
        </thead>
        <tbody>
          {list.rows.map((row, index) => (
            <tr key={row.student_id}>
              <td className={cell}>{part * CHUNK + index + 1}</td>
              <td className={cell}>{row.stop_name}</td>
              <td className={cell}>
                {row.full_name} ({row.student_no})
              </td>
              <td className={cell}>
                {row.section_name ? `${row.class_name} ${row.section_name}` : row.class_name}
              </td>
              <td className={cell}>{row.guardian_phone ?? ""}</td>
              <td className={cell}>
                {BS_MONTHS_EN[row.start_bs_month - 1]} {row.start_bs_year}
              </td>
              <td className={`${cell} text-right`}>{formatRs(row.fee_paisa)}</td>
            </tr>
          ))}
        </tbody>
        <tfoot>
          <tr>
            <td className={`${cell} font-semibold`} colSpan={6}>
              Monthly fees of the route
            </td>
            <td className={`${cell} text-right font-semibold`}>{formatRs(list.fee_total_paisa)}</td>
          </tr>
        </tfoot>
      </table>
      {parts > 1 && (
        <p className="print:hidden">
          Parts:{" "}
          {Array.from({ length: parts }, (_, index) => (
            <a
              key={index}
              className="mr-2 text-primary underline"
              href={`?route=${routeId}&part=${index}`}
            >
              {index + 1}
            </a>
          ))}
        </p>
      )}
      <footer className="mt-4">Printed on {formatBs(adToBs(todayAd()), "D MMM YYYY")}</footer>
    </div>
  );
}
