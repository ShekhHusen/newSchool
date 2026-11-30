"use client";

import { useEffect, useState } from "react";
import { apiFetch } from "@/lib/api-fetch";
import { todayAd } from "@/lib/dates-bs";

export type Option = { value: string; label: string };

/** Active fee heads for pick lists. */
export function useFeeHeads(version = 0) {
  const [heads, setHeads] = useState<Option[]>([]);
  useEffect(() => {
    apiFetch<{ data: { rows: Option[] } }>("/api/v1/fee-heads/options")
      .then((body) => setHeads(body.data.rows))
      .catch(() => setHeads([]));
  }, [version]);
  return heads;
}

type Year = { id: string; label_bs: string; start_date: string; end_date: string; status: string };

/** Academic years (newest first) and the one containing today. */
export function useAcademicYears() {
  const [years, setYears] = useState<Year[]>([]);
  useEffect(() => {
    apiFetch<{ data: { rows: Year[] } }>("/api/v1/academic-years")
      .then((body) => setYears(body.data.rows))
      .catch(() => setYears([]));
  }, []);
  const today = todayAd();
  const current = years.find((year) => year.start_date <= today && year.end_date >= today);
  return { years, currentId: current?.id ?? years[0]?.id ?? "" };
}
