"use client";

import { useEffect, useState } from "react";
import { adOf, paisaOf, type Option } from "@/components/money/money-fields";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { BsDatePicker } from "@/components/ui/bs-date-picker";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Modal } from "@/components/ui/modal";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch, newIdempotencyKey } from "@/lib/api-fetch";
import { todayBs } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";

export type EntryChoice = {
  id: string;
  entry_no: number;
  document_no: string | null;
  narration: string;
  student_id: string | null;
  student: string | null;
};

/**
 * Adjust (FIELDS Entries §13): a separate entry linked to the original, with a reason.
 * Student: reduce or increase the student's due. Ledger: move an amount between two
 * ordinary accounts. The original stays as it is.
 */
export function AdjustDialog({
  entry,
  onClose,
  onDone,
}: {
  entry: EntryChoice | null;
  onClose: () => void;
  onDone: () => void;
}) {
  const toast = useToast();
  const [kind, setKind] = useState("student");
  const [student, setStudent] = useState<AsyncOption | null>(null);
  const [direction, setDirection] = useState("reduce");
  const [debit, setDebit] = useState("");
  const [credit, setCredit] = useState("");
  const [accounts, setAccounts] = useState<Option[]>([]);
  const [amount, setAmount] = useState("");
  const [date, setDate] = useState(todayBs());
  const [reason, setReason] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const [key, setKey] = useState(newIdempotencyKey());

  useEffect(() => {
    setError(null);
    setAmount("");
    setReason("");
    setKey(newIdempotencyKey());
    setStudent(
      entry?.student_id ? { value: entry.student_id, label: entry.student ?? "Student" } : null,
    );
    setKind(entry?.student_id ? "student" : "ledger");
  }, [entry]);

  useEffect(() => {
    if (!entry || kind !== "ledger" || accounts.length > 0) return;
    apiFetch<{ data: { rows: Option[] } }>("/api/v1/accounts/adjustable")
      .then((body) => setAccounts(body.data.rows))
      .catch(() => setError("Could not load the accounts."));
  }, [entry, kind, accounts.length]);

  const paisa = paisaOf(amount);
  const valid =
    (paisa ?? 0) > 0 &&
    reason.trim().length >= 3 &&
    adOf(date) !== null &&
    (kind === "student" ? student !== null : debit !== "" && credit !== "" && debit !== credit);

  async function save() {
    if (!entry) return;
    setSaving(true);
    setError(null);
    try {
      const result = await apiFetch<{ data: { pending?: boolean } }>(
        `/api/v1/entries/${entry.id}/adjust`,
        {
          money: true,
          idempotencyKey: key,
          json:
            kind === "student"
              ? {
                  kind,
                  studentId: student?.value,
                  direction,
                  amount_paisa: paisa,
                  date: adOf(date),
                  reason,
                }
              : {
                  kind,
                  debitAccountId: debit,
                  creditAccountId: credit,
                  amount_paisa: paisa,
                  date: adOf(date),
                  reason,
                },
        },
      );
      toast.show(result.data.pending ? "Sent to the Owner for approval." : "Adjustment posted.");
      onDone();
    } catch (cause) {
      setError(
        cause instanceof ApiError
          ? cause.message
          : "Could not save. Nothing was recorded; try again.",
      );
    } finally {
      setSaving(false);
    }
  }

  return (
    <Modal
      open={entry !== null}
      onClose={onClose}
      dismissible={!saving}
      title={`Adjust ${entry?.document_no ?? `#${entry?.entry_no ?? ""}`}`}
      size="lg"
      footer={
        <>
          <Button variant="secondary" onClick={onClose} disabled={saving}>
            Cancel
          </Button>
          <Button loading={saving} disabled={!valid} onClick={() => void save()}>
            Post adjustment
          </Button>
        </>
      }
    >
      <div className="grid gap-3 sm:grid-cols-2">
        <p className="text-sm text-ink-muted sm:col-span-2">{entry?.narration}</p>
        <Select
          label="Adjust"
          value={kind}
          onChange={(event) => setKind(event.target.value)}
          options={[
            { value: "student", label: "A student's due" },
            { value: "ledger", label: "Between two ledgers" },
          ]}
        />
        {kind === "student" ? (
          <>
            <AsyncSelect
              label="Student"
              endpoint="/api/v1/students/lookup?all=1"
              value={student}
              onChange={setStudent}
            />
            <Select
              label="Direction"
              value={direction}
              onChange={(event) => setDirection(event.target.value)}
              options={[
                { value: "reduce", label: "Reduce the due (Fee Adjustments)" },
                { value: "increase", label: "Increase the due" },
              ]}
            />
          </>
        ) : (
          <>
            <Select
              label="Debit account"
              required
              placeholder="Choose…"
              value={debit}
              onChange={(event) => setDebit(event.target.value)}
              options={accounts}
            />
            <Select
              label="Credit account"
              required
              placeholder="Choose…"
              value={credit}
              onChange={(event) => setCredit(event.target.value)}
              options={accounts}
            />
          </>
        )}
        <Input
          label="Amount (Rs.)"
          required
          inputMode="decimal"
          value={amount}
          onChange={(e) => setAmount(e.target.value)}
        />
        <BsDatePicker label="Date" required value={date} onChange={setDate} />
        <Input
          label="Reason"
          required
          maxLength={300}
          value={reason}
          onChange={(e) => setReason(e.target.value)}
        />
        <p className="text-sm sm:col-span-2">
          {kind === "student"
            ? direction === "reduce"
              ? `Dr Fee Adjustments / Cr Student Receivable ${formatRs(paisa ?? 0)}; the student's open dues go down.`
              : `Dr Student Receivable / Cr Fee Adjustments ${formatRs(paisa ?? 0)}; a new due is added.`
            : `Dr the first account / Cr the second ${formatRs(paisa ?? 0)}.`}
        </p>
        {error && (
          <p role="alert" className="text-sm text-alert sm:col-span-2">
            {error}
          </p>
        )}
      </div>
    </Modal>
  );
}
