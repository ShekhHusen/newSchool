"use client";

import { useEffect, useState } from "react";
import { ReportToolbar } from "@/components/ui/report-toolbar";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { DataTable } from "@/components/ui/data-table";
import { Pager } from "@/components/ui/pager";
import { useListParams } from "@/components/ui/use-list-params";
import { apiFetch } from "@/lib/api-fetch";
import { formatRs } from "@/lib/format";
import { ReverseDialog } from "@/components/money/reverse-dialog";
import { showBs } from "../../people/students/student-labels";

type Row = {
  id: string;
  receipt_no: string;
  paid_on: string;
  student_no: string;
  student_name: string;
  class_name: string;
  method: string;
  bank_name: string | null;
  amount_paisa: number;
  discount_paisa: number;
  status: "posted" | "reversed";
  journal_entry_id: string;
};

/** Receipt register (PRD §8): opens on Today with presets (D-046), paged, totals over the range. */
export function ReceiptRegister({ version }: { version: number }) {
  const { params, update } = useListParams();
  const [rows, setRows] = useState<Row[]>([]);
  const [total, setTotal] = useState(0);
  const [sum, setSum] = useState(0);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [reversing, setReversing] = useState<Row | null>(null);
  const [reload, setReload] = useState(0);

  useEffect(() => {
    const query = new URLSearchParams({
      from: params.from,
      to: params.to,
      page: String(params.page),
      pageSize: String(params.pageSize),
    });
    if (params.q) query.set("q", params.q);
    setStatus("loading");
    apiFetch<{ data: { rows: Row[]; total: number; total_paisa: number } }>(
      `/api/v1/payments?${query.toString()}`,
    )
      .then((body) => {
        setRows(body.data.rows);
        setTotal(body.data.total);
        setSum(body.data.total_paisa);
        setStatus("ready");
      })
      .catch(() => setStatus("error"));
  }, [params, version, reload]);

  return (
    <section className="flex flex-col gap-2">
      <h2 className="text-base font-medium">Receipt register</h2>
      <ReportToolbar searchPlaceholder="Receipt, student number or name" />
      <DataTable
        caption="Receipts"
        rows={rows}
        rowKey={(row) => row.id}
        status={status}
        emptyMessage="No receipts in this range."
        columns={[
          {
            key: "no",
            header: "Receipt",
            primary: true,
            cell: (row) => (
              <a
                className="text-primary underline"
                href={`/money-in/fees/receipt/${row.id}`}
                target="_blank"
                rel="noopener"
              >
                {row.receipt_no}
              </a>
            ),
          },
          { key: "date", header: "Date", cell: (row) => showBs(row.paid_on) },
          {
            key: "student",
            header: "Student",
            cell: (row) => `${row.student_no} ${row.student_name}`,
          },
          { key: "class", header: "Class", lowPriority: true, cell: (row) => row.class_name },
          {
            key: "mode",
            header: "Mode",
            lowPriority: true,
            cell: (row) => row.bank_name ?? row.method,
          },
          {
            key: "amount",
            header: "Amount",
            numeric: true,
            cell: (row) => formatRs(row.amount_paisa),
          },
          {
            key: "status",
            header: "",
            cell: (row) =>
              row.status === "reversed" ? (
                <Badge tone="alert">REVERSED</Badge>
              ) : (
                <Button size="sm" variant="ghost" onClick={() => setReversing(row)}>
                  Reverse
                </Button>
              ),
          },
        ]}
        footer={
          <div className="flex flex-col gap-1">
            <p className="px-3 pt-2 text-right text-sm">
              Total received <span className="font-semibold">{formatRs(sum)}</span>
            </p>
            <Pager
              mode="offset"
              total={total}
              page={params.page}
              pageSize={params.pageSize}
              onPageChange={(page) => update({ page })}
              onPageSizeChange={(pageSize) => update({ pageSize })}
            />
          </div>
        }
      />
      <ReverseDialog
        entryId={reversing?.journal_entry_id ?? null}
        title={`Reverse receipt ${reversing?.receipt_no ?? ""}`}
        summary="The receipt keeps its number and shows REVERSED; its dues come back on the student."
        onClose={() => setReversing(null)}
        onDone={() => {
          setReversing(null);
          setReload((value) => value + 1);
        }}
      />
    </section>
  );
}
