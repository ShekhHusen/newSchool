import { formatBs, todayBs } from "@/lib/dates-bs";
import type { OfflineMarksSheet, OfflinePack } from "@/modules/attendance/schemas";
import type { QueuedMark } from "@/modules/attendance/offline/queue";
import { cellKey, type CellDraft, type CellValue, type MarksSheet } from "./schemas";

// Marks typed but not yet saved are kept in localStorage for the same user and sheet
// (D-112), so a reload, a crash or a lost tab does not lose them. Only ids, the
// component and the typed value are kept; no names.

type DraftStorage = Pick<Storage, "getItem" | "setItem" | "removeItem">;
const PREFIX = "sf-marks-draft:";

export const marksDraftKey = (userId: string, examSubjectId: string, sectionId: string | null) =>
  `${PREFIX}${userId}:${examSubjectId}:${sectionId ?? ""}`;

export function saveMarksDraft(
  storage: DraftStorage,
  key: string,
  cells: Record<string, CellDraft>,
) {
  try {
    if (Object.keys(cells).length === 0) storage.removeItem(key);
    else storage.setItem(key, JSON.stringify(cells));
  } catch {
    // Storage full or blocked: the draft is a convenience only.
  }
}

export function loadMarksDraft(storage: DraftStorage, key: string): Record<string, CellDraft> {
  try {
    const raw = storage.getItem(key);
    if (!raw) return {};
    const parsed: unknown = JSON.parse(raw);
    if (typeof parsed !== "object" || parsed === null) return {};
    const cells: Record<string, CellDraft> = {};
    for (const [cell, value] of Object.entries(parsed as Record<string, unknown>)) {
      const draft = value as Partial<CellDraft>;
      if (
        /^[0-9a-f-]{36}:[a-z]+$/.test(cell) &&
        typeof draft?.text === "string" &&
        typeof draft.absent === "boolean"
      ) {
        cells[cell] = { text: draft.text.slice(0, 10), absent: draft.absent };
      }
    }
    return cells;
  } catch {
    return {};
  }
}

/** Removes another user's marks drafts from this PC (shared computers). */
export function dropOtherMarksDrafts(storage: Storage, userId: string) {
  try {
    const stale: string[] = [];
    for (let index = 0; index < storage.length; index++) {
      const key = storage.key(index);
      if (key && key.startsWith(PREFIX) && !key.startsWith(`${PREFIX}${userId}:`)) stale.push(key);
    }
    for (const key of stale) storage.removeItem(key);
  } catch {
    // Blocked storage: nothing to clean.
  }
}

/**
 * A sheet built from the offline pack: all students and, when the pack carries the
 * snapshot (C3, D-121), the marks saved on the server when it was made. Without the
 * snapshot (an older pack) the rows have no marks and the grid shows the warning.
 */
export function sheetFromPack(
  pack: OfflinePack | null,
  examSubjectId: string,
  sectionId: string | null,
): MarksSheet | null {
  const sheet: OfflineMarksSheet | undefined = pack?.marks?.find(
    (row) => row.exam_subject_id === examSubjectId,
  );
  const section = sheet?.sections.find((row) => row.section_id === sectionId);
  if (!sheet || !section) return null;
  return {
    exam_subject_id: sheet.exam_subject_id,
    exam_id: sheet.exam_id,
    exam_name: sheet.exam_name,
    exam_status: "open",
    class_name: sheet.class_name,
    subject_name: sheet.subject_name,
    subject_code: "",
    section_id: section.section_id,
    section_name: section.section_name,
    status: section.status as MarksSheet["status"],
    is_owner: false,
    is_office: false,
    components: sheet.components.map((row) => ({
      component: row.component,
      full_marks: Number(row.full_marks),
      pass_marks: null,
    })),
    total: section.students.length,
    empty: 0,
    snapshot_at: sheet.marks_snapshot ? (pack?.generated_at ?? null) : null,
    rows: section.students.map((student) => ({
      student_id: student.id,
      full_name: student.full_name,
      roll_no: student.roll_no,
      marks: sheet.marks_snapshot ? snapshotMarks(student.marks) : {},
    })),
  };
}

const snapshotMarks = (
  marks: Record<string, { marks: number | string | null; absent: boolean }> | undefined,
): Record<string, CellValue> =>
  Object.fromEntries(
    Object.entries(marks ?? {}).map(([component, value]) => [
      component,
      { marks: value.marks === null ? null : Number(value.marks), absent: value.absent === true },
    ]),
  );

/**
 * True when a cell of a pack sheet holds a mark saved on the server (a number or Absent):
 * read-only offline, so a value typed offline never overwrites it by mistake.
 */
export function savedInSnapshot(sheet: MarksSheet, studentId: string, component: string) {
  if (!sheet.snapshot_at) return false;
  const value = sheet.rows.find((row) => row.student_id === studentId)?.marks[component];
  return Boolean(value && (value.absent || value.marks !== null));
}

/** Cells waiting in the queue, as typed drafts (shown over the server values). */
export const waitingAsDrafts = (cells: readonly QueuedMark[]): Record<string, CellDraft> =>
  Object.fromEntries(
    cells.map((cell) => [
      cellKey(cell.studentId, cell.component),
      { text: cell.marks === null ? "" : String(cell.marks), absent: cell.absent },
    ]),
  );

/** "D MMMM YYYY HH:MM" (BS, Kathmandu time) of the moment the pack was made. */
export function snapshotLabel(at: string): string {
  const when = new Date(at);
  if (Number.isNaN(when.getTime())) return "";
  const time = new Intl.DateTimeFormat("en-GB", {
    timeZone: "Asia/Kathmandu",
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
  }).format(when);
  return `${formatBs(todayBs(when), "D MMMM YYYY")} ${time}`;
}
