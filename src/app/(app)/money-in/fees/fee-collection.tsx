"use client";

import { useEffect, useState, type FormEvent } from "react";
import Link from "@/components/ui/app-link";
import {
  EntryDate,
  MethodFields,
  adOf,
  paisaOf,
  useMoneyOptions,
} from "@/components/money/money-fields";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch, newIdempotencyKey } from "@/lib/api-fetch";
import { todayBs } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import { showBs } from "../../people/students/student-labels";
import { ReceiptRegister } from "./receipt-register";

type Due = {
  id: string;
  label: string;
  due_date: string;
  amount_paisa: number;
  concession_paisa: number;
  paid_paisa: number;
  remaining_paisa: number;
};
type Dues = { dues: Due[]; due_paisa: number; advance_paisa: number };

/**
 * Student fee collection (T1.14, FR-14): search by number or name, see open dues
 * (oldest first), receive a partial, full or advance payment, optional discount with a
 * reason, cash or a chosen bank. One Idempotency-Key per receipt (a double click makes
 * one receipt). After saving, the A4 receipt opens.
 */
export function FeeCollection() {
  const toast = useToast();
  const { banks } = useMoneyOptions();
  const [student, setStudent] = useState<AsyncOption | null>(null);
  const [dues, setDues] = useState<Dues | null>(null);
  const [chosen, setChosen] = useState<string[]>([]);
  const [date, setDate] = useState(todayBs());
  const [reason, setReason] = useState("");
  const [method, setMethod] = useState("cash");
  const [bankId, setBankId] = useState("");
  const [amount, setAmount] = useState("");
  const [discount, setDiscount] = useState("");
  const [discountReason, setDiscountReason] = useState("");
  const [paidBy, setPaidBy] = useState("");
  const [reference, setReference] = useState("");
  const [remarks, setRemarks] = useState("");
  const [confirming, setConfirming] = useState(false);
  const [key, setKey] = useState(newIdempotencyKey());
  const [error, setError] = useState<string | null>(null);
  const [version, setVersion] = useState(0);

  useEffect(() => {
    setDues(null);
    setChosen([]);
    if (!student) return;
    apiFetch<{ data: Dues }>(`/api/v1/students/${student.value}/dues`)
      .then((body) => setDues(body.data))
      .catch(() => setError("Could not load the dues."));
  }, [student, version]);

  const amountPaisa = paisaOf(amount);
  const discountPaisa = paisaOf(discount);
  const selectedDue = (dues?.dues ?? [])
    .filter((due) => chosen.length === 0 || chosen.includes(due.id))
    .reduce((sum, due) => sum + due.remaining_paisa, 0);
  const settled = (amountPaisa ?? 0) + (discountPaisa ?? 0);
  const valid =
    student !== null &&
    amountPaisa !== null &&
    discountPaisa !== null &&
    settled > 0 &&
    (method === "cash" || bankId !== "") &&
    ((discountPaisa ?? 0) === 0 || discountReason.trim().length >= 3) &&
    adOf(date) !== null;

  function review(event: FormEvent) {
    event.preventDefault();
    setError(null);
    if (valid) setConfirming(true);
  }

  async function save() {
    if (!student) return;
    try {
      const body = await apiFetch<{
        data: { payment_id: string; receipt_no: string; advance_paisa: number };
      }>("/api/v1/payments", {
        money: true,
        idempotencyKey: key,
        json: {
          studentId: student.value,
          date: adOf(date),
          reason,
          method,
          bankAccountId: method === "cash" ? null : bankId,
          amount_paisa: amountPaisa ?? 0,
          discount_paisa: discountPaisa ?? 0,
          discountReason,
          dueIds: chosen.length > 0 ? chosen : null,
          paidBy,
          reference,
          remarks,
        },
      });
      setConfirming(false);
      toast.show(`Receipt ${body.data.receipt_no} saved.`);
      window.open(`/money-in/fees/receipt/${body.data.payment_id}`, "_blank", "noopener");
      setKey(newIdempotencyKey());
      setAmount("");
      setDiscount("");
      setDiscountReason("");
      setReference("");
      setRemarks("");
      setChosen([]);
      setVersion((value) => value + 1);
    } catch (cause) {
      setConfirming(false);
      setError(
        cause instanceof ApiError
          ? cause.message
          : "Could not save. Nothing was recorded; try again.",
      );
    }
  }

  return (
    <div className="flex flex-col gap-5">
      <h1 className="text-xl font-semibold">Fee Collection</h1>
      <div className="w-full sm:w-96">
        <AsyncSelect
          label="Student"
          endpoint="/api/v1/students/lookup?all=1"
          value={student}
          onChange={(option) => {
            setStudent(option);
            setKey(newIdempotencyKey());
          }}
          placeholder="Student number or name"
        />
      </div>

      {student && dues && (
        <div className="grid gap-5 lg:grid-cols-2">
          <section className="flex flex-col gap-2">
            <div className="flex flex-wrap items-baseline justify-between gap-2">
              <h2 className="text-base font-medium">Open dues</h2>
              <Link
                className="text-sm text-primary underline"
                href={`/reports/student-ledger?student=${student.value}`}
              >
                Student ledger
              </Link>
            </div>
            <DataTable
              caption="Open dues"
              rows={dues.dues}
              rowKey={(row) => row.id}
              emptyMessage="No open dues."
              columns={[
                {
                  key: "pick",
                  header: "",
                  cell: (row) => (
                    <input
                      type="checkbox"
                      className="size-4 accent-primary"
                      aria-label={`Pay ${row.label}`}
                      checked={chosen.includes(row.id)}
                      onChange={(event) =>
                        setChosen((current) =>
                          event.target.checked
                            ? [...current, row.id]
                            : current.filter((id) => id !== row.id),
                        )
                      }
                    />
                  ),
                },
                { key: "label", header: "Due", primary: true, cell: (row) => row.label },
                {
                  key: "date",
                  header: "Due date",
                  lowPriority: true,
                  cell: (row) => showBs(row.due_date),
                },
                {
                  key: "left",
                  header: "Remaining",
                  numeric: true,
                  cell: (row) => formatRs(row.remaining_paisa),
                },
              ]}
              footer={
                <p className="px-3 py-2 text-right text-sm">
                  Total due <span className="font-semibold">{formatRs(dues.due_paisa)}</span>
                  {dues.advance_paisa > 0 ? ` · advance ${formatRs(dues.advance_paisa)}` : ""}
                </p>
              }
            />
            <p className="text-xs text-ink-muted">
              Tick dues to pay them first; otherwise the oldest are paid first. Anything above the
              dues is kept as an advance for the next dues.
            </p>
          </section>

          <form onSubmit={review} className="grid gap-3 sm:grid-cols-2" noValidate>
            <EntryDate value={date} reason={reason} onChange={setDate} onReason={setReason} />
            <MethodFields
              method={method}
              bankId={bankId}
              banks={banks}
              onMethod={setMethod}
              onBank={setBankId}
            />
            <Input
              label="Amount received (Rs.)"
              required
              inputMode="decimal"
              value={amount}
              error={amountPaisa === null ? "Enter an amount with at most 2 decimals." : undefined}
              onChange={(event) => setAmount(event.target.value)}
              hint={`Selected dues: ${formatRs(selectedDue)}`}
            />
            <Input
              label="Discount (Rs.)"
              inputMode="decimal"
              value={discount}
              error={
                discountPaisa === null ? "Enter an amount with at most 2 decimals." : undefined
              }
              onChange={(event) => setDiscount(event.target.value)}
            />
            {(discountPaisa ?? 0) > 0 && (
              <Input
                label="Reason for the discount"
                required
                className="sm:col-span-2"
                value={discountReason}
                onChange={(event) => setDiscountReason(event.target.value)}
              />
            )}
            <Input
              label="Paid by"
              value={paidBy}
              maxLength={200}
              onChange={(event) => setPaidBy(event.target.value)}
            />
            <Input
              label="Reference no."
              value={reference}
              maxLength={100}
              onChange={(event) => setReference(event.target.value)}
            />
            <Input
              label="Remarks"
              className="sm:col-span-2"
              value={remarks}
              maxLength={300}
              onChange={(event) => setRemarks(event.target.value)}
            />
            {error && (
              <p role="alert" className="text-sm text-alert sm:col-span-2">
                {error}
              </p>
            )}
            <div className="sm:col-span-2">
              <Button type="submit" disabled={!valid}>
                Save receipt
              </Button>
            </div>
          </form>
        </div>
      )}

      <ConfirmDialog
        open={confirming}
        title="Save this receipt?"
        summary={`${student?.label ?? ""}: received ${formatRs(amountPaisa ?? 0)}${
          (discountPaisa ?? 0) > 0 ? ` and discount ${formatRs(discountPaisa ?? 0)}` : ""
        } by ${method}. ${settled > (dues?.due_paisa ?? 0) ? `Advance ${formatRs(settled - (dues?.due_paisa ?? 0))}.` : ""}`}
        confirmLabel="Save receipt"
        onCancel={() => setConfirming(false)}
        onConfirm={save}
      />

      <ReceiptRegister version={version} />
    </div>
  );
}
