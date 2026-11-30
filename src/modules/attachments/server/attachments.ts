import type { SupabaseClient } from "@supabase/supabase-js";
import { createAdminSupabase } from "@/lib/supabase/admin";
import { reader } from "@/modules/money/server/money";
import { ATTACHMENT_BUCKET, ATTACHMENT_LINK_SECONDS } from "../schemas";

export type AttachmentRow = {
  id: string;
  file_name: string;
  content_type: string;
  size_bytes: number;
  path: string;
  created_at: string;
  url: string | null;
};

const storage = () => (createAdminSupabase() as unknown as SupabaseClient).storage;

/** One-time signed upload URL for a path the server chose (inside the school folder). */
export async function createUpload(path: string) {
  const { data, error } = await storage().from(ATTACHMENT_BUCKET).createSignedUploadUrl(path);
  if (error || !data) throw new Error(`upload url failed: ${error?.message ?? "no data"}`);
  return { path, signedUrl: data.signedUrl, token: data.token };
}

/** A record's files (RLS: O/M/A of the school) with short-lived signed links. */
export async function listAttachments(
  ownerType: string,
  ownerId: string,
): Promise<AttachmentRow[]> {
  const { data, error } = await (
    await reader()
  )
    .from("attachments")
    .select("id, file_name, content_type, size_bytes, path, created_at")
    .eq("owner_type", ownerType)
    .eq("owner_id", ownerId)
    .order("created_at")
    .limit(10);
  if (error) throw new Error(`attachments read failed: ${error.message}`);
  const rows = (data ?? []) as Omit<AttachmentRow, "url">[];
  if (rows.length === 0) return [];
  const { data: signed } = await storage()
    .from(ATTACHMENT_BUCKET)
    .createSignedUrls(
      rows.map((row) => row.path),
      ATTACHMENT_LINK_SECONDS,
    );
  return rows.map((row, index) => ({ ...row, url: signed?.[index]?.signedUrl ?? null }));
}
