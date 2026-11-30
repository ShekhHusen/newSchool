"use client";

import { useEffect, useState } from "react";
import { Search } from "lucide-react";
import {
  DATE_PRESETS,
  PRESET_LABELS,
  adToBs,
  bsToAd,
  formatAd,
  isValidBs,
  type DatePreset,
} from "@/lib/dates-bs";
import { cn } from "@/lib/cn";
import { BsDatePicker } from "./bs-date-picker";
import { controlClass } from "./field";
import { useListParams } from "./use-list-params";

const SEARCH_DELAY_MS = 300;
const BUTTON_PRESETS = DATE_PRESETS.filter((preset) => preset !== "custom");

/**
 * One compact row above every report and date-based list (DESIGN §5, D-046):
 * presets (a select on phones), custom BS range, search. State lives in the URL.
 */
export function ReportToolbar({
  searchPlaceholder = "Search",
  search = true,
}: {
  searchPlaceholder?: string;
  /** false hides the search box on reports without a text filter. */
  search?: boolean;
}) {
  const { params, update } = useListParams();
  const [query, setQuery] = useState(params.q);

  // Debounced search; the URL change resets paging.
  useEffect(() => {
    if (query === params.q) return;
    const timer = window.setTimeout(() => update({ q: query }), SEARCH_DELAY_MS);
    return () => window.clearTimeout(timer);
  }, [query, params.q, update]);

  function choosePreset(preset: DatePreset) {
    if (preset === "custom") update({ preset, from: params.from, to: params.to });
    else update({ preset });
  }

  function setCustom(edge: "from" | "to", bs: string) {
    if (!isValidBs(bs)) return;
    update({ preset: "custom", from: params.from, to: params.to, [edge]: bsToAd(bs) });
  }

  return (
    <div className="mb-3 flex flex-col gap-2">
      <div className="flex flex-wrap items-center gap-2">
        <select
          aria-label="Date range"
          value={params.preset}
          onChange={(event) => choosePreset(event.target.value as DatePreset)}
          className={cn(controlClass(false), "w-auto sm:hidden")}
        >
          {DATE_PRESETS.map((preset) => (
            <option key={preset} value={preset}>
              {PRESET_LABELS[preset]}
            </option>
          ))}
        </select>
        <div role="group" aria-label="Date range" className="hidden flex-wrap gap-1 sm:flex">
          {[...BUTTON_PRESETS, "custom" as const].map((preset) => (
            <button
              key={preset}
              type="button"
              aria-pressed={params.preset === preset}
              onClick={() => choosePreset(preset)}
              className={cn(
                "h-8 rounded border px-2 text-sm",
                params.preset === preset
                  ? "border-primary bg-primary-soft text-primary"
                  : "border-line bg-surface text-ink hover:bg-bg",
              )}
            >
              {PRESET_LABELS[preset].replace("Quarter ", "Q")}
            </button>
          ))}
        </div>
        <div className={cn("relative ml-auto w-full sm:w-56", !search && "hidden")}>
          <Search
            className="pointer-events-none absolute left-2 top-1/2 size-4 -translate-y-1/2 text-ink-muted"
            aria-hidden
          />
          <input
            type="search"
            aria-label={searchPlaceholder}
            placeholder={searchPlaceholder}
            value={query}
            onChange={(event) => setQuery(event.target.value)}
            className={cn(controlClass(false), "pl-8")}
          />
        </div>
      </div>
      {params.preset === "custom" && (
        <div className="grid gap-2 sm:max-w-md sm:grid-cols-2">
          <BsDatePicker
            label="From (BS)"
            value={adToBs(params.from)}
            onChange={(bs) => setCustom("from", bs)}
          />
          <BsDatePicker
            label="To (BS)"
            value={adToBs(params.to)}
            onChange={(bs) => setCustom("to", bs)}
          />
        </div>
      )}
      <p className="text-xs text-ink-muted">
        {params.from === params.to
          ? formatAd(params.from)
          : `${formatAd(params.from)} to ${formatAd(params.to)}`}
      </p>
    </div>
  );
}
