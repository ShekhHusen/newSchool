"use client";

import { useState } from "react";
import Link from "@/components/ui/app-link";
import { EntryRegister } from "@/components/money/entry-register";
import {
  EntryDate,
  MethodFields,
  adOf,
  paisaOf,
  useMoneyOptions,
} from "@/components/money/money-fields";
import { SimpleEntryForm } from "@/components/money/simple-entry-form";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { Badge } from "@/components/ui/badge";
import { Input } from "@/components/ui/input";
import { Select } from "@/components/ui/select";
import { todayBs } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import { showBs } from "../../people/students/student-labels";

const KIND_LABEL: Record<string, string> = { capital_in: "Capital in", withdrawal: "Withdrawal" };

/**
 * Founder entry form (FIELDS Entries §12) and register. Capital in: Dr Cash/Bank, Cr
 * Founder Capital. Withdrawal: Dr Founder Drawings, Cr Cash/Bank; refused (OVERDRAWN)
 * above the founder's balance or what the cash/bank holds (D-122).
 */
export function FounderEntries({ canPost, canReverse }: { canPost: boolean; canReverse: boolean }) {
  const { banks } = useMoneyOptions();
  const [founder, setFounder] = useState<AsyncOption | null>(null);
  const [date, setDate] = useState(todayBs());
  const [reason, setReason] = useState("");
  const [kind, setKind] = useState("capital_in");
  const [amount, setAmount] = useState("");
  const [method, setMethod] = useState("cash");
  const [bankId, setBankId] = useState("");
  const [reference, setReference] = useState("");
  const [narration, setNarration] = useState("");
  const [version, setVersion] = useState(0);
  const paisa = paisaOf(amount);
  const valid =
    founder !== null &&
    (paisa ?? 0) > 0 &&
    (method === "cash" || bankId !== "") &&
    adOf(date) !== null;

  return (
    <div className="flex flex-col gap-5">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Founders and Payments</h1>
        <div className="flex gap-3 text-sm">
          <Link className="text-primary underline" href="/people/founders">
            Founders
          </Link>
          <Link className="text-primary underline" href="/reports/founder-statement">
            Founder statement
          </Link>
        </div>
      </div>
      {canPost ? (
        <SimpleEntryForm
          endpoint={`/api/v1/founders/${founder?.value ?? "none"}/entries`}
          valid={valid}
          submitLabel={kind === "capital_in" ? "Save capital in" : "Save withdrawal"}
          summary={`${KIND_LABEL[kind]} of ${formatRs(paisa ?? 0)} ${kind === "capital_in" ? "from" : "to"} ${founder?.label ?? ""} by ${method}.`}
          body={() => ({
            date: adOf(date),
            reason,
            kind,
            amount_paisa: paisa ?? 0,
            method,
            bankAccountId: method === "cash" ? null : bankId,
            reference,
            narration,
          })}
          onSaved={() => {
            setAmount("");
            setReference("");
            setNarration("");
            setVersion((value) => value + 1);
          }}
        >
          <AsyncSelect
            label="Founder"
            endpoint="/api/v1/founders/lookup"
            value={founder}
            onChange={setFounder}
          />
          <EntryDate value={date} reason={reason} onChange={setDate} onReason={setReason} />
          <Select
            label="Type"
            value={kind}
            onChange={(event) => setKind(event.target.value)}
            options={[
              { value: "capital_in", label: "Capital in" },
              { value: "withdrawal", label: "Withdrawal" },
            ]}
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
            label="Narration"
            value={narration}
            maxLength={300}
            onChange={(event) => setNarration(event.target.value)}
          />
        </SimpleEntryForm>
      ) : (
        <p className="text-sm text-ink-muted">
          View only. The Owner records capital in and withdrawals.
        </p>
      )}
      <EntryRegister
        title="Founder entries"
        endpoint="/api/v1/founder-entries"
        numberKey="entry_no"
        canReverse={canReverse}
        version={version}
        columns={[
          { key: "no", header: "Entry", primary: true, cell: (row) => String(row.entry_no) },
          { key: "date", header: "Date", cell: (row) => showBs(String(row.entry_date)) },
          { key: "founder", header: "Founder", cell: (row) => String(row.founder_name) },
          {
            key: "kind",
            header: "Type",
            cell: (row) => (
              <Badge tone={row.kind === "capital_in" ? "primary" : "neutral"}>
                {KIND_LABEL[String(row.kind)] ?? String(row.kind)}
              </Badge>
            ),
          },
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
