import { z } from "zod";
import { toPaisa } from "@/lib/money";
import type { Role } from "@/lib/roles";
import { isoDate } from "@/modules/attendance/schemas";

/** T7.3 (D-141): the Owner and the Accountant run the cut-over (dates, figures, readiness). */
export const CUTOVER_USERS: readonly Role[] = ["owner", "accountant"];

export const datesSchema = z
  .object({ cutoffDate: isoDate, goLiveDate: isoDate })
  .refine((value) => value.goLiveDate > value.cutoffDate, {
    message: "The go-live date is after the cut-off date.",
    path: ["goLiveDate"],
  });

const KEY = /^(student_receivable|cash|supplier_payable|employee_advances|inventory|bank:[0-9a-f-]{36}|series:[a-z_]{1,40})$/;
export const isSeriesKey = (key: string) => key.startsWith("series:");

/** A figure: rupees for money keys ("4,100.00", minus allowed), a whole number for series; empty = remove. */
export const controlSchema = z
  .object({
    key: z.string().regex(KEY, "Unknown figure."),
    value: z.string().trim().max(20),
    note: z.string().trim().max(200).optional(),
  })
  .transform((input, context) => {
    if (input.value === "") return { key: input.key, amount: null, note: input.note };
    const text = input.value.replace(/,/g, "");
    if (isSeriesKey(input.key)) {
      if (!/^\d{1,12}$/.test(text)) {
        context.addIssue({ code: "custom", message: "Enter the last number used (digits only).", path: ["value"] });
        return z.NEVER;
      }
      return { key: input.key, amount: Number(text), note: input.note };
    }
    try {
      return { key: input.key, amount: Number(toPaisa(text)), note: input.note };
    } catch {
      context.addIssue({ code: "custom", message: "Enter the amount in rupees (e.g. 4100.00).", path: ["value"] });
      return z.NEVER;
    }
  });

export type CheckStatus = "ok" | "warn" | "fail";
export type CutoverCheck = {
  key: string;
  label: string;
  status: CheckStatus;
  detail: string;
  expected: number | null;
  actual: number | null;
};
export type Readiness = {
  configured: boolean;
  ok: boolean;
  cutoff_date?: string;
  go_live_date?: string;
  counts?: { ok: number; warn: number; fail: number };
  checks: CutoverCheck[];
};

/** Checks that take an old-system figure (money totals, banks, series). */
export const takesFigure = (key: string) =>
  /^(student_receivable|cash|supplier_payable|employee_advances|inventory|bank:|series:)/.test(key);

export const STATUS_LABEL: Record<CheckStatus, string> = { ok: "OK", warn: "To do", fail: "Problem" };
