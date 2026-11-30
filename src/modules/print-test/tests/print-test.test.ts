import { existsSync, readFileSync } from "node:fs";
import { createElement } from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";
import { ReceiptSheet } from "@/components/money/receipt-copy";
import {
  duplicateLine,
  journalReceiptData,
  studentReceiptData,
  withPrintMark,
  type JournalReceipt,
  type ReceiptPrintMark,
  type StudentReceipt,
} from "@/components/money/receipt-data";
import { PRINT_DIALOG, PRINT_LAYOUTS } from "../layouts";

/*
 * T7.5 (D-143): the print test pack (every listed layout is a real page; the TASKS list is
 * covered), both receipt types on the shared A4 layout with one or two copies and a cut
 * line, and paper-only fixes (no app menu on the Day Book, landscape register not squeezed,
 * headings repeat, rows not split). The paper itself is the accountant's sign-off.
 */
const SCHOOL = { name: "Demo Boarding School", address: "Kathmandu", phone: "01-5550000" };
const student: StudentReceipt = {
  receipt_no: "SR-2083-000123",
  paid_on: "2026-11-28",
  method: "bank",
  bank_name: "Demo Bank",
  reference: "CHQ 55",
  paid_by_name: "Hari Shrestha",
  remarks: null,
  amount_paisa: 1250000,
  discount_paisa: 50000,
  discount_reason: "Sibling",
  status: "posted",
  student_no: "S-0042",
  student_name: "Sita Shrestha",
  class_name: "Class 5",
  section_name: null,
  roll_no: 7,
  received_by: "Demo Accountant",
  school: SCHOOL,
  lines: [
    { label: "Tuition Mangsir", amount_paisa: 800000 },
    { label: "Transport Mangsir", amount_paisa: 300000 },
  ],
  advance_paisa: 200000,
  balance_after_paisa: 0,
};
const journal: JournalReceipt = {
  receipt_no: "JR-2083-000009",
  received_on: "2026-11-28",
  received_from: "Ram Bahadur",
  phone: "9800000000",
  address: null,
  head_name: "Donation",
  amount_paisa: 1000000,
  method: "cash",
  bank_name: null,
  reference: null,
  narration: "Library donation",
  status: "reversed",
  received_by: "Demo Accountant",
  school: SCHOOL,
};
const html = (node: Parameters<typeof renderToStaticMarkup>[0]) => renderToStaticMarkup(node);

describe("print test pack", () => {
  it("every listed layout is a real page", () => {
    for (const layout of PRINT_LAYOUTS) expect(existsSync(`src/app/${layout.route}`), layout.route).toBe(true);
  });
  it("covers the TASKS T7.5 list as must-sign layouts", () => {
    const required = PRINT_LAYOUTS.filter((layout) => layout.required).map((layout) => layout.key);
    expect(required).toEqual(
      expect.arrayContaining(["student-receipt-1", "student-receipt-2", "journal-receipt", "day-book", "attendance-register", "report-card", "certificate"]),
    );
  });
  it("the print dialog settings say A4, 100 % scale, no headers and footers", () => {
    const text = PRINT_DIALOG.join(" ");
    for (const part of ["A4", "Default (100)", "Headers and footers: OFF", "Background graphics: OFF"]) expect(text).toContain(part);
  });
});

