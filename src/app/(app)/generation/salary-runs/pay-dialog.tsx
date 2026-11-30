"use client";

import { useState } from "react";
import {
  EntryDate,
  MethodFields,
  adOf,
  paisaOf,
  useMoneyOptions,
} from "@/components/money/money-fields";
import { rupeesText } from "@/components/salary/salary-ui";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { Input } from "@/components/ui/input";
import { Modal } from "@/components/ui/modal";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch, newIdempotencyKey } from "@/lib/api-fetch";
import { todayBs } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";

/**
 * Salary payment (FR-53, D-099 Q9): one employee (full or part) or "Pay all" by cash or
 * one bank. One Idempotency-Key per dialog, so a retry or double click pays once.
 */
export function PayDialog({
  title,
  endpoint,
  maxPaisa,
  all,
  onClose,
  onPaid,
}: {
  title: string;
  endpoint: string;
  maxPaisa: number;
  all: boolean;
  onClose: () => void;
  onPaid: () => void;
}) {
  const toast = useToast();
  const { banks } = useMoneyOptions();
  const [date, setDate] = useState(todayBs());
  const [reason, setReason] = useState("");
  const [amount, setAmount] = useState(rupeesText(maxPaisa));
  const [method, setMethod] = useState("cash");
  const [bankId, setBankId] = useState("");
  const [reference, setReference] = useState("");
  const [confirming, setConfirming] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [key] = useState(newIdempotencyKey());
  const paisa = all ? maxPaisa : paisaOf(amount);
  const valid =
    (paisa ?? 0) > 0 &&
    (paisa ?? 0) <= maxPaisa &&
    (method === "cash" || bankId !== "") &&
    adOf(date) !== null;

  async function pay() {
    try {
      const result = await apiFetch<{ data: { payment_no?: string; payments?: number } }>(
        endpoint,
        {
          money: true,
          idempotencyKey: key,
          json: {
            date: adOf(date),
            reason,
            ...(all ? {} : { amount_paisa: paisa }),
            method,
            bankAccountId: method === "cash" ? null : bankId,
            reference,
          },
        },
      );
      setConfirming(false);
      toast.show(
        all
          ? `Paid ${result.data.payments ?? 0} employee(s).`
          : `Saved ${result.data.payment_no ?? ""}.`,
      );
      onPaid();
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
    <Modal
      open
      onClose={onClose}
      title={title}
      footer={
        <>
          <Button variant="secondary" onClick={onClose}>
            Cancel
          </Button>
          <Button disabled={!valid} onClick={() => setConfirming(true)}>
            {all ? "Pay all" : "Pay"}
          </Button>
        </>
      }
    >
      <div className="grid gap-3 sm:grid-cols-2">
        <EntryDate value={date} reason={reason} onChange={setDate} onReason={setReason} />
        {all ? (
          <p className="self-end text-sm">
            Total <span className="font-semibold">{formatRs(maxPaisa)}</span>
          </p>
        ) : (
          <Input
            label={`Amount (Rs.), unpaid ${formatRs(maxPaisa)}`}
            required
            inputMode="decimal"
            value={amount}
            onChange={(event) => setAmount(event.target.value)}
          />
        )}
        <MethodFields
          method={method}
          bankId={bankId}
          banks={banks}
          onMethod={setMethod}
          onBank={setBankId}
        />
        <Input
          label="Reference / cheque no."
          value={reference}
          maxLength={100}
          onChange={(event) => setReference(event.target.value)}
        />
      </div>
      {error && (
        <p role="alert" className="mt-2 text-sm text-alert">
          {error}
        </p>
      )}
      <ConfirmDialog
        open={confirming}
        tone="primary"
        title={all ? "Pay every unpaid salary?" : "Record this salary payment?"}
        summary={`${formatRs(paisa ?? 0)} by ${method}. Dr Salary Payable, Cr ${method === "cash" ? "Cash" : "the bank"}.`}
        confirmLabel={all ? "Pay all" : "Pay"}
        onCancel={() => setConfirming(false)}
        onConfirm={pay}
      />
    </Modal>
  );
}
