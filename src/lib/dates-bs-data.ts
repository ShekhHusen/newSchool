import calendar from "./bs-calendar.json";

/*
 * Days in each BS month, Baisakh to Chaitra, one row per year (D-060, D-150).
 *
 * The data lives in src/lib/bs-calendar.json — the one source of the app's calendar and of
 * the bs_years table (a test keeps every migration equal to that file). Each year carries
 * its sources and a status:
 * - "verified": 2000-2083; five public libraries agree and 2083 matches the published
 *   calendar.
 * - "provisional": 2084-2090; no official calendar is published yet (Nepal Panchang
 *   Nirnayak Samiti); three libraries agree (two others disagree and were not used). The
 *   app shows a note on these years, and a school's Owner confirms a year against the
 *   official calendar before going live in it.
 *
 * Supported range: 2000 Baisakh 1 (1943-04-14 AD) to 2090 Chaitra end. Dates outside are
 * refused, never guessed.
 */
type CalendarYear = { year: number; days: number[]; status: "verified" | "provisional"; sources: string };
const years = calendar.years as CalendarYear[];

export const BS_EPOCH_AD = calendar.epoch.ad; // 2000 Baisakh 1
export const BS_MIN_YEAR = years[0]!.year;
export const BS_MAX_YEAR = years[years.length - 1]!.year;

export const BS_MONTH_DAYS: readonly (readonly number[])[] = years.map((row) => row.days);

/** BS years whose month lengths are not from a published official calendar yet. */
export const PROVISIONAL_YEARS: readonly number[] = years
  .filter((row) => row.status === "provisional")
  .map((row) => row.year);

/** Where a year's month lengths come from (shown in the docs and the confirm dialog). */
export const bsYearSources = (year: number): string | null =>
  years.find((row) => row.year === year)?.sources ?? null;
