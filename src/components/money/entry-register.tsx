"use client";

import { useEffect, useState, type ReactNode } from "react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { DataTable, type Column } from "@/components/ui/data-table";
import { Pager } from "@/components/ui/pager";
import { ReportToolbar } from "@/components/ui/report-toolbar";
import { useListParams } from "@/components/ui/use-list-params";
import { apiFetch } from "@/lib/api-fetch";
import { formatRs } from "@/lib/format";
import { ReverseDialog } from "./reverse-dialog";

export type EntryRow = {
  id: string;
  status: "posted" | "reversed";
  journal_entry_id: string;
  amount_paisa: number;
} & Record<string, unknown>;

/**
 * A register of posted documents (journal receipts, vouchers): opens on Today with
 * presets (D-046), paged, total over the whole range, Reverse with a reason (T1.16).
 */
export function EntryRegister({
  title,
  endpoint,
  numberKey,
  columns,
  canReverse,
  version,
  extraAction,
  filters = {},
}: {
  title: string;
  endpoint: string;
  numberKey: string;
  columns: Column<EntryRow>[];
  canReverse: boolean;
  version: number;
  /** Another button per row (files, print…). */
  extraAction?: (row: EntryRow) => ReactNode;
  /** Extra query parameters (e.g. supplierId). */
  filters?: Record<string, string>;
}) {
  const { params, update } = useListParams();
  const [rows, setRows] = useState<EntryRow[]>([]);
  const [total, setTotal] = useState(0);
  const [sum, setSum] = useState(0);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [reversing, setReversing] = useState<EntryRow | null>(null);
  const [reload, setReload] = useState(0);
  const filterKey = JSON.stringify(filters);

  useEffect(() => {
    const query = new URLSearchParams({
      from: params.from,
      to: params.to,
      page: String(params.page),
      pageSize: String(params.pageSize),
    });
    if (params.q) query.set("q", params.q);
    for (const [key, value] of Object.entries(JSON.parse(filterKey) as Record<string, string>))
      if (value) query.set(key, value);
    setStatus("loading");
    apiFetch<{ data: { rows: EntryRow[]; total: number; total_paisa: number } }>(
      `${endpoint}?${query.toString()}`,
    )
      .then((body) => {
        setRows(body.data.rows);
        setTotal(body.data.total);
        setSum(body.data.total_paisa);
        setStatus("ready");
      })
      .catch(() => setStatus("error"));
  }, [endpoint, params, version, reload, filterKey]);

  return (
    <section className="flex flex-col gap-2">
      <h2 className="text-base font-medium">{title}</h2>
      <ReportToolbar searchPlaceholder="Number or name" />
      <DataTable
        caption={title}
        rows={rows}
        rowKey={(row) => row.id}
        status={status}
        emptyMessage="Nothing in this range."
        columns={[
          ...columns,
          {
            key: "amount",
            header: "Amount",
            numeric: true,
            cell: (row) => formatRs(row.amount_paisa),
          },
          {
            key: "status",
            header: "",
            cell: (row) => (
              <span className="flex items-center gap-1">
                {extraAction?.(row)}
                {row.status === "reversed" ? (
                  <Badge tone="alert">REVERSED</Badge>
                ) : canReverse ? (
                  <Button size="sm" variant="ghost" onClick={() => setReversing(row)}>
                    Reverse
                  </Button>
                ) : null}
              </span>
            ),
          },
        ]}
        footer={
          <div className="flex flex-col gap-1">
            <p className="px-3 pt-2 text-right text-sm">
              Total <span className="font-semibold">{formatRs(sum)}</span>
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
        title={`Reverse ${String(reversing?.[numberKey] ?? "")}`}
        summary="It keeps its number and shows REVERSED; the opposite entry is posted today."
        onClose={() => setReversing(null)}
        onDone={() => {
          setReversing(null);
          setReload((value) => value + 1);
        }}
      />
    </section>
  );
}
