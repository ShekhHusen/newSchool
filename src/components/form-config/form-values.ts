import {
  ADDRESS_PARTS,
  type ConfiguredField,
  type FieldValue,
} from "@/modules/form-config/field-config";

/** Body keys of a field: itself, or the five columns of an address. */
export const keysOfField = (field: Pick<ConfiguredField, "key" | "type">): readonly string[] =>
  field.type === "address" ? ADDRESS_PARTS : [field.key];

/** Form text values from a stored record (booleans as "true" / ""). */
export function formValuesFrom(
  fields: readonly ConfiguredField[],
  record: Record<string, unknown>,
): Record<string, string> {
  const values: Record<string, string> = {};
  for (const field of fields) {
    for (const key of keysOfField(field)) {
      const value = record[key];
      values[key] =
        value === null || value === undefined
          ? ""
          : value === true
            ? "true"
            : value === false
              ? ""
              : String(value);
    }
  }
  return values;
}

/**
 * API body from the form. New records send every visible field; edits send only what
 * changed. Hidden fields are never sent, so their stored data stays (D-045).
 */
export function bodyFrom(
  visible: readonly ConfiguredField[],
  values: Record<string, string>,
  original: Record<string, string> | null,
): Record<string, FieldValue> {
  const body: Record<string, FieldValue> = {};
  for (const field of visible) {
    for (const key of keysOfField(field)) {
      const value = values[key] ?? "";
      if (original && value === (original[key] ?? "")) continue;
      body[key] = field.type === "boolean" ? value === "true" : value;
    }
  }
  return body;
}
