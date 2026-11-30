import type { Mark } from "../marking";
import type { AttendanceSection, AttendanceType, OfflinePack, StudentSheet } from "../schemas";
import type { QueuedRow } from "./queue";

// Read-only offline pack (Tier 2, D-022) turned into the shapes the marking page uses.

export const packSections = (pack: OfflinePack): AttendanceSection[] =>
  pack.sections.map((section) => ({
    section_id: section.section_id,
    class_id: section.class_id,
    class_name: section.class_name,
    section_name: section.section_name,
    is_class_teacher: true,
  }));

export const packTypes = (pack: OfflinePack): AttendanceType[] =>
  pack.types.map((type) => ({
    ...type,
    applies_to: "student",
    paid_fraction: 0,
    is_active: true,
    is_system: false,
  }));

/** How long an EMPTY pack is trusted before it is asked for again (perf phase 2). */
export const EMPTY_PACK_TTL_MS = 15 * 60_000;

/** Nothing to mark offline: no section, marks sheet or hostel (e.g. the Accountant). */
export const packIsEmpty = (pack: OfflinePack): boolean =>
  pack.sections.length === 0 && (pack.marks ?? []).length === 0 && (pack.hostels ?? []).length === 0;

/**
 * Must the app ask the server for the pack on start? Yes, unless the stored pack is
 * empty, of the same school day (`today`, the server's Nepal date) and younger than
 * 15 minutes. A pack with anything in it is always fetched again, as before, so a
 * teacher's or warden's offline sheets stay as fresh as they were. A pack dated in the
 * future (a wrong device clock) counts as old.
 */
export function packNeedsRefresh(stored: OfflinePack | null, now: number, todayAd: string): boolean {
  if (!stored || !packIsEmpty(stored) || stored.today !== todayAd) return true;
  const age = now - Date.parse(stored.generated_at);
  return !(Number.isFinite(age) && age >= -60_000 && age < EMPTY_PACK_TTL_MS);
}

/** Title of a confirmed student holiday on this day in the pack, or null. */
export function packHoliday(pack: OfflinePack, date: string): string | null {
  return (
    pack.holidays?.find((row) => row.start_date <= date && date <= row.end_date)?.title ?? null
  );
}

/** Today's roster of one own section, unmarked; null for another day or class. */
export function packSheet(pack: OfflinePack, sectionId: string, date: string): StudentSheet | null {
  if (date !== pack.today) return null;
  const section = pack.sections.find((row) => row.section_id === sectionId);
  if (!section) return null;
  return {
    section_id: section.section_id,
    class_id: section.class_id,
    date: pack.today,
    can_edit: true,
    day_off: null,
    // T5.4: the pack carries the student holidays, so no mark is queued on one (the
    // server would refuse it at sync). A pack made before T5.4 has none.
    holiday: packHoliday(pack, date),
    rows: section.students.map((student) => ({
      student_id: student.id,
      student_no: "",
      roll_no: student.roll_no,
      full_name: student.full_name,
      type_id: null,
      remark: null,
      source: null,
    })),
  };
}

/** Puts marks still waiting on the device over the loaded rows (same students only). */
export function overlayMarks<T extends Mark>(
  rows: readonly T[],
  waiting: readonly QueuedRow[],
): T[] {
  if (waiting.length === 0) return [...rows];
  const byId = new Map(waiting.map((row) => [row.id, row]));
  return rows.map((row) => {
    const mark = byId.get(row.id);
    return mark ? { ...row, typeId: mark.typeId, remark: mark.remark } : row;
  });
}
