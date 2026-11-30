import Link from "@/components/ui/app-link";
import { redirect } from "next/navigation";
import type { SupabaseClient } from "@supabase/supabase-js";
import { PrintButton } from "@/components/money/print-button";
import { BS_MONTHS } from "@/config/form-fields";
import { adToBs, formatBs } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import { createServerSupabase } from "@/lib/supabase/server";
import { fetchMe } from "@/modules/auth/server/me";

export const metadata = { title: "Fee bills · SchoolFlow" };
export const dynamic = "force-dynamic";
const CHUNK = 200;

type Bill = {
  bill_no: string;
  student_no: string;
  full_name: string;
  roll_no: number | null;
  class_name: string;
  section_name: string | null;
  guardian_name: string | null;
  due_date: string | null;
  month_paisa: number;
  previous_paisa: number;
  lines: { label: string; amount_paisa: number; concession_paisa: number }[];
};

/** Print all fee bills of a month (D-052): one A4 page per bill, class and roll order, 200 per chunk. */
export default async function BillsPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | undefined>>;
}) {
  const supabase = await createServerSupabase();
  if (!(await fetchMe(supabase))) redirect("/login");
  const query = await searchParams;
  const year = Number(query.year);
  const month = Number(query.month);
  const chunk = Math.max(0, Number(query.chunk) || 0);
  const { data } = await (supabase as unknown as SupabaseClient).rpc("fee_bills_print", {
    p_bs_year: year,
    p_bs_month: month,
    p_limit: CHUNK,
    p_offset: chunk * CHUNK,
  });
  const result = data as {
    total: number;
    school: { name: string; address: string | null; phone: string | null };
    rows: Bill[];
  } | null;
  if (!result) return <p>No bills.</p>;
  const monthName = `${BS_MONTHS[month - 1]?.label ?? ""} ${year}`;
  const chunks = Math.ceil(result.total / CHUNK);
  return (
    <div>
      <div className="mb-3 flex items-center justify-between gap-2 print:hidden">
        <p className="text-sm">
          {result.total} bills · part {chunk + 1} of {Math.max(chunks, 1)}
          {chunk + 1 < chunks && (
            <>
              {" · "}
              <Link
                className="text-primary underline"
                href={`?year=${year}&month=${month}&chunk=${chunk + 1}`}
              >
                Next part
              </Link>
            </>
          )}
        </p>
        <PrintButton />
      </div>
      {result.rows.map((bill) => (
        <section
          key={bill.bill_no}
          className="mb-6 flex flex-col gap-2 border border-line-strong p-4 text-sm print:mb-0 print:break-after-page"
        >
          <header className="text-center">
            <p className="text-lg font-semibold">{result.school.name}</p>
            <p>{[result.school.address, result.school.phone].filter(Boolean).join(" · ")}</p>
            <p className="font-medium">Fee bill · {monthName}</p>
          </header>
          <div className="grid grid-cols-2 gap-x-4">
            <p>Bill no.: {bill.bill_no}</p>
            <p className="text-right">
              Due date: {bill.due_date ? formatBs(adToBs(bill.due_date), "D MMMM YYYY") : "—"}
            </p>
            <p>
              Student: {bill.student_no} {bill.full_name}
            </p>
            <p className="text-right">
              Class: {bill.class_name} {bill.section_name ?? ""}{" "}
              {bill.roll_no ? `· Roll ${bill.roll_no}` : ""}
            </p>
            {bill.guardian_name && <p>Guardian: {bill.guardian_name}</p>}
          </div>
          <table className="w-full border-collapse">
            <thead>
              <tr className="border-b border-line-strong text-left">
                <th className="py-1 font-medium">Particulars</th>
                <th className="py-1 text-right font-medium">Amount</th>
                <th className="py-1 text-right font-medium">Concession</th>
                <th className="py-1 text-right font-medium">Net</th>
              </tr>
            </thead>
            <tbody>
              {bill.lines.map((line, index) => (
                <tr key={index} className="border-b border-line">
                  <td className="py-1">{line.label}</td>
                  <td className="py-1 text-right">{formatRs(line.amount_paisa)}</td>
                  <td className="py-1 text-right">{formatRs(line.concession_paisa)}</td>
                  <td className="py-1 text-right">
                    {formatRs(line.amount_paisa - line.concession_paisa)}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
          <div className="flex flex-col items-end">
            <p>This month: {formatRs(bill.month_paisa)}</p>
            <p>Earlier dues: {formatRs(bill.previous_paisa)}</p>
            <p className="text-base font-semibold">
              Total to pay: {formatRs(bill.month_paisa + bill.previous_paisa)}
            </p>
          </div>
        </section>
      ))}
    </div>
  );
}
