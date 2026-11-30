import type { ReactNode } from "react";
import { formatRs } from "@/lib/format";

/*
 * T7.5 (D-143, DESIGN §101): one A4 receipt layout for both receipt types (student and
 * journal). One or two copies per sheet (setting receipt_copies_per_page): with two, a
 * dashed cut line sits between the office copy and the payer's copy, and neither copy is
 * split across sheets. Black lines on white paper; the REVERSED mark is a bordered word,
 * readable on a black-and-white laser printer. D-147: a second or later print carries a
 * bordered DUPLICATE line on every copy (same black-and-white style); the original is unchanged.
 */
export type ReceiptCopyData = {
  title: string;
  schoolName: string;
  schoolLine: string;
  receiptNo: string;
  dateLabel: string;
  reversed: boolean;
  /** Two columns: left, right, left, right… */
  details: string[];
  lines: { label: string; amountPaisa: number }[];
  totals: { label: string; amountPaisa: number; strong?: boolean }[];
  remarks?: string | null;
  receivedBy?: string | null;
  /** D-147: "DUPLICATE · printed again (n) · date" on a reprint; absent on the original. */
  duplicate?: string | null;
};

export function ReceiptCopy({ data, copyLabel }: { data: ReceiptCopyData; copyLabel: string }) {
  return (
    <section
      data-receipt-copy
      className="relative flex break-inside-avoid flex-col gap-2 border border-line-strong p-4 text-sm"
    >
      {data.reversed && (
        <p className="absolute right-4 top-4 rounded border-2 border-ink px-2 text-base font-semibold">REVERSED</p>
      )}
      <header className="text-center">
        <p className="text-lg font-semibold">{data.schoolName}</p>
        {data.schoolLine && <p>{data.schoolLine}</p>}
        <p className="font-medium">
          {data.title} · {copyLabel}
        </p>
      </header>
      {data.duplicate && (
        <p data-duplicate className="rounded border-2 border-ink px-2 text-center text-base font-semibold">
          {data.duplicate}
        </p>
      )}
      <div className="grid grid-cols-2 gap-x-4">
        <p>
          Receipt no.: <span className="font-medium">{data.receiptNo}</span>
        </p>
        <p className="text-right">Date: {data.dateLabel}</p>
        {data.details.map((text, index) => (
          <p key={index} className={index % 2 === 1 ? "text-right" : ""}>
            {text}
          </p>
        ))}
      </div>
      <table className="w-full border-collapse">
        <thead>
          <tr className="border-b border-line-strong text-left">
            <th className="py-1 font-medium">Particulars</th>
            <th className="py-1 text-right font-medium">Amount</th>
          </tr>
        </thead>
        <tbody>
          {data.lines.map((line, index) => (
            <tr key={index} className="border-b border-line">
              <td className="py-1">{line.label}</td>
              <td className="py-1 text-right">{formatRs(line.amountPaisa)}</td>
            </tr>
          ))}
        </tbody>
      </table>
      <div className="flex flex-col items-end gap-1">
        {data.totals.map((total) => (
          <p key={total.label} className={total.strong ? "text-base font-semibold" : ""}>
            {total.label}: {formatRs(total.amountPaisa)}
          </p>
        ))}
      </div>
      {data.remarks && <p>Remarks: {data.remarks}</p>}
      <footer className="mt-6 flex justify-between">
        <p>Received by: {data.receivedBy ?? ""}</p>
        <p>Signature: ____________________</p>
      </footer>
    </section>
  );
}

/** One or two copies on one A4 sheet, with a cut line between them. */
export function ReceiptSheet({
  data,
  copies,
  payerLabel,
}: {
  data: ReceiptCopyData;
  copies: 1 | 2;
  payerLabel: string;
}): ReactNode {
  return (
    <div className="flex flex-col gap-4">
      <ReceiptCopy data={data} copyLabel="Office copy" />
      {copies === 2 && (
        <>
          <p
            data-cut-line
            className="border-t border-dashed border-ink-muted pt-1 text-center text-xs text-ink-muted"
          >
            Cut here
          </p>
          <ReceiptCopy data={data} copyLabel={payerLabel} />
        </>
      )}
    </div>
  );
}
