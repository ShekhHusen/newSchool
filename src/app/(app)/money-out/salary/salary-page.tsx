"use client";

import Link from "@/components/ui/app-link";
import { useListParams } from "@/components/ui/use-list-params";
import { cn } from "@/lib/cn";
import { useSearchParams } from "next/navigation";
import { AdvancesTab } from "./advances-tab";
import { ItemsTab } from "./items-tab";
import { PaymentsTab } from "./payments-tab";
import { StructuresTab } from "./structures-tab";

const TABS = [
  { key: "structures", label: "Salary structures" },
  { key: "advances", label: "Advances" },
  { key: "items", label: "One-time items" },
  { key: "payments", label: "Salary payments" },
] as const;

/** Employees and Salary (PRD FR-50 to FR-52): structures, advances, one-time items, payments. */
export function SalaryPage({ canEdit }: { canEdit: boolean }) {
  const search = useSearchParams();
  const { update } = useListParams();
  const tab = TABS.find((item) => item.key === search.get("tab"))?.key ?? "structures";
  return (
    <div className="flex flex-col gap-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Employees and Salary</h1>
        <div className="flex gap-3 text-sm">
          <Link className="text-primary underline" href="/generation/salary-runs">
            Salary runs
          </Link>
          <Link className="text-primary underline" href="/reports/employee-ledger">
            Employee ledger
          </Link>
        </div>
      </div>
      {!canEdit && <p className="text-sm text-ink-muted">View only.</p>}
      <div role="tablist" className="flex flex-wrap gap-1 border-b border-line">
        {TABS.map((item) => (
          <button
            key={item.key}
            type="button"
            role="tab"
            aria-selected={tab === item.key}
            className={cn(
              "-mb-px border-b-2 px-3 py-2 text-sm font-medium",
              tab === item.key ? "border-primary text-primary" : "border-transparent text-ink-muted",
            )}
            onClick={() => update({ tab: item.key, page: 1, q: "" })}
          >
            {item.label}
          </button>
        ))}
      </div>
      {tab === "structures" && <StructuresTab canEdit={canEdit} />}
      {tab === "advances" && <AdvancesTab canEdit={canEdit} />}
      {tab === "items" && <ItemsTab canEdit={canEdit} />}
      {tab === "payments" && <PaymentsTab />}
    </div>
  );
}
