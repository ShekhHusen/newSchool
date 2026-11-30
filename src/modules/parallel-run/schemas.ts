import { z } from "zod";
import { toPaisa } from "@/lib/money";
import type { Role } from "@/lib/roles";
import { isoDate } from "@/modules/attendance/schemas";

/*
 * T7.6 (D-144): parallel run. The Owner and the Accountant enter the old software's daily
 * money figures; the Manager reads the comparison too.
 */
export const PARALLEL_WRITERS: readonly Role[] = ["owner", "accountant"];
export const PARALLEL_READERS: readonly Role[] = ["owner", "manager", "accountant"];
/** D-149: only the Owner marks a day reviewed. */
export const PARALLEL_REVIEWERS: readonly Role[] = ["owner"];

export const reviewSchema = z.object({ day: isoDate, reviewed: z.boolean() });

const KEY =
  /^(student_receipts_count|student_receipts_total|journal_receipts_count|journal_receipts_total|cash|student_receivable|bank:[0-9a-f-]{36})$/;
export const isCountKey = (key: string) => key.endsWith("_count");

/** One old-software figure: a count (whole number) or rupees ("4,100.00", minus allowed); empty = remove. */
export const figureSchema = z
  .object({
    day: isoDate,
    key: z.string().regex(KEY, "Unknown figure."),
    value: z.string().trim().max(20),
    note: z.string().trim().max(200).optional(),
  })
  .transform((input, context) => {
    const base = { day: input.day, key: input.key, note: input.note };
    if (input.value === "") return { ...base, amount: null };
    const text = input.value.replace(/,/g, "");
    if (isCountKey(input.key)) {
      if (!/^\d{1,9}$/.test(text)) {
        context.addIssue({ code: "custom", message: "Enter how many (digits only).", path: ["value"] });
        return z.NEVER;
      }
      return { ...base, amount: Number(text) };
    }
    try {
      return { ...base, amount: Number(toPaisa(text)) };
    } catch {
      context.addIssue({ code: "custom", message: "Enter the amount in rupees (e.g. 4100.00).", path: ["value"] });
      return z.NEVER;
    }
  });

export const daysQuerySchema = z
  .object({
    from: isoDate,
    to: isoDate,
    page: z.coerce.number().int().min(1).default(1),
    pageSize: z.coerce.number().int().min(1).max(100).default(25),
  })
  .refine((value) => value.to >= value.from, { message: "The end is after the start.", path: ["to"] });

export type FigureStatus = "match" | "differs" | "missing" | "optional";
export type DayStatus = "match" | "differs" | "incomplete" | "not_entered";
export type FigureRow = {
  key: string;
  label: string;
  kind: "count" | "money";
  old: number | null;
  new: number;
  difference: number | null;
  note: string | null;
  status: FigureStatus;
};
/** Receipts of the day reversed since (D-149): shown on their own, not in the figures. */
export type ReversedInfo = { student_count: number; student_total: number; journal_count: number; journal_total: number };
export type ParallelDay = {
  day: string;
  status: DayStatus;
  differs: number;
  missing: number;
  rows: FigureRow[];
  reversed?: ReversedInfo;
  /** The Owner's review mark (D-149); null when not reviewed. */
  reviewed?: { by: string | null; at: string } | null;
};
export type ParallelDays = {
  total: number;
  counts: Record<DayStatus, number> & { reviewed?: number };
  rows: { day: string; status: DayStatus; differs: number; missing: number; reviewed?: boolean }[];
};

/** The info line under a day's figures, or null when nothing of the day was reversed. */
export function reversedLine(info: ReversedInfo | undefined, rupees: (paisa: number) => string): string | null {
  if (!info || info.student_count + info.journal_count === 0) return null;
  return `Reversed receipts of this day (not counted above): ${info.student_count} student receipt(s), ${rupees(info.student_total)} · ${info.journal_count} journal receipt(s), ${rupees(info.journal_total)}.`;
}

export const DAY_STATUS_LABEL: Record<DayStatus, string> = {
  match: "Matches",
  differs: "Differs",
  incomplete: "Incomplete",
  not_entered: "Not entered",
};
export const FIGURE_STATUS_LABEL: Record<FigureStatus, string> = {
  match: "Matches",
  differs: "Differs",
  missing: "Enter",
  optional: "Month end",
};
