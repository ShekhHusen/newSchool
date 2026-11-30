import { z } from "zod";
import type { FieldDef, ScreenDef } from "@/config/form-fields";

/** A stored override (form_field_settings row). */
export type FieldOverride = { key: string; enabled: boolean; required: boolean };

/** One field as a form, list and validator use it after the school's settings. */
export type ConfiguredField = Pick<
  FieldDef,
  "key" | "label" | "type" | "core" | "maxLength" | "options" | "min" | "max" | "decimals"
> & {
  enabled: boolean;
  required: boolean;
};

export type ScreenConfig = {
  screen: string;
  label: string;
  canConfigure: boolean;
  fields: ConfiguredField[];
};

/**
 * Registry + school overrides (ARCHITECTURE §20). Core fields are always on with the
 * registry's required flag; optional fields default on and not required. Overrides for
 * keys the registry no longer has, or for core fields, are ignored.
 */
export function mergeFields(
  screen: ScreenDef,
  overrides: readonly FieldOverride[],
): ConfiguredField[] {
  const byKey = new Map(overrides.map((row) => [row.key, row]));
  return screen.fields.map((field) => {
    const base = {
      key: field.key,
      label: field.label,
      type: field.type,
      core: field.core,
      maxLength: field.maxLength,
      ...(field.options ? { options: field.options } : {}),
      ...(field.type === "number"
        ? { min: field.min, max: field.max, decimals: field.decimals ?? 0 }
        : {}),
    };
    if (field.core) return { ...base, enabled: true, required: field.required ?? false };
    const override = byKey.get(field.key);
    const enabled = override?.enabled ?? true;
    return { ...base, enabled, required: enabled && (override?.required ?? false) };
  });
}

/** The address field travels as these five columns (T1.6). */
export const ADDRESS_PARTS = [
  "province_id",
  "district_id",
  "municipality_id",
  "ward_no",
  "tole",
] as const;

/** Stored or sent value of one field. */
export type FieldValue = string | number | boolean | null;

/** Body/column keys of a field: itself, or its parts for an address. */
const keysOf = (field: Pick<ConfiguredField, "key" | "type">): readonly string[] =>
  field.type === "address" ? ADDRESS_PARTS : [field.key];

export const enabledKeys = (fields: readonly ConfiguredField[]) =>
  fields.filter((field) => field.enabled).flatMap((field) => keysOf(field));

/** Keeps only the visible fields of a stored record (lists, prints, API reads). */
export function visibleValues<T extends Record<string, unknown>>(
  record: T,
  fields: readonly ConfiguredField[],
  alwaysKeep: readonly string[] = ["id"],
): Partial<T> {
  const keep = new Set([...alwaysKeep, ...enabledKeys(fields)]);
  return Object.fromEntries(Object.entries(record).filter(([key]) => keep.has(key))) as Partial<T>;
}

/** A whole number or decimal field; "" means no value. */
function numberSchema(
  label: string,
  limits: { min: number; max: number; decimals: number },
  required: boolean,
) {
  const step = 10 ** limits.decimals;
  const schema = z
    .union([z.number(), z.string().trim(), z.null()])
    .transform((value, context) => {
      if (value === null || value === "") return null;
      const number = typeof value === "number" ? value : Number(value);
      if (!Number.isFinite(number)) {
        context.addIssue({ code: "custom", message: `${label}: enter a number.` });
        return z.NEVER;
      }
      return number;
    })
    .refine((value) => value === null || (value >= limits.min && value <= limits.max), {
      message: `${label}: ${limits.min} to ${limits.max}.`,
    })
    .refine((value) => value === null || Math.abs(Math.round(value * step) - value * step) < 1e-9, {
      message:
        limits.decimals === 0
          ? `${label}: use a whole number.`
          : `${label}: at most ${limits.decimals} decimals.`,
    });
  return required
    ? schema.refine((value) => value !== null, { message: `${label} is required.` })
    : schema.optional();
}

/** Schemas of the five address columns; a required address needs province to municipality. */
function addressSchemas(field: ConfiguredField): Record<string, z.ZodType> {
  const part = (label: string, max: number) =>
    numberSchema(`${field.label}: ${label}`, { min: 1, max, decimals: 0 }, field.required);
  return {
    province_id: part("province", 7),
    district_id: part("district", 77),
    municipality_id: part("municipality", 9999),
    ward_no: numberSchema(`${field.label}: ward`, { min: 1, max: 35, decimals: 0 }, false),
    tole: z
      .union([z.string().trim().max(100, `${field.label}: tole at most 100 characters.`), z.null()])
      .transform((value) => (value ? value : null))
      .optional(),
  };
}

