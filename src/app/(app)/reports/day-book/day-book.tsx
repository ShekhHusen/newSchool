"use client";

import { useEffect, useState } from "react";
import { Printer } from "lucide-react";
import { adOf, paisaOf } from "@/components/money/money-fields";
import { Badge } from "@/components/ui/badge";
import { BsDatePicker } from "@/components/ui/bs-date-picker";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { Input } from "@/components/ui/input";
import { Modal } from "@/components/ui/modal";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch, newIdempotencyKey } from "@/lib/api-fetch";
import { adToBs, formatBs, todayBs } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";

type Bank = { bank_account_id: string; name: string; opening_paisa: number; closing_paisa: number };
type Book = {
  date: string;
  school: { name: string; address: string | null };
  student_receipts: {
    students: number;
    total_paisa: number;
    rows: {
      receipt_no: string;
      status: string;
      method: string;
      bank_name: string | null;
      amount_paisa: number;
      student_no: string;
      full_name: string;
      class_name: string;
      section_name: string | null;
    }[];
  };
  journal_receipts: {
    total_paisa: number;
    rows: {
      receipt_no: string;
      status: string;
      method: string;
      bank_name: string | null;
      amount_paisa: number;
      received_from: string;
      head_name: string;
    }[];
  };
  vouchers: {
    total_paisa: number;
    rows: {
      voucher_no: string;
      status: string;
      kind: string;
      method: string;
      bank_name: string | null;
      amount_paisa: number;
      paid_to: string;
      head_name: string;
    }[];
  };
  supplier_payments: {
    total_paisa: number;
    rows: {
      payment_no: string;
      status: string;
      method: string;
      bank_name: string | null;
      amount_paisa: number;
      tds_paisa: number;
      supplier_name: string;
    }[];
  };
  sales: {
    total_paisa: number;
    rows: {
      sale_no: string;
      status: string;
      buyer: string;
      method: string;
      bank_name: string | null;
      amount_paisa: number;
    }[];
  };
  purchases: {
    total_paisa: number;
    rows: {
      purchase_no: string;
      status: string;
      supplier_name: string;
      supplier_bill_no: string | null;
      amount_paisa: number;
    }[];
  };
  reversals: {
    entry_no: number;
    document_no: string | null;
    narration: string;
    amount_paisa: number;
  }[];
  position: { cash_opening_paisa: number; cash_closing_paisa: number; banks: Bank[] };
  close: {
    cash_system_paisa: number;
    cash_counted_paisa: number;
    difference_paisa: number;
    note: string | null;
    closed_by_name: string | null;
    bank_snapshot: (Bank & { counted_paisa: number; difference_paisa: number })[];
  } | null;
};

const mode = (row: { method: string; bank_name: string | null }) =>
  row.bank_name ? `${row.method} · ${row.bank_name}` : row.method;
const status = (value: string) =>
  value === "reversed" ? <Badge tone="alert">REVERSED</Badge> : null;

function Table({
  head,
  rows,
  total,
}: {
  head: string[];
  rows: (string | number | React.ReactNode)[][];
  total?: string;
}) {
  return (
    <table className="w-full border-collapse text-sm">
      <thead>
        <tr className="border-b border-line-strong text-left">
          {head.map((cell, index) => (
            <th
              key={index}
              className={`py-1 pr-2 font-medium ${index === head.length - 1 ? "text-right" : ""}`}
            >
              {cell}
            </th>
          ))}
        </tr>
      </thead>
      <tbody>
        {rows.length === 0 && (
          <tr>
            <td colSpan={head.length} className="py-1 text-ink-muted">
              None.
            </td>
          </tr>
        )}
        {rows.map((row, index) => (
          <tr key={index} className="border-b border-line">
            {row.map((cell, cellIndex) => (
              <td
                key={cellIndex}
                className={`py-1 pr-2 ${cellIndex === row.length - 1 ? "text-right" : ""}`}
              >
                {cell}
              </td>
            ))}
          </tr>
        ))}
      </tbody>
      {total && (
        <tfoot>
          <tr>
            <td colSpan={head.length} className="py-1 text-right font-semibold">
              Total {total}
            </td>
          </tr>
        </tfoot>
      )}
    </table>
  );
}

