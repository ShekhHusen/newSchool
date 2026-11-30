import { z } from "zod";
import { PASSWORD_MAX } from "./password-policy";

export const loginInputSchema = z.object({
  identifier: z.string().trim().min(1, "Enter your username or email.").max(320),
  password: z.string().min(1, "Enter your password.").max(200),
});

export const forgotPasswordInputSchema = z.object({
  identifier: z.string().trim().min(1, "Enter your username or email.").max(320),
});

export const changePasswordInputSchema = z
  .object({
    newPassword: z
      .string()
      .min(1, "Enter a new password.")
      .max(PASSWORD_MAX * 4),
    confirmPassword: z.string().min(1, "Type the new password again."),
  })
  .refine((value) => value.newPassword === value.confirmPassword, {
    path: ["confirmPassword"],
    message: "The two passwords are not the same.",
  });

const yearSchema = z
  .object({
    id: z.string(),
    label: z.string(),
    status: z.enum(["draft", "open", "closed"]),
    startDate: z.string(),
    endDate: z.string(),
  })
  .nullable();

/** Shape of public.get_me() (GET /me). */
export const meSchema = z.object({
  userId: z.string(),
  username: z.string(),
  fullName: z.string(),
  email: z.string().nullable(),
  mustChangePassword: z.boolean(),
  /** T7.4 (D-142): what the session still needs: "enroll" an authenticator or "verify" a code. */
  twoFactor: z.enum(["ok", "enroll", "verify"]).default("ok"),
  roles: z.array(z.enum(["owner", "manager", "accountant", "teacher"])),
  school: z.object({ id: z.string(), name: z.string() }),
  currentFiscalYear: yearSchema,
  currentAcademicYear: yearSchema,
  /** The school's stored settings (overrides only); read through resolveSettings(). */
  settings: z.record(z.string(), z.unknown()).default({}),
  /** T6.1: warden of at least one hostel (menu and page guard; the database checks reads). */
  isWarden: z.boolean().default(false),
  /** T6.5: named health room staff (menu only; the database checks every read and logs it). */
  isHealthStaff: z.boolean().default(false),
});

export type Me = z.infer<typeof meSchema>;
