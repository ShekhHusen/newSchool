"use client";

import { createContext, useContext, type ReactNode } from "react";
import { PROVISIONAL_YEARS } from "@/lib/dates-bs-data";
import { PROVISIONAL_TEXT, isProvisionalYear } from "@/lib/calendar-status";

/*
 * D-150: BS years whose month lengths are not from a published official calendar yet. The
 * signed-in layout gives the school's list (a year the Owner confirmed is left out); without
 * it (sign-in, print pages) every provisional year of the data file counts.
 */
const ProvisionalYears = createContext<readonly number[]>(PROVISIONAL_YEARS);

export function CalendarStatusProvider({ years, children }: { years: readonly number[]; children: ReactNode }) {
  return <ProvisionalYears.Provider value={years}>{children}</ProvisionalYears.Provider>;
}

export const useProvisionalYears = () => useContext(ProvisionalYears);

/** The short note under a date, a year row or a year-end step whose BS year is provisional. */
export function ProvisionalNote({ year, className = "" }: { year: number | null | undefined; className?: string }) {
  const years = useProvisionalYears();
  if (!isProvisionalYear(years, year)) return null;
  return (
    <p data-provisional-note className={`text-xs text-alert ${className}`.trim()}>
      {PROVISIONAL_TEXT}
    </p>
  );
}
