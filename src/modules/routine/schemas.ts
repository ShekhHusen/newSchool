import { z } from "zod";

/** Class routine (T3.8, D-116). Weekday 0 = Sunday. */
export const WEEKDAY_LABELS = [
  "Sunday",
  "Monday",
  "Tuesday",
  "Wednesday",
  "Thursday",
  "Friday",
  "Saturday",
];
export const MAX_PERIODS = 12;

const time = z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/, "Use a time like 10:15.");

export const slotSchema = z
  .object({
    academic_year_id: z.uuid(),
    class_id: z.uuid(),
    section_id: z.uuid().nullable(),
    weekday: z.number().int().min(0).max(6),
    period_no: z.number().int().min(1).max(MAX_PERIODS),
    start_time: time,
    end_time: time,
    class_subject_id: z.uuid("Choose the subject."),
    teacher_employee_id: z.uuid().nullable(),
    room: z
      .string()
      .trim()
      .max(30)
      .nullable()
      .transform((value) => (value ? value : null)),
  })
  .refine((slot) => slot.end_time > slot.start_time, {
    message: "The end time must be after the start time.",
    path: ["end_time"],
  });

export const saveSlotSchema = z.object({
  id: z.uuid().nullable(),
  slot: slotSchema,
  confirmClash: z.boolean().default(false),
});

export const gridQuerySchema = z.object({
  yearId: z.uuid(),
  classId: z.uuid(),
  sectionId: z.uuid().optional(),
});

export type Slot = {
  id: string;
  weekday: number;
  period_no: number;
  start_time: string;
  end_time: string;
  class_subject_id: string;
  subject_name: string;
  subject_code: string;
  teacher_employee_id: string | null;
  teacher_name: string | null;
  room: string | null;
  clashes: number;
};

export type Clash = {
  kind: "teacher" | "room" | "class";
  id: string;
  class_name: string;
  section_name: string | null;
  period_no: number;
  start_time: string;
  end_time: string;
};

export const clashText = (clash: Clash) =>
  `${clash.kind === "teacher" ? "Same teacher" : clash.kind === "room" ? "Same room" : "Same class"}: ${
    clash.class_name
  }${clash.section_name ? ` ${clash.section_name}` : ""}, period ${clash.period_no} (${String(clash.start_time).slice(0, 5)}–${String(
    clash.end_time,
  ).slice(0, 5)})`;

/** Rows of the grid: at least 8 periods, more when a slot uses a later one. */
export const periodRows = (slots: readonly { period_no: number }[]) =>
  Array.from(
    { length: Math.max(8, ...slots.map((slot) => slot.period_no)) },
    (_, index) => index + 1,
  );

/** One slot of a teacher's week (C2, D-121): class and section instead of the teacher. */
export type TeacherSlot = {
  id: string;
  weekday: number;
  period_no: number;
  start_time: string;
  end_time: string;
  class_id: string;
  class_name: string;
  section_id: string | null;
  section_name: string | null;
  subject_name: string;
  subject_code: string;
  room: string | null;
  clashes: number;
};

export type TeacherWeek = { teacher: { id: string; full_name: string }; slots: TeacherSlot[] };

export const teacherWeekQuerySchema = z.object({
  yearId: z.uuid(),
  teacherId: z.uuid().optional(),
});

/** Common bell timings (C2, D-121): default start and end per period number. */
export type Bell = { period_no: number; start_time: string; end_time: string };

export const bellsSchema = z
  .object({
    bells: z
      .array(
        z.object({
          period_no: z.number().int().min(1).max(MAX_PERIODS),
          start_time: time,
          end_time: time,
        }),
      )
      .max(MAX_PERIODS),
  })
  .superRefine((body, ctx) => {
    const sorted = [...body.bells].sort((a, b) => a.period_no - b.period_no);
    sorted.forEach((bell, index) => {
      const at = body.bells.indexOf(bell);
      if (bell.end_time <= bell.start_time) {
        ctx.addIssue({
          code: "custom",
          path: ["bells", at, "end_time"],
          message: `Period ${bell.period_no}: the end time must be after the start time.`,
        });
      }
      const before = sorted[index - 1];
      if (before && before.period_no === bell.period_no) {
        ctx.addIssue({
          code: "custom",
          path: ["bells", at, "period_no"],
          message: `Period ${bell.period_no} is listed twice.`,
        });
      } else if (before && bell.start_time < before.end_time) {
        ctx.addIssue({
          code: "custom",
          path: ["bells", at, "start_time"],
          message: `Period ${bell.period_no} starts before period ${before.period_no} ends.`,
        });
      }
    });
  });

/** Default time of a new slot from the bell timings; empty when the period has none. */
export const bellTimeFor = (bells: readonly Bell[], period: number) => {
  const bell = bells.find((row) => row.period_no === period);
  return { start: bell?.start_time ?? "", end: bell?.end_time ?? "" };
};

/** Weekdays that have a slot (all seven when none has), for the one-page print. */
export const usedWeekdays = (slots: readonly { weekday: number }[]) => {
  const used = WEEKDAY_LABELS.map((_, day) => day).filter((day) =>
    slots.some((slot) => slot.weekday === day),
  );
  return used.length > 0 ? used : WEEKDAY_LABELS.map((_, day) => day);
};
