import { z } from "zod";
import type { FieldValue, ScreenConfig } from "@/modules/form-config/field-config";
import { buildRecordSchema } from "@/modules/form-config/field-config";
import { guardianIdSchema, rupeesToPaisa } from "../schemas";

type Parsed =
  | {
      ok: true;
      values: Record<string, FieldValue>;
      guardians: Record<string, FieldValue>[] | null;
    }
  | { ok: false; error: z.ZodError };

const uuidOrEmpty = z.union([z.uuid("Choose from the list."), z.literal(""), z.null()]);

/**
 * Admission / edit body: `{ ...student fields, guardians?: [...] }`. Student fields follow
 * the school's Configure settings (hidden ones refused); each guardian row follows the
 * guardian settings and may carry its `id`. The opening balance arrives in rupees and
 * leaves as `opening_balance_paisa`. `roll_no` is dropped (set on Roll Numbers only).
 */
export function parseStudentBody(
  raw: unknown,
  student: ScreenConfig,
  guardian: ScreenConfig,
  options: { partial: boolean },
): Parsed {
  const body = (raw && typeof raw === "object" ? raw : {}) as Record<string, unknown>;
  // `transport` is not a student column: parseStudentTransport reads it (T4.2).
  const { guardians: rawGuardians, transport: _transport, ...rest } = body;
  void _transport;
  const parsed = buildRecordSchema(student.fields, options).safeParse(rest);
  if (!parsed.success) return { ok: false, error: parsed.error };
  const refs = z
    .object({ class_id: uuidOrEmpty.optional(), section_id: uuidOrEmpty.optional() })
    .safeParse({ class_id: rest.class_id, section_id: rest.section_id });
  if (!refs.success) return { ok: false, error: refs.error };

  const values: Record<string, FieldValue> = { ...parsed.data };
  // The roll is set only in Academics > Roll Numbers (one source of truth, T3.3);
  // a roll in the admission or edit body is ignored, so the stored roll stays.
  delete values.roll_no;
  delete values.transport;
  if ("opening_balance" in values) {
    const rupees = values.opening_balance;
    delete values.opening_balance;
    values.opening_balance_paisa = typeof rupees === "number" ? rupeesToPaisa(rupees) : 0;
  }

  let guardians: Record<string, FieldValue>[] | null = null;
  if (rawGuardians !== undefined) {
    const list = z.array(z.record(z.string(), z.unknown())).max(6, "At most 6 guardians.");
    const rows = list.safeParse(rawGuardians);
    if (!rows.success) return { ok: false, error: rows.error };
    const rowSchema = buildRecordSchema(guardian.fields, { partial: false });
    guardians = [];
    for (const [index, row] of rows.data.entries()) {
      const { id, ...fields } = row;
      const idCheck = guardianIdSchema.safeParse(id);
      const one = rowSchema.safeParse(fields);
      if (!one.success || !idCheck.success) {
        const issues = (one.error?.issues ?? idCheck.error?.issues ?? []).map((issue) => ({
          ...issue,
          path: ["guardians", index, ...issue.path],
        }));
        return { ok: false, error: new z.ZodError(issues) };
      }
      guardians.push({ ...(idCheck.data ? { id: idCheck.data } : {}), ...one.data });
    }
  }
  return { ok: true, values, guardians };
}
