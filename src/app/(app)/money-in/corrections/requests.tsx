"use client";

import { useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { DataTable } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { formatRs } from "@/lib/format";

type Request = {
  id: string;
  kind: string;
  entry_no: number;
  document_no: string | null;
  narration: string;
  reason: string;
  payload: { amount_paisa?: number; direction?: string };
  entry_amount_paisa: number;
  requested_by_name: string | null;
  requested_at: string;
};

const KIND: Record<string, string> = {
  reverse: "Reverse",
  student_adjustment: "Adjust a student's due",
  ledger_adjustment: "Adjust between ledgers",
};

/** Requests waiting for the Owner (D-027 setting on). The Owner approves or rejects with a note. */
export function PendingRequests({
  isOwner,
  version,
  onDecided,
}: {
  isOwner: boolean;
  version: number;
  onDecided: () => void;
}) {
  const toast = useToast();
  const [rows, setRows] = useState<Request[]>([]);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [notes, setNotes] = useState<Record<string, string>>({});
  const [reload, setReload] = useState(0);

  useEffect(() => {
    apiFetch<{ data: { rows: Request[] } }>("/api/v1/correction-requests?status=pending")
      .then((body) => {
        setRows(body.data.rows);
        setStatus("ready");
      })
      .catch(() => setStatus("error"));
  }, [version, reload]);

  async function decide(row: Request, approve: boolean) {
    try {
      await apiFetch(`/api/v1/correction-requests/${row.id}/decide`, {
        json: { approve, note: notes[row.id] ?? "" },
      });
      toast.show(approve ? "Approved and posted." : "Rejected.");
      setReload((value) => value + 1);
      onDecided();
    } catch (cause) {
      toast.show(cause instanceof ApiError ? cause.message : "Could not save. Try again.", "alert");
    }
  }

  if (status === "ready" && rows.length === 0) return null;
  return (
    <section className="flex flex-col gap-2">
      <h2 className="text-base font-medium">Waiting for the Owner</h2>
      <DataTable
        caption="Requests waiting for the Owner"
        rows={rows}
        rowKey={(row) => row.id}
        status={status}
        emptyMessage="Nothing waiting."
        columns={[
          {
            key: "kind",
            header: "Request",
            primary: true,
            cell: (row) => KIND[row.kind] ?? row.kind,
          },
          { key: "entry", header: "Entry", cell: (row) => row.document_no ?? `#${row.entry_no}` },
          {
            key: "amount",
            header: "Amount",
            numeric: true,
            cell: (row) => formatRs(row.payload.amount_paisa ?? row.entry_amount_paisa),
          },
          { key: "reason", header: "Reason", cell: (row) => row.reason },
          {
            key: "by",
            header: "Asked by",
            lowPriority: true,
            cell: (row) => row.requested_by_name ?? "—",
          },
          {
            key: "decide",
            header: "",
            cell: (row) =>
              isOwner ? (
                <span className="flex flex-wrap items-end gap-1">
                  <Input
                    label="Note"
                    value={notes[row.id] ?? ""}
                    maxLength={300}
                    onChange={(event) =>
                      setNotes((current) => ({ ...current, [row.id]: event.target.value }))
                    }
                  />
                  <Button size="sm" onClick={() => void decide(row, true)}>
                    Approve
                  </Button>
                  <Button size="sm" variant="danger" onClick={() => void decide(row, false)}>
                    Reject
                  </Button>
                </span>
              ) : (
                "Waiting"
              ),
          },
        ]}
      />
    </section>
  );
}