/**
 * Day Book (PRD §8, T1.19): header, student receipts (count and list), journal receipts,
 * expenses and payments, sales and purchases, then opening and closing cash and every
 * bank's closing balance. Print is A4. Closing records counted against system.
 */
export function DayBook({
  canClose,
  canReopen,
  preparedBy,
}: {
  canClose: boolean;
  canReopen: boolean;
  preparedBy: string;
}) {
  const toast = useToast();
  const [date, setDate] = useState(todayBs());
  const [book, setBook] = useState<Book | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [version, setVersion] = useState(0);
  const [closing, setClosing] = useState(false);
  const [reopening, setReopening] = useState(false);

  useEffect(() => {
    const ad = adOf(date);
    if (!ad) return;
    setError(null);
    apiFetch<{ data: Book }>(`/api/v1/day-book?date=${ad}`)
      .then((body) => setBook(body.data))
      .catch(() => setError("Could not load the Day Book."));
  }, [date, version]);

  return (
    <div className="flex flex-col gap-4">
      <div className="flex flex-wrap items-end justify-between gap-3 print:hidden">
        <h1 className="text-xl font-semibold">Day Book</h1>
        <div className="flex flex-wrap items-end gap-2">
          <div className="w-44">
            <BsDatePicker label="Date" value={date} onChange={setDate} />
          </div>
          <Button variant="secondary" onClick={() => window.print()}>
            <Printer className="size-4" aria-hidden />
            Print
          </Button>
          {book && !book.close && canClose && (
            <Button onClick={() => setClosing(true)}>Close the day</Button>
          )}
          {book?.close && canReopen && (
            <Button variant="secondary" onClick={() => setReopening(true)}>
              Reopen the day
            </Button>
          )}
        </div>
      </div>
      {error && <p className="text-sm text-alert">{error}</p>}
      {book && (
        <article className="flex flex-col gap-4 rounded border border-line bg-surface p-4 print:border-0 print:p-0">
          <header>
            <p className="text-lg font-semibold">{book.school.name}</p>
            <p className="text-sm">
              Day Book · {formatBs(adToBs(book.date), "D MMMM YYYY")} {book.close ? "· CLOSED" : ""}
            </p>
            <p className="text-sm">
              Prepared by {preparedBy}
              {book.close?.closed_by_name ? ` · closed by ${book.close.closed_by_name}` : ""}
            </p>
          </header>
          <section>
            <h2 className="font-medium">
              1. Student receipts · {book.student_receipts.students} students paid
            </h2>
            <Table
              head={["Receipt", "Student", "Class", "Mode", "Amount"]}
              rows={book.student_receipts.rows.map((row) => [
                <span key="n">
                  {row.receipt_no} {status(row.status)}
                </span>,
                `${row.student_no} ${row.full_name}`,
                `${row.class_name} ${row.section_name ?? ""}`,
                mode(row),
                formatRs(row.amount_paisa),
              ])}
              total={formatRs(book.student_receipts.total_paisa)}
            />
          </section>
          <section>
            <h2 className="font-medium">2. Journal receipts</h2>
            <Table
              head={["Receipt", "From", "Head", "Mode", "Amount"]}
              rows={book.journal_receipts.rows.map((row) => [
                <span key="n">
                  {row.receipt_no} {status(row.status)}
                </span>,
                row.received_from,
                row.head_name,
                mode(row),
                formatRs(row.amount_paisa),
              ])}
              total={formatRs(book.journal_receipts.total_paisa)}
            />
          </section>
          <section>
            <h2 className="font-medium">3. Expenses and payments</h2>
            <Table
              head={["Voucher", "Paid to", "Head", "Mode", "Amount"]}
              rows={book.vouchers.rows.map((row) => [
                <span key="n">
                  {row.voucher_no} {status(row.status)}
                </span>,
                row.paid_to,
                row.head_name,
                mode(row),
                formatRs(row.amount_paisa),
              ])}
              total={formatRs(book.vouchers.total_paisa)}
            />
            <Table
              head={["Supplier payment", "Supplier", "TDS", "Mode", "Amount"]}
              rows={book.supplier_payments.rows.map((row) => [
                <span key="n">
                  {row.payment_no} {status(row.status)}
                </span>,
                row.supplier_name,
                row.tds_paisa ? formatRs(row.tds_paisa) : "",
                mode(row),
                formatRs(row.amount_paisa),
              ])}
              total={formatRs(book.supplier_payments.total_paisa)}
            />
          </section>
          <section>
            <h2 className="font-medium">4. Sales and purchases</h2>
            <Table
              head={["Sale", "Buyer", "Mode", "Amount"]}
              rows={book.sales.rows.map((row) => [
                <span key="n">
                  {row.sale_no} {status(row.status)}
                </span>,
                row.buyer,
                row.method === "on_account" ? "on account (dues)" : mode(row),
                formatRs(row.amount_paisa),
              ])}
              total={formatRs(book.sales.total_paisa)}
            />
            <Table
              head={["Purchase", "Supplier", "Bill no.", "Amount"]}
              rows={book.purchases.rows.map((row) => [
                <span key="n">
                  {row.purchase_no} {status(row.status)}
                </span>,
                row.supplier_name,
                row.supplier_bill_no ?? "—",
                formatRs(row.amount_paisa),
              ])}
              total={formatRs(book.purchases.total_paisa)}
            />
          </section>
          {book.reversals.length > 0 && (
            <section>
              <h2 className="font-medium">Reversals of the day</h2>
              <Table
                head={["Entry", "Document", "Narration", "Amount"]}
                rows={book.reversals.map((row) => [
                  `#${row.entry_no}`,
                  row.document_no ?? "—",
                  row.narration,
                  formatRs(row.amount_paisa),
                ])}
              />
            </section>
          )}
          <section>
            <h2 className="font-medium">5. Cash and banks</h2>
            <Table
              head={["", "Opening", "Closing"]}
              rows={[
                [
                  "Cash in hand",
                  formatRs(book.position.cash_opening_paisa),
                  formatRs(book.position.cash_closing_paisa),
                ],
                ...book.position.banks.map((bank) => [
                  bank.name,
                  formatRs(bank.opening_paisa),
                  formatRs(bank.closing_paisa),
                ]),
              ]}
            />
          </section>
          {book.close && (
            <section className="text-sm">
              <h2 className="font-medium">Day closing</h2>
              <p>
                Cash in system {formatRs(book.close.cash_system_paisa)} · counted{" "}
                {formatRs(book.close.cash_counted_paisa)} · difference{" "}
                <span className="font-semibold">{formatRs(book.close.difference_paisa)}</span>
              </p>
              {book.close.bank_snapshot
                .filter((bank) => bank.difference_paisa !== 0)
                .map((bank) => (
                  <p key={bank.bank_account_id}>
                    {bank.name}: system {formatRs(bank.closing_paisa)}, counted{" "}
                    {formatRs(bank.counted_paisa)}, difference {formatRs(bank.difference_paisa)}
                  </p>
                ))}
              {book.close.note && <p>Note: {book.close.note}</p>}
              <p>Closed by {book.close.closed_by_name ?? ""}</p>
            </section>
          )}
        </article>
      )}
      {book && (
        <CloseDialog
          open={closing}
          book={book}
          onClose={() => setClosing(false)}
          onDone={() => {
            setClosing(false);
            setVersion((value) => value + 1);
            toast.show("Day closed. Cash and bank entries for this date are now locked.");
          }}
        />
      )}
      <ConfirmDialog
        open={reopening}
        title="Reopen this day?"
        summary="Cash and bank entries can be dated on this day again. The close stays in history."
        confirmLabel="Reopen"
        reasonRequired
        onCancel={() => setReopening(false)}
        onConfirm={async (reason) => {
          const ad = adOf(date);
          try {
            await apiFetch(`/api/v1/day-closings/${ad}/reopen`, { json: { reason } });
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not reopen.");
          }
          setReopening(false);
          setVersion((value) => value + 1);
          toast.show("Day reopened.");
        }}
      />
    </div>
  );
}

