"use client";

import { usePathname, useRouter, useSearchParams } from "next/navigation";
import { useCallback, useMemo } from "react";
import { isDatePreset, isValidAd, resolvePreset, todayAd, type DatePreset } from "@/lib/dates-bs";
import { DEFAULT_PAGE_SIZE, PAGE_SIZES } from "@/lib/paging";

export type ListParams = {
  preset: DatePreset;
  from: string;
  to: string;
  q: string;
  page: number;
  pageSize: number;
  cursor: string | null;
};

/** Known list keys, plus any screen-specific key such as `mode`. */
type Patch = Partial<ListParams> & Record<string, string | number | null | undefined>;

/**
 * List state kept in the URL (ARCHITECTURE §21) so Back, refresh and shared links
 * keep the same view. Opens on Today (D-046). Changing a filter returns to page 1.
 */
export function useListParams() {
  const router = useRouter();
  const pathname = usePathname();
  const search = useSearchParams();

  const params = useMemo<ListParams>(() => {
    const presetParam = search.get("preset");
    const preset: DatePreset = isDatePreset(presetParam) ? presetParam : "today";
    const today = todayAd();
    let range: { from: string; to: string };
    try {
      range = resolvePreset(preset, today, {
        from: search.get("from") ?? "",
        to: search.get("to") ?? "",
      });
    } catch {
      range = resolvePreset("today", today);
    }
    const size = Number(search.get("pageSize"));
    return {
      preset: preset === "custom" && !isValidAd(search.get("from") ?? "") ? "today" : preset,
      ...range,
      q: search.get("q") ?? "",
      page: Math.max(1, Number(search.get("page")) || 1),
      pageSize: (PAGE_SIZES as readonly number[]).includes(size) ? size : DEFAULT_PAGE_SIZE,
      cursor: search.get("cursor"),
    };
  }, [search]);

  const update = useCallback(
    (patch: Patch) => {
      const next = new URLSearchParams(search.toString());
      // Anything other than moving between pages starts again at page 1.
      const filterChanged = Object.keys(patch).some((key) => key !== "page" && key !== "cursor");
      for (const [key, value] of Object.entries(patch)) {
        if (value === null || value === undefined || value === "") next.delete(key);
        else next.set(key, String(value));
      }
      if (patch.preset && patch.preset !== "custom") {
        next.delete("from");
        next.delete("to");
      }
      if (filterChanged) {
        next.delete("page");
        next.delete("cursor");
      }
      const query = next.toString();
      router.push(query ? `${pathname}?${query}` : pathname, { scroll: false });
    },
    [pathname, router, search],
  );

  return { params, update };
}
