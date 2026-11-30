import { z } from "zod";
import {
  BS_MAX_YEAR,
  BS_MIN_YEAR,
  BS_MONTHS_EN,
  adToBs,
  bsMonthGrid,
  bsMonthRange,
  formatBs,
  type BsGridDay,
} from "@/lib/dates-bs";

/**
 * Events calendar (T5.1, D-128): types, audiences and the pure helpers of the BS month
 * view. Stored dates are AD; everything shown is BS. The BS table ends at 2083 Chaitra,
 * so every helper answers null (never throws) for a month or date outside it.
 */

export const EVENT_TYPES = ["holiday", "exam", "event", "meeting", "other"] as const;
export type EventType = (typeof EVENT_TYPES)[number];

export const EVENT_TYPE_LABELS: Record<EventType, string> = {
  holiday: "Holiday",
  exam: "Exam",
  event: "Event",
  meeting: "Meeting",
  other: "Other",
};

/** Stored audience → label. `both` is shown as All. */
export const AUDIENCE_LABELS: Record<string, string> = {
  both: "All",
  staff: "Staff",
  students: "Students",
};

export const EVENT_VIEWS = ["active", "drafts", "archived"] as const;
export type EventView = (typeof EVENT_VIEWS)[number];

export type CalendarEvent = {
  id: string;
  title: string;
  event_type: EventType;
  is_holiday: boolean;
  start_date: string;
  end_date: string;
  all_day: boolean;
  start_time: string | null;
  end_time: string | null;
  note: string | null;
  applies_to: "both" | "staff" | "students";
  is_draft: boolean;
  archived: boolean;
  /** O/M only: true when attendance, a salary run or a copy uses it (delete refused). */
  used: boolean | null;
};

export const BEYOND_CALENDAR =
  `The BS calendar in SchoolFlow ends at ${BS_MAX_YEAR} Chaitra. ` +
  "Months after that cannot be shown until the next year's calendar is added.";

const isoDate = z.string().regex(/^\d{4}-\d{2}-\d{2}$/, "Use a date.");

export const eventListQuerySchema = z
  .object({
    from: isoDate,
    to: isoDate,
    q: z.string().trim().max(100).optional(),
    type: z.enum(EVENT_TYPES).optional(),
    view: z.enum(EVENT_VIEWS).default("active"),
  })
  .refine((value) => value.from <= value.to, { message: "The range ends before it starts." });

const TIME = /^([01]\d|2[0-3]):[0-5]\d$/;
/** Times are typed as HH:MM (24 hours); empty means none. */
export const eventTimesSchema = z.object({
  start_time: z
    .union([z.string().regex(TIME, "Start time: use HH:MM, for example 09:30."), z.null()])
    .optional(),
  end_time: z
    .union([z.string().regex(TIME, "End time: use HH:MM, for example 13:30."), z.null()])
    .optional(),
});

export type BsMonth = { year: number; month: number };

/** "2083-08" → { year: 2083, month: 8 } when the calendar has it, else null. */
export function parseBsMonth(text: string | null | undefined): BsMonth | null {
  const match = /^(\d{4})-(\d{1,2})$/.exec(text ?? "");
  if (!match) return null;
  const month = { year: Number(match[1]), month: Number(match[2]) };
  return inCalendar(month) ? month : null;
}

export const monthParam = ({ year, month }: BsMonth) => `${year}-${String(month).padStart(2, "0")}`;

export const inCalendar = ({ year, month }: BsMonth) =>
  year >= BS_MIN_YEAR && year <= BS_MAX_YEAR && month >= 1 && month <= 12;

/** The month `delta` months away, or null when it falls outside the BS table. */
export function stepMonth({ year, month }: BsMonth, delta: number): BsMonth | null {
  const index = year * 12 + (month - 1) + delta;
  const next = { year: Math.floor(index / 12), month: (index % 12) + 1 };
  return inCalendar(next) ? next : null;
}

export const monthTitle = ({ year, month }: BsMonth) => `${BS_MONTHS_EN[month - 1]} ${year}`;

export type MonthCell = BsGridDay & { events: CalendarEvent[] };

/**
 * The month laid out Sunday first: `blanks` empty cells, then one cell per BS day with
 * the events that touch it (a multi-day event shows on each of its days).
 */
export function monthCells(
  month: BsMonth,
  events: readonly CalendarEvent[],
): { blanks: number; cells: MonthCell[]; from: string; to: string } | null {
  if (!inCalendar(month)) return null;
  const grid = bsMonthGrid(month.year, month.month);
  const range = bsMonthRange(month.year, month.month);
  return {
    blanks: grid.blanks,
    from: range.from,
    to: range.to,
    cells: grid.days.map((day) => ({
      ...day,
      events: events.filter((event) => event.start_date <= day.ad && event.end_date >= day.ad),
    })),
  };
}

/** A BS date text for an AD date, or the AD date itself when it is outside the table. */
export function bsText(ad: string, pattern = "D MMMM YYYY"): string {
  try {
    return formatBs(adToBs(ad), pattern);
  } catch {
    return ad;
  }
}

/** "9 Mangsir 2083" or "9 – 11 Mangsir 2083" style range, plus the time when timed. */
export function eventWhen(event: CalendarEvent): string {
  const days =
    event.start_date === event.end_date
      ? bsText(event.start_date)
      : `${bsText(event.start_date)} – ${bsText(event.end_date)}`;
  if (event.all_day || !event.start_time) return days;
  return `${days}, ${event.start_time}${event.end_time ? `–${event.end_time}` : ""}`;
}

/** Number of school holiday days of the events inside [from, to] (for the month footer). */
export function holidayDays(cells: readonly MonthCell[]): number {
  return cells.filter((cell) => cell.events.some((event) => event.is_holiday)).length;
}
