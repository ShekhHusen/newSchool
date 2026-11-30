"use client";

import { useState } from "react";
import { EntryRegister } from "@/components/money/entry-register";
import {
  EntryDate,
  MethodFields,
  adOf,
  paisaOf,
  useMoneyOptions,
} from "@/components/money/money-fields";
import { SimpleEntryForm } from "@/components/money/simple-entry-form";
import { Input } from "@/components/ui/input";
import { Select } from "@/components/ui/select";
import { todayBs } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import { showBs } from "../../people/students/student-labels";

/** Journal receipt form (FIELDS Entries §3) and register; posts Dr Cash/Bank, Cr the income head. */
export function JournalReceipts() {
  const { banks, heads } = useMoneyOptions("income");
  const [date, setDate] = useState(todayBs());
  const [reason, setReason] = useState("");
  const [from, setFrom] = useState("");
  const [phone, setPhone] = useState("");
  const [address, setAddress] = useState("");
  const [headId, setHeadId] = useState("");
  const [amount, setAmount] = useState("");
  const [method, setMethod] = useState("cash");
  const [bankId, setBankId] = useState("");
  const [reference, setReference] = useState("");
  const [narration, setNarration] = useState("");
  const [version, setVersion] = useState(0);
  const paisa = paisaOf(amount);
  const valid =
    from.trim() !== "" &&
    headId !== "" &&
    (paisa ?? 0) > 0 &&
    (method === "cash" || bankId !== "") &&
    adOf(date) !== null;

  return (
    <div className="flex flex-col gap-5">
      <h1 className="text-xl font-semibold">Journal Receipts</h1>
      <SimpleEntryForm
        endpoint="/api/v1/journal-receipts"
        valid={valid}
        submitLabel="Save journal receipt"
        summary={`${formatRs(paisa ?? 0)} from ${from} by ${method}.`}
        body={() => ({
          date: adOf(date),
          reason,
          receivedFrom: from,
          phone,
          address,
          headId,
          amount_paisa: paisa ?? 0,
          method,
          bankAccountId: method === "cash" ? null : bankId,
          reference,
          narration,
        })}
        onSaved={(saved) => {
          // T7.5: the A4 receipt opens in a new tab, like the student receipt.
          if (typeof saved.id === "string") {
            window.open(`/money-in/journal-receipts/receipt/${saved.id}`, "_blank", "noopener");
          }
          setFrom("");
          setPhone("");
          setAddress("");
          setAmount("");
          setReference("");
          setNarration("");
          setVersion((value) => value + 1);
        }}
      >
        <EntryDate value={date} reason={reason} onChange={setDate} onReason={setReason} />
        <Input
          label="Received from"
          required
          value={from}
          maxLength={200}
          onChange={(event) => setFrom(event.target.value)}
        />
        <Input
          label="Phone"
          value={phone}
          maxLength={20}
          onChange={(event) => setPhone(event.target.value)}
        />
        <Input
          label="Address"
          value={address}
          maxLength={200}
          onChange={(event) => setAddress(event.target.value)}
        />
        <Select
          label="Income head"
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
          label="Reference no."
          value={reference}
          maxLength={100}
          onChange={(event) => setReference(event.target.value)}
        />
        <Input
          label="Narration / purpose"
          value={narration}
          maxLength={300}
          onChange={(event) => setNarration(event.target.value)}
        />
      </SimpleEntryForm>
      <EntryRegister
        title="Journal receipt register"
        endpoint="/api/v1/journal-receipts"
        numberKey="receipt_no"
        canReverse
        version={version}
        columns={[
          {
            key: "no",
            header: "Receipt",
            primary: true,
            cell: (row) => (
              <a
                className="text-primary underline"
                href={`/money-in/journal-receipts/receipt/${String(row.id)}`}
                target="_blank"
                rel="noopener"
              >
                {String(row.receipt_no)}
              </a>
            ),
          },
          { key: "date", header: "Date", cell: (row) => showBs(String(row.received_on)) },
          { key: "from", header: "From", cell: (row) => String(row.received_from) },
          { key: "head", header: "Head", lowPriority: true, cell: (row) => String(row.head_name) },
          {
            key: "mode",
            header: "Mode",
            lowPriority: true,
            cell: (row) => String(row.bank_name ?? row.method),
          },
        ]}
      />
    </div>
  );
}
