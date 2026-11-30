import type { AttendanceType } from "./schemas";

/** One row on the marking screen (student or employee). */
export type Mark = { id: string; typeId: string | null; remark: string | null };

/** Mark all present (D-054): fills only the rows not marked yet; exceptions stay. */
export function fillUnmarked<T extends Mark>(rows: readonly T[], typeId: string): T[] {
  return rows.map((row) => (row.typeId ? row : { ...row, typeId, remark: null }));
}

/** Present closes with OK; any other type keeps the typed remark (D-054). */
export function applyStatus<T extends Mark>(
  rows: readonly T[],
  id: string,
  type: Pick<AttendanceType, "id" | "code">,
  remark: string,
): T[] {
  const kept = type.code === "P" ? null : remark.trim() || null;
  return rows.map((row) => (row.id === id ? { ...row, typeId: type.id, remark: kept } : row));
}

/** Count of rows per type id, plus the unmarked ones. */
export function countMarks(rows: readonly Mark[]): {
  byType: Record<string, number>;
  unmarked: number;
} {
  const byType: Record<string, number> = {};
  let unmarked = 0;
  for (const row of rows) {
    if (!row.typeId) unmarked += 1;
    else byType[row.typeId] = (byType[row.typeId] ?? 0) + 1;
  }
  return { byType, unmarked };
}

/** Rows that differ from what was loaded (only these need saving). */
export function changedMarks<T extends Mark>(rows: readonly T[], loaded: readonly Mark[]): T[] {
  const before = new Map(loaded.map((row) => [row.id, row]));
  return rows.filter((row) => {
    const old = before.get(row.id);
    return (
      row.typeId !== null && (old?.typeId !== row.typeId || (old?.remark ?? null) !== row.remark)
    );
  });
}

/** Label for the student popup: the one leave type reads "Leave" (D-054). */
export function studentLabel(type: Pick<AttendanceType, "name" | "is_leave">, leaveTypes: number) {
  return type.is_leave && leaveTypes === 1 ? "Leave" : type.name;
}