function valueSchema(field: ConfiguredField): z.ZodType {
  const label = field.label;
  if (field.type === "number") {
    return numberSchema(
      label,
      { min: field.min ?? 0, max: field.max ?? 999999, decimals: field.decimals ?? 0 },
      field.required,
    );
  }
  if (field.type === "boolean") {
    const schema = z.union([z.boolean(), z.null()]);
    return field.required
      ? schema.refine((value) => value !== null, { message: `${label} is required.` })
      : schema.optional();
  }
  let text = z
    .string()
    .trim()
    .max(field.maxLength, `${label}: at most ${field.maxLength} characters.`);
  if (field.type === "email") {
    text = text.refine((value) => value === "" || z.email().safeParse(value).success, {
      message: `${label}: enter a valid email.`,
    });
  }
  if (field.type === "url") {
    text = text.refine((value) => value === "" || /^https?:\/\/[^\s]+\.[^\s]+$/.test(value), {
      message: `${label}: start with http:// or https://.`,
    });
  }
  if (field.type === "phone") {
    text = text.refine((value) => value === "" || /^[0-9+\-\s()]{6,20}$/.test(value), {
      message: `${label}: use digits, spaces, + or -.`,
    });
  }
  if (field.type === "date") {
    text = text.refine(
      (value) =>
        value === "" ||
        (/^\d{4}-\d{2}-\d{2}$/.test(value) &&
          new Date(`${value}T00:00:00Z`).toISOString().startsWith(value)),
      { message: `${label}: enter a valid date.` },
    );
  }
  if (field.type === "checklist") {
    const allowed = (field.options ?? []).map((option) => option.value);
    text = text.refine(
      (value) => value === "" || value.split(",").every((item) => allowed.includes(item)),
      { message: `${label}: choose from the list.` },
    );
  }
  if (field.type === "select") {
    const allowed = (field.options ?? []).map((option) => option.value);
    text = text.refine((value) => value === "" || allowed.includes(value), {
      message: `${label}: choose one of the options.`,
    });
  }
  // Empty text means "no value"; required fields must have one.
  const normalized = text.transform((value) => (value === "" ? null : value));
  if (field.required) {
    return normalized.refine((value) => value !== null, { message: `${label} is required.` });
  }
  return normalized.nullable().optional();
}

/**
 * Server validator for a create or update (ARCHITECTURE §20): only enabled fields are
 * accepted, a switched-off field in the body is refused, required fields must be
 * filled. On `partial` (edit) missing fields are left unchanged, so hidden data is kept.
 */
export function buildRecordSchema(
  fields: readonly ConfiguredField[],
  options: { partial: boolean },
) {
  const shape: Record<string, z.ZodType> = {};
  for (const field of fields) {
    if (!field.enabled) continue;
    const schemas =
      field.type === "address" ? addressSchemas(field) : { [field.key]: valueSchema(field) };
    for (const [key, schema] of Object.entries(schemas)) {
      shape[key] = options.partial ? schema.optional() : schema;
    }
  }
  const hidden = fields.filter((field) => !field.enabled);
  return z
    .looseObject(shape)
    .superRefine((value, context) => {
      for (const field of hidden) {
        for (const key of keysOf(field)) {
          if (key in value) {
            context.addIssue({
              code: "custom",
              path: [key],
              message: `${field.label} is switched off for this school.`,
            });
          }
        }
      }
      const known = new Set(fields.flatMap((field) => keysOf(field)));
      for (const key of Object.keys(value)) {
        if (!known.has(key)) {
          context.addIssue({ code: "custom", path: [key], message: "Unknown field." });
        }
      }
    })
    .transform((value) => {
      const allowed = new Set(enabledKeys(fields));
      return Object.fromEntries(
        Object.entries(value).filter(([key, item]) => allowed.has(key) && item !== undefined),
      ) as Record<string, FieldValue>;
    });
}

/** PUT /form-config/:screen body: optional fields only, each with enabled and required. */
export function buildSettingsSchema(screen: ScreenDef) {
  const optionalKeys = screen.fields.filter((field) => !field.core).map((field) => field.key);
  return z.object({
    fields: z
      .array(
        z.object({
          key: z.string().refine((key) => optionalKeys.includes(key), {
            message: "Not an optional field of this screen (core fields are locked).",
          }),
          enabled: z.boolean(),
          required: z.boolean(),
        }),
      )
      .min(1, "Send at least one field.")
      .max(optionalKeys.length)
      .refine((rows) => new Set(rows.map((row) => row.key)).size === rows.length, {
        message: "Each field only once.",
      })
      .transform((rows) => rows.map((row) => ({ ...row, required: row.enabled && row.required }))),
  });
}
