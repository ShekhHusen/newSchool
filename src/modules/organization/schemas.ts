import { z } from "zod";

export type YearKind = "fiscal" | "academic";

export const yearRowSchema = z.object({
  id: z.string(),
  label_bs: z.string(),
  start_date: z.string(),
  end_date: z.string(),
  status: z.enum(["draft", "open", "closed"]),
});
export type YearRow = z.infer<typeof yearRowSchema>;

export const renameYearSchema = z.object({
  label: z.string().trim().min(1, "Enter a label.").max(20, "At most 20 characters."),
});

export const IMAGE_KINDS = ["logo", "stamp", "signature"] as const;
export type ImageKind = (typeof IMAGE_KINDS)[number];
export const IMAGE_MAX_BYTES = 2 * 1024 * 1024;

export const imageUploadSchema = z.object({
  kind: z.enum(IMAGE_KINDS),
  contentType: z.enum(["image/png", "image/jpeg"], { message: "Use a PNG or JPG image." }),
  size: z.number().int().min(1).max(IMAGE_MAX_BYTES, "The image must be 2 MB or smaller."),
});

/** Storage path for a new school image: always inside the school's own folder. */
export function imagePath(schoolId: string, kind: ImageKind, contentType: string, id: string) {
  return `${schoolId}/${kind}-${id}.${contentType === "image/png" ? "png" : "jpg"}`;
}

export type SchoolProfile = {
  id: string;
  name: string;
  address: string | null;
  registration_no: string | null;
  phone: string | null;
  email: string | null;
  website: string | null;
  principal_name: string | null;
  principal_designation: string | null;
  school_code: string | null;
  established_year?: string | null;
  logo_path: string | null;
  stamp_path: string | null;
  signature_path: string | null;
  /** Short-lived signed URLs for the images (1 hour). */
  imageUrls: Partial<Record<"logo_path" | "stamp_path" | "signature_path", string>>;
};

/** View year (D-038): the chosen year when it exists, else the one containing today. */
export function pickViewYear<T extends { id: string; start_date: string; end_date: string }>(
  years: readonly T[],
  chosenId: string | null | undefined,
  today: string,
): T | null {
  return (
    years.find((year) => year.id === chosenId) ??
    years.find((year) => year.start_date <= today && today <= year.end_date) ??
    null
  );
}

export const VIEW_YEAR_COOKIE = "sf_view_year";
