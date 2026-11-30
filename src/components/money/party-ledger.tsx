"use client";

import { useEffect, useState } from "react";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { Badge } from "@/components/ui/badge";
import { DataTable } from "@/components/ui/data-table";
import { Pager } from "@/components/ui/pager";
import { ReportToolbar } from "@/components/ui/report-toolbar";
import { useListParams } from "@/components/ui/use-list-params";
import { apiFetch } from "@/lib/api-fetch";
import { formatRs } from "@/lib/format";
import { showBs } from "@/app/(app)/people/students/student-labels";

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
 * Ledger of one party (supplier, …) with opening, running and closing balance; opens on
 * Today with presets (D-046), server-paged. `creditNormal` shows a credit balance as a
 * positive "payable" (suppliers).
 */
export function PartyLedger({
  label,
  lookupEndpoint,
  ledgerEndpoint,
  initial,
  creditNormal = false,
  balanceLabel,
  debitLabel = "Debit",
  creditLabel = "Credit",
  onPartyChange,
}: {
  label: string;
  lookupEndpoint: string;
  ledgerEndpoint: (id: string) => string;
  initial?: AsyncOption | null;
  creditNormal?: boolean;
  /** Header of the balance column (default "Payable" when creditNormal, else "Balance"). */
  balanceLabel?: string;
  debitLabel?: string;
  creditLabel?: string;
  /** Tells the page which party is chosen (for its export and print buttons). */
  onPartyChange?: (party: AsyncOption | null) => void;
}) {
  const { params, update } = useListParams();
  const [party, setParty] = useState<AsyncOption | null>(initial ?? null);
  const [ledger, setLedger] = useState<Ledger | null>(null);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("ready");
  const shown = (paisa: number) => formatRs(creditNormal ? -paisa : paisa);

  useEffect(() => {
    if (!party) return;
    const query = new URLSearchParams({
      from: params.from,
      to: params.to,
      page: String(params.page),
      pageSize: String(params.pageSize),
    });
    setStatus("loading");
    apiFetch<{ data: Ledger }>(`${ledgerEndpoint(party.value)}?${query.toString()}`)
      .then((body) => {
        setLedger(body.data);
        setStatus("ready");
      })
      .catch(() => setStatus("error"));
  }, [party, params, ledgerEndpoint]);

  return (
    <section className="flex flex-col gap-2">
      <div className="w-full sm:w-96">
        <AsyncSelect
          label={label}
          endpoint={lookupEndpoint}
          value={party}
          onChange={(next) => {
            setParty(next);
            onPartyChange?.(next);
          }}
        />
      </div>
      <ReportToolbar searchPlaceholder="(not used)" />
      {party && ledger && (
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
              header: debitLabel,
              numeric: true,
              cell: (row) => (row.debit_paisa ? formatRs(row.debit_paisa) : ""),
            },
            {
              key: "cr",
              header: creditLabel,
              numeric: true,
              cell: (row) => (row.credit_paisa ? formatRs(row.credit_paisa) : ""),
            },
            {
              key: "bal",
              header: balanceLabel ?? (creditNormal ? "Payable" : "Balance"),
              numeric: true,
              cell: (row) => shown(row.balance_paisa),
            },
          ]}
          footer={
            <div className="flex flex-col gap-1">
              <p className="px-3 pt-2 text-right text-sm">
                Opening {shown(ledger.opening_paisa)} · {debitLabel.toLowerCase()}{" "}
                {formatRs(ledger.total_debit_paisa)} · {creditLabel.toLowerCase()}{" "}
                {formatRs(ledger.total_credit_paisa)} ·{" "}
                <span className="font-semibold">closing {shown(ledger.closing_paisa)}</span>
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
    </section>
  );
}