function CloseDialog({
  open,
  book,
  onClose,
  onDone,
}: {
  open: boolean;
  book: Book;
  onClose: () => void;
  onDone: () => void;
}) {
  const [cash, setCash] = useState("");
  const [banks, setBanks] = useState<Record<string, string>>({});
  const [note, setNote] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const [key, setKey] = useState(newIdempotencyKey());

  useEffect(() => {
    if (!open) return;
    setCash((book.position.cash_closing_paisa / 100).toFixed(2));
    setBanks(
      Object.fromEntries(
        book.position.banks.map((bank) => [
          bank.bank_account_id,
          (bank.closing_paisa / 100).toFixed(2),
        ]),
      ),
    );
    setNote("");
    setError(null);
    setKey(newIdempotencyKey());
  }, [open, book]);

  const cashPaisa = paisaOf(cash);
  const difference = (cashPaisa ?? 0) - book.position.cash_closing_paisa;

  async function save() {
    setSaving(true);
    setError(null);
    try {
      await apiFetch("/api/v1/day-closings", {
        money: true,
        idempotencyKey: key,
        json: {
          date: book.date,
          cashCounted_paisa: cashPaisa ?? 0,
          banks: book.position.banks.map((bank) => ({
            bankAccountId: bank.bank_account_id,
            counted_paisa: paisaOf(banks[bank.bank_account_id] ?? "") ?? 0,
          })),
          note,
        },
      });
      onDone();
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : "Could not close the day. Try again.");
    } finally {
      setSaving(false);
    }
  }

  return (
    <Modal
      open={open}
      onClose={onClose}
      dismissible={!saving}
      size="lg"
      title="Close the day"
      footer={
        <>
          <Button variant="secondary" onClick={onClose} disabled={saving}>
            Cancel
          </Button>
          <Button loading={saving} disabled={cashPaisa === null} onClick={() => void save()}>
            Close the day
          </Button>
        </>
      }
    >
      <div className="grid gap-3 sm:grid-cols-2">
        <p className="text-sm sm:col-span-2">
          Count the cash and check each bank. A difference is recorded with your note; the day is
          then locked for cash and bank entries until the Owner reopens it.
        </p>
        <Input
          label={`Cash counted (system ${formatRs(book.position.cash_closing_paisa)})`}
          inputMode="decimal"
          value={cash}
          onChange={(event) => setCash(event.target.value)}
          hint={difference !== 0 ? `Difference ${formatRs(difference)}` : "Matches the system."}
        />
        {book.position.banks.map((bank) => (
          <Input
            key={bank.bank_account_id}
            label={`${bank.name} (system ${formatRs(bank.closing_paisa)})`}
            inputMode="decimal"
            value={banks[bank.bank_account_id] ?? ""}
            onChange={(event) =>
              setBanks((current) => ({ ...current, [bank.bank_account_id]: event.target.value }))
            }
          />
        ))}
        <Input
          label="Note"
          className="sm:col-span-2"
          value={note}
          maxLength={500}
          onChange={(event) => setNote(event.target.value)}
        />
        {error && (
          <p role="alert" className="text-sm text-alert sm:col-span-2">
            {error}
          </p>
        )}
      </div>
    </Modal>
  );
}
