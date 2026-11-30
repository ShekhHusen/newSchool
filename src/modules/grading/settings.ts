import { z } from "zod";
import { bandsSchema, type Band } from "./bands";
import { DEFAULT_SYMBOL_PATTERN, type SymbolToken } from "./symbol";

/** Settings > Academics (GRADING.md §1). Owner and Manager change them. */
export const EXTRA_COMPONENTS = [
  { value: "discipline", label: "Discipline" },
  { value: "homework", label: "Homework" },
  { value: "attendance", label: "Attendance" },
  { value: "handwriting", label: "Handwriting" },
  { value: "presentation", label: "Presentation" },
] as const;
export type ExtraComponent = (typeof EXTRA_COMPONENTS)[number]["value"];

/** Every marks component, in print order (GRADING §3 rule 2). */
export const COMPONENTS = [
  { value: "theory", label: "Theory" },
  { value: "practical", label: "Practical" },
  { value: "internal", label: "Internal" },
  ...EXTRA_COMPONENTS,
] as const;
export type Component = (typeof COMPONENTS)[number]["value"];
export const BASE_COMPONENTS: readonly Component[] = ["theory", "practical", "internal"];

export const componentLabel = (value: string) =>
  COMPONENTS.find((item) => item.value === value)?.label ?? value;

type Choice = { value: string; label: string };
export type GradingSettingDef =
  | { key: string; label: string; help: string; kind: "choice"; options: readonly Choice[] }
  | { key: string; label: string; help: string; kind: "boolean" }
  | { key: string; label: string; help: string; kind: "components" };

export const GRADING_SETTINGS = [
  {
    key: "result_display",
    label: "Result shows",
    help: "What the marksheet and result lists show.",
    kind: "choice",
    options: [
      { value: "percentage", label: "Percentage and division" },
      { value: "grade", label: "Grade and CGPA" },
      { value: "both", label: "Both" },
    ],
  },
  {
    key: "overall_grade_from",
    label: "Overall grade from",
    help: "CGPA: the band with the highest grade point not above the CGPA.",
    kind: "choice",
    options: [
      { value: "cgpa", label: "CGPA" },
      { value: "percentage", label: "Overall percentage" },
    ],
  },
  {
    key: "combine_theory_practical",
    label: "Combine theory and practical for pass",
    help: "Off: each component must reach its own pass marks. On: theory + practical together.",
    kind: "boolean",
  },
  {
    key: "rank_scope",
    label: "Rank scope",
    help: "Rank within the whole class or within each section.",
    kind: "choice",
    options: [
      { value: "class", label: "Class (all sections)" },
      { value: "section", label: "Section" },
    ],
  },
  {
    key: "rank_order",
    label: "Rank order",
    help: "Equal percentages share a rank; the next rank is skipped.",
    kind: "choice",
    options: [
      { value: "pass_fail_absent", label: "Pass, then Fail, then Absent" },
      { value: "sat_together", label: "Pass and Fail together, then Absent" },
      { value: "everyone", label: "Everyone together" },
    ],
  },
  {
    key: "yearly_mode",
    label: "Yearly result",
    help: "With weightage uses each exam's weightage, normalised to 100.",
    kind: "choice",
    options: [
      { value: "terminal_only", label: "Terminal-wise only" },
      { value: "weighted", label: "Yearly with weightage" },
      { value: "unweighted", label: "Yearly without weightage" },
    ],
  },
  {
    key: "attendance_box",
    label: "Attendance box on marksheet",
    help: "Automatic counts from attendance records.",
    kind: "choice",
    options: [
      { value: "automatic", label: "Automatic" },
      { value: "entered", label: "Entered by class teacher" },
      { value: "hidden", label: "Hidden" },
    ],
  },
  {
    key: "marksheet_show_rank",
    label: "Show rank on the marksheet",
    help: "When off, the rank is left out of the printed result box.",
    kind: "boolean",
  },
  {
    key: "marksheet_show_symbol",
    label: "Show symbol number on the marksheet",
    help: "When off, the symbol number is left out of the printed marksheet.",
    kind: "boolean",
  },
  {
    key: "extra_components",
    label: "Extra marks components",
    help: "Switched-on components can be added to a subject and count toward its total.",
    kind: "components",
  },
] as const satisfies readonly GradingSettingDef[];

export type GradingSettings = {
  result_display: "percentage" | "grade" | "both";
  overall_grade_from: "cgpa" | "percentage";
  combine_theory_practical: boolean;
  rank_scope: "class" | "section";
  rank_order: "pass_fail_absent" | "sat_together" | "everyone";
  yearly_mode: "terminal_only" | "weighted" | "unweighted";
  attendance_box: "automatic" | "entered" | "hidden";
  extra_components: ExtraComponent[];
  marksheet_show_rank: boolean;
  marksheet_show_symbol: boolean;
};

export { DEFAULT_SYMBOL_PATTERN };

export const DEFAULT_GRADING_SETTINGS: GradingSettings = {
  result_display: "both",
  overall_grade_from: "cgpa",
  combine_theory_practical: false,
  rank_scope: "class",
  rank_order: "pass_fail_absent",
  yearly_mode: "weighted",
  attendance_box: "automatic",
  extra_components: [],
  marksheet_show_rank: true,
  marksheet_show_symbol: true,
};

export type GradingConfig = {
  settings: GradingSettings;
  bands: Band[];
  bands_are_default: boolean;
  settings_are_default: boolean;
  symbol_pattern: SymbolToken[];
};

const extraValues = EXTRA_COMPONENTS.map((item) => item.value) as [
  ExtraComponent,
  ...ExtraComponent[],
];

export const gradingSettingsSchema = z.object({
  result_display: z.enum(["percentage", "grade", "both"]),
  overall_grade_from: z.enum(["cgpa", "percentage"]),
  combine_theory_practical: z.boolean(),
  rank_scope: z.enum(["class", "section"]),
  rank_order: z.enum(["pass_fail_absent", "sat_together", "everyone"]),
  yearly_mode: z.enum(["terminal_only", "weighted", "unweighted"]),
  attendance_box: z.enum(["automatic", "entered", "hidden"]),
  extra_components: z
    .array(z.enum(extraValues))
    .max(5)
    .transform((list) => extraValues.filter((value) => list.includes(value))),
  marksheet_show_rank: z.boolean(),
  marksheet_show_symbol: z.boolean(),
});

/** PUT /grading: either part may be left out; both are validated in full. */
export const saveGradingSchema = z
  .object({
    settings: gradingSettingsSchema.optional(),
    bands: bandsSchema.optional(),
  })
  .refine((body) => body.settings || body.bands, "Nothing to save.");
