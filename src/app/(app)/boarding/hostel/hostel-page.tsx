"use client";

import { useSearchParams } from "next/navigation";
import { useListParams } from "@/components/ui/use-list-params";
import { cn } from "@/lib/cn";
import { AllocateTab } from "./allocate-tab";
import { NightTab } from "./night-tab";
import { OccupancyTab } from "./occupancy-tab";
import { SetupTab } from "./setup-tab";

type TabKey = "occupancy" | "night" | "allocate" | "setup";

/**
 * Tabs: Occupancy (every reader), Night roll call (Owner, Manager, wardens), Allocate (Owner,
 * Manager), Setup (office; edit O, M).
 */
export function HostelPage({
  canEdit,
  office,
  night,
}: {
  canEdit: boolean;
  office: boolean;
  night: boolean;
}) {
  const search = useSearchParams();
  const { update } = useListParams();
  const tabs: { key: TabKey; label: string }[] = [
    { key: "occupancy", label: "Occupancy" },
    ...(night ? [{ key: "night" as const, label: "Night roll call" }] : []),
    ...(canEdit ? [{ key: "allocate" as const, label: "Allocate" }] : []),
    ...(office ? [{ key: "setup" as const, label: "Hostels, rooms and wardens" }] : []),
  ];
  const tab = tabs.find((item) => item.key === search.get("tab"))?.key ?? "occupancy";
  return (
    <div className="flex flex-col gap-4">
      <h1 className="text-xl font-semibold">Hostel</h1>
      {!office && (
        <p className="text-sm text-ink-muted">
          You see the hostel where you are the warden. The Owner or Manager allocates beds.
        </p>
      )}
      {office && !canEdit && (
        <p className="text-sm text-ink-muted">View only. The Owner or Manager allocates beds.</p>
      )}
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
      {tab === "occupancy" && <OccupancyTab office={office} />}
      {tab === "night" && night && <NightTab office={canEdit} />}
      {tab === "allocate" && canEdit && <AllocateTab />}
      {tab === "setup" && office && <SetupTab canEdit={canEdit} />}
    </div>
  );
}
