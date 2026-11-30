"use client";

import { useEffect, useState } from "react";
import { DataTable } from "@/components/ui/data-table";
import { Pager } from "@/components/ui/pager";
import { ReportToolbar } from "@/components/ui/report-toolbar";
import { useListParams } from "@/components/ui/use-list-params";
import { apiFetch } from "@/lib/api-fetch";
import { formatRs } from "@/lib/format";
import { showBs } from "../../people/students/student-labels";

type Move = {
  id: number;
  movement_date: string;
  kind: string;
  quantity: number;
  value_paisa: number;
  reason: string | null;
  document_no: string | null;
  balance_qty: number;
};
type Ledger = {
  opening_qty: number;
  in_qty: number;
  out_qty: number;
  closing_qty: number;
  closing_value_paisa: number;
  total: number;
  rows: Move[];
};

const KINDS: Record<string, string> = {
  opening: "Opening",
  purchase: "Purchase",
  sale: "Sale",
  adjust_in: "Adjustment in",
  adjust_out: "Adjustment out",
  reversal: "Reversal",
};

/** Stock ledger of one size: opens on Today with presets (D-046), server-paged. */
export function StockLedger({ variantId, name }: { variantId: string; name: string }) {
  const { params, update } = useListParams();
  const [ledger, setLedger] = useState<Ledger | null>(null);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");

  useEffect(() => {
    const query = new URLSearchParams({
      from: params.from,
      to: params.to,
      page: String(params.page),
      pageSize: String(params.pageSize),
    });
    setStatus("loading");
    apiFetch<{ data: Ledger }>(`/api/v1/stock/${variantId}/ledger?${query.toString()}`)
      .then((body) => {
        setLedger(body.data);
        setStatus("ready");
      })
      .catch(() => setStatus("error"));
  }, [variantId, params]);

  return (
    <section className="flex flex-col gap-2">
      <h2 className="text-base font-medium">Stock ledger · {name}</h2>
      <ReportToolbar searchPlaceholder="(not used)" />
      <DataTable
        caption={`Stock ledger of ${name}`}
        rows={ledger?.rows ?? []}
        rowKey={(row) => String(row.id)}
        status={status}
        emptyMessage="No movement in this range."
        columns={[
          { key: "date", header: "Date", cell: (row) => showBs(row.movement_date) },
          {
            key: "kind",
            header: "Movement",
            primary: true,
            cell: (row) => `${KINDS[row.kind] ?? row.kind}${row.reason ? ` · ${row.reason}` : ""}`,
          },
          {
            key: "doc",
            header: "Document",
            lowPriority: true,
            cell: (row) => row.document_no ?? "—",
          },
          {
            key: "in",
            header: "In",
            numeric: true,
            cell: (row) => (row.quantity > 0 ? String(row.quantity) : ""),
          },
          {
            key: "out",
            header: "Out",
            numeric: true,
            cell: (row) => (row.quantity < 0 ? String(-row.quantity) : ""),
          },
          { key: "bal", header: "Balance", numeric: true, cell: (row) => String(row.balance_qty) },
          {
            key: "value",
            header: "Value",
            numeric: true,
            lowPriority: true,
            cell: (row) => formatRs(row.value_paisa),
          },
        ]}
        footer={
          <div className="flex flex-col gap-1">
            {ledger && (
              <p className="px-3 pt-2 text-right text-sm">
                Opening {ledger.opening_qty} · in {ledger.in_qty} · out {ledger.out_qty} ·{" "}
                <span className="font-semibold">
                  closing {ledger.closing_qty} ({formatRs(ledger.closing_value_paisa)})
                </span>
              </p>
            )}
            <Pager
              mode="offset"
              total={ledger?.total ?? 0}
              page={params.page}
              pageSize={params.pageSize}
              onPageChange={(page) => update({ page })}
              onPageSizeChange={(pageSize) => update({ pageSize })}
            />
          </div>
        }
      />
    </section>
  );
}
