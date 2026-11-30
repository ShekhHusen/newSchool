import { renderReminder, type ReminderContext, type ReminderStudent } from "../schemas";
import { read } from "./db";

export const NO_STORE = { "Cache-Control": "no-store" };

/** School name, contact and template for the signed-in user's school (O/M/A). */
export const reminderContext = () => read<ReminderContext>("reminder_context");

/** The message for one student, built only from that student's own fields. */
export const messageFor = (context: ReminderContext, student: ReminderStudent) =>
  renderReminder(
    context.template,
    { name: context.school_name, phone: context.school_phone },
    student,
  );
