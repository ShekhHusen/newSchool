import type { NextResponse } from "next/server";
import type { SupabaseClient } from "@supabase/supabase-js";
import { screenDef, type ScreenDef } from "@/config/form-fields";
import { validationError } from "@/lib/errors";
import type { Role } from "@/lib/roles";
import { createAdminSupabase } from "@/lib/supabase/admin";
import type { Database } from "@/lib/supabase/database.types";
import { AccountError } from "@/modules/accounts/account-service";
import { toAccountError } from "@/modules/accounts/server/accounts-db";
import { buildRecordSchema, type FieldValue } from "@/modules/form-config/field-config";
import { loadScreenConfig } from "@/modules/form-config/server/load-config";
import type { CertificatePrint, CertificateRow } from "../schemas";

type Actor = { userId: string; ip: string };
type Db = SupabaseClient<Database>;
type PgError = { code?: string; message: string };
const sentence = (text: string) => `${text.charAt(0).toUpperCase()}${text.slice(1)}.`;

function certificateError(error: PgError): Error {
  if (error.code === "42501") return new AccountError("forbidden", "Not allowed for your role.");
  if (error.code === "P0002") return new AccountError("not_found", sentence(error.message));
  if (error.code === "23514" || error.code === "23505")
    return new AccountError("conflict", sentence(error.message));
  return toAccountError(error);
}

/** Configure fields of the "certificates" screen (issue date + optional template fields). */
export async function parseCertificateFields(
  supabase: Db,
  roles: readonly Role[],
  body: Record<string, unknown>,
  extraKeys: readonly string[],
): Promise<
  { ok: true; values: Record<string, FieldValue> } | { ok: false; response: NextResponse }
> {
  const config = await loadScreenConfig(supabase, screenDef("certificates") as ScreenDef, roles);
  const rest = Object.fromEntries(Object.entries(body).filter(([key]) => !extraKeys.includes(key)));
  const parsed = buildRecordSchema(config.fields, { partial: false }).safeParse(rest);
  if (!parsed.success) return { ok: false, response: validationError(parsed.error) };
  return { ok: true, values: parsed.data };
}

const split = (values: Record<string, FieldValue>) => {
  const { issued_on: issuedOn, ...fields } = values;
  return {
    issuedOn: String(issuedOn),
    fields: Object.fromEntries(
      Object.entries(fields).filter(([, value]) => value !== null && value !== ""),
    ),
  };
};

export async function issueCharacter(
  actor: Actor,
  studentId: string,
  values: Record<string, FieldValue>,
) {
  const { issuedOn, fields } = split(values);
  const { data, error } = await createAdminSupabase().rpc("certificate_issue_character", {
    p_actor: actor.userId,
    p_student: studentId,
    p_issued_on: issuedOn,
    p_fields: fields,
    p_ip: actor.ip,
  });
  if (error) throw certificateError(error);
  return data as string;
}

export async function issueTc(
  actor: Actor,
  extra: {
    student_id: string;
    date_of_leaving: string;
    reason: string;
    confirm: string;
    issue_anyway: boolean;
  },
  values: Record<string, FieldValue>,
) {
  const { issuedOn, fields } = split(values);
  const { data, error } = await createAdminSupabase().rpc("certificate_issue_tc", {
    p_actor: actor.userId,
    p_student: extra.student_id,
    p_issued_on: issuedOn,
    p_date_of_leaving: extra.date_of_leaving,
    p_reason: extra.reason,
    p_confirm: extra.confirm,
    p_fields: fields,
    p_issue_anyway: extra.issue_anyway,
    p_ip: actor.ip,
  });
  if (error) throw certificateError(error);
  return data as string;
}

/** Outstanding dues of a student in paisa for the TC form (O/M); null for others. */
export async function tcDues(supabase: Db, studentId: string) {
  const { data, error } = await supabase.rpc("tc_dues", { p_student: studentId });
  if (error) throw new Error(`dues read failed: ${error.message}`);
  return data === null || data === undefined ? null : Number(data);
}

export async function voidCertificate(actor: Actor, id: string, reason: string) {
  const { error } = await createAdminSupabase().rpc("certificate_void", {
    p_actor: actor.userId,
    p_id: id,
    p_reason: reason,
    p_ip: actor.ip,
  });
  if (error) throw certificateError(error);
}

export async function certificateRegister(
  supabase: Db,
  query: { kind?: string; q?: string; offset: number; limit: number },
) {
  const { data, error } = await supabase.rpc("certificates_register", {
    p_kind: query.kind ?? null,
    p_q: query.q ?? null,
    p_offset: query.offset,
    p_limit: query.limit,
  });
  if (error) throw new Error(`certificate register failed: ${error.message}`);
  return data as { total: number; rows: CertificateRow[] } | null;
}

export async function printCertificate(supabase: Db, id: string) {
  const { data, error } = await supabase.rpc("certificate_print", { p_id: id });
  if (error) throw new Error(`certificate print failed: ${error.message}`);
  return data as CertificatePrint | null;
}
