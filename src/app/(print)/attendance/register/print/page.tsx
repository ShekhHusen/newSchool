import { redirect } from "next/navigation";
import type { SupabaseClient } from "@supabase/supabase-js";
import { PrintButton } from "@/components/money/print-button";
import { adToBs, formatBs } from "@/lib/dates-bs";
import { createServerSupabase } from "@/lib/supabase/server";
import { fetchMe } from "@/modules/auth/server/me";
import { registerQuerySchema, type Register } from "@/modules/attendance/reports";

export const metadata = { title: "Attendance register · SchoolFlow" };
export const dynamic = "force-dynamic";
const CHUNK = 100;

/** A4 landscape print of the monthly register, 100 rows per part (D-047). */
export default async function RegisterPrint({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | undefined>>;
}) {
  const supabase = await createServerSupabase();
  const me = await fetchMe(supabase);
  if (!me) redirect("/login");
  const params = await searchParams;
  const query = registerQuerySchema.safeParse(params);
  if (!query.success) return <p>Choose the register on the Attendance Register page.</p>;
  const part = Math.max(0, Number(params.part) || 0);
  const { data, error } = await (supabase as unknown as SupabaseClient).rpc("attendance_register", {
    p_kind: query.data.kind,
    p_section: query.data.sectionId ?? null,
    p_from: query.data.from,
    p_to: query.data.to,
    p_limit: CHUNK,
    p_offset: part * CHUNK,
  });
  if (error || !data) return <p>You cannot print this register.</p>;
  const register = data as Register;
  const parts = Math.max(1, Math.ceil(register.total / CHUNK));
  const day = (ad: string) => Number(adToBs(ad).slice(8, 10));
  return (
    <div className="text-xs">
      <style>{"@page { size: A4 landscape; margin: 10mm; }"}</style>
      <PrintButton />
      <h1 className="text-base font-semibold">
        {me.school.name} · Attendance register · {formatBs(adToBs(register.from), "MMMM YYYY")}
      </h1>
      <p className="mb-2">
        Part {part + 1} of {parts} · Present {register.totals.present} · Absent{" "}
        {register.totals.absent} · Leave {register.totals.leave} · Holiday {register.totals.holiday}
      </p>
      <table className="w-full border-collapse">
        <thead>
          <tr>
            <th className="border border-line-strong px-1 text-left">Name</th>
            {register.days.map((ad) => (
              <th key={ad} className="border border-line-strong px-0.5">
                {day(ad)}
              </th>
            ))}
            <th className="border border-line-strong px-1">P</th>
            <th className="border border-line-strong px-1">A</th>
            <th className="border border-line-strong px-1">L</th>
            <th className="border border-line-strong px-1">H</th>
          </tr>
        </thead>
        <tbody>
          {register.rows.map((row) => (
            <tr key={row.id}>
              <td className="whitespace-nowrap border border-line-strong px-1">
                {row.roll ? `${row.roll}. ` : ""}
                {row.name}
              </td>
              {register.days.map((ad) => (
                <td key={ad} className="border border-line-strong px-0.5 text-center">
                  {row.marks[ad] ?? ""}
                </td>
              ))}
              <td className="border border-line-strong px-1 text-center">{row.present}</td>
              <td className="border border-line-strong px-1 text-center">{row.absent}</td>
              <td className="border border-line-strong px-1 text-center">{row.leave}</td>
              <td className="border border-line-strong px-1 text-center">{row.holiday}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
