"use client";

import { useSearchParams } from "next/navigation";
import { useListParams } from "@/components/ui/use-list-params";
import { cn } from "@/lib/cn";
import { StaffTab } from "./staff-tab";
import { VisitsTab } from "./visits-tab";

/** Tabs: Visits (Owner, Manager, health staff) and Health room staff (Owner). */
export function HealthRoomPage({ isOwner }: { isOwner: boolean }) {
  const search = useSearchParams();
  const { update } = useListParams();
  const tabs = [
    { key: "visits", label: "Visits" },
    ...(isOwner ? [{ key: "staff", label: "Health room staff" }] : []),
  ];
  const tab = tabs.find((item) => item.key === search.get("tab"))?.key ?? "visits";
  return (
    <div className="flex flex-col gap-4">
      <h1 className="text-xl font-semibold">Health Room</h1>
      <p className="text-sm text-ink-muted">
        Restricted: only the Owner, the Manager and named health room staff see these records.
        Every view is recorded in the audit trail.
      </p>
      <div role="tablist" className="flex flex-wrap gap-1 border-b border-line">
        {tabs.map((item) => (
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
      {tab === "staff" && isOwner ? <StaffTab /> : <VisitsTab />}
    </div>
  );
}
