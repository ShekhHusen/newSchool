"use client";

import { useSearchParams } from "next/navigation";
import { useListParams } from "@/components/ui/use-list-params";
import { cn } from "@/lib/cn";
import { LaundryTab } from "./laundry-tab";
import { MenuTab } from "./menu-tab";
import { PlansTab } from "./plans-tab";

type TabKey = "plans" | "menu" | "laundry";

/** Tabs: Plans and students (office), Weekly menu (office, wardens), Laundry (O, M, wardens). */
export function MessLaundryPage({
  canEdit,
  office,
  laundry,
}: {
  canEdit: boolean;
  office: boolean;
  laundry: boolean;
}) {
  const search = useSearchParams();
  const { update } = useListParams();
  const tabs: { key: TabKey; label: string }[] = [
    ...(office ? [{ key: "plans" as const, label: "Mess plans and students" }] : []),
    { key: "menu", label: "Weekly menu" },
    ...(laundry ? [{ key: "laundry" as const, label: "Laundry" }] : []),
  ];
  const tab = tabs.find((item) => item.key === search.get("tab"))?.key ?? tabs[0]?.key ?? "menu";
  return (
    <div className="flex flex-col gap-4">
      <h1 className="text-xl font-semibold">Mess and Laundry</h1>
      {office && !canEdit && (
        <p className="text-sm text-ink-muted">View only. The Owner or Manager edits plans and the menu.</p>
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
      {tab === "plans" && office && <PlansTab canEdit={canEdit} />}
      {tab === "menu" && <MenuTab canEdit={canEdit} />}
      {tab === "laundry" && laundry && <LaundryTab />}
    </div>
  );
}
