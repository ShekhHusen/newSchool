"use client";

import { useState } from "react";
import Link from "@/components/ui/app-link";
import { monthLabel, useApi } from "@/components/salary/salary-ui";
import { Badge } from "@/components/ui/badge";
import { DataTable } from "@/components/ui/data-table";
import { Pager } from "@/components/ui/pager";
import { ReportToolbar } from "@/components/ui/report-toolbar";
import { useListParams } from "@/components/ui/use-list-params";
import { formatRs } from "@/lib/format";
import { showBs } from "../../people/students/student-labels";

type Row = {
  id: string;
  payment_no: string;
  paid_on: string;
  amount_paisa: number;
  method: string;
  bank_name: string | null;
  status: string;
  slip_id: string;
  employee_code: string;
  employee_name: string;
  bs_year: number;
  bs_month: number;
};
type List = { total: number; total_paisa: number; rows: Row[] };

/** Salary payment register (SY series): opens on Today with presets (D-046); reverse from Reverse and Adjust. */
export function PaymentsTab() {
  const { params, update } = useListParams();
  const [version, setVersion] = useState(0);
  const query = new URLSearchParams({
    from: params.from,
    to: params.to,
    q: params.q,
    page: String(params.page),
    pageSize: String(params.pageSize),
  });
  const { data, status } = useApi<List>(`/api/v1/salary/payments?${query.toString()}`, version);
  return (
    <div className="flex flex-col gap-3">
      <ReportToolbar />
      {data && (
        <p className="text-sm text-ink-muted">
          Paid <span className="font-semibold text-ink">{formatRs(data.total_paisa)}</span> in {data.total} payment(s)
        </p>
      )}
      <DataTable
        caption="Salary payments"
        status={status}
        onRetry={() => setVersion((value) => value + 1)}
        rows={data?.rows ?? []}
        rowKey={(row) => row.id}
        emptyMessage="No salary payments in this range."
        columns={[
          { key: "no", header: "Payment", primary: true, cell: (row) => row.payment_no },
          { key: "date", header: "Date", cell: (row) => showBs(row.paid_on) },
          { key: "emp", header: "Employee", cell: (row) => `${row.employee_name} (${row.employee_code})` },
          { key: "month", header: "Salary of", lowPriority: true, cell: (row) => monthLabel(row.bs_year, row.bs_month) },
          { key: "mode", header: "Mode", lowPriority: true, cell: (row) => row.bank_name ?? row.method },
          { key: "amount", header: "Amount", numeric: true, cell: (row) => formatRs(row.amount_paisa) },
          {
            key: "slip",
            header: "",
            cell: (row) => (
              <span className="flex items-center gap-2">
                {row.status === "reversed" && <Badge tone="alert">REVERSED</Badge>}
                <Link className="text-primary underline" href={`/salary/payslip/${row.slip_id}`}>
                  Payslip
                </Link>
              </span>
            ),
          },
        ]}
        footer={
          <Pager
            mode="offset"
            total={data?.total ?? 0}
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
