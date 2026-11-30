"use client";

import { useEffect, useState } from "react";
import { Select } from "@/components/ui/select";
import { apiFetch } from "@/lib/api-fetch";
import { BS_MAX_YEAR, BS_MIN_YEAR, BS_MONTHS_EN, bsMonthRange, currentBsMonth } from "@/lib/dates-bs";

export type BsMonth = { year: number; month: number };

export const monthLabel = (year: number, month: number) => `${BS_MONTHS_EN[month - 1] ?? month} ${year}`;

/** AD date of the 1st of a BS month (salary structures start there, D-099 Q6). */
export const monthStartAd = (value: BsMonth) => bsMonthRange(value.year, value.month).from;

/** The BS month before this one. */
export function previousMonth(value: BsMonth): BsMonth {
  return value.month === 1 ? { year: value.year - 1, month: 12 } : { year: value.year, month: value.month - 1 };
}

/** BS year and month pickers. */
export function MonthPicker({
  value,
  onChange,
  label = "Month (BS)",
}: {
  value: BsMonth;
  onChange: (value: BsMonth) => void;
  label?: string;
}) {
  const now = currentBsMonth();
  const years = [];
  for (let year = Math.min(now.year + 1, BS_MAX_YEAR); year >= Math.max(now.year - 5, BS_MIN_YEAR); year -= 1) {
    years.push({ value: String(year), label: String(year) });
  }
  return (
    <div className="flex gap-2">
      <Select
        label={label}
        value={String(value.month)}
        onChange={(event) => onChange({ ...value, month: Number(event.target.value) })}
        options={BS_MONTHS_EN.map((name, index) => ({ value: String(index + 1), label: name }))}
      />
      <Select
        label="Year"
        value={String(value.year)}
        onChange={(event) => onChange({ ...value, year: Number(event.target.value) })}
        options={years}
      />
    </div>
  );
}

/** GET an API endpoint; reloads when the url or `version` changes. */
export function useApi<T>(url: string | null, version = 0) {
  const [data, setData] = useState<T | null>(null);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  useEffect(() => {
    if (!url) return;
    const controller = new AbortController();
    setStatus("loading");
    apiFetch<{ data: T }>(url, { signal: controller.signal })
      .then((body) => {
        setData(body.data);
        setStatus("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setStatus("error");
      });
    return () => controller.abort();
  }, [url, version]);
  return { data, status };
}

/** Rupees text from paisa for an input box ("" for zero). */
export const rupeesText = (paisa: number | null | undefined) =>
  paisa ? (paisa / 100).toFixed(2).replace(/\.00$/, "") : "";

export const STATUS_LABELS: Record<string, string> = {
  draft: "Draft",
  awaiting_approval: "Waiting for the Owner",
  verified: "Verified",
  paid: "Paid",
  reversed: "Reversed",
};
