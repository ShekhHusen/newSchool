import { notFound, redirect } from "next/navigation";
import type { SupabaseClient } from "@supabase/supabase-js";
import { PrintButton } from "@/components/money/print-button";
import { BS_MONTHS_EN, adToBs, formatBs } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import { createServerSupabase } from "@/lib/supabase/server";
import { fetchMe } from "@/modules/auth/server/me";

export const metadata = { title: "Payslip · SchoolFlow" };
export const dynamic = "force-dynamic";

type Line = {
  key: string;
  label: string;
  kind: "earning" | "deduction" | "employer";
  full_paisa: number | null;
  amount_paisa: number;
};
type Detail = {
  slip: {
    pay_basis: string;
    basis_days: number;
    payable_days: number;
    basic_paisa: number;
    gross_paisa: number;
    earned_paisa: number;
    onetime_earnings_paisa: number;
    net_paisa: number;
    paid_paisa: number;
    lines: Line[];
  };
  run: {
    bs_year: number;
    bs_month: number;
    status: string;
    period_end: string;
    remark: string | null;
  };
  employee: { code: string; full_name: string; designation: string; employment_type: string };
  school: { name: string; address: string | null };
  payments: {
    payment_no: string;
    paid_on: string;
    amount_paisa: number;
    method: string;
    status: string;
  }[];
};

const bs = (ad: string) => {
  try {
    return formatBs(adToBs(ad), "D MMMM YYYY");
  } catch {
    return ad;
  }
};

/** A4 payslip (FR-54). The office opens any slip; an employee only their own verified slip, else 404. */
export default async function PayslipPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  const supabase = await createServerSupabase();
  const me = await fetchMe(supabase);
  if (!me) redirect("/login");
  if (!/^[0-9a-f-]{36}$/i.test(id)) notFound();
  const { data } = await (supabase as unknown as SupabaseClient).rpc("salary_slip_detail", {
    p_slip: id,
  });
  const detail = data as Detail | null;
  if (!detail) notFound();
  const { slip, run, employee, school } = detail;
  const earnings = slip.lines.filter((line) => line.kind === "earning");
  const deductions = slip.lines.filter((line) => line.kind === "deduction");
  const employer = slip.lines.filter((line) => line.kind === "employer");
  const sum = (lines: Line[]) => lines.reduce((total, line) => total + line.amount_paisa, 0);
  const month = `${BS_MONTHS_EN[run.bs_month - 1]} ${run.bs_year}`;

  return (
    <>
      <PrintButton />
      <section className="relative flex flex-col gap-3 border border-line-strong p-5 text-sm">
        {(run.status === "reversed" ||
          run.status === "draft" ||
          run.status === "awaiting_approval") && (
          <p className="absolute right-4 top-4 rounded border border-alert px-2 text-base font-semibold text-alert">
            {run.status === "reversed" ? "REVERSED" : "DRAFT"}
          </p>
        )}
        <header className="text-center">
          <p className="text-lg font-semibold">{school.name}</p>
          {school.address && <p>{school.address}</p>}
          <p className="font-medium">Payslip · {month}</p>
        </header>
        <div className="grid grid-cols-2 gap-x-4">
          <p>
            Employee: <span className="font-medium">{employee.full_name}</span> ({employee.code})
          </p>
          <p>Designation: {employee.designation}</p>
          <p>
            {slip.pay_basis === "daily" ? "Daily rate" : "Monthly gross"}:{" "}
            {formatRs(slip.pay_basis === "daily" ? slip.basic_paisa : slip.gross_paisa)}
          </p>
          <p>
            Payable days: {Number(slip.payable_days)}
            {slip.pay_basis === "daily" ? "" : ` of ${slip.basis_days}`}
          </p>
          <p>Credited on: {bs(run.period_end)}</p>
        </div>
        <div className="grid grid-cols-2 gap-4">
          <table className="w-full border-collapse">
            <thead>
              <tr className="border-b border-line-strong">
                <th className="py-1 text-left font-medium">Earnings</th>
                <th className="py-1 text-right font-medium">Rs.</th>
              </tr>
            </thead>
            <tbody>
              {earnings.map((line) => (
                <tr key={line.key} className="border-b border-line">
                  <td className="py-1">{line.label}</td>
                  <td className="py-1 text-right tabular-nums">{formatRs(line.amount_paisa)}</td>
                </tr>
              ))}
              <tr>
                <td className="py-1 font-medium">Total earnings</td>
                <td className="py-1 text-right font-semibold tabular-nums">
                  {formatRs(sum(earnings))}
                </td>
              </tr>
            </tbody>
          </table>
          <table className="w-full border-collapse">
            <thead>
              <tr className="border-b border-line-strong">
                <th className="py-1 text-left font-medium">Deductions</th>
                <th className="py-1 text-right font-medium">Rs.</th>
              </tr>
            </thead>
            <tbody>
              {deductions.map((line) => (
                <tr key={line.key} className="border-b border-line">
                  <td className="py-1">{line.label}</td>
                  <td className="py-1 text-right tabular-nums">{formatRs(line.amount_paisa)}</td>
                </tr>
              ))}
              <tr>
                <td className="py-1 font-medium">Total deductions</td>
                <td className="py-1 text-right font-semibold tabular-nums">
                  {formatRs(sum(deductions))}
                </td>
              </tr>
            </tbody>
          </table>
        </div>
        <p className="text-base">
          Net pay: <span className="font-semibold">{formatRs(slip.net_paisa)}</span> · Paid{" "}
          {formatRs(slip.paid_paisa)} · Unpaid {formatRs(slip.net_paisa - slip.paid_paisa)}
        </p>
        {employer.length > 0 && (
          <p className="text-ink-muted">
            School contribution (not deducted):{" "}
            {employer.map((line) => `${line.label} ${formatRs(line.amount_paisa)}`).join(", ")}
          </p>
        )}
        {run.remark && <p>Remark: {run.remark}</p>}
        {detail.payments.length > 0 && (
          <p>
            Payments:{" "}
            {detail.payments
              .map(
                (payment) =>
                  `${payment.payment_no} ${bs(payment.paid_on)} ${formatRs(payment.amount_paisa)} ${payment.method}${payment.status === "reversed" ? " (reversed)" : ""}`,
              )
              .join(" · ")}
          </p>
        )}
        <div className="mt-8 grid grid-cols-2 gap-8">
          <p className="border-t border-line-strong pt-1 text-center">Accountant</p>
          <p className="border-t border-line-strong pt-1 text-center">Employee</p>
        </div>
      </section>
    </>
  );
}
