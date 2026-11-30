import { redirect } from "next/navigation";
import type { SupabaseClient } from "@supabase/supabase-js";
import { PrintButton } from "@/components/money/print-button";
import { adToBs, formatBs, todayAd } from "@/lib/dates-bs";
import { createServerSupabase } from "@/lib/supabase/server";
import { fetchMe } from "@/modules/auth/server/me";
import { floorLabel, hostelTypeLabel, type Occupancy } from "@/modules/hostel/schemas";

export const metadata = { title: "Hostel room list · SchoolFlow" };
export const dynamic = "force-dynamic";
const CHUNK = 100;
const UUID = /^[0-9a-f-]{36}$/i;

/**
 * A4 portrait room list (T6.1): every bed by hostel, floor and room with the student on it,
 * 100 beds per part. Same filters as Occupancy; a warden prints only their own hostel (the
 * database decides). No fees on the print.
 */
export default async function HostelRoomListPrint({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | undefined>>;
}) {
  const supabase = await createServerSupabase();
  const me = await fetchMe(supabase);
  if (!me) redirect("/login");
  const params = await searchParams;
  const hostelId = UUID.test(params.hostelId ?? "") ? params.hostelId : null;
  const floor = /^-?\d{1,2}$/.test(params.floor ?? "") ? Number(params.floor) : null;
  const vacant = params.vacant === "1";
  const q = (params.q ?? "").slice(0, 100) || null;
  const part = Math.max(0, Number(params.part) || 0);
  const { data, error } = await (supabase as unknown as SupabaseClient).rpc("hostel_occupancy", {
    p_hostel: hostelId,
    p_floor: floor,
    p_vacant_only: vacant,
    p_q: q,
    p_limit: CHUNK,
    p_offset: part * CHUNK,
  });
  if (error || !data) return <p>You cannot print this room list.</p>;
  const list = data as Occupancy;
  const parts = Math.max(1, Math.ceil(list.total / CHUNK));
  const cell = "border border-line-strong px-1 py-0.5";
  const partLink = (index: number) => {
    const next = new URLSearchParams();
    if (hostelId) next.set("hostelId", hostelId);
    if (floor !== null) next.set("floor", String(floor));
    if (vacant) next.set("vacant", "1");
    if (q) next.set("q", q);
    next.set("part", String(index));
    return `?${next.toString()}`;
  };
  const title = hostelId && list.rows[0] ? list.rows[0].hostel_name : "All hostels";

  return (
    <div className="flex flex-col gap-2 text-xs">
      <PrintButton />
      <header className="border-b border-line-strong pb-1">
        <h1 className="text-base font-semibold">{me.school.name}</h1>
        <p className="text-sm font-medium">Hostel room list · {title}</p>
        <p>
          {[
            floor !== null ? floorLabel(floor) : "",
            vacant ? "Vacant beds only" : "",
            `${list.total} beds · ${list.occupied} occupied · ${list.vacant} vacant`,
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
            <th className={`${cell} text-left`}>Hostel</th>
            <th className={`${cell} text-left`}>Floor</th>
            <th className={`${cell} text-left`}>Room</th>
            <th className={`${cell} text-left`}>Bed</th>
            <th className={`${cell} text-left`}>Student</th>
            <th className={`${cell} text-left`}>Class</th>
            <th className={`${cell} text-left`}>Since</th>
          </tr>
        </thead>
        <tbody>
          {list.rows.map((row, index) => (
            <tr key={row.bed_id}>
              <td className={cell}>{part * CHUNK + index + 1}</td>
              <td className={cell}>
                {row.hostel_name} ({hostelTypeLabel(row.hostel_type)})
              </td>
              <td className={cell}>{floorLabel(row.floor)}</td>
              <td className={cell}>
                {row.room_no} ({row.room_students}/{row.capacity})
              </td>
              <td className={cell}>{row.bed_no}</td>
              <td className={cell}>
                {row.student_id ? `${row.student_name} (${row.student_no})` : "Vacant"}
              </td>
              <td className={cell}>
                {row.class_name
                  ? row.section_name
                    ? `${row.class_name} ${row.section_name}`
                    : row.class_name
                  : ""}
              </td>
              <td className={cell}>
                {row.start_date ? formatBs(adToBs(row.start_date), "D MMM YYYY") : ""}
              </td>
            </tr>
          ))}
        </tbody>
      </table>
      {parts > 1 && (
        <p className="print:hidden">
          Parts:{" "}
          {Array.from({ length: parts }, (_, index) => (
            <a key={index} className="mr-2 text-primary underline" href={partLink(index)}>
              {index + 1}
            </a>
          ))}
        </p>
      )}
      <footer className="mt-4">Printed on {formatBs(adToBs(todayAd()), "D MMM YYYY")}</footer>
    </div>
  );
}
