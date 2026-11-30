import { BS_EPOCH_AD, BS_MAX_YEAR, BS_MIN_YEAR, BS_MONTH_DAYS } from "./dates-bs-data";

// Stored dates are AD "YYYY-MM-DD"; the UI shows BS "YYYY-MM-DD" (D-009). English
// month names only (D-025). "Today" is decided in Asia/Kathmandu.

export { BS_MAX_YEAR, BS_MIN_YEAR };

export const BS_MONTHS_EN = [
  "Baisakh",
  "Jestha",
  "Asar",
  "Shrawan",
  "Bhadra",
  "Ashwin",
  "Kartik",
  "Mangsir",
  "Poush",
  "Magh",
  "Falgun",
  "Chaitra",
] as const;

const AD_MONTHS_SHORT = [
  "Jan",
  "Feb",
  "Mar",
  "Apr",
  "May",
  "Jun",
  "Jul",
  "Aug",
  "Sep",
  "Oct",
  "Nov",
  "Dec",
] as const;

export const TIME_ZONE = "Asia/Kathmandu";
const DAY_MS = 86_400_000;
const DATE_PATTERN = /^(\d{4})-(\d{2})-(\d{2})$/;

export type DateParts = { year: number; month: number; day: number };

const pad = (value: number) => String(value).padStart(2, "0");
const toIso = ({ year, month, day }: DateParts) => `${year}-${pad(month)}-${pad(day)}`;

function splitIso(text: string): DateParts | null {
  const match = DATE_PATTERN.exec(text);
  if (!match) return null;
  return { year: Number(match[1]), month: Number(match[2]), day: Number(match[3]) };
}

function outOfRange(): Error {
  return new Error(
    `Date is outside the supported calendar (${BS_MIN_YEAR} Baisakh 1 to ${BS_MAX_YEAR} Chaitra end). ` +
      "Add the official year to src/lib/bs-calendar.json.",
  );
}

/** Days in a BS month; throws for years outside the table. */
export function bsDaysInMonth(year: number, month: number): number {
  const days = BS_MONTH_DAYS[year - BS_MIN_YEAR]?.[month - 1];
  if (days === undefined) throw outOfRange();
  return days;
}

/** Day index since the epoch for the first day of every supported BS year. */
const yearStartIndex: number[] = [];
{
  let index = 0;
  for (const months of BS_MONTH_DAYS) {
    yearStartIndex.push(index);
    index += months.reduce((sum, days) => sum + days, 0);
  }
  yearStartIndex.push(index); // one past the last day
}
const LAST_INDEX = (yearStartIndex[yearStartIndex.length - 1] ?? 0) - 1;
const EPOCH_UTC = Date.parse(`${BS_EPOCH_AD}T00:00:00Z`);

export function isValidBs(text: string): boolean {
  const parts = splitIso(text);
  if (!parts || parts.month < 1 || parts.month > 12 || parts.day < 1) return false;
  const days = BS_MONTH_DAYS[parts.year - BS_MIN_YEAR]?.[parts.month - 1];
  return days !== undefined && parts.day <= days;
}

/** "2083-08-09" → { year: 2083, month: 8, day: 9 }; throws if not a supported BS date. */
export function parseBs(text: string): DateParts {
  const parts = splitIso(text);
  if (!parts || !isValidBs(text)) {
    if (parts && BS_MONTH_DAYS[parts.year - BS_MIN_YEAR] === undefined) throw outOfRange();
    throw new Error(`"${text}" is not a valid BS date (YYYY-MM-DD).`);
  }
  return parts;
}

export function isValidAd(text: string): boolean {
  const parts = splitIso(text);
  if (!parts) return false;
  const date = new Date(Date.UTC(parts.year, parts.month - 1, parts.day));
  return date.getUTCFullYear() === parts.year && date.getUTCMonth() === parts.month - 1;
}

/** BS "2083-08-09" → AD "2026-11-25". */
export function bsToAd(bs: string): string {
  const { year, month, day } = parseBs(bs);
  let index = yearStartIndex[year - BS_MIN_YEAR] ?? 0;
  for (let m = 1; m < month; m++) index += bsDaysInMonth(year, m);
  index += day - 1;
  return new Date(EPOCH_UTC + index * DAY_MS).toISOString().slice(0, 10);
}

/** AD "2026-11-25" → BS "2083-08-09". */
export function adToBs(ad: string): string {
  if (!isValidAd(ad)) throw new Error(`"${ad}" is not a valid AD date (YYYY-MM-DD).`);
  let index = Math.round((Date.parse(`${ad}T00:00:00Z`) - EPOCH_UTC) / DAY_MS);
  if (index < 0 || index > LAST_INDEX) throw outOfRange();

  let year = BS_MIN_YEAR;
  while ((yearStartIndex[year - BS_MIN_YEAR + 1] ?? Infinity) <= index) year++;
  index -= yearStartIndex[year - BS_MIN_YEAR] ?? 0;
  let month = 1;
  while (index >= bsDaysInMonth(year, month)) index -= bsDaysInMonth(year, month++);
  return toIso({ year, month, day: index + 1 });
}

/** First and last AD date of a BS month, for `from`/`to` filters. */
export function bsMonthRange(year: number, month: number): { from: string; to: string } {
  const last = bsDaysInMonth(year, month);
  return {
    from: bsToAd(toIso({ year, month, day: 1 })),
    to: bsToAd(toIso({ year, month, day: last })),
  };
}

