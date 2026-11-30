import { z } from "zod";

/** New-year setup copy (T3.9b, D-118). Fees: Owner, Accountant. Academic: Owner, Manager. */
export const SECTIONS = [
  { value: "fee_structures", label: "Class fee structures", area: "fees" },
  { value: "fee_plans", label: "Students' fee plans ending with the year", area: "fees" },
  { value: "concessions", label: "Concessions ending with the year", area: "fees" },
  { value: "class_teachers", label: "Class teachers", area: "academic" },
  { value: "routine", label: "Class routine", area: "academic" },
  { value: "holidays", label: "Holidays (as drafts to confirm)", area: "academic" },
] as const;
export type Section = (typeof SECTIONS)[number]["value"];
const values = SECTIONS.map((item) => item.value) as [Section, ...Section[]];

export const sectionsFor = (roles: readonly string[]) =>
  SECTIONS.filter((item) =>
    item.area === "fees"
      ? roles.includes("owner") || roles.includes("accountant")
      : roles.includes("owner") || roles.includes("manager"),
  );

export const copySchema = z.object({
  fromId: z.uuid(),
  toId: z.uuid(),
  sections: z.array(z.enum(values)).min(1, "Choose what to copy.").max(values.length),
});

export const previewQuerySchema = z.object({
  fromId: z.uuid(),
  toId: z.uuid(),
  sections: z
    .string()
    .transform((text) => text.split(",").filter(Boolean))
    .pipe(z.array(z.enum(values)).min(1)),
});

export type Counts = Partial<Record<Section, number>>;
export type HolidayDraft = { id: string; title: string; start_date: string; end_date: string };
