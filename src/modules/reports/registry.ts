import type { Role } from "@/lib/roles";

/**
 * Reports part 1 (T4.4a, D-125): one definition per report, shared by the API (CSV),
 * the screen and the A4 print. Every figure comes from the database function `fn`; the
 * app only formats. Totals are over the whole filter, never the visible page.
 */
export type Row = Record<string, unknown>;
export type CellKind = "text" | "money" | "date" | "count" | "pct" | "status";
export type Column = {
  key: string;
  header: string;
  kind: CellKind;
  get: (row: Row) => string | number | null;
  primary?: boolean;
  lowPriority?: boolean;
};
export type Total = { key: string; label: string; kind: "money" | "count" };
export type FilterKey =
  | "class"
  | "section"
  | "route"
  | "method"
  | "paymentKind"
  | "student"
  | "employee"
  | "attendanceKind"
  | "dayBookSection"
  | "minRupees"
  | "accountType"
  | "incomeExpenseType"
  | "variant"
  | "hostel";
export type ReportDef = {
  name: string;
  title: string;
  description: string;
  fn: string;
  roles: readonly Role[];
  filters: readonly FilterKey[];
  search: boolean;
  /** "as_of": the report is a position at the end of the range (outstanding). */
  dateMode?: "range" | "as_of";
  /** The report shows nothing until this filter is chosen. */
  requires?: "studentId" | "employeeId";
  /** Report part (T4.4a = 1, T4.4b = 2) for the hub. */
  part?: 1 | 2;
  columns: readonly Column[];
  totals: readonly Total[];
};

const MONEY: readonly Role[] = ["owner", "manager", "accountant"];
const ATTENDANCE: readonly Role[] = ["owner", "manager", "accountant", "teacher"];
/** The employee ledger is for the Owner and the Accountant only (T4.5, D-127). */
export const EMPLOYEE_LEDGER_READERS: readonly Role[] = ["owner", "accountant"];

const text = (key: string) => (row: Row) => (row[key] == null ? null : String(row[key]));
const num = (key: string) => (row: Row) => (row[key] == null ? null : Number(row[key]));
const withNo = (name: string, no: string) => (row: Row) =>
  row[no] ? `${String(row[name] ?? "")} (${String(row[no])})` : text(name)(row);
const classOf = (row: Row) =>
  row.class_name
    ? `${String(row.class_name)}${row.section_name ? ` ${String(row.section_name)}` : ""}`
    : null;
const mode = (row: Row) => {
  const method = row.method == null ? null : String(row.method).replace("_", " ");
  return row.bank_name ? `${method} · ${String(row.bank_name)}` : method;
};

const docColumns = (party: string): Column[] => [
  { key: "date", header: "Date", kind: "date", get: text("doc_date") },
  { key: "no", header: "Number", kind: "text", get: text("doc_no") },
  { key: "party", header: party, kind: "text", primary: true, get: withNo("party", "party_no") },
];
const status: Column = { key: "status", header: "Status", kind: "status", get: text("status") };
const registerTotals = (extra: Total[] = []): Total[] => [
  { key: "posted", label: "Documents", kind: "count" },
  { key: "reversed", label: "Reversed (not in totals)", kind: "count" },
  ...extra,
  { key: "amount_paisa", label: "Total", kind: "money" },
];
const ledgerColumns: Column[] = [
  { key: "date", header: "Date", kind: "date", get: text("entry_date") },
  {
    key: "doc",
    header: "Document",
    kind: "text",
    get: (row) => text("document_no")(row) ?? `#${String(row.entry_no)}`,
  },
  { key: "what", header: "Particulars", kind: "text", primary: true, get: text("narration") },
  { key: "account", header: "Account", kind: "text", lowPriority: true, get: text("account_name") },
  { key: "dr", header: "Debit", kind: "money", get: num("debit_paisa") },
  { key: "cr", header: "Credit", kind: "money", get: num("credit_paisa") },
  { key: "bal", header: "Balance", kind: "money", get: num("balance_paisa") },
  status,
];
const ledgerTotals: Total[] = [
  { key: "opening_paisa", label: "Opening", kind: "money" },
  { key: "debit_paisa", label: "Debit", kind: "money" },
  { key: "credit_paisa", label: "Credit", kind: "money" },
  { key: "closing_paisa", label: "Closing", kind: "money" },
];
const attendanceTotals: Total[] = [
  { key: "present", label: "Present", kind: "count" },
  { key: "absent", label: "Absent", kind: "count" },
  { key: "leave", label: "Leave", kind: "count" },
  { key: "holiday", label: "Holiday", kind: "count" },
];