describe("receipts: both types on one A4 layout", () => {
  it("student receipt: lines, advance, discount, received and balance", () => {
    const data = studentReceiptData(student);
    expect(data.title).toBe("Student Receipt");
    expect(data.details).toContain("Class: Class 5 · Roll 7");
    expect(data.details).toContain("Mode: bank · Demo Bank · CHQ 55");
    expect(data.lines.map((line) => line.label)).toEqual(["Tuition Mangsir", "Transport Mangsir", "Advance"]);
    expect(data.totals.map((total) => total.label)).toEqual(["Discount (Sibling)", "Received", "Balance due after this receipt"]);
    expect(data.dateLabel).toMatch(/2083/);
  });
  it("journal receipt: from, head, amount and narration; reversed is marked", () => {
    const data = journalReceiptData(journal);
    expect(data.title).toBe("Journal Receipt");
    expect(data.details[0]).toBe("Received from: Ram Bahadur");
    expect(data.lines).toEqual([{ label: "Donation", amountPaisa: 1000000 }]);
    expect(data.remarks).toBe("Library donation");
    expect(html(createElement(ReceiptSheet, { data, copies: 1, payerLabel: "Payer copy" }))).toContain("REVERSED");
  });
  it("one copy: the office copy only, no cut line", () => {
    const markup = html(createElement(ReceiptSheet, { data: studentReceiptData(student), copies: 1, payerLabel: "Student copy" }));
    expect(markup.match(/data-receipt-copy/g)).toHaveLength(1);
    expect(markup).toContain("Office copy");
    expect(markup).not.toContain("data-cut-line");
  });
  it("two copies: office and payer copy with the cut line between; a copy is never split", () => {
    const markup = html(createElement(ReceiptSheet, { data: journalReceiptData(journal), copies: 2, payerLabel: "Payer copy" }));
    expect(markup.match(/data-receipt-copy/g)).toHaveLength(2);
    expect(markup.indexOf("Office copy")).toBeLessThan(markup.indexOf("Cut here"));
    expect(markup.indexOf("Cut here")).toBeLessThan(markup.indexOf("Payer copy"));
    expect(markup).toContain("break-inside-avoid");
    expect(markup).toContain("Rs. 10,000.00");
  });
  it("the journal receipt register links to the A4 receipt and opens it after saving", () => {
    const page = readFileSync("src/app/(app)/money-in/journal-receipts/journal-receipts.tsx", "utf8");
    expect(page.match(/\/money-in\/journal-receipts\/receipt\//g)).toHaveLength(2);
  });
});

describe("receipt reprint (D-147): DUPLICATE on later prints, the original unchanged", () => {
  const mark = (printNo: number): ReceiptPrintMark => ({
    receipt_no: "SR-2083-000123",
    print_no: printNo,
    duplicate: printNo > 1,
    reprints: printNo - 1,
    printed_at: "2026-11-28T05:30:00Z",
    first_printed_at: "2026-11-27T05:30:00Z",
  });
  it("the first print renders exactly as before (no DUPLICATE)", () => {
    const plain = html(createElement(ReceiptSheet, { data: studentReceiptData(student), copies: 2, payerLabel: "Student copy" }));
    const first = html(
      createElement(ReceiptSheet, { data: withPrintMark(studentReceiptData(student), mark(1)), copies: 2, payerLabel: "Student copy" }),
    );
    expect(first).toBe(plain);
    expect(duplicateLine(mark(1))).toBeNull();
    expect(duplicateLine(null)).toBeNull();
  });
  it("a reprint says DUPLICATE, how many times again and the print day (BS), on every copy", () => {
    expect(duplicateLine(mark(2))).toMatch(/^DUPLICATE · printed again \(1\) · 12 Mangsir 2083$/);
    expect(duplicateLine(mark(4))).toContain("printed again (3)");
    const markup = html(
      createElement(ReceiptSheet, { data: withPrintMark(journalReceiptData(journal), mark(3)), copies: 2, payerLabel: "Payer copy" }),
    );
    expect(markup.match(/data-duplicate/g)).toHaveLength(2);
    expect(markup.match(/data-receipt-copy/g)).toHaveLength(2);
    expect(markup).toContain("data-cut-line");
    // A bordered black word, like REVERSED: readable on a black-and-white laser printer.
    expect(markup).toMatch(/data-duplicate="true" class="[^"]*border-2 border-ink/);
    expect(markup).toContain("REVERSED");
  });
  it("both print pages log the print before rendering and refuse an unlogged copy", () => {
    for (const page of [
      "src/app/(print)/money-in/fees/receipt/[id]/page.tsx",
      "src/app/(print)/money-in/journal-receipts/receipt/[id]/page.tsx",
    ]) {
      const source = readFileSync(page, "utf8");
      expect(source).toContain("markReceiptPrinted(me.userId");
      expect(source).toContain("if (!mark) return");
    }
  });
});

describe("paper-only fixes", () => {
  it("the app shell prints only the page (Day Book prints from inside the app)", () => {
    const shell = readFileSync("src/components/shell/app-shell.tsx", "utf8");
    expect(shell.match(/print:hidden/g)?.length).toBeGreaterThanOrEqual(5); // top bar, sidebar, drawer, banner, bottom bar
    expect(shell).toContain("print:!p-0");
    expect(readFileSync("src/components/ui/toast.tsx", "utf8")).toContain("print:hidden");
  });
  it("the print layout does not squeeze a landscape page to portrait width", () => {
    expect(readFileSync("src/app/(print)/layout.tsx", "utf8")).toContain("print:max-w-none");
  });
  it("long tables: headings repeat on every sheet, rows are not cut between sheets", () => {
    const css = readFileSync("src/styles/globals.css", "utf8");
    expect(css).toMatch(/thead\s*{\s*display:\s*table-header-group/);
    expect(css).toMatch(/tr,\s*img\s*{\s*break-inside:\s*avoid/);
  });
});
