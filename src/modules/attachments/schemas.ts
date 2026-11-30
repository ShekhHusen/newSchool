import { z } from "zod";

/** D-051: images or PDF, 2 MB per file, 3 files per record, private bucket. */
export const ATTACHMENT_TYPES = ["image/png", "image/jpeg", "application/pdf"] as const;
export const ATTACHMENT_MAX_BYTES = 2 * 1024 * 1024;
export const ATTACHMENTS_PER_RECORD = 3;
export const ATTACHMENT_BUCKET = "attachments";
/** Signed links are short-lived (D-051). */
export const ATTACHMENT_LINK_SECONDS = 300;

export const ownerTypeSchema = z.enum(["purchase", "voucher"], {
  message: "Attachments are for purchases and vouchers.",
});

export const uploadUrlSchema = z.object({
  ownerType: ownerTypeSchema,
  contentType: z.enum(ATTACHMENT_TYPES, { message: "Use a PNG, JPG or PDF file." }),
  size: z.number().int().min(1).max(ATTACHMENT_MAX_BYTES, "A file can be at most 2 MB."),
});

export const attachmentSchema = uploadUrlSchema.extend({
  ownerId: z.uuid(),
  path: z.string().min(10).max(300),
  fileName: z.string().trim().min(1).max(200),
});

export const listSchema = z.object({ ownerType: ownerTypeSchema, ownerId: z.uuid() });

const EXTENSIONS: Record<(typeof ATTACHMENT_TYPES)[number], string> = {
  "image/png": "png",
  "image/jpeg": "jpg",
  "application/pdf": "pdf",
};

/** Storage path inside the school's folder: `<school>/<ownerType>/<uuid>.<ext>`. */
export function attachmentPath(
  schoolId: string,
  ownerType: z.infer<typeof ownerTypeSchema>,
  contentType: (typeof ATTACHMENT_TYPES)[number],
  id: string,
): string {
  return `${schoolId}/${ownerType}/${id}.${EXTENSIONS[contentType]}`;
}
