import { PROVISIONAL_YEARS } from "./dates-bs-data";

/*
 * D-150: provisional BS years (pure helpers, unit-tested). A year is provisional while no
 * official calendar is published for it; a school's Owner confirms its month lengths against
 * the official calendar, after which it no longer is for that school.
 */
export const PROVISIONAL_TEXT = "This year's calendar is provisional. Check it against the official calendar.";

export const isProvisionalYear = (years: readonly number[], year: number | null | undefined) =>
  typeof year === "number" && years.includes(year);

/** The BS year of "2084-01-01", or of a year label such as "2084/85"; null when not readable. */
export function bsYearOf(text: string | null | undefined): number | null {
  const match = /^(\d{4})(?:[-/]|$)/.exec(text ?? "");
  return match ? Number(match[1]) : null;
}

export type CalendarYearStatus = {
  bs_year: number;
  start_date: string;
  month_days: number[];
  provisional: boolean;
  confirmed_by_name: string | null;
  confirmed_at: string | null;
};
export type CalendarStatus = { provisional_years: number[]; years: CalendarYearStatus[] };

/** The school's provisional years from calendar_status(), or the data file's when it failed. */
export const provisionalYearsOf = (status: CalendarStatus | null | undefined): number[] =>
  Array.isArray(status?.provisional_years) ? status.provisional_years : [...PROVISIONAL_YEARS];
