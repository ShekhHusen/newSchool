"use client";

import { useRouter } from "next/navigation";
import { VIEW_YEAR_COOKIE } from "@/modules/organization/schemas";

export type ViewYearOption = { id: string; label: string; status: "draft" | "open" | "closed" };

/**
 * Top-bar View year (D-038, ARCHITECTURE §18): only changes what reports and lists
 * show; entries always take their year from their own date. Closed years are read-only.
 */
export function ViewYearSelect({
  years,
  selectedId,
}: {
  years: readonly ViewYearOption[];
  selectedId: string | null;
}) {
  const router = useRouter();
  if (years.length === 0) return null;
  return (
    <label className="hidden items-center gap-1 text-xs text-ink-muted md:flex">
      View year
      <select
        value={selectedId ?? ""}
        onChange={(event) => {
          document.cookie = `${VIEW_YEAR_COOKIE}=${encodeURIComponent(event.target.value)}; path=/; max-age=31536000; samesite=lax`;
          router.refresh();
        }}
        className="h-8 rounded border border-line-strong bg-surface px-1 text-sm text-ink"
      >
        {years.map((year) => (
          <option key={year.id} value={year.id}>
            {year.label}
            {year.status === "closed"
              ? " (closed, read-only)"
              : year.status === "draft"
                ? " (draft)"
                : ""}
          </option>
        ))}
      </select>
    </label>
  );
}
