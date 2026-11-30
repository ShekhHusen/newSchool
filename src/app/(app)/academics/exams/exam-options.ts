"use client";

import { useEffect, useState } from "react";
import { apiFetch } from "@/lib/api-fetch";
export { bsDate } from "@/modules/exams/schemas";

export type Option = { value: string; label: string };
type YearRow = { id: string; label_bs: string; start_date: string; end_date: string };

/** Academic years (newest first) and active classes for the exam filters and form. */
export function useExamOptions() {
  const [years, setYears] = useState<(Option & { start: string; end: string })[]>([]);
  const [classes, setClasses] = useState<Option[]>([]);
  useEffect(() => {
    apiFetch<{ data: { rows: YearRow[] } }>("/api/v1/academic-years")
      .then((body) =>
        setYears(
          body.data.rows.map((row) => ({
            value: row.id,
            label: row.label_bs,
            start: row.start_date,
            end: row.end_date,
          })),
        ),
      )
      .catch(() => setYears([]));
    apiFetch<{ data: { rows: Option[] } }>("/api/v1/classes/options")
      .then((body) => setClasses(body.data.rows.map(({ value, label }) => ({ value, label }))))
      .catch(() => setClasses([]));
  }, []);
  return { years, classes };
}
