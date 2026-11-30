import { z } from "zod";

const isoDate = z.string().regex(/^\d{4}-\d{2}-\d{2}$/, "Enter a valid date.");

/** Deactivate: reason and date (FIELDS §18). Reactivate: date, reason optional. */
export const statusChangeSchema = z.object({
  reason: z.string().trim().max(300).default(""),
  date: isoDate,
});
export const deactivateSchema = statusChangeSchema.refine((value) => value.reason.length >= 3, {
  path: ["reason"],
  message: "Give a reason (at least 3 characters).",
});

export const linkLoginSchema = z.object({ userId: z.uuid().nullable() });

export const listQuerySchema = z.object({
  q: z.string().trim().max(100).optional(),
  status: z.enum(["active", "inactive"]).optional(),
  type: z.enum(["permanent", "contract", "part_time", "daily_wage"]).optional(),
});

export const photoUploadSchema = z.object({
  contentType: z.enum(["image/png", "image/jpeg"], { message: "Use a PNG or JPG image." }),
  size: z
    .number()
    .int()
    .min(1)
    .max(2 * 1024 * 1024, "The image must be 2 MB or smaller."),
});

export type EmployeeRow = {
  id: string;
  code: string;
  full_name: string;
  employment_type: "permanent" | "contract" | "part_time" | "daily_wage";
  designation: string;
  phone: string | null;
  joined_on: string;
  status: "active" | "inactive";
  status_reason: string | null;
  status_date: string | null;
  login_username?: string | null;
  photoUrl?: string | null;
  subjectsTaught?: { class: string; subject: string }[];
} & Record<string, unknown>;

/**
 * Fields only the Owner and Accountant (and the employee) may read, and only they may set
 * (D-081). The database enforces both; the form hides them from everyone else.
 */
export const PRIVATE_EMPLOYEE_FIELDS: readonly string[] = [
  "pan_or_citizenship_no",
  "bank_name",
  "bank_account_no",
  "bank_account_name",
  "ssf_pf_no",
];

/** Columns every reader keeps besides the visible Configure fields. */
export const ALWAYS_KEEP = [
  "id",
  "status",
  "status_reason",
  "status_date",
  "login_username",
  "photoUrl",
  "subjectsTaught",
];
