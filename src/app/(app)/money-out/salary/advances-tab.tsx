"use client";

import { useState } from "react";
import { useFormConfig } from "@/components/form-config/use-form-config";
import { EntryDate, MethodFields, adOf, paisaOf, useMoneyOptions } from "@/components/money/money-fields";
import { SimpleEntryForm } from "@/components/money/simple-entry-form";
import { MonthPicker, monthLabel, useApi, type BsMonth } from "@/components/salary/salary-ui";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { Modal } from "@/components/ui/modal";
import { Pager } from "@/components/ui/pager";
import { useToast } from "@/components/ui/toast";
import { useListParams } from "@/components/ui/use-list-params";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { currentBsMonth, todayBs } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import { showBs } from "../../people/students/student-labels";

type Pause = { id: string; bs_year: number; bs_month: number; reason: string };
type Row = {
  id: string;
  advance_no: string;
  employee_name: string;
  employee_code: string;
  given_on: string;
  amount_paisa: number;
  monthly_recovery_paisa: number;
  start_bs_year: number;
  start_bs_month: number;
  method: string;
  bank_name: string | null;
  reason: string | null;
  status: string;
  recovered_paisa: number;
  balance_paisa: number;
  pauses: Pause[];
};
type List = { total: number; total_balance_paisa: number; rows: Row[] };

/** Pause one month's recovery (reason required, audited) or withdraw a pause. */
function PauseDialog({ row, onClose, onDone }: { row: Row; onClose: () => void; onDone: () => void }) {
  const toast = useToast();
  const [month, setMonth] = useState<BsMonth>(currentBsMonth());
  const [confirming, setConfirming] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function run(call: () => Promise<unknown>, message: string) {
    try {
      await call();
      toast.show(message);
      onDone();
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : "Could not save. Try again.");
    }
  }

  return (
    <Modal open onClose={onClose} title={`Recovery of ${row.advance_no}`}>
      <div className="flex flex-col gap-3">
        {row.pauses.length > 0 && (
          <ul className="flex flex-col gap-1 text-sm">
            {row.pauses.map((pause) => (
              <li key={pause.id} className="flex items-center justify-between gap-2">
                <span>
                  Paused {monthLabel(pause.bs_year, pause.bs_month)} · {pause.reason}
                </span>
                <Button
                  size="sm"
                  variant="ghost"
                  onClick={() =>
                    run(
                      () => apiFetch(`/api/v1/salary/advance-pauses/${pause.id}/cancel`, { method: "POST", json: {} }),
                      "Pause withdrawn.",
                    )
                  }
                >
                  Withdraw
                </Button>
              </li>
            ))}
          </ul>
        )}
        <MonthPicker label="Pause the month" value={month} onChange={setMonth} />
        {error && (
          <p role="alert" className="text-sm text-alert">
            {error}
          </p>
        )}
        <div>
          <Button onClick={() => setConfirming(true)}>Pause recovery</Button>
        </div>
      </div>
      <ConfirmDialog
        open={confirming}
        tone="primary"
        reasonRequired
        title="Pause recovery?"
        summary={`No recovery of ${row.advance_no} (${row.employee_name}) in ${monthLabel(month.year, month.month)}.`}
        confirmLabel="Pause"
        onCancel={() => setConfirming(false)}
        onConfirm={(reason) => {
          setConfirming(false);
          return run(
            () =>
              apiFetch(`/api/v1/salary/advances/${row.id}/pause`, {
                json: { bsYear: month.year, bsMonth: month.month, reason },
              }),
            "Recovery paused for that month.",
          );
        }}
      />
    </Modal>
  );
}

