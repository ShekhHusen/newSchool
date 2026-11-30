import type { FieldValue } from "@/modules/form-config/field-config";
import type { SupabaseClient } from "@supabase/supabase-js";
import { createAdminSupabase } from "@/lib/supabase/admin";
import type { Database } from "@/lib/supabase/database.types";
import { toAccountError } from "@/modules/accounts/server/accounts-db";
import type { SchoolProfile } from "../schemas";

const BUCKET = "school-assets";
const IMAGE_KEYS = ["logo_path", "stamp_path", "signature_path"] as const;
const COLUMNS =
  "id, name, address, registration_no, phone, email, website, principal_name, principal_designation, school_code, established_year, logo_path, stamp_path, signature_path";

/** The caller's school (RLS) with signed image URLs. */
export async function getSchool(supabase: SupabaseClient<Database>): Promise<SchoolProfile | null> {
  const { data, error } = await supabase.from("schools").select(COLUMNS).maybeSingle();
  if (error) throw new Error(`school read failed: ${error.message}`);
  if (!data) return null;
  return { ...data, imageUrls: await signedUrls(data) };
}

async function signedUrls(row: Record<(typeof IMAGE_KEYS)[number], string | null>) {
  const urls: SchoolProfile["imageUrls"] = {};
  const paths = IMAGE_KEYS.filter((key) => row[key]);
  if (paths.length === 0) return urls;
  const { data } = await createAdminSupabase()
    .storage.from(BUCKET)
    .createSignedUrls(
      paths.map((key) => row[key]!),
      3600,
    );
  paths.forEach((key, index) => {
    const url = data?.[index]?.signedUrl;
    if (url) urls[key] = url;
  });
  return urls;
}

/** Signed URL of the logo for the login page (no session yet). */
export async function loginLogoUrl(): Promise<string | null> {
  try {
    const admin = createAdminSupabase();
    const { data } = await admin
      .from("schools")
      .select("logo_path")
      .order("created_at")
      .limit(1)
      .maybeSingle();
    if (!data?.logo_path) return null;
    const signed = await admin.storage.from(BUCKET).createSignedUrl(data.logo_path, 3600);
    return signed.data?.signedUrl ?? null;
  } catch {
    return null;
  }
}

export async function saveSchoolProfile(
  actor: { userId: string; ip: string },
  values: Record<string, FieldValue>,
) {
  const { error } = await createAdminSupabase().rpc("save_school_profile", {
    p_actor: actor.userId,
    p_values: values,
    p_ip: actor.ip,
  });
  if (error) throw toAccountError(error);
}

/** One-time signed upload URL for a new image in the school's folder. */
export async function createImageUpload(path: string) {
  const { data, error } = await createAdminSupabase()
    .storage.from(BUCKET)
    .createSignedUploadUrl(path);
  if (error || !data) throw new Error(`upload url failed: ${error?.message ?? "no data"}`);
  return { path, signedUrl: data.signedUrl, token: data.token };
}
