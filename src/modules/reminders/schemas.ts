import { z } from "zod";
import { adToBs, formatBs } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import type { Role } from "@/lib/roles";
import { isoDate } from "@/modules/attendance/schemas";

/** Collection reminders (T4.3, D-124): Owner, Manager and Accountant; Teacher never. */
export const REMINDER_USERS: readonly Role[] = ["owner", "manager", "accountant"];
/** The template is a money screen setting (D-045): Owner and Accountant. */
export const TEMPLATE_EDITORS: readonly Role[] = ["owner", "accountant"];

export const PLACEHOLDERS = [
  "{school}",
  "{student}",
  "{amount}",
  "{due_date}",
  "{contact}",
] as const;

const optionalId = z.preprocess((value) => (value === "" ? undefined : value), z.uuid().optional());

/** GET /collection-reminders filters (rupees in the URL, paisa to the database). */
export const outstandingQuerySchema = z.object({
  classId: optionalId,
  sectionId: optionalId,
  routeId: optionalId,
  minRupees: z.preprocess(
    (value) => (value === "" ? undefined : value),
    z.coerce.number().int().min(0).max(100_000_000).optional(),
  ),
  monthsOverdue: z.preprocess(
    (value) => (value === "" ? undefined : value),
    z.coerce.number().int().min(0).max(120).optional(),
  ),
  q: z.string().trim().max(100).optional(),
});

export const logBodySchema = z.object({
  studentId: z.uuid(),
  channel: z.enum(["whatsapp", "copy"]),
});

export const logQuerySchema = z.object({
  from: isoDate.optional(),
  to: isoDate.optional(),
  q: z.string().trim().max(100).optional(),
});

export const templateBodySchema = z.object({
  template: z
    .string()
    .max(1000, "At most 1000 characters.")
    .refine(
      (text) => text.trim() === "" || text.includes("{amount}"),
      "Keep {amount} in the text.",
    ),
});

export type ReminderContext = {
  school_name: string;
  school_phone: string | null;
  template: string;
  default_template: string;
  custom: boolean;
};

/** Only the fields of one student that the message may use. */
export type ReminderStudent = {
  full_name: string;
  due_paisa: number;
  due_date: string | null;
};

const showDate = (ad: string | null) => {
  if (!ad) return "the due date";
  try {
    return formatBs(adToBs(ad), "D MMMM YYYY");
  } catch {
    return ad;
  }
};

/**
 * The WhatsApp text for one student: the school's template filled with the school name,
 * this student's name, amount due and due date, and the school contact. Nothing else is
 * read, so the text can never hold another student's data.
 */
export function renderReminder(
  template: string,
  school: { name: string; phone: string | null },
  student: ReminderStudent,
): string {
  const values: Record<(typeof PLACEHOLDERS)[number], string> = {
    "{school}": school.name,
    "{student}": student.full_name,
    "{amount}": formatRs(student.due_paisa),
    "{due_date}": showDate(student.due_date),
    "{contact}": school.phone?.trim() || "the school office",
  };
  return PLACEHOLDERS.reduce((text, key) => text.split(key).join(values[key]), template);
}

/**
 * A Nepal mobile number in the international form WhatsApp needs (97798XXXXXXXX), or
 * null when the phone is not a mobile number (landline, too short, empty).
 */
export function whatsappNumber(phone: string | null | undefined): string | null {
  if (!phone) return null;
  let digits = phone.replace(/\D/g, "");
  if (digits.startsWith("00")) digits = digits.slice(2);
  if (digits.startsWith("977")) digits = digits.slice(3);
  return /^9[678]\d{8}$/.test(digits) ? `977${digits}` : null;
}

/** wa.me link with the text (opened only when the user clicks). */
export function whatsappLink(phone: string | null | undefined, text: string): string | null {
  const number = whatsappNumber(phone);
  return number ? `https://wa.me/${number}?text=${encodeURIComponent(text)}` : null;
}
