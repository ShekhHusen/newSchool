"use client";

import { useSearchParams } from "next/navigation";
import { useListParams } from "@/components/ui/use-list-params";
import { cn } from "@/lib/cn";
import { OutpassTab } from "./outpass-tab";
import { VisitsTab } from "./visits-tab";

const TABS = [
  { key: "outpass", label: "Outpasses" },
  { key: "visits", label: "Guardian visits" },
] as const;

/** Tabs: Outpasses (request, approve, out, returned) and Guardian visits. */
export function OutpassPage() {
  const search = useSearchParams();
  const { update } = useListParams();
  const tab = TABS.find((item) => item.key === search.get("tab"))?.key ?? "outpass";
  return (
    <div className="flex flex-col gap-4">
      <h1 className="text-xl font-semibold">Outpass and Guardian Visits</h1>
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
      {tab === "outpass" ? <OutpassTab /> : <VisitsTab />}
    </div>
  );
}
