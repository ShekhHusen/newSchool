import Link from "@/components/ui/app-link";
import { redirect } from "next/navigation";
import type { Role } from "@/lib/roles";
import { currentMe } from "@/modules/auth/server/current-me";
import { FOUNDER_READERS } from "@/modules/founders/schemas";
import { REPORTS as PART_ONE } from "@/modules/reports/registry";

export const metadata = { title: "Reports · SchoolFlow" };
export const dynamic = "force-dynamic";

const STAFF: readonly Role[] = ["owner", "manager", "accountant"];

/** Reports with the common toolbar, CSV parts and A4 print (T4.4a, T4.4b), then the older screens. */
const REPORTS = [
  ...PART_ONE.map((report) => ({
    href: `/reports/view/${report.name}`,
    title: report.title,
    text: report.description,
    roles: report.roles,
  })),
  {
    href: "/reports/day-book",
    title: "Day Book of one day and day closing",
    text: "The PRD §8 A4 Day Book of one date; count cash and banks and close the day.",
  },
  {
    href: "/reports/supplier-ledger",
    title: "Supplier ledger",
    text: "Opening, purchases, payments and TDS of one supplier; what the school owes.",
  },
  {
    href: "/reports/founder-statement",
    title: "Founder statement",
    text: "Capital in and withdrawals of one founder with the balance held; CSV and A4 print.",
    roles: FOUNDER_READERS as readonly Role[],
  },
  {
    href: "/generation/salary-runs",
    title: "Salary sheet",
    text: "Days, earnings, deductions and net pay of every employee for a BS month (on Salary Runs).",
  },
  {
    href: "/inventory/stock",
    title: "Stock as of today",
    text: "Stock as of today with value and reorder flags (on Stock).",
  },
  {
    href: "/reports/trial-balance",
    title: "Reconciliation checks",
    text: "Trial balance as of a date with the sub-ledger reconciliation checks.",
  },
  {
    href: "/attendance/register",
    title: "Attendance register",
    text: "Monthly register of a class or of all staff, with day codes and totals.",
  },
];

/** Reports (PRD §8): every client report plus trial balance, income and expense and stock ledger. */
export default async function ReportsPage() {
  const me = await currentMe();
  if (!me) redirect("/login");
  // Only the reports this user may open (founder data and the employee ledger: O, A; D-127).
  const visible = REPORTS.filter((report) =>
    me.roles.some((role) =>
      ("roles" in report && report.roles ? report.roles : STAFF).includes(role),
    ),
  );
  return (
    <div className="flex flex-col gap-3">
      <h1 className="text-xl font-semibold">Reports</h1>
      <ul className="grid gap-3 sm:grid-cols-2">
        {visible.map((report) => (
          <li key={report.href} className="rounded border border-line bg-surface p-3">
            <Link className="font-medium text-primary underline" href={report.href}>
              {report.title}
            </Link>
            <p className="text-sm text-ink-muted">{report.text}</p>
          </li>
        ))}
      </ul>
    </div>
  );
}
