"use client";

import { useState } from "react";
import Link from "@/components/ui/app-link";
import { monthLabel, STATUS_LABELS, useApi } from "@/components/salary/salary-ui";
import { Badge } from "@/components/ui/badge";
import { DataTable } from "@/components/ui/data-table";
import { EmptyState } from "@/components/ui/empty-state";
import { Pager } from "@/components/ui/pager";
import { ReportToolbar } from "@/components/ui/report-toolbar";
import { useListParams } from "@/components/ui/use-list-params";
import { formatRs } from "@/lib/format";
import { showBs } from "../../people/students/student-labels";

type Slip = {
  id: string;
  bs_year: number;
  bs_month: number;
  run_status: string;
  payable_days: number;
  basis_days: number;
  earned_paisa: number;
  onetime_earnings_paisa: number;
  statutory_paisa: number;
  other_deductions_paisa: number;
  advance_recovery_paisa: number;
  net_paisa: number;
  paid_paisa: number;
};
type Advance = {
  advance_no: string;
  given_on: string;
  amount_paisa: number;
  monthly_recovery_paisa: number;
  start_bs_year: number;
  start_bs_month: number;
  status: string;
  balance_paisa: number;
};
type Account = {
  employee: { code: string; full_name: string; designation: string } | null;
  salary_owed_paisa?: number;
  advance_balance_paisa?: number;
  advances?: Advance[];
  total?: number;
  slips?: Slip[];
};
type Line = {
  id: number;
  entry_date: string;
  narration: string;
  document_no: string | null;
  account_name: string;
  debit_paisa: number;
  credit_paisa: number;
  balance_paisa: number;
  status: string;
};
type Ledger = { opening_paisa: number; closing_paisa: number; total: number; rows: Line[] };

/** My Account (FR-54): own payslips, advances and ledger only. */
export function MyAccountPage() {
  const { params, update } = useListParams();
  const [slipPage, setSlipPage] = useState(1);
  const account = useApi<Account>(`/api/v1/me/salary?page=${slipPage}&pageSize=12`);
  const query = new URLSearchParams({ from: params.from, to: params.to, page: String(params.page), pageSize: String(params.pageSize) });
  const ledger = useApi<Ledger>(`/api/v1/me/ledger?${query.toString()}`);
  const data = account.data;

  if (account.status === "ready" && data && !data.employee) {
    return (
      <div className="flex flex-col gap-3">
        <h1 className="text-xl font-semibold">My Account</h1>
        <EmptyState message="Your login is not linked to an employee record. Ask the Owner to link it." />
      </div>
    );
  }

  return (
    <div className="flex flex-col gap-4">
      <h1 className="text-xl font-semibold">My Account</h1>
      {data?.employee && (
        <p className="text-sm">
          {data.employee.full_name} ({data.employee.code}) · {data.employee.designation} · Salary due to me{" "}
          <span className="font-semibold">{formatRs(data.salary_owed_paisa ?? 0)}</span> · Advance I owe{" "}
          <span className="font-semibold">{formatRs(data.advance_balance_paisa ?? 0)}</span>
        </p>
      )}
      <h2 className="font-medium">Payslips</h2>
      <DataTable
        caption="My payslips"
        status={account.status}
        rows={data?.slips ?? []}
        rowKey={(row) => row.id}
        emptyMessage="No verified salary yet."
        columns={[
          { key: "month", header: "Month", primary: true, cell: (row) => monthLabel(row.bs_year, row.bs_month) },
          { key: "days", header: "Days", numeric: true, lowPriority: true, cell: (row) => `${Number(row.payable_days)} / ${row.basis_days}` },
          { key: "earned", header: "Earned", numeric: true, cell: (row) => formatRs(row.earned_paisa + row.onetime_earnings_paisa) },
          {
            key: "ded",
            header: "Deductions",
            numeric: true,
            lowPriority: true,
            cell: (row) => formatRs(row.statutory_paisa + row.other_deductions_paisa + row.advance_recovery_paisa),
          },
          { key: "net", header: "Net pay", numeric: true, cell: (row) => formatRs(row.net_paisa) },
          { key: "paid", header: "Paid", numeric: true, cell: (row) => formatRs(row.paid_paisa) },
          {
            key: "open",
            header: "",
            cell: (row) => (
              <span className="flex items-center gap-2">
                {row.run_status === "reversed" && <Badge tone="alert">{STATUS_LABELS.reversed}</Badge>}
                <Link className="text-primary underline" href={`/salary/payslip/${row.id}`}>
                  Payslip
                </Link>
              </span>
            ),
          },
        ]}
        footer={
          <Pager mode="offset" total={data?.total ?? 0} page={slipPage} pageSize={12} onPageChange={setSlipPage} onPageSizeChange={() => undefined} />
        }
      />
      {(data?.advances?.length ?? 0) > 0 && (
        <>
          <h2 className="font-medium">Advances</h2>
          <DataTable
            caption="My advances"
            rows={data?.advances ?? []}
            rowKey={(row) => row.advance_no}
            columns={[
              { key: "no", header: "Advance", primary: true, cell: (row) => row.advance_no },
              { key: "date", header: "Given on", cell: (row) => showBs(row.given_on) },
              { key: "amount", header: "Amount", numeric: true, cell: (row) => formatRs(row.amount_paisa) },
              { key: "monthly", header: "Per month", numeric: true, lowPriority: true, cell: (row) => formatRs(row.monthly_recovery_paisa) },
              { key: "balance", header: "Balance", numeric: true, cell: (row) => formatRs(row.balance_paisa) },
            ]}
          />
        </>
      )}
      <h2 className="font-medium">My ledger</h2>
      <ReportToolbar search={false} />
      {ledger.data && (
        <p className="text-sm text-ink-muted">
          Opening {formatRs(ledger.data.opening_paisa)} · Closing{" "}
          <span className="font-semibold text-ink">{formatRs(ledger.data.closing_paisa)}</span> (negative = the school owes you)
        </p>
      )}
      <DataTable
        caption="My ledger"
        status={ledger.status}
        rows={ledger.data?.rows ?? []}
        rowKey={(row) => String(row.id)}
        emptyMessage="No entries in this range."
        columns={[
          { key: "date", header: "Date", primary: true, cell: (row) => showBs(row.entry_date) },
          { key: "text", header: "Entry", cell: (row) => row.narration },
          { key: "acc", header: "Account", lowPriority: true, cell: (row) => row.account_name },
          { key: "dr", header: "Debit", numeric: true, cell: (row) => (row.debit_paisa ? formatRs(row.debit_paisa) : "") },
          { key: "cr", header: "Credit", numeric: true, cell: (row) => (row.credit_paisa ? formatRs(row.credit_paisa) : "") },
          { key: "bal", header: "Balance", numeric: true, cell: (row) => formatRs(row.balance_paisa) },
        ]}
        footer={
          <Pager
            mode="offset"
            total={ledger.data?.total ?? 0}
            page={params.page}
            pageSize={params.pageSize}
            onPageChange={(page) => update({ page })}
            onPageSizeChange={(pageSize) => update({ pageSize })}
          />
        }
      />
    </div>
  );
}
