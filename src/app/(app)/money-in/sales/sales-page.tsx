"use client";

import { useState } from "react";
import { EntryRegister } from "@/components/money/entry-register";
import {
  EntryDate,
  METHODS,
  adOf,
  paisaOf,
  useMoneyOptions,
} from "@/components/money/money-fields";
import { SimpleEntryForm } from "@/components/money/simple-entry-form";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { Input } from "@/components/ui/input";
import { Select } from "@/components/ui/select";
import { todayBs } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import { showBs } from "../../people/students/student-labels";
import { SaleLines, emptySaleLine, saleLineAmount, type SaleLineDraft } from "./sale-lines";

const PAYMENT = [{ value: "on_account", label: "On account (add to dues)" }, ...METHODS];

/**
 * Sale (FR-32): to a student on account (added to the student's dues) or for cash or
 * bank; to anyone else for cash or bank. Stock reduces; it can never go below zero.
 */
export function SalesPage({ canEdit }: { canEdit: boolean }) {
  const { banks } = useMoneyOptions();
  const [date, setDate] = useState(todayBs());
  const [reason, setReason] = useState("");
  const [buyerKind, setBuyerKind] = useState("student");
  const [student, setStudent] = useState<AsyncOption | null>(null);
  const [buyerName, setBuyerName] = useState("");
  const [method, setMethod] = useState("on_account");
  const [bankId, setBankId] = useState("");
  const [lines, setLines] = useState<SaleLineDraft[]>([emptySaleLine()]);
  const [discount, setDiscount] = useState("");
  const [remarks, setRemarks] = useState("");
  const [version, setVersion] = useState(0);

  const amounts = lines.map(saleLineAmount);
  const subtotal = amounts.reduce<number>((sum, amount) => sum + (amount ?? 0), 0);
  const discountPaisa = paisaOf(discount);
  const total = subtotal - (discountPaisa ?? 0);
  const needsBank = !["cash", "on_account"].includes(method);
  const valid =
    (buyerKind === "student" ? student !== null : buyerName.trim() !== "") &&
    (method !== "on_account" || buyerKind === "student") &&
    amounts.every((amount) => amount !== null) &&
    subtotal > 0 &&
    discountPaisa !== null &&
    discountPaisa < subtotal &&
    (!needsBank || bankId !== "") &&
    adOf(date) !== null;

  return (
    <div className="flex flex-col gap-5">
      <h1 className="text-xl font-semibold">Sales</h1>
      {canEdit && (
        <SimpleEntryForm
          endpoint="/api/v1/sales"
          valid={valid}
          submitLabel="Save sale"
          summary={`Sale of ${formatRs(total)} to ${buyerKind === "student" ? (student?.label ?? "") : buyerName}${
            method === "on_account" ? ", added to the student's dues" : ` by ${method}`
          }.`}
          body={() => ({
            date: adOf(date),
            reason,
            buyerKind,
            studentId: buyerKind === "student" ? student?.value : null,
            buyerName,
            method,
            bankAccountId: needsBank ? bankId : null,
            lines: lines.map((line) => ({
              variantId: line.item?.value,
              quantity: Number(line.quantity),
              rate_paisa: paisaOf(line.rate) ?? 0,
            })),
            discount_paisa: discountPaisa ?? 0,
            remarks,
          })}
          onSaved={() => {
            setLines([emptySaleLine()]);
            setDiscount("");
            setRemarks("");
            setVersion((value) => value + 1);
          }}
        >
          <EntryDate value={date} reason={reason} onChange={setDate} onReason={setReason} />
          <Select
            label="Buyer"
            value={buyerKind}
            onChange={(event) => {
              setBuyerKind(event.target.value);
              if (event.target.value === "other" && method === "on_account") setMethod("cash");
            }}
            options={[
              { value: "student", label: "Student" },
              { value: "other", label: "Someone else" },
            ]}
          />
          {buyerKind === "student" ? (
            <AsyncSelect
              label="Student"
              endpoint="/api/v1/students/lookup"
              value={student}
              onChange={setStudent}
              placeholder="Student number or name"
            />
          ) : (
            <Input
              label="Buyer name"
              required
              maxLength={200}
              value={buyerName}
              onChange={(event) => setBuyerName(event.target.value)}
            />
          )}
          <Select
            label="Payment"
            value={method}
            onChange={(event) => setMethod(event.target.value)}
            options={buyerKind === "student" ? PAYMENT : METHODS}
          />
          {needsBank && (
            <Select
              label="Bank account"
              required
              placeholder="Choose…"
              value={bankId}
              onChange={(event) => setBankId(event.target.value)}
              options={banks}
            />
          )}
          <SaleLines lines={lines} onChange={setLines} />
          <Input
            label="Discount (Rs.)"
            inputMode="decimal"
            value={discount}
            onChange={(event) => setDiscount(event.target.value)}
          />
          <Input
            label="Remarks"
            maxLength={300}
            value={remarks}
            onChange={(event) => setRemarks(event.target.value)}
          />
          <p className="text-sm sm:col-span-2 lg:col-span-3">
            Items {formatRs(subtotal)} − discount {formatRs(discountPaisa ?? 0)} ={" "}
            <span className="font-semibold">{formatRs(total)}</span>
          </p>
        </SimpleEntryForm>
      )}
      <EntryRegister
        title="Sales register"
        endpoint="/api/v1/sales"
        numberKey="sale_no"
        canReverse={canEdit}
        version={version}
        columns={[
          { key: "no", header: "Sale", primary: true, cell: (row) => String(row.sale_no) },
          { key: "date", header: "Date", cell: (row) => showBs(String(row.sale_date)) },
          { key: "buyer", header: "Buyer", cell: (row) => String(row.buyer_name) },
          {
            key: "items",
            header: "Items",
            lowPriority: true,
            cell: (row) => String(row.items ?? ""),
          },
          {
            key: "mode",
            header: "Payment",
            lowPriority: true,
            cell: (row) =>
              row.method === "on_account" ? "On account" : String(row.bank_name ?? row.method),
          },
        ]}
      />
    </div>
  );
}
