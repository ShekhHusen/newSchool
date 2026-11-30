"use client";

import { useEffect, useState } from "react";
import { EntryRegister, type EntryRow } from "@/components/money/entry-register";
import {
  EntryDate,
  MethodFields,
  adOf,
  paisaOf,
  useMoneyOptions,
} from "@/components/money/money-fields";
import { SimpleEntryForm } from "@/components/money/simple-entry-form";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { apiFetch } from "@/lib/api-fetch";
import { todayBs } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import { showBs } from "../../people/students/student-labels";
import { AllocateDialog } from "./allocate-dialog";
import { fillOldestFirst, type OpenPurchase } from "@/modules/purchasing/allocation";

type OpenItems = { balance_paisa: number; purchases: OpenPurchase[] };

/**
 * Supplier payment (D-053): Dr Supplier Payable (amount + TDS) / Cr Cash or Bank and
 * TDS Payable. Allocated to chosen purchases; whatever is not allocated stays on account.
 */
export function SupplierPayments({
  canEdit,
  tdsEnabled,
}: {
  canEdit: boolean;
  tdsEnabled: boolean;
}) {
  const { banks } = useMoneyOptions();
  const [supplier, setSupplier] = useState<AsyncOption | null>(null);
  const [items, setItems] = useState<OpenItems | null>(null);
  const [date, setDate] = useState(todayBs());
  const [reason, setReason] = useState("");
  const [amount, setAmount] = useState("");
  const [tds, setTds] = useState("");
  const [method, setMethod] = useState("cash");
  const [bankId, setBankId] = useState("");
  const [reference, setReference] = useState("");
  const [narration, setNarration] = useState("");
  const [alloc, setAlloc] = useState<Record<string, string>>({});
  const [version, setVersion] = useState(0);
  const [allocating, setAllocating] = useState<EntryRow | null>(null);

  useEffect(() => {
    setItems(null);
    setAlloc({});
    if (!supplier) return;
    apiFetch<{ data: OpenItems }>(`/api/v1/suppliers/${supplier.value}/open-items`)
      .then((body) => setItems(body.data))
      .catch(() => setItems(null));
  }, [supplier, version]);

  const paisa = paisaOf(amount);
  const tdsPaisa = tdsEnabled ? paisaOf(tds) : 0;
  const allocations = Object.entries(alloc)
    .map(([purchaseId, text]) => ({ purchaseId, amount_paisa: paisaOf(text) }))
    .filter((item) => (item.amount_paisa ?? 0) > 0);
  const allocated = allocations.reduce((sum, item) => sum + (item.amount_paisa ?? 0), 0);
  const gross = (paisa ?? 0) + (tdsPaisa ?? 0);
  const allocValid =
    allocations.every((item) => item.amount_paisa !== null) &&
    Object.values(alloc).every((text) => paisaOf(text) !== null) &&
    allocated <= gross &&
    allocations.every(
      (item) =>
        (item.amount_paisa ?? 0) <=
        (items?.purchases.find((p) => p.id === item.purchaseId)?.remaining_paisa ?? 0),
    );
  const valid =
    supplier !== null &&
    (paisa ?? 0) > 0 &&
    tdsPaisa !== null &&
    allocValid &&
    (method === "cash" || bankId !== "") &&
    adOf(date) !== null;

  return (
    <div className="flex flex-col gap-5">
      <h1 className="text-xl font-semibold">Supplier Payments</h1>
      {canEdit && (
        <SimpleEntryForm
          endpoint="/api/v1/supplier-payments"
          valid={valid}
          submitLabel="Save payment"
          summary={`Pay ${formatRs(paisa ?? 0)} to ${supplier?.label ?? ""} by ${method}${
            tdsPaisa ? ` (TDS ${formatRs(tdsPaisa)})` : ""
          }; ${formatRs(allocated)} against purchases, ${formatRs(gross - allocated)} on account.`}
          body={() => ({
            supplierId: supplier?.value,
            date: adOf(date),
            reason,
            amount_paisa: paisa ?? 0,
            tds_paisa: tdsPaisa ?? 0,
            method,
            bankAccountId: method === "cash" ? null : bankId,
            reference,
            narration,
            allocations: allocations.map((item) => ({
              purchaseId: item.purchaseId,
              amount_paisa: item.amount_paisa ?? 0,
            })),
          })}
          onSaved={() => {
            setAmount("");
            setTds("");
            setReference("");
            setNarration("");
            setVersion((value) => value + 1);
          }}
        >
          <AsyncSelect
            label="Supplier"
            endpoint="/api/v1/suppliers/lookup?all=1"
            value={supplier}
            onChange={setSupplier}
            placeholder="Supplier name or phone"
          />
          <EntryDate value={date} reason={reason} onChange={setDate} onReason={setReason} />
          <Input
            label="Amount paid (Rs.)"
            required
            inputMode="decimal"
            value={amount}
            onChange={(event) => setAmount(event.target.value)}
          />
          {tdsEnabled && (
            <Input
              label="TDS withheld (Rs.)"
              inputMode="decimal"
              value={tds}
              onChange={(event) => setTds(event.target.value)}
              hint="Settles the bill together with the amount paid; posted to TDS Payable."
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
          <Input
            label="Narration"
            value={narration}
            maxLength={300}
            onChange={(event) => setNarration(event.target.value)}
          />
          {items && (
            <div className="flex flex-col gap-2 sm:col-span-2 lg:col-span-3">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <span className="text-sm">
                  Payable to this supplier:{" "}
                  <span className="font-semibold">{formatRs(items.balance_paisa)}</span>
                </span>
                {items.purchases.length > 0 && (
                  <Button
                    size="sm"
                    variant="secondary"
                    onClick={() => setAlloc(fillOldestFirst(items.purchases, gross))}
                  >
                    Against oldest bills
                  </Button>
                )}
              </div>
              {items.purchases.length === 0 && (
                <p className="text-sm text-ink-muted">
                  No unpaid purchase; the payment stays on account.
                </p>
              )}
              {items.purchases.map((purchase) => (
                <div key={purchase.id} className="grid grid-cols-2 items-end gap-2 sm:grid-cols-4">
                  <span className="text-sm">
                    {purchase.purchase_no} · {showBs(purchase.bill_date)}
                    {purchase.supplier_bill_no ? ` · bill ${purchase.supplier_bill_no}` : ""}
                  </span>
                  <span className="text-sm">Unpaid {formatRs(purchase.remaining_paisa)}</span>
                  <Input
                    label={`Against ${purchase.purchase_no} (Rs.)`}
                    inputMode="decimal"
                    value={alloc[purchase.id] ?? ""}
                    onChange={(event) =>
                      setAlloc((current) => ({ ...current, [purchase.id]: event.target.value }))
                    }
                  />
                </div>
              ))}
              <p className="text-sm">
                Against purchases {formatRs(allocated)} · on account{" "}
                {formatRs(Math.max(gross - allocated, 0))}
                {!allocValid && (
                  <span className="text-alert">
                    {" "}
                    · allocations are more than the payment or a bill
                  </span>
                )}
              </p>
            </div>
          )}
        </SimpleEntryForm>
      )}
      <EntryRegister
        title="Supplier payment register"
        endpoint="/api/v1/supplier-payments"
        numberKey="payment_no"
        canReverse={canEdit}
        version={version}
        extraAction={(row) =>
          canEdit && row.status === "posted" && Number(row.on_account_paisa) > 0 ? (
            <Button size="sm" variant="ghost" onClick={() => setAllocating(row)}>
              Allocate
            </Button>
          ) : null
        }
        columns={[
          { key: "no", header: "Payment", primary: true, cell: (row) => String(row.payment_no) },
          { key: "date", header: "Date", cell: (row) => showBs(String(row.paid_on)) },
          { key: "supplier", header: "Supplier", cell: (row) => String(row.supplier_name) },
          {
            key: "mode",
            header: "Mode",
            lowPriority: true,
            cell: (row) => String(row.bank_name ?? row.method),
          },
          {
            key: "tds",
            header: "TDS",
            numeric: true,
            lowPriority: true,
            cell: (row) => (Number(row.tds_paisa) ? formatRs(Number(row.tds_paisa)) : ""),
          },
          {
            key: "free",
            header: "On account",
            numeric: true,
            lowPriority: true,
            cell: (row) =>
              Number(row.on_account_paisa) ? formatRs(Number(row.on_account_paisa)) : "",
          },
        ]}
      />
      <AllocateDialog
        payment={allocating}
        onClose={() => setAllocating(null)}
        onDone={() => {
          setAllocating(null);
          setVersion((value) => value + 1);
        }}
      />
    </div>
  );
}
