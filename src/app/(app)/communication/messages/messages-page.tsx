"use client";

import { useEffect, useState } from "react";
import { useSearchParams } from "next/navigation";
import { useListParams } from "@/components/ui/use-list-params";
import { apiFetch } from "@/lib/api-fetch";
import { cn } from "@/lib/cn";
import { SMS_DISABLED_MESSAGE } from "@/modules/sms/schemas";
import { AnnouncementTab } from "./announcement-tab";
import { HistoryTab } from "./history-tab";
import { OptOutTab } from "./opt-out-tab";

const TABS = [
  { key: "announce", label: "Announcement" },
  { key: "history", label: "History" },
  { key: "optout", label: "Do not SMS" },
] as const;
type TabKey = (typeof TABS)[number]["key"];

export function MessagesPage() {
  const search = useSearchParams();
  const { update } = useListParams();
  const asked = search.get("tab");
  const tab: TabKey = TABS.some((item) => item.key === asked) ? (asked as TabKey) : "announce";
  const [enabled, setEnabled] = useState<boolean | null>(null);

  useEffect(() => {
    apiFetch<{ data: { enabled: boolean } }>("/api/v1/sms/status")
      .then((body) => setEnabled(body.data.enabled))
      .catch(() => setEnabled(false));
  }, []);

  return (
    <div className="flex flex-col gap-3">
      <h1 className="text-xl font-semibold">Messages</h1>
      {enabled === false && <p className="text-sm text-alert">{SMS_DISABLED_MESSAGE}</p>}
      <nav aria-label="Messages" className="flex flex-wrap gap-1">
        {TABS.map((item) => (
          <button
            key={item.key}
            type="button"
            aria-current={item.key === tab ? "page" : undefined}
            onClick={() =>
              update({ tab: item.key, q: "", preset: undefined, from: "", to: "", status: "" })
            }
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
      {tab === "announce" && <AnnouncementTab enabled={enabled === true} />}
      {tab === "history" && <HistoryTab />}
      {tab === "optout" && <OptOutTab />}
    </div>
  );
}
