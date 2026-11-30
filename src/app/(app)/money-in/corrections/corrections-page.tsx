"use client";

import { useEffect, useState } from "react";
import { EntryRegister } from "@/components/money/entry-register";
import { ReverseDialog } from "@/components/money/reverse-dialog";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { DataTable } from "@/components/ui/data-table";
import { Pager } from "@/components/ui/pager";
import { ReportToolbar } from "@/components/ui/report-toolbar";
import { useListParams } from "@/components/ui/use-list-params";
import { apiFetch } from "@/lib/api-fetch";
import { formatRs } from "@/lib/format";
import { showBs } from "../../people/students/student-labels";
import { AdjustDialog, type EntryChoice } from "./adjust-dialog";
import { PendingRequests } from "./requests";

type Entry = EntryChoice & {
  entry_date: string;
  status: string;
  source_type: string;
  reversal_of: string | null;
  adjustment_of: string | null;
  amount_paisa: number;
  pending: boolean;
};

/**
 * Reverse or adjust any posted entry with a reason (FR-19). The original keeps its
 * number; nothing is deleted. With the Owner-approval setting on, the Accountant's
 * corrections wait for the Owner.
 */
export function CorrectionsPage({
  canEdit,
  isOwner,
  approvalOn,
}: {
  canEdit: boolean;
  isOwner: boolean;
  approvalOn: boolean;
}) {
  const { params, update } = useListParams();
  const [rows, setRows] = useState<Entry[]>([]);
  const [total, setTotal] = useState(0);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [version, setVersion] = useState(0);
  const [reversing, setReversing] = useState<Entry | null>(null);
  const [adjusting, setAdjusting] = useState<Entry | null>(null);

  useEffect(() => {
    const query = new URLSearchParams({
      from: params.from,
      to: params.to,
      page: String(params.page),
      pageSize: String(params.pageSize),
    });
    if (params.q) query.set("q", params.q);
    setStatus("loading");
    apiFetch<{ data: { rows: Entry[]; total: number } }>(`/api/v1/entries?${query.toString()}`)
      .then((body) => {
        setRows(body.data.rows);
        setTotal(body.data.total);
        setStatus("ready");
      })
      .catch(() => setStatus("error"));
  }, [params, version]);

  const changed = () => setVersion((value) => value + 1);
  const correctable = (row: Entry) => row.status === "posted" && !row.reversal_of && !row.pending;

  return (
    <div className="flex flex-col gap-5">
      <h1 className="text-xl font-semibold">Reverse and Adjust</h1>
      {approvalOn && (
        <p className="rounded border border-line p-2 text-sm">
          Owner approval is on (Settings &gt; Approvals):{" "}
          {isOwner
            ? "your corrections post at once; the Accountant's wait below."
            : "your reversals and adjustments are sent to the Owner."}
        </p>
      )}
      <PendingRequests isOwner={isOwner} version={version} onDecided={changed} />
      <section className="flex flex-col gap-2">
        <h2 className="text-base font-medium">Posted entries</h2>
        <ReportToolbar searchPlaceholder="Document no., #entry no. or text" />
        <DataTable
          caption="Posted entries"
          rows={rows}
          rowKey={(row) => row.id}
          status={status}
          onRetry={changed}
          emptyMessage="No entry in this range."
          columns={[
            { key: "date", header: "Date", cell: (row) => showBs(row.entry_date) },
            { key: "no", header: "Entry", cell: (row) => row.document_no ?? `#${row.entry_no}` },
            {
              key: "what",
              header: "Particulars",
              primary: true,
              cell: (row) => (
                <span>
                  {row.narration}{" "}
                  {row.status === "reversed" && <Badge tone="alert">REVERSED</Badge>}
                  {row.reversal_of && <Badge>Reversal</Badge>}
                  {row.adjustment_of && <Badge>Adjustment</Badge>}
                  {row.pending && <Badge>Waiting for Owner</Badge>}
                </span>
              ),
            },
            {
              key: "amount",
              header: "Amount",
              numeric: true,
              cell: (row) => formatRs(row.amount_paisa),
            },
            {
              key: "actions",
              header: "",
              cell: (row) =>
                canEdit && correctable(row) ? (
                  <span className="flex gap-1">
                    <Button size="sm" variant="ghost" onClick={() => setReversing(row)}>
                      Reverse
                    </Button>
                    {!row.adjustment_of && (
                      <Button size="sm" variant="ghost" onClick={() => setAdjusting(row)}>
                        Adjust
                      </Button>
                    )}
                  </span>
                ) : null,
            },
          ]}
          footer={
            <Pager
              mode="offset"
              total={total}
              page={params.page}
              pageSize={params.pageSize}
              onPageChange={(page) => update({ page })}
              onPageSizeChange={(pageSize) => update({ pageSize })}
            />
          }
        />
      </section>
      <EntryRegister
        title="Adjustment register"
        endpoint="/api/v1/adjustments"
        numberKey="entry_no"
        canReverse={canEdit}
        version={version}
        columns={[
          { key: "date", header: "Date", cell: (row) => showBs(String(row.adjusted_on)) },
          {
            key: "of",
            header: "Of",
            primary: true,
            cell: (row) => String(row.document_no ?? `#${String(row.original_no)}`),
          },
          {
            key: "what",
            header: "What",
            cell: (row) =>
              row.kind === "student"
                ? `${String(row.student)} · ${row.direction === "reduce" ? "due reduced" : "due increased"}`
                : `${String(row.debit_name)} ← ${String(row.credit_name)}`,
          },
          { key: "reason", header: "Reason", lowPriority: true, cell: (row) => String(row.reason) },
        ]}
      />
      <ReverseDialog
        entryId={reversing?.id ?? null}
        title={`Reverse ${reversing?.document_no ?? `#${reversing?.entry_no ?? ""}`}`}
        summary="It keeps its number and shows REVERSED; the opposite entry is posted today."
        onClose={() => setReversing(null)}
        onDone={() => {
          setReversing(null);
          changed();
        }}
      />
      <AdjustDialog
        entry={adjusting}
        onClose={() => setAdjusting(null)}
        onDone={() => {
          setAdjusting(null);
          changed();
        }}
      />
    </div>
  );
}
