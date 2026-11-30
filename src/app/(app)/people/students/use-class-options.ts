"use client";

import { useEffect, useState } from "react";
import { apiFetch } from "@/lib/api-fetch";

export type ClassOption = {
  value: string;
  label: string;
  sections: { value: string; label: string }[];
};

/** Active classes with their sections (GET /api/v1/classes/options). */
export function useClassOptions() {
  const [classes, setClasses] = useState<ClassOption[]>([]);
  useEffect(() => {
    const controller = new AbortController();
    apiFetch<{ data: { rows: ClassOption[] } }>("/api/v1/classes/options", {
      signal: controller.signal,
    })
      .then((body) => setClasses(body.data.rows))
      .catch(() => undefined);
    return () => controller.abort();
  }, []);
  return classes;
}

export const sectionsOf = (classes: readonly ClassOption[], classId: string) =>
  classes.find((item) => item.value === classId)?.sections ?? [];
