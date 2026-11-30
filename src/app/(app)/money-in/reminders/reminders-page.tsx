"use client";

import { useSearchParams } from "next/navigation";
import { cn } from "@/lib/cn";
import { useListParams } from "@/components/ui/use-list-params";
import { OutstandingTab } from "./outstanding-tab";
import { ReminderLogTab } from "./reminder-log-tab";
import { TemplateTab } from "./template-tab";

const TABS = [
  { key: "outstanding", label: "Outstanding" },
  { key: "log", label: "Reminder log" },
  { key: "template", label: "Message template" },
] as const;
type TabKey = (typeof TABS)[number]["key"];

/** Who owes (as of today), the WhatsApp text per student, and who was reminded when. */
export function RemindersPage({ canEditTemplate }: { canEditTemplate: boolean }) {
  const search = useSearchParams();
  const { update } = useListParams();
  const asked = search.get("tab");
  const tab: TabKey = TABS.some((item) => item.key === asked) ? (asked as TabKey) : "outstanding";

  return (
    <div className="flex flex-col gap-3">
      <h1 className="text-xl font-semibold">Collection Reminders</h1>
      <nav aria-label="Collection reminders" className="flex flex-wrap gap-1">
        {TABS.map((item) => (
          <button
            key={item.key}
            type="button"
            aria-current={item.key === tab ? "page" : undefined}
            onClick={() => update({ tab: item.key, q: "", preset: undefined, from: "", to: "" })}
            className={cn(
              "rounded border px-2 py-1 text-sm",
              item.key === tab
                ? "border-primary bg-primary-soft text-primary"
                : "border-line bg-surface text-ink hover:bg-bg",
            )}
          >
            {item.label}
          </button>
        ))}
      </nav>
      {tab === "outstanding" && <OutstandingTab />}
      {tab === "log" && <ReminderLogTab />}
      {tab === "template" && <TemplateTab canEdit={canEditTemplate} />}
    </div>
  );
}
