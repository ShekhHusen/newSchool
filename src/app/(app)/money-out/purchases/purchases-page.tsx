"use client";

import { useState } from "react";
import { Paperclip } from "lucide-react";
import { AttachmentsDialog } from "@/components/money/attachments-dialog";
import { EntryRegister, type EntryRow } from "@/components/money/entry-register";
import { EntryDate, adOf, paisaOf, useMoneyOptions } from "@/components/money/money-fields";
import { SimpleEntryForm } from "@/components/money/simple-entry-form";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { todayBs } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import { suggestedVat } from "@/modules/purchasing/schemas";
import { showBs } from "../../people/students/student-labels";
import { PurchaseLines, emptyLine, lineAmount, lineReady, type LineDraft } from "./purchase-lines";

/**
 * Purchase (supplier bill) on credit: Dr each line's expense head or Inventory (stock
 * in at the net cost) (+ VAT) / Cr Supplier
 * Payable. Dated on the bill date; a closed day accepts it (no cash or bank, D-040).
 * Payment is a separate Supplier Payment.
 */
export function PurchasesPage({
  canEdit,
  vatEnabled,
  vatRate,
}: {
  canEdit: boolean;
  vatEnabled: boolean;
  vatRate: number;
}) {
  const { heads } = useMoneyOptions("expense");
  const [supplier, setSupplier] = useState<AsyncOption | null>(null);
  const [date, setDate] = useState(todayBs());
  const [reason, setReason] = useState("");
  const [billNo, setBillNo] = useState("");
  const [lines, setLines] = useState<LineDraft[]>([emptyLine()]);
  const [discount, setDiscount] = useState("");
  const [vat, setVat] = useState("");
  const [narration, setNarration] = useState("");
  const [version, setVersion] = useState(0);
  const [files, setFiles] = useState<EntryRow | null>(null);

  const amounts = lines.map(lineAmount);
  const linesValid = amounts.every((amount) => amount !== null) && lines.every(lineReady);
  const subtotal = amounts.reduce<number>((sum, amount) => sum + (amount ?? 0), 0);
  const discountPaisa = paisaOf(discount);
  const vatPaisa = vatEnabled ? paisaOf(vat) : 0;
  const total = subtotal - (discountPaisa ?? 0) + (vatPaisa ?? 0);
  const valid =
    supplier !== null &&
    linesValid &&
    subtotal > 0 &&
    discountPaisa !== null &&
    discountPaisa < subtotal &&
    vatPaisa !== null &&
    adOf(date) !== null;

  return (
    <div className="flex flex-col gap-5">
      <h1 className="text-xl font-semibold">Purchases</h1>
      {canEdit && (
        <SimpleEntryForm
          endpoint="/api/v1/purchases"
          valid={valid}
          submitLabel="Save purchase"
          summary={`Purchase of ${formatRs(total)} from ${supplier?.label ?? ""} on credit. Pay it later on Supplier Payments.`}
          body={() => ({
            supplierId: supplier?.value,
            billDate: adOf(date),
            reason,
            supplierBillNo: billNo,
            lines: lines.map((line) => ({
              description: line.description,
              quantity: Number(line.quantity),
              rate_paisa: paisaOf(line.rate) ?? 0,
              headId: line.kind === "head" ? line.headId : null,
              variantId: line.kind === "item" ? line.item?.value : null,
            })),
            discount_paisa: discountPaisa ?? 0,
            vat_paisa: vatPaisa ?? 0,
            narration,
          })}
          onSaved={() => {
            setLines([emptyLine()]);
            setBillNo("");
            setDiscount("");
            setVat("");
            setNarration("");
            setVersion((value) => value + 1);
          }}
        >
          <AsyncSelect
            label="Supplier"
            endpoint="/api/v1/suppliers/lookup"
            value={supplier}
            onChange={setSupplier}
            placeholder="Supplier name or phone"
          />
          <EntryDate value={date} reason={reason} onChange={setDate} onReason={setReason} />
          <Input
            label="Supplier bill number"
            value={billNo}
            maxLength={50}
            onChange={(event) => setBillNo(event.target.value)}
          />
          <PurchaseLines lines={lines} heads={heads} onChange={setLines} />
          <Input
            label="Discount (Rs.)"
            inputMode="decimal"
            value={discount}
            onChange={(event) => setDiscount(event.target.value)}
          />
          {vatEnabled && (
            <div className="flex items-end gap-2">
              <Input
                label={`VAT (Rs.)`}
                inputMode="decimal"
                value={vat}
                onChange={(event) => setVat(event.target.value)}
                hint={`As on the bill. ${vatRate} % would be ${formatRs(suggestedVat(subtotal - (discountPaisa ?? 0), vatRate))}.`}
              />
              <Button
                size="sm"
                variant="ghost"
                onClick={() =>
                  setVat((suggestedVat(subtotal - (discountPaisa ?? 0), vatRate) / 100).toFixed(2))
                }
              >
                Use {vatRate} %
              </Button>
            </div>
          )}
          <Input
            label="Narration"
            value={narration}
            maxLength={300}
            onChange={(event) => setNarration(event.target.value)}
          />
          <p className="text-sm sm:col-span-2 lg:col-span-3">
            Lines {formatRs(subtotal)} − discount {formatRs(discountPaisa ?? 0)}
            {vatEnabled ? ` + VAT ${formatRs(vatPaisa ?? 0)}` : ""} ={" "}
            <span className="font-semibold">{formatRs(total)}</span>
          </p>
        </SimpleEntryForm>
      )}
      <EntryRegister
        title="Purchase register"
        endpoint="/api/v1/purchases"
        numberKey="purchase_no"
        canReverse={canEdit}
        version={version}
        extraAction={(row) => (
          <Button
            size="sm"
            variant="ghost"
            aria-label={`Files of ${String(row.purchase_no)}`}
            onClick={() => setFiles(row)}
          >
            <Paperclip className="size-4" aria-hidden />
            {Number(row.attachments ?? 0) > 0 ? String(row.attachments) : ""}
          </Button>
        )}
        columns={[
          { key: "no", header: "Purchase", primary: true, cell: (row) => String(row.purchase_no) },
          { key: "date", header: "Bill date", cell: (row) => showBs(String(row.bill_date)) },
          { key: "supplier", header: "Supplier", cell: (row) => String(row.supplier_name) },
          {
            key: "bill",
            header: "Bill no.",
            lowPriority: true,
            cell: (row) => String(row.supplier_bill_no ?? "—"),
          },
          {
            key: "unpaid",
            header: "Unpaid",
            numeric: true,
            lowPriority: true,
            cell: (row) => (row.status === "posted" ? formatRs(Number(row.remaining_paisa)) : "—"),
          },
        ]}
      />
      <AttachmentsDialog
        ownerType="purchase"
        ownerId={files?.id ?? null}
        title={`Files of ${String(files?.purchase_no ?? "")}`}
        canEdit={canEdit}
        onClose={() => setFiles(null)}
      />
    </div>
  );
}
