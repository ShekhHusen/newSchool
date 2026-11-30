"use client";

import { useState, type ReactNode } from "react";
import {
  BookOpen,
  CalendarCheck,
  Home,
  Hotel,
  Receipt,
  UserRound,
  Users,
  Wallet,
} from "lucide-react";
import { AppShell, type NavGroup, type NavItem } from "@/components/shell/app-shell";
import { Badge } from "@/components/ui/badge";
import { BsDatePicker } from "@/components/ui/bs-date-picker";
import { Button } from "@/components/ui/button";
import { ComingSoon } from "@/components/ui/coming-soon";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable, type Column } from "@/components/ui/data-table";
import { EmptyState } from "@/components/ui/empty-state";
import { Input } from "@/components/ui/input";
import { Modal } from "@/components/ui/modal";
import { Popover } from "@/components/ui/popover";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { formatRs } from "@/lib/money";

// Sample data for this gallery only (D-062). Not real people.
type SampleRow = {
  no: string;
  name: string;
  className: string;
  duePaisa: bigint;
  overdue: boolean;
};
const SAMPLE_ROWS: SampleRow[] = [
  {
    no: "SF-1001",
    name: "Demo Student One",
    className: "Class 5 A",
    duePaisa: 500000n,
    overdue: true,
  },
  { no: "SF-1002", name: "Demo Student Two", className: "Class 5 A", duePaisa: 0n, overdue: false },
  {
    no: "SF-1003",
    name: "Demo Student Three",
    className: "Class 6 B",
    duePaisa: 12500000n,
    overdue: false,
  },
];

const COLUMNS: Column<SampleRow>[] = [
  { key: "no", header: "Student no.", cell: (row) => row.no },
  { key: "name", header: "Name", cell: (row) => row.name, primary: true },
  { key: "class", header: "Class", cell: (row) => row.className, lowPriority: true },
  {
    key: "due",
    header: "Due",
    numeric: true,
    cell: (row) => (
      <span className={row.overdue ? "text-alert" : undefined}>{formatRs(row.duePaisa)}</span>
    ),
  },
  {
    key: "status",
    header: "Status",
    cell: (row) =>
      row.overdue ? <Badge tone="alert">Overdue</Badge> : <Badge tone="primary">Active</Badge>,
  },
];

const NAV: NavGroup[] = [
  { label: "Main", items: [{ href: "/design-preview", label: "Dashboard", icon: Home }] },
  {
    label: "Accounts",
    items: [
      { href: "/design-preview/fees", label: "Fee collection", icon: Receipt },
      { href: "/design-preview/day-book", label: "Day Book", icon: BookOpen },
    ],
  },
  {
    label: "Boarding",
    items: [{ href: "/design-preview/hostel", label: "Hostel", icon: Hotel, soon: true }],
  },
];

const SHORTCUTS: NavItem[] = [
  { href: "/design-preview/attendance", label: "Attendance", icon: CalendarCheck },
  { href: "/design-preview/me", label: "My Attendance", icon: UserRound },
  { href: "/design-preview/account", label: "My Account", icon: Wallet },
];

