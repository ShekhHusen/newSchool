"use client";

import { useState } from "react";
import { paisaOf } from "@/components/money/money-fields";
import { MonthPicker, monthLabel, useApi, type BsMonth } from "@/components/salary/salary-ui";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { Pager } from "@/components/ui/pager";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { useListParams } from "@/components/ui/use-list-params";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { currentBsMonth } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";

type Row = {
  id: string;
  employee_name: string;
  employee_code: string;
  kind: "earning" | "deduction";
  amount_paisa: number;
  reason: string;
  status: string;
  cancel_reason: string | null;
};
type List = { total: number; earnings_paisa: number; deductions_paisa: number; locked: boolean; rows: Row[] };

/** One-time earnings (bonus, overtime) and deductions of a BS month (FIELDS Entries §10). */
export function ItemsTab({ canEdit }: { canEdit: boolean }) {
  const toast = useToast();
  const { params, update } = useListParams();
  const [month, setMonth] = useState<BsMonth>(currentBsMonth());
  const [version, setVersion] = useState(0);
  const [employee, setEmployee] = useState<AsyncOption | null>(null);
  const [kind, setKind] = useState<"earning" | "deduction">("earning");
  const [amount, setAmount] = useState("");
  const [reason, setReason] = useState("");
  const [confirming, setConfirming] = useState(false);
  const [cancelling, setCancelling] = useState<Row | null>(null);
  const [error, setError] = useState<string | null>(null);
  const paisa = paisaOf(amount);
  const valid = employee !== null && (paisa ?? 0) > 0 && reason.trim().length >= 3;
  const query = new URLSearchParams({
    year: String(month.year),
    month: String(month.month),
    page: String(params.page),
    pageSize: String(params.pageSize),
  });
  const { data, status } = useApi<List>(`/api/v1/salary/adjustments?${query.toString()}`, version);

  async function call(run: () => Promise<unknown>, message: string) {
    setError(null);
    try {
      await run();
      toast.show(message);
      setVersion((value) => value + 1);
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : "Could not save. Try again.");
    }
  }

  return (
    <div className="flex flex-col gap-4">
      <MonthPicker value={month} onChange={(value) => { setMonth(value); update({ page: 1 }); }} />
      {data?.locked && <p className="text-sm text-ink-muted">Salary of this month is verified; items cannot change.</p>}
      {canEdit && !data?.locked && (
        <div className="grid gap-3 rounded border border-line p-3 sm:grid-cols-2 lg:grid-cols-4">
          <AsyncSelect label="Employee" endpoint="/api/v1/salary/employees" value={employee} onChange={setEmployee} />
          <Select
            label="Kind"
            value={kind}
            onChange={(event) => setKind(event.target.value as typeof kind)}
            options={[
              { value: "earning", label: "Earning (bonus, overtime)" },
              { value: "deduction", label: "Deduction" },
            ]}
          />
          <Input label="Amount (Rs.)" required inputMode="decimal" value={amount} onChange={(event) => setAmount(event.target.value)} />
          <Input label="Reason" required value={reason} maxLength={300} onChange={(event) => setReason(event.target.value)} />
          <div className="sm:col-span-2 lg:col-span-4">
            <Button disabled={!valid} onClick={() => setConfirming(true)}>
              Add item
            </Button>
          </div>
        </div>
      )}
      {error && (
        <p role="alert" className="text-sm text-alert">
          {error}
        </p>
      )}
      {data && (
        <p className="text-sm text-ink-muted">
          Earnings <span className="font-semibold text-ink">{formatRs(data.earnings_paisa)}</span> · Deductions{" "}
          <span className="font-semibold text-ink">{formatRs(data.deductions_paisa)}</span>
        </p>
      )}
      <DataTable
        caption="One-time items"
        status={status}
        onRetry={() => setVersion((value) => value + 1)}
        rows={data?.rows ?? []}
        rowKey={(row) => row.id}
        emptyMessage={`No one-time items in ${monthLabel(month.year, month.month)}.`}
        columns={[
          { key: "emp", header: "Employee", primary: true, cell: (row) => `${row.employee_name} (${row.employee_code})` },
          { key: "kind", header: "Kind", cell: (row) => (row.kind === "earning" ? "Earning" : "Deduction") },
          { key: "amount", header: "Amount", numeric: true, cell: (row) => formatRs(row.amount_paisa) },
          { key: "reason", header: "Reason", lowPriority: true, cell: (row) => row.reason },
          {
            key: "status",
            header: "",
            cell: (row) =>
              row.status === "cancelled" ? (
                <Badge>Cancelled</Badge>
              ) : canEdit && !data?.locked ? (
                <Button size="sm" variant="ghost" onClick={() => setCancelling(row)}>
                  Cancel
                </Button>
              ) : null,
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
      <ConfirmDialog
        open={confirming}
        tone="primary"
        title="Add one-time item?"
        summary={`${kind === "earning" ? "Earning" : "Deduction"} of ${formatRs(paisa ?? 0)} for ${employee?.label ?? ""} in ${monthLabel(month.year, month.month)}: ${reason}.`}
        confirmLabel="Add"
        onCancel={() => setConfirming(false)}
        onConfirm={() => {
          setConfirming(false);
          return call(
            () =>
              apiFetch("/api/v1/salary/adjustments", {
                json: { employeeId: employee?.value, bsYear: month.year, bsMonth: month.month, kind, amount_paisa: paisa, reason },
              }).then(() => {
                setAmount("");
                setReason("");
              }),
            "Item added. Recalculate the month's salary run.",
          );
        }}
      />
      <ConfirmDialog
        open={cancelling !== null}
        reasonRequired
        title="Cancel this item?"
        summary={cancelling ? `${cancelling.reason} · ${formatRs(cancelling.amount_paisa)} for ${cancelling.employee_name}.` : ""}
        confirmLabel="Cancel item"
        onCancel={() => setCancelling(null)}
        onConfirm={(why) => {
          const row = cancelling;
          setCancelling(null);
          if (!row) return;
          return call(() => apiFetch(`/api/v1/salary/adjustments/${row.id}/cancel`, { json: { reason: why } }), "Item cancelled.");
        }}
      />
    </div>
  );
}
