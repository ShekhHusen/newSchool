import { z } from "zod";

/**
 * Grading bands (GRADING.md §2-§3, D-103). Percentages and grade points have at most
 * two decimals; all comparisons work in hundredths (integers) so 89.99 + 0.01 is
 * exactly 90. Marks are decimals, not money: paisa rules do not apply here.
 */
export type Band = {
  min_percent: number;
  max_percent: number;
  grade: string;
  grade_point: number;
  division: string;
  remark: string | null;
};

/** GRADING.md §2 defaults, highest first (the database holds the same list). */
export const DEFAULT_BANDS: readonly Band[] = [
  b(90, 100, "A+", 4.0, "Distinction", "Outstanding"),
  b(80, 89.99, "A", 3.6, "Distinction", "Excellent"),
  b(70, 79.99, "B+", 3.2, "First Division", "Very Good"),
  b(60, 69.99, "B", 2.8, "First Division", "Good"),
  b(50, 59.99, "C+", 2.4, "Second Division", "Satisfactory"),
  b(45, 49.99, "C", 2.0, "Second Division", "Acceptable"),
  b(40, 44.99, "C", 2.0, "Third Division", "Acceptable"),
  b(0, 39.99, "NG", 0.0, "Fail", "Not Graded"),
];

function b(
  min: number,
  max: number,
  grade: string,
  gp: number,
  division: string,
  remark: string,
): Band {
  return { min_percent: min, max_percent: max, grade, grade_point: gp, division, remark };
}

export const MAX_BANDS = 20;

/** Hundredths as an integer (2 decimals); NaN for anything else. */
export const hundredths = (value: number) => Math.round(value * 100);
const hasTwoDecimals = (value: number) =>
  Number.isFinite(value) && Math.abs(value * 100 - Math.round(value * 100)) < 1e-6;

/** Round half up to 2 decimals (GRADING §3 rules 5 and 6), safe for values like 1.005. */
export function roundHalfUp2(value: number): number {
  const sign = value < 0 ? -1 : 1;
  const scaled = Math.abs(value) * 100;
  const rounded = Math.floor(scaled + 0.5 + 1e-9);
  return (sign * rounded) / 100;
}

/**
 * Problems with a band table, in plain words; empty when the bands are contiguous
 * (each Min = the Max below + 0.01), start at 0, end at 100 and every row is filled.
 */
export function checkBands(bands: readonly Band[]): string[] {
  const problems: string[] = [];
  if (bands.length === 0) return ["Add at least one band."];
  if (bands.length > MAX_BANDS) problems.push(`Use at most ${MAX_BANDS} bands.`);
  bands.forEach((band, index) => {
    const row = `Row ${index + 1}`;
    if (!band.grade.trim()) problems.push(`${row}: enter the grade.`);
    if (!band.division.trim()) problems.push(`${row}: enter the division.`);
    if (!hasTwoDecimals(band.grade_point) || band.grade_point < 0 || band.grade_point > 10) {
      problems.push(`${row}: grade point must be from 0 to 10.`);
    }
    if (
      !hasTwoDecimals(band.min_percent) ||
      !hasTwoDecimals(band.max_percent) ||
      band.min_percent < 0 ||
      band.max_percent > 100
    ) {
      problems.push(`${row}: Min and Max must be from 0 to 100 with at most 2 decimals.`);
    } else if (band.min_percent > band.max_percent) {
      problems.push(`${row}: Min is above Max.`);
    }
  });
  if (problems.length > 0) return problems;

  const sorted = [...bands].sort((a, c) => a.min_percent - c.min_percent);
  if (hundredths(sorted[0]!.min_percent) !== 0) problems.push("The lowest band must start at 0.");
  for (let i = 1; i < sorted.length; i += 1) {
    const below = hundredths(sorted[i - 1]!.max_percent);
    const min = hundredths(sorted[i]!.min_percent);
    if (min <= below) problems.push(`Bands overlap at ${sorted[i]!.min_percent}.`);
    else if (min > below + 1) {
      problems.push(`Gap between ${sorted[i - 1]!.max_percent} and ${sorted[i]!.min_percent}.`);
    }
  }
  if (hundredths(sorted[sorted.length - 1]!.max_percent) !== 10000) {
    problems.push("The highest band must end at 100.");
  }
  return problems;
}

/** The band of a percentage (rounded half up to 2 decimals first); null if none. */
export function bandForPercent(bands: readonly Band[], percent: number): Band | null {
  const p = hundredths(roundHalfUp2(percent));
  return (
    bands.find((band) => hundredths(band.min_percent) <= p && p <= hundredths(band.max_percent)) ??
    null
  );
}

/**
 * Overall grade from CGPA (GRADING §3 rule 7): the band with the highest grade point
 * that is not above the CGPA. CGPA 3.90 gives A (3.6); only 4.00 gives A+.
 */
export function bandForCgpa(bands: readonly Band[], cgpa: number): Band | null {
  const value = hundredths(roundHalfUp2(cgpa));
  let best: Band | null = null;
  for (const band of bands) {
    const gp = hundredths(band.grade_point);
    if (gp > value) continue;
    if (!best || gp > hundredths(best.grade_point)) best = band;
    // Equal grade points (two "C" rows): keep the higher percentage band.
    else if (gp === hundredths(best.grade_point) && band.min_percent > best.min_percent) {
      best = band;
    }
  }
  return best;
}

/** Bands sorted highest first, as shown and stored. */
export const sortBands = (bands: readonly Band[]) =>
  [...bands].sort((a, c) => c.min_percent - a.min_percent);

const twoDecimals = (label: string, min: number, max: number) =>
  z
    .number(`${label}: enter a number.`)
    .min(min, `${label}: at least ${min}.`)
    .max(max, `${label}: at most ${max}.`)
    .refine(hasTwoDecimals, `${label}: at most 2 decimals.`);

export const bandSchema = z.object({
  min_percent: twoDecimals("Min %", 0, 100),
  max_percent: twoDecimals("Max %", 0, 100),
  grade: z.string().trim().min(1, "Enter the grade.").max(10),
  grade_point: twoDecimals("Grade point", 0, 10),
  division: z.string().trim().min(1, "Enter the division.").max(30),
  remark: z
    .string()
    .trim()
    .max(60)
    .nullable()
    .default(null)
    .transform((value) => (value ? value : null)),
});

/** A full band table: each row valid, and the table contiguous from 0 to 100. */
export const bandsSchema = z
  .array(bandSchema)
  .min(1)
  .max(MAX_BANDS)
  .superRefine((bands, context) => {
    for (const problem of checkBands(bands)) {
      context.addIssue({ code: "custom", message: problem });
    }
  })
  .transform(sortBands);