export function DesignPreview() {
  const toast = useToast();
  const [tableStatus, setTableStatus] = useState<"ready" | "loading" | "error" | "empty">("ready");
  const [modalOpen, setModalOpen] = useState(false);
  const [confirmOpen, setConfirmOpen] = useState(false);
  const [popoverOpen, setPopoverOpen] = useState(false);
  const [date, setDate] = useState("");
  const [amount, setAmount] = useState("");

  return (
    <AppShell schoolName="Demo School" nav={NAV} shortcuts={SHORTCUTS}>
      <h1 className="mb-4 text-xl font-semibold">Design preview</h1>

      <Section title="Buttons">
        <Button>Save</Button>
        <Button variant="secondary">Cancel</Button>
        <Button variant="ghost">More</Button>
        <Button variant="danger">Delete</Button>
        <Button loading>Saving</Button>
        <Button disabled disabledReason="Needs internet. Nothing was recorded.">
          Collect fee
        </Button>
        <Button size="sm" variant="secondary">
          Small
        </Button>
      </Section>

      <Section title="Fields">
        <div className="grid w-full gap-3 sm:grid-cols-2 lg:grid-cols-3">
          <Input label="Student name" placeholder="Full name" required />
          <Input
            label="Amount (Rs.)"
            inputMode="decimal"
            value={amount}
            onChange={(event) => setAmount(event.target.value)}
            error={
              amount !== "" && !/^\d+(\.\d{1,2})?$/.test(amount)
                ? "Use a number with up to 2 decimals."
                : undefined
            }
            hint="Example 1250.50"
          />
          <Select
            label="Class"
            placeholder="Choose class"
            options={[
              { value: "5", label: "Class 5" },
              { value: "6", label: "Class 6" },
            ]}
          />
          <BsDatePicker label="Admission date (BS)" value={date} onChange={setDate} required />
          <Input label="Disabled" value="Locked after save" disabled readOnly />
        </div>
      </Section>

      <Section title="Badges">
        <Badge>Draft</Badge>
        <Badge tone="primary">Verified</Badge>
        <Badge tone="alert">Reversed</Badge>
      </Section>

      <Section title="Data table">
        <div className="flex w-full flex-col gap-2">
          <div className="flex flex-wrap gap-2">
            {(["ready", "loading", "empty", "error"] as const).map((status) => (
              <Button
                key={status}
                size="sm"
                variant={tableStatus === status ? "primary" : "secondary"}
                onClick={() => setTableStatus(status)}
              >
                {status}
              </Button>
            ))}
          </div>
          <DataTable
            caption="Sample students"
            columns={COLUMNS}
            rows={tableStatus === "empty" ? [] : SAMPLE_ROWS}
            rowKey={(row) => row.no}
            status={tableStatus === "empty" ? "ready" : tableStatus}
            onRetry={() => setTableStatus("ready")}
            emptyMessage="No students in this class."
            footer={
              <div className="flex justify-between text-sm">
                <span className="text-ink-muted">3 rows</span>
                <span className="font-semibold tabular-nums">Total {formatRs(13000000n)}</span>
              </div>
            }
          />
        </div>
      </Section>

      <Section title="Overlays">
        <Button variant="secondary" onClick={() => setModalOpen(true)}>
          Open modal
        </Button>
        <Button variant="danger" onClick={() => setConfirmOpen(true)}>
          Reverse receipt
        </Button>
        <Button variant="secondary" onClick={() => toast.show("Saved")}>
          Toast
        </Button>
        <Button
          variant="secondary"
          onClick={() => toast.show("Could not save. Your data is kept. Try again.", "alert")}
        >
          Error toast
        </Button>
        <Popover
          open={popoverOpen}
          onOpenChange={setPopoverOpen}
          label="Row actions"
          anchor={
            <Button
              variant="secondary"
              aria-expanded={popoverOpen}
              onClick={() => setPopoverOpen((v) => !v)}
            >
              Popover
            </Button>
          }
        >
          <div className="flex w-40 flex-col">
            <Button variant="ghost" className="justify-start" onClick={() => setPopoverOpen(false)}>
              Edit
            </Button>
            <Button variant="ghost" className="justify-start" onClick={() => setPopoverOpen(false)}>
              Print
            </Button>
          </div>
        </Popover>
      </Section>

      <Section title="Empty state">
        <div className="w-full rounded border border-line bg-surface">
          <EmptyState
            icon={Users}
            message="No employees yet."
            action={<Button size="sm">Add employee</Button>}
          />
        </div>
      </Section>

      <Section title="Coming soon">
        <div className="w-full rounded border border-line bg-surface">
          <ComingSoon moduleName="Hostel" backHref="/design-preview" />
        </div>
      </Section>

      <Modal
        open={modalOpen}
        onClose={() => setModalOpen(false)}
        title="Add fee head"
        footer={
          <>
            <Button variant="secondary" onClick={() => setModalOpen(false)}>
              Cancel
            </Button>
            <Button
              onClick={() => {
                setModalOpen(false);
                toast.show("Saved");
              }}
            >
              Save
            </Button>
          </>
        }
      >
        <div className="flex flex-col gap-3">
          <Input label="Name" data-autofocus required />
          <Input label="Amount (Rs.)" inputMode="decimal" />
        </div>
      </Modal>

      <ConfirmDialog
        open={confirmOpen}
        title="Reverse receipt"
        summary={<>Reverse receipt SR-2083-000124, {formatRs(300000n)}, Demo Student One?</>}
        confirmLabel="Reverse"
        reasonRequired
        onCancel={() => setConfirmOpen(false)}
        onConfirm={async () => {
          await new Promise((resolve) => setTimeout(resolve, 600));
          setConfirmOpen(false);
          toast.show("Receipt reversed (preview only, nothing saved)");
        }}
      />
    </AppShell>
  );
}

function Section({ title, children }: { title: string; children: ReactNode }) {
  return (
    <section className="mb-6">
      <h2 className="mb-2 text-sm font-medium text-ink-muted">{title}</h2>
      <div className="flex flex-wrap items-start gap-2">{children}</div>
    </section>
  );
}
