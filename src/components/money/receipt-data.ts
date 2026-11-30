import { TIME_ZONE, adToBs, formatBs } from "@/lib/dates-bs";
import type { ReceiptCopyData } from "./receipt-copy";

/*
 * T7.5 (D-143): what receipt_print() and journal_receipt_print() answer, turned into the
 * shared A4 layout. Pure, unit-tested.
 */
export type StudentReceipt = {
  receipt_no: string;
  paid_on: string;
  method: string;
  bank_name: string | null;
  reference: string | null;
  paid_by_name: string | null;
  remarks: string | null;
  amount_paisa: number;
  discount_paisa: number;
  discount_reason: string | null;
  status: "posted" | "reversed";
  student_no: string;
  student_name: string;
  class_name: string;
  section_name: string | null;
  roll_no: number | null;
  received_by: string | null;
  school: { name: string; address: string | null; phone: string | null };
  lines: { label: string; amount_paisa: number }[];
  advance_paisa: number;
  balance_after_paisa: number;
};

export type JournalReceipt = {
  receipt_no: string;
  received_on: string;
  received_from: string;
  phone: string | null;
  address: string | null;
  head_name: string;
  amount_paisa: number;
  method: string;
  bank_name: string | null;
  reference: string | null;
  narration: string | null;
  status: "posted" | "reversed";
  received_by: string | null;
  school: { name: string; address: string | null; phone: string | null };
};

export const bsLabel = (ad: string) => {
  try {
    return formatBs(adToBs(ad), "D MMMM YYYY");
  } catch {
    return ad;
  }
};

/** D-147 (A2): what receipt_print_mark() answers for one print of a receipt. */
export type ReceiptPrintMark = {
  receipt_no: string;
  /** 1 = the original print; 2 = printed again once; … */
  print_no: number;
  duplicate: boolean;
  /** How many times it was printed before this one. */
  reprints: number;
  printed_at: string;
  first_printed_at: string;
};

/** Nepal calendar day of a time stamp, as the BS label. */
const printDay = (iso: string) => bsLabel(new Date(iso).toLocaleDateString("en-CA", { timeZone: TIME_ZONE }));

/**
 * The DUPLICATE line of a second or later print ("DUPLICATE · printed again (1) · 13 Mangsir
 * 2083" = the first reprint, printed today); null for the original, which is unchanged.
 */
export function duplicateLine(mark: ReceiptPrintMark | null): string | null {
  if (!mark || !mark.duplicate || mark.reprints < 1) return null;
  return `DUPLICATE · printed again (${mark.reprints}) · ${printDay(mark.printed_at)}`;
}

/** The copy data with the print mark (only a reprint changes anything). */
export const withPrintMark = (data: ReceiptCopyData, mark: ReceiptPrintMark | null): ReceiptCopyData => {
  const duplicate = duplicateLine(mark);
  return duplicate ? { ...data, duplicate } : data;
};

const schoolLine = (school: { address: string | null; phone: string | null }) =>
  [school.address, school.phone].filter(Boolean).join(" · ");

const modeOf = (method: string, bank: string | null, reference: string | null) =>
  `Mode: ${bank ? `${method} · ${bank}` : method}${reference ? ` · ${reference}` : ""}`;

export function studentReceiptData(receipt: StudentReceipt): ReceiptCopyData {
  return {
    title: "Student Receipt",
    schoolName: receipt.school.name,
    schoolLine: schoolLine(receipt.school),
    receiptNo: receipt.receipt_no,
    dateLabel: bsLabel(receipt.paid_on),
    reversed: receipt.status === "reversed",
    details: [
      `Student: ${receipt.student_no} ${receipt.student_name}`,
      `Class: ${[receipt.class_name, receipt.section_name].filter(Boolean).join(" ")}${receipt.roll_no ? ` · Roll ${receipt.roll_no}` : ""}`,
      ...(receipt.paid_by_name ? [`Paid by: ${receipt.paid_by_name}`] : []),
      modeOf(receipt.method, receipt.bank_name, receipt.reference),
    ],
    lines: [
      ...receipt.lines.map((line) => ({ label: line.label, amountPaisa: line.amount_paisa })),
      ...(receipt.advance_paisa > 0 ? [{ label: "Advance", amountPaisa: receipt.advance_paisa }] : []),
    ],
    totals: [
      ...(receipt.discount_paisa > 0
        ? [{ label: `Discount (${receipt.discount_reason ?? ""})`, amountPaisa: receipt.discount_paisa }]
        : []),
      { label: "Received", amountPaisa: receipt.amount_paisa, strong: true },
      { label: "Balance due after this receipt", amountPaisa: receipt.balance_after_paisa },
    ],
    remarks: receipt.remarks,
    receivedBy: receipt.received_by,
  };
}

export function journalReceiptData(receipt: JournalReceipt): ReceiptCopyData {
  return {
    title: "Journal Receipt",
    schoolName: receipt.school.name,
    schoolLine: schoolLine(receipt.school),
    receiptNo: receipt.receipt_no,
    dateLabel: bsLabel(receipt.received_on),
    reversed: receipt.status === "reversed",
    details: [
      `Received from: ${receipt.received_from}`,
      receipt.phone ? `Phone: ${receipt.phone}` : "",
      ...(receipt.address ? [`Address: ${receipt.address}`, ""] : []),
      modeOf(receipt.method, receipt.bank_name, receipt.reference),
    ],
    lines: [{ label: receipt.head_name, amountPaisa: receipt.amount_paisa }],
    totals: [{ label: "Received", amountPaisa: receipt.amount_paisa, strong: true }],
    remarks: receipt.narration,
    receivedBy: receipt.received_by,
  };
}
