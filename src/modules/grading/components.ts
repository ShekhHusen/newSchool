import { z } from "zod";
import { COMPONENTS, type Component } from "./settings";

/** Full and pass marks of one component (numeric(6,2) in the database). */
export type ComponentMarks = { component: Component; full_marks: number; pass_marks: number };

const twoDecimals = (value: number) =>
  Number.isFinite(value) && Math.abs(value * 100 - Math.round(value * 100)) < 1e-6;
const componentValues = COMPONENTS.map((item) => item.value) as [Component, ...Component[]];

const marks = (label: string, min: number) =>
  z
    .number(`${label}: enter a number.`)
    .min(min, `${label}: at least ${min}.`)
    .max(1000, `${label}: at most 1000.`)
    .refine(twoDecimals, `${label}: at most 2 decimals.`);

export const componentMarksSchema = z
  .object({
    component: z.enum(componentValues),
    full_marks: marks("Full marks", 0.01),
    pass_marks: marks("Pass marks", 0),
  })
  .refine((row) => row.pass_marks <= row.full_marks, {
    message: "Pass marks cannot be above the full marks.",
    path: ["pass_marks"],
  });

/** Components of one subject row: 1-8, each at most once, in print order. */
export const componentListSchema = z
  .array(componentMarksSchema)
  .min(1, "Enter at least one component.")
  .max(COMPONENTS.length)
  .refine(
    (rows) => new Set(rows.map((row) => row.component)).size === rows.length,
    "Each component once.",
  )
  .transform((rows) =>
    [...rows].sort(
      (a, c) => componentValues.indexOf(a.component) - componentValues.indexOf(c.component),
    ),
  );

export const creditHoursSchema = z
  .number("Credit hours: enter a number.")
  .min(0, "Credit hours: at least 0.")
  .max(99, "Credit hours: at most 99.")
  .refine(twoDecimals, "Credit hours: at most 2 decimals.")
  .nullable();

/** PUT /class-subjects/:id/marks */
export const classSubjectMarksSchema = z.object({
  credit_hours: creditHoursSchema,
  components: componentListSchema,
});

/** Total full marks of a subject row (2 decimals, exact in hundredths). */
export function fullTotal(rows: readonly ComponentMarks[]): number {
  return rows.reduce((sum, row) => sum + Math.round(row.full_marks * 100), 0) / 100;
}