/** Today's AD date in Kathmandu, whatever the device's time zone. */
export function todayAd(now: Date = new Date()): string {
  // en-CA formats as YYYY-MM-DD.
  return new Intl.DateTimeFormat("en-CA", {
    timeZone: TIME_ZONE,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(now);
}

export function todayBs(now: Date = new Date()): string {
  return adToBs(todayAd(now));
}

export function currentBsMonth(now: Date = new Date()): { year: number; month: number } {
  const { year, month } = parseBs(todayBs(now));
  return { year, month };
}

/**
 * Formats a BS date. Tokens: YYYY, MMMM (month name), MM, M, DD, D.
 * formatBs("2083-08-09") → "9 Mangsir 2083".
 */
export function formatBs(bs: string, pattern = "D MMMM YYYY"): string {
  const { year, month, day } = parseBs(bs);
  return pattern.replace(/YYYY|MMMM|MM|M|DD|D/g, (token) => {
    switch (token) {
      case "YYYY":
        return String(year);
      case "MMMM":
        return BS_MONTHS_EN[month - 1] ?? "";
      case "MM":
        return pad(month);
      case "M":
        return String(month);
      case "DD":
        return pad(day);
      default:
        return String(day);
    }
  });
}

/** AD "2026-11-25" → "25 Nov 2026". */
export function formatAd(ad: string): string {
  if (!isValidAd(ad)) throw new Error(`"${ad}" is not a valid AD date (YYYY-MM-DD).`);
  const parts = splitIso(ad) as DateParts;
  return `${parts.day} ${AD_MONTHS_SHORT[parts.month - 1]} ${parts.year}`;
}

/**
 * Reads what a user typed into a BS date box: "2083/8/9", "2083-8-9", "2083.08.09".
 * Returns "2083-08-09", or null when it is not a supported BS date.
 */
export function normalizeBsInput(text: string): string | null {
  const match = /^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})$/.exec(text.trim());
  if (!match) return null;
  const bs = toIso({ year: Number(match[1]), month: Number(match[2]), day: Number(match[3]) });
  return isValidBs(bs) ? bs : null;
}

export type BsGridDay = { bs: string; ad: string; day: number; adDay: number };

/** A BS month laid out for a Sunday-first calendar grid. */
export function bsMonthGrid(year: number, month: number): { blanks: number; days: BsGridDay[] } {
  const firstAd = bsToAd(toIso({ year, month, day: 1 }));
  const firstUtc = Date.parse(`${firstAd}T00:00:00Z`);
  const days: BsGridDay[] = [];
  for (let day = 1; day <= bsDaysInMonth(year, month); day++) {
    const ad = new Date(firstUtc + (day - 1) * DAY_MS);
    days.push({
      bs: toIso({ year, month, day }),
      ad: ad.toISOString().slice(0, 10),
      day,
      adDay: ad.getUTCDate(),
    });
  }
  return { blanks: new Date(firstUtc).getUTCDay(), days };
}

/** Report presets (D-046). Months, quarters and the year follow the BS fiscal year. */
export const DATE_PRESETS = [
  "today",
  "yesterday",
  "this_month",
  "previous_month",
  "q1",
  "q2",
  "q3",
  "q4",
  "this_year",
  "custom",
] as const;
export type DatePreset = (typeof DATE_PRESETS)[number];

export const PRESET_LABELS: Record<DatePreset, string> = {
  today: "Today",
  yesterday: "Yesterday",
  this_month: "This month",
  previous_month: "Previous month",
  q1: "Quarter 1",
  q2: "Quarter 2",
  q3: "Quarter 3",
  q4: "Quarter 4",
  this_year: "This year",
  custom: "Custom",
};

export function isDatePreset(value: string | null | undefined): value is DatePreset {
  return (DATE_PRESETS as readonly string[]).includes(value ?? "");
}

function addDaysAd(ad: string, days: number): string {
  return new Date(Date.parse(`${ad}T00:00:00Z`) + days * DAY_MS).toISOString().slice(0, 10);
}

/**
 * Resolves a preset to an AD range { from, to } (inclusive) for list and report
 * filters. Quarters: Q1 Baisakh-Asar, Q2 Shrawan-Ashwin, Q3 Kartik-Poush,
 * Q4 Magh-Chaitra of the fiscal year containing `todayAdDate`. Ranges cover the
 * whole period even when part of it is still ahead.
 */
export function resolvePreset(
  preset: DatePreset,
  todayAdDate: string,
  custom?: { from: string; to: string },
): { from: string; to: string } {
  const { year, month } = parseBs(adToBs(todayAdDate));
  const months = (first: number, last: number) => ({
    from: bsMonthRange(year, first).from,
    to: bsMonthRange(year, last).to,
  });

  switch (preset) {
    case "today":
      return { from: todayAdDate, to: todayAdDate };
    case "yesterday": {
      const day = addDaysAd(todayAdDate, -1);
      return { from: day, to: day };
    }
    case "this_month":
      return bsMonthRange(year, month);
    case "previous_month":
      return month === 1 ? bsMonthRange(year - 1, 12) : bsMonthRange(year, month - 1);
    case "q1":
      return months(1, 3);
    case "q2":
      return months(4, 6);
    case "q3":
      return months(7, 9);
    case "q4":
      return months(10, 12);
    case "this_year":
      return months(1, 12);
    case "custom": {
      if (!custom || !isValidAd(custom.from) || !isValidAd(custom.to)) {
        throw new Error("Choose a valid custom date range.");
      }
      if (custom.from > custom.to) throw new Error("The start date is after the end date.");
      return { from: custom.from, to: custom.to };
    }
  }
}