export const REPORTS: readonly ReportDef[] = [
  {
    name: "student-ledger",
    title: "Student ledger",
    description: "Dues, receipts, sales and adjustments of one student with the running balance.",
    fn: "report_student_ledger",
    roles: MONEY,
    filters: ["student"],
    search: false,
    requires: "studentId",
    columns: ledgerColumns,
    totals: ledgerTotals,
  },
  {
    name: "employee-ledger",
    title: "Employee ledger",
    description: "Advances (debit) and salary payable (credit) of one employee.",
    fn: "report_employee_ledger",
    roles: EMPLOYEE_LEDGER_READERS,
    filters: ["employee"],
    search: false,
    requires: "employeeId",
    columns: ledgerColumns,
    totals: [
      ...ledgerTotals,
      { key: "advances_paisa", label: "Advances left", kind: "money" },
      { key: "salary_payable_paisa", label: "Salary payable", kind: "money" },
    ],
  },
  {
    name: "day-book",
    title: "Day Book",
    description:
      "Every receipt, payment, sale and purchase of the range with cash and bank positions.",
    fn: "report_day_book",
    roles: MONEY,
    filters: ["dayBookSection"],
    search: false,
    columns: [
      { key: "date", header: "Date", kind: "date", get: text("doc_date") },
      {
        key: "section",
        header: "Section",
        kind: "text",
        get: (row) => SECTION_LABELS[String(row.section)] ?? null,
      },
      { key: "no", header: "Number", kind: "text", get: text("doc_no") },
      {
        key: "party",
        header: "Party",
        kind: "text",
        primary: true,
        get: withNo("party", "party_no"),
      },
      {
        key: "head",
        header: "Head / class",
        kind: "text",
        lowPriority: true,
        get: (row) => text("head")(row) ?? classOf(row),
      },
      { key: "mode", header: "Mode", kind: "text", get: mode },
      { key: "amount", header: "Amount", kind: "money", get: num("amount_paisa") },
      status,
    ],
    totals: [
      { key: "students", label: "Students who paid", kind: "count" },
      { key: "student_receipts_paisa", label: "Student receipts", kind: "money" },
      { key: "journal_receipts_paisa", label: "Journal receipts", kind: "money" },
      { key: "payments_paisa", label: "Expenses and payments", kind: "money" },
      { key: "sales_paisa", label: "Sales", kind: "money" },
      { key: "sales_on_account_paisa", label: "Of which on account", kind: "money" },
      { key: "purchases_paisa", label: "Purchases", kind: "money" },
      { key: "cash_opening_paisa", label: "Opening cash", kind: "money" },
      { key: "cash_closing_paisa", label: "Closing cash", kind: "money" },
    ],
  },
  {
    name: "outstanding",
    title: "Outstanding report",
    description: "What each student owes at the end of the range, by class, section or route.",
    fn: "report_outstanding",
    roles: MONEY,
    filters: ["class", "section", "route", "minRupees"],
    search: true,
    dateMode: "as_of",
    columns: [
      {
        key: "student",
        header: "Student",
        kind: "text",
        primary: true,
        get: withNo("full_name", "student_no"),
      },
      { key: "class", header: "Class", kind: "text", get: classOf },
      { key: "route", header: "Route", kind: "text", lowPriority: true, get: text("route_name") },
      {
        key: "billed",
        header: "Billed in range",
        kind: "money",
        lowPriority: true,
        get: num("billed_paisa"),
      },
      {
        key: "paid",
        header: "Paid in range",
        kind: "money",
        lowPriority: true,
        get: num("paid_paisa"),
      },
      { key: "due", header: "Due", kind: "money", get: num("due_paisa") },
    ],
    totals: [
      { key: "billed_paisa", label: "Billed in range", kind: "money" },
      { key: "paid_paisa", label: "Paid in range", kind: "money" },
      { key: "due_paisa", label: "Total due", kind: "money" },
    ],
  },
  {
    name: "monthly-report",
    title: "Monthly report",
    description:
      "Per BS month: dues billed, fees collected, other receipts, payments, sales, purchases.",
    fn: "report_monthly_report",
    roles: MONEY,
    filters: [],
    search: false,
    columns: [
      { key: "month", header: "Month", kind: "text", primary: true, get: text("month_label") },
      { key: "billed", header: "Dues billed", kind: "money", get: num("dues_billed_paisa") },
      { key: "fees", header: "Fees collected", kind: "money", get: num("fee_collected_paisa") },
      { key: "other", header: "Other receipts", kind: "money", get: num("other_receipts_paisa") },
      { key: "pay", header: "Payments", kind: "money", get: num("payments_paisa") },
      { key: "sales", header: "Sales", kind: "money", lowPriority: true, get: num("sales_paisa") },
      {
        key: "pu",
        header: "Purchases",
        kind: "money",
        lowPriority: true,
        get: num("purchases_paisa"),
      },
      { key: "net", header: "Net cash flow", kind: "money", get: num("net_cash_flow_paisa") },
    ],
    totals: [
      { key: "dues_billed_paisa", label: "Dues billed", kind: "money" },
      { key: "fee_collected_paisa", label: "Fees collected", kind: "money" },
      { key: "other_receipts_paisa", label: "Other receipts", kind: "money" },
      { key: "payments_paisa", label: "Payments", kind: "money" },
      { key: "sales_paisa", label: "Sales", kind: "money" },
      { key: "purchases_paisa", label: "Purchases", kind: "money" },
      { key: "net_cash_flow_paisa", label: "Net cash flow", kind: "money" },
    ],
  },
  {
    name: "class-attendance",
    title: "Class-wise attendance",
    description: "Present, absent and leave per class and section in the range.",
    fn: "report_class_attendance",
    roles: ATTENDANCE,
    filters: [],
    search: false,
    columns: [
      { key: "class", header: "Class", kind: "text", primary: true, get: classOf },
      { key: "students", header: "Students", kind: "count", get: num("students") },
      { key: "marked", header: "Marked", kind: "count", lowPriority: true, get: num("marked") },
      { key: "present", header: "Present", kind: "count", get: num("present") },
      { key: "absent", header: "Absent", kind: "count", get: num("absent") },
      { key: "leave", header: "Leave", kind: "count", get: num("leave") },
      { key: "pct", header: "Present %", kind: "pct", get: num("present_pct") },
    ],
    totals: [{ key: "students", label: "Students", kind: "count" }, ...attendanceTotals],
  },
  {
    name: "attendance",
    title: "Attendance report",
    description: "Present, absent, leave and present % per student or employee in the range.",
    fn: "report_attendance",
    roles: ATTENDANCE,
    filters: ["attendanceKind", "class", "section"],
    search: false,
    columns: [
      { key: "no", header: "Number", kind: "text", get: text("no") },
      { key: "name", header: "Name", kind: "text", primary: true, get: text("name") },
      { key: "class", header: "Class", kind: "text", lowPriority: true, get: classOf },
      { key: "present", header: "Present", kind: "count", get: num("present") },
      { key: "absent", header: "Absent", kind: "count", get: num("absent") },
      { key: "leave", header: "Leave", kind: "count", get: num("leave") },
      { key: "pct", header: "Present %", kind: "pct", get: num("present_pct") },
    ],
    totals: [{ key: "marked", label: "Marked", kind: "count" }, ...attendanceTotals],
  },
  {
    name: "receipt-register",
    title: "Receipt register",
    description: "Student receipts of the range; reversed ones listed but not totalled.",
    fn: "report_receipt_register",
    roles: MONEY,
    filters: ["class", "method"],
    search: true,
    columns: [
      ...docColumns("Student"),
      { key: "class", header: "Class", kind: "text", lowPriority: true, get: classOf },
      { key: "mode", header: "Mode", kind: "text", get: mode },
      {
        key: "discount",
        header: "Discount",
        kind: "money",
        lowPriority: true,
        get: num("discount_paisa"),
      },
      { key: "amount", header: "Amount", kind: "money", get: num("amount_paisa") },
      status,
    ],
    totals: registerTotals([
      { key: "students", label: "Students", kind: "count" },
      { key: "discount_paisa", label: "Discounts", kind: "money" },
    ]),
  },
  {
    name: "payment-register",
    title: "Payment register",
    description: "Vouchers, supplier payments, salary payments, advances and founder withdrawals.",
    fn: "report_payment_register",
    roles: MONEY,
    filters: ["paymentKind", "method"],
    search: true,
    columns: [
      ...docColumns("Paid to"),
      { key: "head", header: "Head", kind: "text", get: text("head") },
      { key: "mode", header: "Mode", kind: "text", lowPriority: true, get: mode },
      { key: "tds", header: "TDS", kind: "money", lowPriority: true, get: num("tax_paisa") },
      { key: "amount", header: "Amount", kind: "money", get: num("amount_paisa") },
      status,
    ],
    totals: registerTotals([{ key: "tax_paisa", label: "TDS", kind: "money" }]),
  },
  {
    name: "sales-register",
    title: "Sales register",
    description: "Sales of the range, on account and for cash or bank.",
    fn: "report_sales_register",
    roles: MONEY,
    filters: ["method"],
    search: true,
    columns: [
      ...docColumns("Buyer"),
      { key: "class", header: "Class", kind: "text", lowPriority: true, get: classOf },
      { key: "mode", header: "Mode", kind: "text", get: mode },
      {
        key: "discount",
        header: "Discount",
        kind: "money",
        lowPriority: true,
        get: num("discount_paisa"),
      },
      { key: "amount", header: "Amount", kind: "money", get: num("amount_paisa") },
      status,
    ],
    totals: registerTotals([{ key: "on_account_paisa", label: "On account", kind: "money" }]),
  },
  {
    name: "purchase-register",
    title: "Purchase register",
    description: "Supplier bills of the range with discount and VAT.",
    fn: "report_purchase_register",
    roles: MONEY,
    filters: [],
    search: true,
    columns: [
      ...docColumns("Supplier"),
      {
        key: "bill",
        header: "Supplier bill",
        kind: "text",
        lowPriority: true,
        get: text("party_no"),
      },
      {
        key: "discount",
        header: "Discount",
        kind: "money",
        lowPriority: true,
        get: num("discount_paisa"),
      },
      { key: "vat", header: "VAT", kind: "money", get: num("tax_paisa") },
      { key: "amount", header: "Total", kind: "money", get: num("amount_paisa") },
      status,
    ],
    totals: registerTotals([{ key: "tax_paisa", label: "VAT", kind: "money" }]),
  },
  {
    name: "trial-balance",
    title: "Trial balance",
    description:
      "Opening, debit and credit of the range and closing of every account; debits = credits.",
    fn: "report_trial_balance",
    roles: MONEY,
    filters: ["accountType"],
    search: true,
    part: 2,
    columns: [
      { key: "code", header: "Code", kind: "text", get: text("code") },
      { key: "name", header: "Account", kind: "text", primary: true, get: text("name") },
      { key: "type", header: "Type", kind: "text", lowPriority: true, get: text("type") },
      {
        key: "open",
        header: "Opening",
        kind: "money",
        lowPriority: true,
        get: num("opening_paisa"),
      },
      { key: "dr", header: "Debit", kind: "money", get: num("debit_paisa") },
      { key: "cr", header: "Credit", kind: "money", get: num("credit_paisa") },
      { key: "cdr", header: "Closing debit", kind: "money", get: num("closing_debit_paisa") },
      { key: "ccr", header: "Closing credit", kind: "money", get: num("closing_credit_paisa") },
    ],
    totals: [
      { key: "debit_paisa", label: "Debit of the range", kind: "money" },
      { key: "credit_paisa", label: "Credit of the range", kind: "money" },
      { key: "closing_debit_paisa", label: "Closing debit", kind: "money" },
      { key: "closing_credit_paisa", label: "Closing credit", kind: "money" },
      { key: "difference_paisa", label: "Difference (must be 0)", kind: "money" },
    ],
  },
  {
    name: "income-expense",
    title: "Income and expense",
    description: "Income and expense of the range per account, with the surplus or deficit.",
    fn: "report_income_expense",
    roles: MONEY,
    filters: ["incomeExpenseType"],
    search: false,
    part: 2,
    columns: [
      {
        key: "type",
        header: "Type",
        kind: "text",
        get: (row) => (row.type === "income" ? "Income" : "Expense"),
      },
      { key: "code", header: "Code", kind: "text", lowPriority: true, get: text("code") },
      { key: "name", header: "Account", kind: "text", primary: true, get: text("name") },
      { key: "amount", header: "Amount", kind: "money", get: num("amount_paisa") },
    ],
    totals: [
      { key: "income_paisa", label: "Total income", kind: "money" },
      { key: "expense_paisa", label: "Total expense", kind: "money" },
      { key: "surplus_paisa", label: "Surplus (deficit if negative)", kind: "money" },
    ],
  },
  {
    name: "stock-ledger",
    title: "Stock ledger",
    description:
      "Every stock movement of the range with quantity after it; closing value = Inventory.",
    fn: "report_stock_ledger",
    roles: MONEY,
    filters: ["variant"],
    search: true,
    part: 2,
    columns: [
      { key: "date", header: "Date", kind: "date", get: text("movement_date") },
      { key: "item", header: "Item", kind: "text", primary: true, get: text("item_name") },
      {
        key: "kind",
        header: "Movement",
        kind: "text",
        get: (row) => String(row.kind ?? "").replace("_", " "),
      },
      {
        key: "doc",
        header: "Document",
        kind: "text",
        lowPriority: true,
        get: (row) => text("document_no")(row) ?? text("reason")(row),
      },
      { key: "in", header: "In", kind: "count", get: num("in_qty") },
      { key: "out", header: "Out", kind: "count", get: num("out_qty") },
      { key: "bal", header: "Balance qty", kind: "count", get: num("balance_qty") },
      { key: "value", header: "Value", kind: "money", get: num("value_paisa") },
    ],
    totals: [
      { key: "opening_qty", label: "Opening qty", kind: "count" },
      { key: "opening_value_paisa", label: "Opening value", kind: "money" },
      { key: "in_qty", label: "In qty", kind: "count" },
      { key: "in_value_paisa", label: "In value", kind: "money" },
      { key: "out_qty", label: "Out qty", kind: "count" },
      { key: "out_value_paisa", label: "Out value", kind: "money" },
      { key: "closing_qty", label: "Closing qty", kind: "count" },
      { key: "closing_value_paisa", label: "Closing value", kind: "money" },
      { key: "inventory_account_paisa", label: "Inventory account", kind: "money" },
    ],
  },
  {
    // T6.2 (D-134): Owner and Manager; a warden reads their own hostel on the Hostel page.
    name: "night-attendance",
    title: "Night attendance (hostel)",
    description:
      "Nights in the hostel per student: present, absent, on leave, sick and not marked in the range.",
    fn: "report_night_attendance",
    roles: ["owner", "manager"],
    filters: ["hostel"],
    search: true,
    part: 2,
    columns: [
      { key: "hostel", header: "Hostel", kind: "text", lowPriority: true, get: text("hostel_name") },
      { key: "no", header: "Number", kind: "text", get: text("student_no") },
      { key: "name", header: "Student", kind: "text", primary: true, get: text("full_name") },
      { key: "class", header: "Class", kind: "text", lowPriority: true, get: classOf },
      { key: "nights", header: "Nights", kind: "count", get: num("nights") },
      { key: "present", header: "Present", kind: "count", get: num("present") },
      { key: "absent", header: "Absent", kind: "count", get: num("absent") },
      { key: "leave", header: "On leave", kind: "count", get: num("on_leave") },
      { key: "sick", header: "Sick", kind: "count", get: num("sick") },
      { key: "unmarked", header: "Not marked", kind: "count", get: num("unmarked") },
    ],
    totals: [
      { key: "students", label: "Students", kind: "count" },
      { key: "nights", label: "Nights", kind: "count" },
      { key: "present", label: "Present", kind: "count" },
      { key: "absent", label: "Absent", kind: "count" },
      { key: "on_leave", label: "On leave", kind: "count" },
      { key: "sick", label: "Sick", kind: "count" },
      { key: "unmarked", label: "Not marked", kind: "count" },
    ],
  },
];

export const SECTION_LABELS: Record<string, string> = {
  student_receipt: "Student receipt",
  journal_receipt: "Journal receipt",
  payment: "Expense / payment",
  sale: "Sale",
  purchase: "Purchase",
};

export function reportByName(name: string): ReportDef | null {
  return REPORTS.find((report) => report.name === name) ?? null;
}
