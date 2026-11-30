import { z } from "zod";

/**
 * Symbol number pattern (GRADING §6, D-107), built from tokens in Number Series.
 * Numbers are generated per student per exam in T3.3; this file validates a pattern
 * and formats a preview from sample values.
 */
export const symbolTokenSchema = z.discriminatedUnion("type", [
  z.object({ type: z.literal("year") }).strict(),
  z.object({ type: z.literal("month") }).strict(),
  z.object({ type: z.literal("day") }).strict(),
  z.object({ type: z.literal("class_code") }).strict(),
  z.object({ type: z.literal("roll"), digits: z.number().int().min(1).max(6) }).strict(),
  z.object({ type: z.literal("serial"), digits: z.number().int().min(1).max(6) }).strict(),
  z
    .object({
      type: z.literal("text"),
      value: z
        .string()
        .regex(/^[A-Za-z0-9/-]{1,10}$/, "Fixed text: 1 to 10 letters, digits, - or /."),
    })
    .strict(),
]);
export type SymbolToken = z.infer<typeof symbolTokenSchema>;

export const symbolPatternSchema = z
  .array(symbolTokenSchema)
  .min(1, "Add at least one part.")
  .max(10, "Use at most 10 parts.")
  .refine(
    (tokens) => tokens.some((token) => token.type === "roll" || token.type === "serial"),
    "The pattern needs a roll number or a running serial so numbers are unique.",
  );

export const DEFAULT_SYMBOL_PATTERN: SymbolToken[] = [
  { type: "year" },
  { type: "month" },
  { type: "day" },
  { type: "class_code" },
  { type: "roll", digits: 3 },
];

export const TOKEN_LABEL: Record<SymbolToken["type"], string> = {
  year: "Academic year (last 3 digits)",
  month: "Exam start month (2)",
  day: "Exam start day (2)",
  class_code: "Class code (2)",
  roll: "Roll number",
  serial: "Running serial",
  text: "Fixed text",
};

export type SymbolSample = {
  /** BS academic year, e.g. 2083. */
  yearBs: number;
  /** BS month and day of the exam start. */
  month: number;
  day: number;
  classCode: string;
  roll: number;
  serial: number;
};

const pad = (value: number, digits: number) => String(value).padStart(digits, "0").slice(-digits);

/** The symbol number for one student from the pattern and the sample values. */
export function formatSymbolNo(pattern: readonly SymbolToken[], sample: SymbolSample): string {
  return pattern
    .map((token) => {
      switch (token.type) {
        case "year":
          return pad(sample.yearBs, 3);
        case "month":
          return pad(sample.month, 2);
        case "day":
          return pad(sample.day, 2);
        case "class_code":
          return sample.classCode.padStart(2, "0").slice(-2);
        case "roll":
          return pad(sample.roll, token.digits);
        case "serial":
          return pad(sample.serial, token.digits);
        case "text":
          return token.value;
      }
    })
    .join("");
}
