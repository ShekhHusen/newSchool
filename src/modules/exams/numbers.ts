import { z } from "zod";

/** T3.3 bodies and rows: roll numbers per class section and year, symbol numbers per exam. */
export const rollListQuerySchema = z.object({
  yearId: z.uuid(),
  classId: z.uuid(),
  sectionId: z.uuid().optional(),
});

export const rollSetSchema = z.object({
  yearId: z.uuid(),
  studentId: z.uuid(),
  rollNo: z.number().int("Roll: a whole number.").min(1, "Roll: at least 1.").max(9999).nullable(),
});

export const rollAutoSchema = z.object({
  yearId: z.uuid(),
  classId: z.uuid(),
  sectionId: z.uuid().nullable(),
});

export const SYMBOL_RE = /^[A-Za-z0-9/-]{1,30}$/;

export const symbolSetSchema = z.object({
  studentId: z.uuid(),
  symbolNo: z.string().trim().regex(SYMBOL_RE, "Symbol number: 1 to 30 letters, digits, - or /."),
  reason: z.string().trim().max(300).nullable().default(null),
});

export const symbolGenerateSchema = z.object({ mode: z.enum(["missing", "all"]) });
export const examStatusSchema = z.object({ status: z.enum(["draft", "open"]) });
export const instructionsSchema = z.object({
  text: z.string().trim().max(600, "Instructions: at most 600 characters."),
});
export const symbolListQuerySchema = z.object({ sectionId: z.uuid().optional() });

export type RollRow = {
  student_id: string;
  student_no: string;
  full_name: string;
  roll_no: number | null;
};
export type RollPage = { rows: RollRow[]; total: number; without_roll: number };

export type SymbolRow = {
  student_id: string;
  student_no: string;
  full_name: string;
  section_name: string | null;
  roll_no: number | null;
  symbol_no: string | null;
  is_manual: boolean;
};
export type SymbolPage = {
  rows: SymbolRow[];
  total: number;
  without_symbol: number;
  without_roll: number;
  locked: boolean;
  instructions: string | null;
};

export type AdmitCard = {
  full_name: string;
  symbol_no: string;
  section_name: string | null;
  roll_no: number | null;
};
export type AdmitCardBatch = {
  exam: {
    name: string;
    class_name: string;
    year_label: string;
    start_date: string;
    end_date: string;
  };
  instructions: string | null;
  total: number;
  rows: AdmitCard[];
};

/** Splits cards into A4 pages: 1 or 2 cards per page. */
export function cardPages<T>(cards: readonly T[], perPage: 1 | 2): T[][] {
  const pages: T[][] = [];
  for (let i = 0; i < cards.length; i += perPage) pages.push(cards.slice(i, i + perPage));
  return pages;
}
