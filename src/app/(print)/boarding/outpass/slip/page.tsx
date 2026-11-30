import { redirect } from "next/navigation";
import type { SupabaseClient } from "@supabase/supabase-js";
import { PrintButton } from "@/components/money/print-button";
import { adToBs, formatBs, todayAd } from "@/lib/dates-bs";
import { createServerSupabase } from "@/lib/supabase/server";
import { fetchMe } from "@/modules/auth/server/me";
import { outpassStatusLabel } from "@/modules/outpass/schemas";

export const metadata = { title: "Outpass · SchoolFlow" };
export const dynamic = "force-dynamic";

type Slip = {
  status: string;
  out_date: string;
  return_date: string;
  reason: string;
  pickup_by: string | null;
  pickup_phone: string | null;
  pickup_unregistered: boolean;
  decision_note: string | null;
  return_note: string | null;
  student_no: string;
  full_name: string;
  class_name: string | null;
  section_name: string | null;
  hostel_name: string;
  school_name: string;
  requested_by_name: string | null;
  decided_by_name: string | null;
};
const bs = (ad: string) => formatBs(adToBs(ad), "D MMMM YYYY");

/** Gate slip of one outpass (T6.4), the top half of an A4 page; Owner, Manager or the warden. */
export default async function OutpassSlip({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | undefined>>;
}) {
  const supabase = await createServerSupabase();
  const me = await fetchMe(supabase);
  if (!me) redirect("/login");
  const id = (await searchParams).id ?? "";
  if (!/^[0-9a-f-]{36}$/i.test(id)) return <p>Open the slip from the outpass list.</p>;
  const { data, error } = await (supabase as unknown as SupabaseClient).rpc("outpass_get", { p_id: id });
  if (error || !data) return <p>You cannot print this outpass.</p>;
  const slip = data as Slip;
  const line = (label: string, value: string | null) => (
    <tr>
      <th className="w-40 border border-line-strong px-2 py-1 text-left font-medium">{label}</th>
      <td className="border border-line-strong px-2 py-1">{value ?? ""}</td>
    </tr>
  );
  return (
    <div className="flex flex-col gap-3 text-sm">
      <PrintButton />
      <header className="border-b border-line-strong pb-1">
        <h1 className="text-base font-semibold">{slip.school_name}</h1>
        <p className="font-medium">Hostel outpass · {outpassStatusLabel(slip.status)}</p>
      </header>
      <table className="w-full border-collapse">
        <tbody>
          {line("Student", `${slip.full_name} (${slip.student_no})`)}
          {line("Class", slip.class_name ? `${slip.class_name}${slip.section_name ? ` ${slip.section_name}` : ""}` : null)}
          {line("Hostel", slip.hostel_name)}
          {line("Leaves on", bs(slip.out_date))}
          {line("Returns on", bs(slip.return_date))}
          {line("Reason", slip.reason)}
          {line(
            "Picked up by",
            [slip.pickup_by, slip.pickup_phone, slip.pickup_unregistered ? "NOT A SAVED GUARDIAN" : null]
              .filter(Boolean)
              .join(" · ") || null,
          )}
          {line("Requested by", slip.requested_by_name)}
          {line("Approved by", slip.status === "requested" ? "Not yet approved" : slip.decided_by_name)}
          {line("Note", [slip.decision_note, slip.return_note].filter(Boolean).join(" · ") || null)}
        </tbody>
      </table>
      <div className="mt-8 grid grid-cols-3 gap-6 text-center">
        <p className="border-t border-line-strong pt-1">Warden</p>
        <p className="border-t border-line-strong pt-1">Guardian</p>
        <p className="border-t border-line-strong pt-1">Gate</p>
      </div>
      <footer className="mt-2 text-xs">Printed on {formatBs(adToBs(todayAd()), "D MMM YYYY")}</footer>
    </div>
  );
}
