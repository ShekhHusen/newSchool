import { redirect } from "next/navigation";
import type { SupabaseClient } from "@supabase/supabase-js";
import { PrintButton } from "@/components/money/print-button";
import { adToBs, formatBs, todayAd } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import { createServerSupabase } from "@/lib/supabase/server";
import { fetchMe } from "@/modules/auth/server/me";
import { statementQuerySchema, type Statement } from "@/modules/founders/schemas";

export const metadata = { title: "Founder statement · SchoolFlow" };
export const dynamic = "force-dynamic";
const CHUNK = 100;

const bs = (ad: string | undefined) => {
  if (!ad) return "";
  try {
    return formatBs(adToBs(ad), "D MMM YYYY");
  } catch {
    return ad;
  }
};

/** A4 portrait founder statement, 100 lines per part (D-047); dark lines, no fills. */
export default async function FounderStatementPrint({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | undefined>>;
}) {
  const supabase = await createServerSupabase();
  const me = await fetchMe(supabase);
  if (!me) redirect("/login");
  const params = await searchParams;
  const query = statementQuerySchema.safeParse(params);
  const founderId = /^[0-9a-f-]{36}$/i.test(params.founder ?? "") ? params.founder : null;
  if (!query.success || !founderId) return <p>Choose the founder on the Founder statement page.</p>;
  const part = Math.max(0, Number(params.part) || 0);
  const { data, error } = await (supabase as unknown as SupabaseClient).rpc("founder_statement", {
    p_founder: founderId,
    p_from: query.data.from ?? null,
    p_to: query.data.to ?? null,
    p_limit: CHUNK,
    p_offset: part * CHUNK,
  });
  if (error || !data) return <p>You cannot print this statement.</p>;
  const statement = data as Statement;
  const parts = Math.max(1, Math.ceil(statement.total / CHUNK));
  const held = (paisa: number) => formatRs(-paisa);
  const cell = "border border-line-strong px-1 py-0.5";

  return (
    <div className="flex flex-col gap-2 text-xs">
      <PrintButton />
      <header className="border-b border-line-strong pb-1">
        <h1 className="text-base font-semibold">{statement.school.name}</h1>
        {statement.school.address && <p>{statement.school.address}</p>}
        <p className="text-sm font-medium">
          Founder statement · {statement.founder.name}
          {statement.founder.phone ? ` · ${statement.founder.phone}` : ""}
        </p>
        <p>
          {query.data.from ? bs(query.data.from) : "From the start"} to{" "}
          {query.data.to ? bs(query.data.to) : "today"}
          {parts > 1 ? ` · Part ${part + 1} of ${parts}` : ""}
        </p>
      </header>
      <table className="w-full border-collapse">
        <thead>
          <tr>
            <th className={`${cell} text-left`}>Date</th>
            <th className={`${cell} text-left`}>Document</th>
            <th className={`${cell} text-left`}>Particulars</th>
            <th className={`${cell} text-right`}>Capital in</th>
            <th className={`${cell} text-right`}>Withdrawal</th>
            <th className={`${cell} text-right`}>Balance</th>
          </tr>
        </thead>
        <tbody>
          {part === 0 && (
            <tr>
              <td className={cell} colSpan={5}>
                Opening balance
              </td>
              <td className={`${cell} text-right`}>{held(statement.opening_paisa)}</td>
            </tr>
          )}
          {statement.rows.map((row) => (
            <tr key={row.id}>
              <td className={`${cell} whitespace-nowrap`}>{bs(row.entry_date)}</td>
              <td className={`${cell} whitespace-nowrap`}>
                {row.document_no ?? `#${row.entry_no}`}
              </td>
              <td className={cell}>
                {row.narration}
                {row.status === "reversed" ? " (REVERSED)" : ""}
              </td>
              <td className={`${cell} text-right`}>
                {row.credit_paisa ? formatRs(row.credit_paisa) : ""}
              </td>
              <td className={`${cell} text-right`}>
                {row.debit_paisa ? formatRs(row.debit_paisa) : ""}
              </td>
              <td className={`${cell} text-right`}>{held(row.balance_paisa)}</td>
            </tr>
          ))}
        </tbody>
        <tfoot>
          <tr>
            <td className={`${cell} font-semibold`} colSpan={3}>
              Total of the range · closing balance
            </td>
            <td className={`${cell} text-right font-semibold`}>
              {formatRs(statement.total_credit_paisa)}
            </td>
            <td className={`${cell} text-right font-semibold`}>
              {formatRs(statement.total_debit_paisa)}
            </td>
            <td className={`${cell} text-right font-semibold`}>{held(statement.closing_paisa)}</td>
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
              href={`?founder=${founderId}${query.data.from ? `&from=${query.data.from}` : ""}${query.data.to ? `&to=${query.data.to}` : ""}&part=${index}`}
            >
              {index + 1}
            </a>
          ))}
        </p>
      )}
      <footer className="mt-4 flex justify-between pt-6">
        <span>Printed on {bs(todayAd())}</span>
        <span className="border-t border-line-strong px-6">Owner signature</span>
      </footer>
    </div>
  );
}
