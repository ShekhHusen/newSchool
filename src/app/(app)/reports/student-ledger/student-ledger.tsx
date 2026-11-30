"use client";

import { useEffect, useState } from "react";
import { useSearchParams } from "next/navigation";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { Badge } from "@/components/ui/badge";
import { DataTable } from "@/components/ui/data-table";
import { Pager } from "@/components/ui/pager";
import { ReportToolbar } from "@/components/ui/report-toolbar";
import { useListParams } from "@/components/ui/use-list-params";
import { apiFetch } from "@/lib/api-fetch";
import { formatRs } from "@/lib/format";
import { showBs } from "../../people/students/student-labels";

type Line = {
  id: number;
  entry_no: number;
  entry_date: string;
  narration: string;
  document_no: string | null;
  debit_paisa: number;
  credit_paisa: number;
  balance_paisa: number;
  status: string;
};
type Ledger = {
  opening_paisa: number;
  closing_paisa: number;
  total_debit_paisa: number;
  total_credit_paisa: number;
  total: number;
  rows: Line[];
};

/**
 * Student ledger (PRD §8): dues (debit), receipts and discounts (credit), reversals and
 * adjustments, with the opening balance of the range and the running balance. Opens on
 * Today; This year shows the whole fiscal year (D-046).
 */
export function StudentLedger() {
  const search = useSearchParams();
  const { params, update } = useListParams();
  const [student, setStudent] = useState<AsyncOption | null>(
    search.get("student")
      ? { value: search.get("student") as string, label: "Selected student" }
      : null,
  );
  const [ledger, setLedger] = useState<Ledger | null>(null);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("ready");

  useEffect(() => {
    if (!student) return;
    const query = new URLSearchParams({
      from: params.from,
      to: params.to,
      page: String(params.page),
      pageSize: String(params.pageSize),
    });
    setStatus("loading");
    apiFetch<{ data: Ledger }>(`/api/v1/students/${student.value}/ledger?${query.toString()}`)
      .then((body) => {
        setLedger(body.data);
        setStatus("ready");
      })
      .catch(() => setStatus("error"));
  }, [student, params]);

  return (
    <div className="flex flex-col gap-3">
      <h1 className="text-xl font-semibold">Student ledger</h1>
      <div className="w-full sm:w-96">
        <AsyncSelect
          label="Student"
          endpoint="/api/v1/students/lookup?all=1"
          value={student}
          onChange={setStudent}
          placeholder="Student number or name"
        />
      </div>
      <ReportToolbar searchPlaceholder="(not used)" />
      {student && ledger && (
        <DataTable
          caption="Ledger"
          rows={ledger.rows}
          rowKey={(row) => String(row.id)}
          status={status}
          emptyMessage="No entries in this range."
          columns={[
            { key: "date", header: "Date", cell: (row) => showBs(row.entry_date) },
            {
              key: "what",
              header: "Particulars",
              primary: true,
              cell: (row) => (
                <span>
                  {row.narration}{" "}
                  {row.status === "reversed" && <Badge tone="alert">REVERSED</Badge>}
                </span>
              ),
            },
            {
              key: "doc",
              header: "Document",
              lowPriority: true,
              cell: (row) => row.document_no ?? `#${row.entry_no}`,
            },
            {
              key: "dr",
              header: "Debit",
              numeric: true,
              cell: (row) => (row.debit_paisa ? formatRs(row.debit_paisa) : ""),
            },
            {
              key: "cr",
              header: "Credit",
              numeric: true,
              cell: (row) => (row.credit_paisa ? formatRs(row.credit_paisa) : ""),
            },
            {
              key: "bal",
              header: "Balance",
              numeric: true,
              cell: (row) => formatRs(row.balance_paisa),
            },
          ]}
          footer={
            <div className="flex flex-col gap-1">
              <p className="px-3 pt-2 text-right text-sm">
                Opening {formatRs(ledger.opening_paisa)} · debit{" "}
                {formatRs(ledger.total_debit_paisa)} · credit {formatRs(ledger.total_credit_paisa)}{" "}
                · <span className="font-semibold">closing {formatRs(ledger.closing_paisa)}</span>
                {ledger.closing_paisa < 0 ? " (advance)" : ""}
              </p>
              <Pager
                mode="offset"
                total={ledger.total}
                page={params.page}
                pageSize={params.pageSize}
                onPageChange={(page) => update({ page })}
                onPageSizeChange={(pageSize) => update({ pageSize })}
              />
            </div>
          }
        />
      )}
    </div>
  );
}
