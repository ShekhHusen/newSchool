import { z } from "zod";
import { isoDate, uuidSchema } from "./schemas";

/** Query of the monthly register (BS month, one section or all staff). */
export const registerQuerySchema = z
  .object({
    kind: z.enum(["student", "employee"]),
    sectionId: uuidSchema.optional(),
    from: isoDate,
    to: isoDate,
    format: z.enum(["json", "csv"]).default("json"),
  })
  .refine((value) => value.kind === "employee" || Boolean(value.sectionId), {
    path: ["sectionId"],
    message: "Choose the class and section.",
  });

export const summaryQuerySchema = z.object({
  kind: z.enum(["student", "employee"]),
  from: isoDate,
  to: isoDate,
  sectionId: uuidSchema.optional(),
  format: z.enum(["json", "csv"]).default("json"),
});

export const classesQuerySchema = z.object({
  from: isoDate,
  to: isoDate,
  format: z.enum(["json", "csv"]).default("json"),
});

export type Counts = { present: number; absent: number; leave: number; holiday: number };

export type RegisterRow = Counts & {
  id: string;
  no: string;
  roll: number | null;
  name: string;
  marks: Record<string, string>;
};
export type Register = {
  from: string;
  to: string;
  days: string[];
  total: number;
  totals: Counts & { other: number };
  rows: RegisterRow[];
};

export type SummaryRow = Counts & {
  id: string;
  no: string;
  roll: number | null;
  name: string;
  class_name: string | null;
  section_name: string | null;
  marked: number;
  other: number;
  present_pct: number | null;
};
export type Summary = {
  total: number;
  totals: Counts & { marked: number; other: number };
  rows: SummaryRow[];
};

export type ClassRow = Counts & {
  section_id: string;
  class_name: string;
  section_name: string;
  students: number;
  marked: number;
  present_pct: number | null;
};
export type ClassReport = {
  total: number;
  totals: Counts & { students: number; marked: number };
  rows: ClassRow[];
};

const pct = (value: number | null) => (value === null ? "" : `${value}`);

/** CSV lines of a register: one column per day with the register code. */
export function registerCsv(
  register: Pick<Register, "days" | "rows">,
  dayLabel: (ad: string) => string,
) {
  return [
    [
      "No.",
      "Roll",
      "Name",
      ...register.days.map(dayLabel),
      "Present",
      "Absent",
      "Leave",
      "Holiday",
    ],
    ...register.rows.map((row) => [
      row.no,
      row.roll ?? "",
      row.name,
      ...register.days.map((day) => row.marks[day] ?? ""),
      row.present,
      row.absent,
      row.leave,
      row.holiday,
    ]),
  ];
}

export function summaryCsv(rows: readonly SummaryRow[]) {
  return [
    [
      "No.",
      "Name",
      "Class",
      "Section",
      "Marked",
      "Present",
      "Absent",
      "Leave",
      "Holiday",
      "Other",
      "Present %",
    ],
    ...rows.map((row) => [
      row.no,
      row.name,
      row.class_name ?? "",
      row.section_name ?? "",
      row.marked,
      row.present,
      row.absent,
      row.leave,
      row.holiday,
      row.other,
      pct(row.present_pct),
    ]),
  ];
}

export function classesCsv(rows: readonly ClassRow[]) {
  return [
    [
      "Class",
      "Section",
      "Students",
      "Marked",
      "Present",
      "Absent",
      "Leave",
      "Holiday",
      "Present %",
    ],
    ...rows.map((row) => [
      row.class_name,
      row.section_name,
      row.students,
      row.marked,
      row.present,
      row.absent,
      row.leave,
      row.holiday,
      pct(row.present_pct),
    ]),
  ];
}
