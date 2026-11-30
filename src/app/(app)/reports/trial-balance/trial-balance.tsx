"use client";

import { useEffect, useState } from "react";
import { adOf } from "@/components/money/money-fields";
import { Badge } from "@/components/ui/badge";
import { BsDatePicker } from "@/components/ui/bs-date-picker";
import { DataTable } from "@/components/ui/data-table";
import { apiFetch } from "@/lib/api-fetch";
import { todayBs } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import { Reconciliation } from "./reconciliation";

type Row = {
  id: string;
  code: string;
  name: string;
  type: string;
  debit_paisa: number;
  credit_paisa: number;
  balance_paisa: number;
};
type Trial = { rows: Row[]; total_debit_paisa: number; total_credit_paisa: number };

/** Trial balance as of a date (opens on today): debit, credit and balance of each account. */
export function TrialBalance() {
  const [date, setDate] = useState(todayBs());
  const [trial, setTrial] = useState<Trial | null>(null);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");

  useEffect(() => {
    const ad = adOf(date);
    if (!ad) return;
    setStatus("loading");
    apiFetch<{ data: Trial }>(`/api/v1/trial-balance?asOf=${ad}`)
      .then((body) => {
        setTrial(body.data);
        setStatus("ready");
      })
      .catch(() => setStatus("error"));
  }, [date]);

  const balanced = trial !== null && trial.total_debit_paisa === trial.total_credit_paisa;
  return (
    <div className="flex flex-col gap-3">
      <h1 className="text-xl font-semibold">Trial balance</h1>
      <div className="w-44">
        <BsDatePicker label="As of" value={date} onChange={setDate} />
      </div>
      <DataTable
        caption="Trial balance"
        rows={trial?.rows ?? []}
        rowKey={(row) => row.id}
        status={status}
        emptyMessage="No entries yet."
        columns={[
          { key: "code", header: "Code", cell: (row) => row.code },
          { key: "name", header: "Account", primary: true, cell: (row) => row.name },
          { key: "dr", header: "Debit", numeric: true, cell: (row) => formatRs(row.debit_paisa) },
          { key: "cr", header: "Credit", numeric: true, cell: (row) => formatRs(row.credit_paisa) },
          {
            key: "bal",
            header: "Balance",
            numeric: true,
            cell: (row) => formatRs(row.balance_paisa),
          },
        ]}
        footer={
          trial && (
            <p className="px-3 py-2 text-right text-sm">
              Total debit <span className="font-semibold">{formatRs(trial.total_debit_paisa)}</span>{" "}
              · total credit{" "}
              <span className="font-semibold">{formatRs(trial.total_credit_paisa)}</span>{" "}
              {balanced ? (
                <Badge tone="primary">Balanced</Badge>
              ) : (
                <Badge tone="alert">Not balanced</Badge>
              )}
            </p>
          )
        }
      />
      <Reconciliation />
    </div>
  );
}
