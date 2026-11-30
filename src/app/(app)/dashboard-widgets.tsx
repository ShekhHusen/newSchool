import Link from "@/components/ui/app-link";
import type { ReactNode } from "react";
import { formatRs } from "@/lib/format";
import { moneyHeld, type OfficeDashboard, type TeacherDashboard } from "@/modules/dashboard/types";
import type { NightSummary } from "@/modules/hostel/schemas";

/** Stat tile: label (sentence case), value (semibold), optional note and link. */
function Tile({
  label,
  value,
  note,
  href,
  alert = false,
}: {
  label: string;
  value: ReactNode;
  note?: ReactNode;
  href?: string;
  alert?: boolean;
}) {
  const body = (
    <>
      <span className="text-sm text-ink-muted">{label}</span>
      <span className="text-lg font-semibold text-ink">{value}</span>
      {note && (
        <span className={alert ? "text-sm text-alert" : "text-sm text-ink-muted"}>{note}</span>
      )}
    </>
  );
  const box = "flex flex-col gap-1 rounded border border-line bg-surface p-3";
  return href ? (
    <Link href={href} className={`${box} hover:border-primary`}>
      {body}
    </Link>
  ) : (
    <div className={box}>{body}</div>
  );
}

function Group({ title, children }: { title: string; children: ReactNode }) {
  return (
    <section className="flex flex-col gap-2">
      <h2 className="text-base font-medium">{title}</h2>
      <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">{children}</div>
    </section>
  );
}

/** Owner and Accountant (and Manager, view-only): collection and balances from the ledger. */
export function OfficeWidgets({ data, canPost }: { data: OfficeDashboard; canPost: boolean }) {
  const { today, month, balances, counts } = data;
  return (
    <div className="flex flex-col gap-5">
      <Group title="Today">
        <Tile
          label="Fee collected"
          value={formatRs(today.collected_paisa)}
          note={`${today.student_receipts} receipts`}
          href="/reports/day-book"
        />
        <Tile
          label="Other receipts and sales"
          value={formatRs(today.journal_receipts_paisa + today.sales_paisa)}
        />
        <Tile
          label="Paid out"
          value={formatRs(today.paid_out_paisa)}
          note="Vouchers and supplier payments"
        />
        <Tile
          label="Day Book"
          value={today.closed ? "Closed" : "Open"}
          note={
            month.unclosed_days > 0
              ? `${month.unclosed_days} earlier days this month not closed`
              : "Earlier days closed"
          }
          alert={month.unclosed_days > 0}
          href="/reports/day-book"
        />
      </Group>
      <Group title="This month">
        <Tile label="Fee collected" value={formatRs(month.collected_paisa)} />
        <Tile
          label="Dues generated"
          value={formatRs(month.dues_paisa)}
          href={canPost ? "/generation/dues" : undefined}
        />
        <Tile label="Expenses" value={formatRs(month.expenses_paisa)} />
      </Group>
      <Group title="Balances">
        <Tile
          label="Cash and banks"
          value={formatRs(moneyHeld(balances))}
          note={[
            `Cash ${formatRs(balances.cash_closing_paisa)}`,
            ...balances.banks.map((bank) => `${bank.name} ${formatRs(bank.closing_paisa)}`),
          ].join(" · ")}
        />
        <Tile
          label="Students owe"
          value={formatRs(balances.student_receivable_paisa)}
          note={`${balances.students_owing} students with dues`}
          href={canPost ? "/money-in/fees" : undefined}
        />
        <Tile
          label="Owed to suppliers"
          value={formatRs(balances.supplier_payable_paisa)}
          href="/money-out/suppliers"
        />
        <Tile
          label="Stock value"
          value={formatRs(balances.stock_value_paisa)}
          note={
            balances.low_stock > 0
              ? `${balances.low_stock} items at or below reorder level`
              : "No item to reorder"
          }
          alert={balances.low_stock > 0}
          href="/inventory/stock"
        />
      </Group>
      <Group title="School">
        <Tile label="Active students" value={counts.students} href="/people/students" />
        <Tile label="Active employees" value={counts.employees} href="/people/employees" />
        {counts.pending_requests > 0 && (
          <Tile
            label="Corrections waiting for the Owner"
            value={counts.pending_requests}
            alert
            href="/money-in/corrections"
          />
        )}
      </Group>
    </div>
  );
}

/** Teacher: own sections (class teacher) and subjects taught; no money (PRD §4). */
export function TeacherWidgets({ data }: { data: TeacherDashboard }) {
  return (
    <div className="flex flex-col gap-5">
      <Group title="My classes">
        {data.classes.length === 0 && (
          <p className="text-sm text-ink-muted">You are not a class teacher this year.</p>
        )}
        {data.classes.map((row) => (
          <Tile
            key={row.section_id}
            label={`${row.class} ${row.section}`}
            value={`${row.students} students`}
            href="/people/students"
          />
        ))}
      </Group>
      <Group title="Subjects I teach">
        {data.subjects.length === 0 && (
          <p className="text-sm text-ink-muted">No subject is mapped to you yet.</p>
        )}
        {data.subjects.map((row) => (
          <Tile key={`${row.class}-${row.subject}`} label={row.class} value={row.subject} />
        ))}
      </Group>
    </div>
  );
}

/** Owner and Manager (T6.2): tonight's hostel roll calls, missing ones, absent and sick. */
export function HostelNightWidgets({ data }: { data: NightSummary }) {
  const href = "/boarding/hostel?tab=night";
  return (
    <Group title="Hostel tonight">
      <Tile
        label="Roll calls missing"
        value={`${data.missing} of ${data.hostels}`}
        note={data.missing > 0 ? "Not every student is marked yet" : "All hostels marked"}
        alert={data.missing > 0}
        href={href}
      />
      <Tile
        label="Absent at night"
        value={data.absent}
        note={data.absent > 0 ? "See the names and remarks" : undefined}
        alert={data.absent > 0}
        href={href}
      />
      <Tile label="Sick at night" value={data.sick} href={href} />
    </Group>
  );
}
