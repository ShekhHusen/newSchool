import { z } from "zod";
import { isoDate } from "@/modules/attendance/schemas";
import { normalizeMobile } from "@/modules/sms/schemas";

/** Student / guardian portal (T5.3, D-130). English only, read-only. */
export const PORTAL_COOKIE = "sf_portal";

export const MESSAGES = {
  unavailable: "Portal is not available.",
  sent: "If this number is registered with the school, a 6-digit code has been sent by SMS. It is valid for 5 minutes.",
  invalid: "The code is wrong or has expired. Ask for a new code.",
  rateLimited: "Too many attempts. Wait 15 minutes and try again.",
  ended: "Your portal session has ended. Sign in again.",
  sectionOff: "The school does not show this part in the portal.",
} as const;

const schoolCode = z
  .string()
  .trim()
  .toLowerCase()
  .regex(/^[a-z0-9][a-z0-9-]{3,30}$/, "Open the portal link the school gave you.");

const mobile = z
  .string()
  .trim()
  .max(20)
  .refine((value) => normalizeMobile(value) !== null, "Enter a Nepal mobile number (98XXXXXXXX).");

export const otpRequestSchema = z.object({ school: schoolCode, phone: mobile });
export const otpVerifySchema = z.object({
  school: schoolCode,
  phone: mobile,
  code: z
    .string()
    .trim()
    .regex(/^\d{6}$/, "Enter the 6-digit code."),
});

export const attendanceQuerySchema = z.object({
  studentId: z.uuid(),
  bsYear: z.coerce.number().int().min(2000).max(2200),
  bsMonth: z.coerce.number().int().min(1).max(12),
});
export const childQuerySchema = z.object({
  studentId: z.preprocess((value) => (value === "" ? undefined : value), z.uuid().optional()),
});
export const eventsQuerySchema = z.object({ from: isoDate, to: isoDate });

/** Owner: Administration > Portal. */
export const portalSettingsSchema = z.object({
  enabled: z.boolean(),
  schoolCode: schoolCode,
  showAttendance: z.boolean(),
  showDues: z.boolean(),
  showResults: z.boolean(),
  sessionMinutes: z.coerce.number().int().min(10).max(120),
});

export type PortalChild = {
  student_id: string;
  full_name: string;
  student_no: string;
  class_name: string;
  section_name: string | null;
};
export type PortalMe = {
  school_name: string;
  phone_hint: string;
  expires_at: string;
  show: { attendance: boolean; dues: boolean; results: boolean };
  children: PortalChild[];
};
