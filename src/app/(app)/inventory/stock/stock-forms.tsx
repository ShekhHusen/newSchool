"use client";

import { useState } from "react";
import { EntryDate, adOf, paisaOf } from "@/components/money/money-fields";
import { SimpleEntryForm } from "@/components/money/simple-entry-form";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { BsDatePicker } from "@/components/ui/bs-date-picker";
import { Input } from "@/components/ui/input";
import { Select } from "@/components/ui/select";
import { todayBs } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";

const LOOKUP = "/api/v1/item-variants/lookup";

/** Opening stock of one size: Dr Inventory / Cr Opening Balance Equity (listed on Opening Balances). */
export function OpeningStockForm({ onSaved }: { onSaved: () => void }) {
  const [item, setItem] = useState<AsyncOption | null>(null);
  const [asOf, setAsOf] = useState(todayBs());
  const [qty, setQty] = useState("");
  const [rate, setRate] = useState("");
  const quantity = Number(qty);
  const ratePaisa = paisaOf(rate);
  const valid =
    item !== null &&
    Number.isInteger(quantity) &&
    quantity >= 1 &&
    (ratePaisa ?? 0) > 0 &&
    adOf(asOf) !== null;
  return (
    <SimpleEntryForm
      endpoint="/api/v1/stock/openings"
      valid={valid}
      submitLabel="Post opening stock"
      summary={`${item?.label ?? ""}: ${qty} at ${formatRs(ratePaisa ?? 0)} = ${formatRs(quantity * (ratePaisa ?? 0))} as of ${asOf}.`}
      body={() => ({
        variantId: item?.value,
        asOf: adOf(asOf),
        quantity,
        rate_paisa: ratePaisa ?? 0,
      })}
      onSaved={() => {
        setItem(null);
        setQty("");
        setRate("");
        onSaved();
      }}
    >
      <AsyncSelect label="Item and size" endpoint={LOOKUP} value={item} onChange={setItem} />
      <BsDatePicker label="As of" required value={asOf} onChange={setAsOf} />
      <Input
        label="Quantity"
        required
        inputMode="numeric"
        value={qty}
        onChange={(e) => setQty(e.target.value)}
      />
      <Input
        label="Rate (Rs.)"
        required
        inputMode="decimal"
        value={rate}
        onChange={(e) => setRate(e.target.value)}
      />
    </SimpleEntryForm>
  );
}

/** Stock adjustment with a reason: in at a rate (default purchase price) or out at average cost. */
export function AdjustmentForm({ onSaved }: { onSaved: () => void }) {
  const [item, setItem] = useState<AsyncOption | null>(null);
  const [date, setDate] = useState(todayBs());
  const [direction, setDirection] = useState("out");
  const [qty, setQty] = useState("");
  const [rate, setRate] = useState("");
  const [reason, setReason] = useState("");
  const [dateReason, setDateReason] = useState("");
  const quantity = Number(qty);
  const ratePaisa = rate.trim() ? paisaOf(rate) : null;
  const valid =
    item !== null &&
    Number.isInteger(quantity) &&
    quantity >= 1 &&
    reason.trim().length >= 3 &&
    (rate.trim() === "" || ratePaisa !== null) &&
    adOf(date) !== null;
  return (
    <SimpleEntryForm
      endpoint="/api/v1/stock/adjustments"
      valid={valid}
      submitLabel="Save adjustment"
      summary={`${direction === "in" ? "Add" : "Remove"} ${qty} of ${item?.label ?? ""}: ${reason}.`}
      body={() => ({
        variantId: item?.value,
        date: adOf(date),
        quantity: direction === "in" ? quantity : -quantity,
        rate_paisa: direction === "in" ? ratePaisa : null,
        reason: [reason, dateReason].filter(Boolean).join(" · "),
      })}
      onSaved={() => {
        setQty("");
        setRate("");
        setReason("");
        onSaved();
      }}
    >
      <AsyncSelect label="Item and size" endpoint={LOOKUP} value={item} onChange={setItem} />
      <EntryDate value={date} reason={dateReason} onChange={setDate} onReason={setDateReason} />
      <Select
        label="Direction"
        value={direction}
        onChange={(event) => setDirection(event.target.value)}
        options={[
          { value: "out", label: "Out (damaged, lost, given)" },
          { value: "in", label: "In (found in count)" },
        ]}
      />
      <Input
        label="Quantity"
        required
        inputMode="numeric"
        value={qty}
        onChange={(e) => setQty(e.target.value)}
      />
      {direction === "in" && (
        <Input
          label="Rate (Rs.)"
          inputMode="decimal"
          value={rate}
          onChange={(e) => setRate(e.target.value)}
          hint="Empty = the item's purchase price."
        />
      )}
      <Input
        label="Reason"
        required
        maxLength={300}
        value={reason}
        onChange={(e) => setReason(e.target.value)}
      />
    </SimpleEntryForm>
  );
}
