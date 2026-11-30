/** Shape of `dashboard()` (T1.20): office widgets for O/M/A, own classes for a Teacher. */
export type OfficeDashboard = {
  role: "office";
  today: {
    student_receipts: number;
    collected_paisa: number;
    journal_receipts_paisa: number;
    sales_paisa: number;
    paid_out_paisa: number;
    closed: boolean;
  };
  month: {
    from: string;
    to: string;
    collected_paisa: number;
    dues_paisa: number;
    expenses_paisa: number;
    unclosed_days: number;
  };
  balances: {
    cash_closing_paisa: number;
    banks: { bank_account_id: string; name: string; closing_paisa: number }[];
    student_receivable_paisa: number;
    students_owing: number;
    supplier_payable_paisa: number;
    stock_value_paisa: number;
    low_stock: number;
  };
  counts: { students: number; employees: number; pending_requests: number };
};

export type TeacherDashboard = {
  role: "teacher";
  classes: {
    class: string;
    section: string;
    class_id: string;
    section_id: string;
    students: number;
  }[];
  subjects: { class: string; subject: string }[];
};

export type Dashboard = OfficeDashboard | TeacherDashboard;

/** Total of cash and every bank (what the school holds today). */
export function moneyHeld(balances: OfficeDashboard["balances"]): number {
  return (
    balances.cash_closing_paisa + balances.banks.reduce((sum, bank) => sum + bank.closing_paisa, 0)
  );
}
