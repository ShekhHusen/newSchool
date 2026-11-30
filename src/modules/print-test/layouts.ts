/*
 * T7.5 (D-143): the layouts the accountant prints on the school's A4 laser printer and
 * signs off (TASKS T7.5: receipts of both types, Day Book, registers, report card,
 * certificates), and the others to check the first time they are used. Each `route` is a
 * page under src/app (checked by a test), so the list cannot point at a missing page.
 */
export type PrintLayout = {
  key: string;
  label: string;
  /** Where to open it, in menu words. */
  open: string;
  /** What to look at on the paper. */
  check: string;
  /** The page file that prints it (relative to src/app). */
  route: string;
  required: boolean;
};

export const PRINT_LAYOUTS: PrintLayout[] = [
  {
    key: "test-sheet",
    label: "Printer test sheet",
    open: "Administration > Print Test > Printer test sheet",
    check: "Both 100 mm lines measure 100 mm with a ruler; all four frame lines are on the paper; the smallest text is readable.",
    route: "(print)/admin/print-test/sheet/page.tsx",
    required: true,
  },
  {
    key: "student-receipt-1",
    label: "Student receipt, 1 copy",
    open: "Money In > Fee Collection: save a payment (or the receipt register: click a receipt number)",
    check: "School name, receipt number, date, student, every fee line, Received and Balance due are all on one sheet.",
    route: "(print)/money-in/fees/receipt/[id]/page.tsx",
    required: true,
  },
  {
    key: "student-receipt-2",
    label: "Student receipt, 2 copies",
    open: "Administration > Settings (Owner or Manager): Receipt copies per A4 page = 2, then print a receipt",
    check: "Office copy and Student copy on ONE sheet, a dashed 'Cut here' line between them; a receipt with many months may move the second copy to sheet 2, never split it.",
    route: "(print)/money-in/fees/receipt/[id]/page.tsx",
    required: true,
  },
  {
    key: "journal-receipt",
    label: "Journal receipt (1 and 2 copies)",
    open: "Money In > Journal Receipts: save one (or click a receipt number)",
    check: "Received from, head, amount, mode and narration; with 2 copies: Office copy and Payer copy with the cut line.",
    route: "(print)/money-in/journal-receipts/receipt/[id]/page.tsx",
    required: true,
  },
  {
    key: "day-book",
    label: "Day Book",
    open: "Compliance > Reports > Day Book > Print",
    check: "No menu or top bar on the paper; all sections and the cash / bank closing; a long day continues on sheet 2 with the column headings repeated.",
    route: "(app)/reports/day-book/page.tsx",
    required: true,
  },
  {
    key: "attendance-register",
    label: "Attendance register (monthly)",
    open: "Academics > Attendance Register > Print",
    check: "Landscape; every day of the month and the P / A / L / H totals fit across; rows not cut between sheets.",
    route: "(print)/attendance/register/print/page.tsx",
    required: true,
  },
  {
    key: "attendance-report",
    label: "Attendance report / class-wise",
    open: "Academics > Attendance Register > Report or Class-wise > Print",
    check: "Headings repeat on every sheet; totals on the last sheet.",
    route: "(print)/attendance/register/print/report/page.tsx",
    required: true,
  },
  {
    key: "report-card",
    label: "Report card / marksheet",
    open: "Academics > Results: a published result > Marksheets",
    check: "One student per sheet; subjects, grades, GPA, attendance and signatures on the same sheet.",
    route: "(print)/academics/results/[id]/marksheets/page.tsx",
    required: true,
  },
  {
    key: "certificate",
    label: "Certificates (character, transfer)",
    open: "Academics > Certificates: issue or reprint",
    check: "Centred on the sheet, signature and stamp space at the bottom, nothing on a second sheet.",
    route: "(print)/academics/certificates/[id]/page.tsx",
    required: true,
  },
  { key: "bills", label: "Monthly bills (Print all)", open: "Generation > Dues > Generate bills > Print all bills", check: "One student per sheet.", route: "(print)/generation/dues/bills/page.tsx", required: false },
  { key: "payslip", label: "Payslip", open: "Money Out > Employees and Salary: a verified run > Payslip", check: "Earnings, deductions and net pay on one sheet.", route: "(print)/salary/payslip/[id]/page.tsx", required: false },
  { key: "admit-cards", label: "Admit cards", open: "Academics > Exams and Tests > Admit cards", check: "Cards not cut between sheets.", route: "(print)/academics/exams/[id]/admit-cards/page.tsx", required: false },
  { key: "reports", label: "Reports (any)", open: "Compliance > Reports > a report > Print", check: "Headings repeat; totals on the last sheet.", route: "(print)/reports/print/[name]/page.tsx", required: false },
  { key: "routine", label: "Class / teacher routine", open: "Academics > Class Routine > Print", check: "The whole week fits.", route: "(print)/academics/routine/print/page.tsx", required: false },
  { key: "hostel", label: "Hostel lists, mess menu, laundry, outpass slip", open: "Boarding > the page > Print", check: "Lists readable; the outpass slip fits one sheet.", route: "(print)/boarding/outpass/slip/page.tsx", required: false },
  { key: "cutover", label: "Cut-over checklist", open: "Administration > Cut-over > Print checklist", check: "Sign-off lines at the end.", route: "(print)/admin/cutover/print/page.tsx", required: false },
];

/** Chrome / Edge print dialog settings for every layout. */
export const PRINT_DIALOG = [
  "Destination: the school's laser printer (not 'Save as PDF')",
  "Paper size: A4",
  "Margins: Default (SchoolFlow sets 10 mm)",
  "Scale: Default (100). Never 'Fit to page'",
  "Headers and footers: OFF",
  "Background graphics: OFF",
];
