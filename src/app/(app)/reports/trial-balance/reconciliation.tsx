"use client";

import { useEffect, useState } from "react";
import { Badge } from "@/components/ui/badge";
import { DataTable } from "@/components/ui/data-table";
import { apiFetch } from "@/lib/api-fetch";
import { formatRs } from "@/lib/format";

type Check = {
  key: string;
  label: string;
  ledger_paisa: number;
  documents_paisa: number;
  difference_paisa: number;
  parties_off: number | null;
  ok: boolean;
};

/** Reconciliation checks today (T1.21): every ledger control account against its documents. */
export function Reconciliation() {
  const [checks, setChecks] = useState<Check[]>([]);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");

  useEffect(() => {
    apiFetch<{ data: { checks: Check[] } }>("/api/v1/reconciliation")
      .then((body) => {
        setChecks(body.data.checks);
        setStatus("ready");
      })
      .catch(() => setStatus("error"));
  }, []);

  return (
    <section className="flex flex-col gap-2">
      <h2 className="text-base font-medium">Reconciliation (today)</h2>
      <DataTable
        caption="Reconciliation checks"
        rows={checks}
        rowKey={(row) => row.key}
        status={status}
        emptyMessage="No checks."
        columns={[
          { key: "label", header: "Check", primary: true, cell: (row) => row.label },
          {
            key: "ledger",
            header: "Ledger",
            numeric: true,
            cell: (row) => formatRs(row.ledger_paisa),
          },
          {
            key: "docs",
            header: "Documents",
            numeric: true,
            cell: (row) => formatRs(row.documents_paisa),
          },
          {
            key: "result",
            header: "Result",
            cell: (row) =>
              row.ok ? (
                <Badge tone="primary">OK</Badge>
              ) : (
                <span>
                  <Badge tone="alert">Differs</Badge> {formatRs(row.difference_paisa)}
                  {row.parties_off ? ` · ${row.parties_off} off` : ""}
                </span>
              ),
          },
        ]}
      />
    </section>
  );
}
