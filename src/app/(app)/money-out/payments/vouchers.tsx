"use client";

import { useState } from "react";
import { Paperclip } from "lucide-react";
import { AttachmentsDialog } from "@/components/money/attachments-dialog";
import { EntryRegister, type EntryRow } from "@/components/money/entry-register";
import {
  EntryDate,
  MethodFields,
  adOf,
  paisaOf,
  useMoneyOptions,
} from "@/components/money/money-fields";
import { SimpleEntryForm } from "@/components/money/simple-entry-form";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Select } from "@/components/ui/select";
import { todayBs } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import { showBs } from "../../people/students/student-labels";

/** Voucher form (FIELDS Entries §4) and payment register; posts Dr the expense head, Cr Cash/Bank. */
export function Vouchers() {
  const { banks, heads } = useMoneyOptions("expense");
  const [date, setDate] = useState(todayBs());
  const [reason, setReason] = useState("");
  const [kind, setKind] = useState("expense");
  const [paidTo, setPaidTo] = useState("");
  const [headId, setHeadId] = useState("");
  const [amount, setAmount] = useState("");
  const [method, setMethod] = useState("cash");
  const [bankId, setBankId] = useState("");
  const [reference, setReference] = useState("");
  const [narration, setNarration] = useState("");
  const [billNo, setBillNo] = useState("");
  const [approvedBy, setApprovedBy] = useState("");
  const [version, setVersion] = useState(0);
  const [files, setFiles] = useState<EntryRow | null>(null);
  const paisa = paisaOf(amount);
  const valid =
    paidTo.trim() !== "" &&
    headId !== "" &&
    (paisa ?? 0) > 0 &&
    (method === "cash" || bankId !== "") &&
    adOf(date) !== null;

  return (
    <div className="flex flex-col gap-5">
      <h1 className="text-xl font-semibold">Payments and Expenses</h1>
      <SimpleEntryForm
        endpoint="/api/v1/vouchers"
        valid={valid}
        submitLabel="Save voucher"
        summary={`${kind === "expense" ? "Expense" : "Payment"} of ${formatRs(paisa ?? 0)} to ${paidTo} by ${method}.`}
        body={() => ({
          date: adOf(date),
          reason,
          kind,
          paidTo,
          headId,
          amount_paisa: paisa ?? 0,
          method,
          bankAccountId: method === "cash" ? null : bankId,
          reference,
          narration,
          billNo,
          approvedBy,
        })}
        onSaved={() => {
          setPaidTo("");
          setAmount("");
          setReference("");
          setNarration("");
          setBillNo("");
          setVersion((value) => value + 1);
        }}
      >
        <EntryDate value={date} reason={reason} onChange={setDate} onReason={setReason} />
        <Select
          label="Type"
          value={kind}
          onChange={(event) => setKind(event.target.value)}
          options={[
            { value: "expense", label: "Expense" },
            { value: "payment", label: "Payment" },
          ]}
        />
        <Input
          label="Paid to"
          required
          value={paidTo}
          maxLength={200}
          onChange={(event) => setPaidTo(event.target.value)}
        />
        <Select
          label="Expense head"
          required
          placeholder="Choose…"
          value={headId}
          onChange={(event) => setHeadId(event.target.value)}
          options={heads}
        />
        <Input
          label="Amount (Rs.)"
          required
          inputMode="decimal"
          value={amount}
          onChange={(event) => setAmount(event.target.value)}
        />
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
        <Input
          label="Bill number"
          value={billNo}
          maxLength={50}
          onChange={(event) => setBillNo(event.target.value)}
        />
        <Input
          label="Approved by"
          value={approvedBy}
          maxLength={100}
          onChange={(event) => setApprovedBy(event.target.value)}
        />
        <Input
          label="Narration"
          value={narration}
          maxLength={300}
          onChange={(event) => setNarration(event.target.value)}
        />
      </SimpleEntryForm>
      <EntryRegister
        title="Payment register"
        endpoint="/api/v1/vouchers"
        numberKey="voucher_no"
        canReverse
        version={version}
        extraAction={(row) => (
          <Button
            size="sm"
            variant="ghost"
            aria-label={`Files of ${String(row.voucher_no)}`}
            onClick={() => setFiles(row)}
          >
            <Paperclip className="size-4" aria-hidden />
          </Button>
        )}
        columns={[
          { key: "no", header: "Voucher", primary: true, cell: (row) => String(row.voucher_no) },
          { key: "date", header: "Date", cell: (row) => showBs(String(row.voucher_date)) },
          { key: "to", header: "Paid to", cell: (row) => String(row.paid_to) },
          { key: "head", header: "Head", lowPriority: true, cell: (row) => String(row.head_name) },
          {
            key: "mode",
            header: "Mode",
            lowPriority: true,
            cell: (row) => String(row.bank_name ?? row.method),
          },
        ]}
      />
      <AttachmentsDialog
        ownerType="voucher"
        ownerId={files?.id ?? null}
        title={`Files of ${String(files?.voucher_no ?? "")}`}
        canEdit
        onClose={() => setFiles(null)}
      />
    </div>
  );
}
