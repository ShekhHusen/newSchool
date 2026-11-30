import { z } from "zod";

/** Certificates (T3.7, D-115). */
export const CERTIFICATE_KINDS = [
  { value: "character", label: "Character certificate" },
  { value: "transfer", label: "Transfer certificate (TC)" },
] as const;
export const kindLabel = (kind: string) =>
  CERTIFICATE_KINDS.find((item) => item.value === kind)?.label ?? kind;

export const registerQuerySchema = z.object({
  kind: z.enum(["character", "transfer"]).optional(),
  q: z.string().trim().max(100).optional(),
});

const isoDate = z.string().regex(/^\d{4}-\d{2}-\d{2}$/, "Enter a valid date.");

/** TC parts that are not Configure fields. */
export const tcExtraSchema = z.object({
  student_id: z.uuid("Choose the student."),
  date_of_leaving: isoDate,
  reason: z.string().trim().min(3, "Give the reason (at least 3 characters).").max(300),
  confirm: z.string().trim().min(1, "Type the student number to confirm.").max(40),
  /** Dues outstanding: the Owner issues the TC anyway (audited). */
  issue_anyway: z.boolean().default(false),
});
export const characterExtraSchema = z.object({ student_id: z.uuid("Choose the student.") });
export const voidSchema = z.object({
  reason: z.string().trim().min(3, "Give a reason (at least 3 characters).").max(300),
});

export type CertificateRow = {
  id: string;
  kind: "character" | "transfer";
  certificate_no: string;
  issued_on: string;
  status: "issued" | "void";
  reason: string | null;
  void_reason: string | null;
  full_name: string;
  student_no: string;
  class_name: string;
  issued_by_name: string | null;
  prints: number;
  last_printed_at: string | null;
};

export type CertificatePrint = {
  id: string;
  kind: "character" | "transfer";
  certificate_no: string;
  issued_on: string;
  status: "issued" | "void";
  reason: string | null;
  print_no: number;
  snapshot: Record<string, string | number | null>;
  school: {
    name: string;
    address: string | null;
    phone: string | null;
    registration_no: string | null;
    school_code: string | null;
    principal_name: string | null;
    principal_designation: string | null;
  };
};
