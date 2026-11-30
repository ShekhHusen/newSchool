import { redirect } from "next/navigation";
import type { SupabaseClient } from "@supabase/supabase-js";
import { PrintButton } from "@/components/money/print-button";
import { adToBs, formatBs, todayAd } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import { createServerSupabase } from "@/lib/supabase/server";
import { fetchMe } from "@/modules/auth/server/me";
import { STATUS_LABEL, isSeriesKey, takesFigure, type Readiness } from "@/modules/cutover/schemas";

export const metadata = { title: "Cut-over checklist · SchoolFlow" };
export const dynamic = "force-dynamic";

/** A4 cut-over checklist (T7.3): every check with the old and new figures, signed off on paper. */
export default async function CutoverPrint() {
  const supabase = await createServerSupabase();
  const me = await fetchMe(supabase);
  if (!me) redirect("/login");
  const { data, error } = await (supabase as unknown as SupabaseClient).rpc("cutover_readiness");
  if (error || !data) return <p>You cannot print the cut-over checklist.</p>;
  const ready = data as Readiness;
  const cell = "border border-line-strong px-1 py-0.5 align-top";
  const figure = (key: string, value: number | null) =>
    value === null ? "" : isSeriesKey(key) ? String(value) : formatRs(value);
  const bs = (ad?: string) => (ad ? formatBs(adToBs(ad), "D MMMM YYYY") : "not set");
  return (
    <div className="flex flex-col gap-2 text-xs">
      <PrintButton />
      <header className="border-b border-line-strong pb-1">
        <h1 className="text-base font-semibold">{me.school.name}</h1>
        <p className="text-sm font-medium">Cut-over checklist</p>
        <p>
          Openings as of {bs(ready.cutoff_date)} · Go-live {bs(ready.go_live_date)} ·{" "}
          {ready.ok ? "READY" : `NOT READY (${ready.counts?.fail ?? 0} problem(s))`}
        </p>
      </header>
      <table className="w-full border-collapse">
        <thead>
          <tr>
            <th className={`${cell} text-left`}>Check</th>
            <th className={`${cell} text-left`}>Status</th>
            <th className={`${cell} text-right`}>Old system</th>
            <th className={`${cell} text-right`}>SchoolFlow</th>
            <th className={`${cell} text-left`}>Detail</th>
          </tr>
        </thead>
        <tbody>
          {ready.checks.map((check) => (
            <tr key={check.key}>
              <td className={cell}>{check.label}</td>
              <td className={cell}>{STATUS_LABEL[check.status]}</td>
              <td className={`${cell} text-right`}>{takesFigure(check.key) ? figure(check.key, check.expected) : ""}</td>
              <td className={`${cell} text-right`}>{takesFigure(check.key) ? figure(check.key, check.actual) : ""}</td>
              <td className={cell}>{check.detail}</td>
            </tr>
          ))}
        </tbody>
      </table>
      <div className="mt-10 grid grid-cols-2 gap-10 text-center">
        <p className="border-t border-line-strong pt-1">Accountant (name, signature, date)</p>
        <p className="border-t border-line-strong pt-1">Owner (name, signature, date)</p>
      </div>
      <footer className="mt-4">Printed on {formatBs(adToBs(todayAd()), "D MMM YYYY")}</footer>
    </div>
  );
}