/** Advances (FIELDS Entries §9, FR-52): Dr Employee Advances / Cr Cash or Bank; recovered by salary runs. */
export function AdvancesTab({ canEdit }: { canEdit: boolean }) {
  const { banks } = useMoneyOptions();
  const { config } = useFormConfig("employee_advances");
  const reasonOn = config ? config.fields.some((field) => field.key === "reason" && field.enabled) : true;
  const { params, update } = useListParams();
  const [version, setVersion] = useState(0);
  const [employee, setEmployee] = useState<AsyncOption | null>(null);
  const [date, setDate] = useState(todayBs());
  const [backReason, setBackReason] = useState("");
  const [amount, setAmount] = useState("");
  const [monthly, setMonthly] = useState("");
  const [chooseStart, setChooseStart] = useState(false);
  const [start, setStart] = useState<BsMonth>(currentBsMonth());
  const [method, setMethod] = useState("cash");
  const [bankId, setBankId] = useState("");
  const [reference, setReference] = useState("");
  const [note, setNote] = useState("");
  const [pausing, setPausing] = useState<Row | null>(null);
  const amountPaisa = paisaOf(amount);
  const monthlyPaisa = paisaOf(monthly);
  const valid =
    employee !== null &&
    (amountPaisa ?? 0) > 0 &&
    (monthlyPaisa ?? 0) > 0 &&
    (monthlyPaisa ?? 0) <= (amountPaisa ?? 0) &&
    (method === "cash" || bankId !== "") &&
    adOf(date) !== null;
  const query = new URLSearchParams({ page: String(params.page), pageSize: String(params.pageSize), q: params.q });
  const { data, status } = useApi<List>(`/api/v1/salary/advances?${query.toString()}`, version);

  return (
    <div className="flex flex-col gap-4">
      {canEdit && (
        <SimpleEntryForm
          endpoint="/api/v1/salary/advances"
          valid={valid}
          submitLabel="Give advance"
          summary={`Advance of ${formatRs(amountPaisa ?? 0)} to ${employee?.label ?? ""}, recovered ${formatRs(monthlyPaisa ?? 0)} a month${chooseStart ? ` from ${monthLabel(start.year, start.month)}` : " from next month"}.`}
          body={() => ({
            employeeId: employee?.value,
            date: adOf(date),
            reason: backReason,
            amount_paisa: amountPaisa ?? 0,
            monthly_paisa: monthlyPaisa ?? 0,
            startYear: chooseStart ? start.year : null,
            startMonth: chooseStart ? start.month : null,
            method,
            bankAccountId: method === "cash" ? null : bankId,
            reference,
            note: reasonOn ? note : "",
          })}
          onSaved={(saved) => {
            setAmount("");
            setMonthly("");
            setReference("");
            setNote("");
            setVersion((value) => value + 1);
            void saved;
          }}
        >
          <AsyncSelect label="Employee" endpoint="/api/v1/salary/employees" value={employee} onChange={setEmployee} />
          <EntryDate value={date} reason={backReason} onChange={setDate} onReason={setBackReason} />
          <Input label="Amount (Rs.)" required inputMode="decimal" value={amount} onChange={(event) => setAmount(event.target.value)} />
          <Input label="Monthly recovery (Rs.)" required inputMode="decimal" value={monthly} onChange={(event) => setMonthly(event.target.value)} />
          <label className="flex items-center gap-2 self-end text-sm">
            <input type="checkbox" checked={chooseStart} onChange={(event) => setChooseStart(event.target.checked)} />
            Choose the first recovery month (else next month)
          </label>
          {chooseStart && <MonthPicker label="Recover from" value={start} onChange={setStart} />}
          <MethodFields method={method} bankId={bankId} banks={banks} onMethod={setMethod} onBank={setBankId} />
          <Input label="Reference / cheque no." value={reference} maxLength={100} onChange={(event) => setReference(event.target.value)} />
          {reasonOn && <Input label="Reason" value={note} maxLength={300} onChange={(event) => setNote(event.target.value)} />}
        </SimpleEntryForm>
      )}
      <div className="flex flex-wrap items-end gap-3">
        <Input label="Search" value={params.q} onChange={(event) => update({ q: event.target.value, page: 1 })} />
        {data && (
          <p className="text-sm text-ink-muted">
            Still to recover <span className="font-semibold text-ink">{formatRs(data.total_balance_paisa)}</span>
          </p>
        )}
      </div>
      <DataTable
        caption="Employee advances"
        status={status}
        onRetry={() => setVersion((value) => value + 1)}
        rows={data?.rows ?? []}
        rowKey={(row) => row.id}
        emptyMessage="No advances."
        columns={[
          { key: "no", header: "Advance", primary: true, cell: (row) => row.advance_no },
          { key: "emp", header: "Employee", cell: (row) => `${row.employee_name} (${row.employee_code})` },
          { key: "date", header: "Given on", lowPriority: true, cell: (row) => showBs(row.given_on) },
          { key: "amount", header: "Amount", numeric: true, cell: (row) => formatRs(row.amount_paisa) },
          { key: "monthly", header: "Per month", numeric: true, lowPriority: true, cell: (row) => formatRs(row.monthly_recovery_paisa) },
          { key: "from", header: "From", lowPriority: true, cell: (row) => monthLabel(row.start_bs_year, row.start_bs_month) },
          { key: "balance", header: "Balance", numeric: true, cell: (row) => formatRs(row.balance_paisa) },
          {
            key: "status",
            header: "",
            cell: (row) =>
              row.status === "reversed" ? (
                <Badge tone="alert">REVERSED</Badge>
              ) : row.balance_paisa === 0 ? (
                <Badge>Recovered</Badge>
              ) : canEdit ? (
                <Button size="sm" variant="ghost" onClick={() => setPausing(row)}>
                  Pause{row.pauses.length ? ` (${row.pauses.length})` : ""}
                </Button>
              ) : row.pauses.length ? (
                <Badge>Paused months {row.pauses.length}</Badge>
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
      {pausing && (
        <PauseDialog
          row={pausing}
          onClose={() => setPausing(null)}
          onDone={() => {
            setPausing(null);
            setVersion((value) => value + 1);
          }}
        />
      )}
    </div>
  );
}
