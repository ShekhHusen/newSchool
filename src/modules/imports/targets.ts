import type { ConfiguredField, ScreenConfig } from "@/modules/form-config/field-config";

export type ImportKind = "students" | "employees";

/** One importable column: a configured field, or a helper column resolved by name. */
export type ImportTarget = {
  key: string;
  label: string;
  required: boolean;
  field?: ConfiguredField;
};

/** Address travels as names in a file; municipality waits for the local-level list (D-080). */
const ADDRESS_TARGETS = (prefix: string, label: string): ImportTarget[] => [
  { key: `${prefix}province`, label: `${label} province`, required: false },
  { key: `${prefix}district`, label: `${label} district`, required: false },
  { key: `${prefix}ward_no`, label: `${label} ward no.`, required: false },
  { key: `${prefix}tole`, label: `${label} tole`, required: false },
];

/**
 * Columns a school can import, from its Configure settings (D-045): switched-off fields
 * are not offered and not in the template; photos are not importable. `hidden` removes
 * fields the importing role may not set (for example PAN and bank for a Manager, D-081).
 */
export function importTargets(
  kind: ImportKind,
  config: ScreenConfig,
  hidden: readonly string[] = [],
): ImportTarget[] {
  const targets: ImportTarget[] = [];
  for (const field of config.fields) {
    if (!field.enabled || field.type === "image" || hidden.includes(field.key)) continue;
    if (field.type === "address") {
      targets.push(...ADDRESS_TARGETS("", field.label));
      continue;
    }
    if (kind === "students" && field.key === "class_id") {
      targets.push({ key: "class", label: "Class", required: true });
      continue;
    }
    // D-149 (B4): roll numbers are given by Academics > Roll Numbers, never imported.
    if (kind === "students" && field.key === "roll_no") continue;
    if (kind === "students" && field.key === "section_id") {
      targets.push({ key: "section", label: "Section", required: false });
      continue;
    }
    targets.push({ key: field.key, label: field.label, required: field.required, field });
  }
  if (kind === "students") {
    targets.push(
      { key: "guardian_relation", label: "Guardian relation", required: false },
      { key: "guardian_name", label: "Guardian name", required: false },
      { key: "guardian_phone", label: "Guardian phone", required: false },
      { key: "guardian_email", label: "Guardian email", required: false },
    );
  }
  return targets;
}

const normal = (text: string) => text.toLowerCase().replace(/[^a-z0-9]/g, "");

/** A file column that holds roll numbers ("Roll", "Roll no.", "Roll number", "roll_no"…). */
export const isRollHeader = (header: string) => /^roll(no|num|number)?$/.test(normal(header));

export const ROLL_COLUMN_MESSAGE =
  "Roll numbers are not imported: the school gives them in Academics > Roll Numbers. Remove this column and check the file again.";

/** Matches file headers to targets by label or key, ignoring case, spaces and marks. */
export function autoMap(headers: readonly string[], targets: readonly ImportTarget[]) {
  const mapping: Record<string, number> = {};
  for (const target of targets) {
    const wanted = new Set([normal(target.label), normal(target.key)]);
    const index = headers.findIndex((header) => wanted.has(normal(header)));
    if (index >= 0) mapping[target.key] = index;
  }
  return mapping;
}
