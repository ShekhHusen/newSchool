import type { ApiErrorCode } from "@/lib/api-fetch";
import type { SyncConflict, SyncResult } from "../schemas";

// Offline queue (D-022, ARCHITECTURE §14, D-101, D-112): pure rules, no storage.
// Each item is one Save by one user: student attendance of one section and day, or the
// marks of one exam subject and section. Only ids and values are kept (names come
// from the offline pack).

export type QueueStatus = "pending" | "syncing" | "synced" | "conflict" | "failed";

export type QueuedRow = {
  id: string;
  typeId: string;
  remark: string | null;
  clientMarkedAt: string;
};

/** One cell of a marks sheet. `marks` null and not absent = clear the entry. */
export type QueuedMark = {
  studentId: string;
  component: string;
  marks: number | null;
  absent: boolean;
  clientMarkedAt: string;
};

export type MarksPayload = {
  examSubjectId: string;
  sectionId: string | null;
  /** Owner correction of locked marks. */
  reason: string | null;
  rows: QueuedMark[];
};

export type QueueItem = {
  batchId: string;
  userId: string;
  /** "night" (T6.2): a hostel's night roll call; sectionId = the hostel, typeId = the status. */
  kind: "students" | "marks" | "night";
  /** Attendance: the section. Marks: "examSubjectId:sectionId" (the merge key). Night: the hostel. */
  sectionId: string;
  /** "Class 5 A", shown on the Pending Sync screen. */
  label: string;
  date: string;
  rows: QueuedRow[];
  /** Only for kind "marks". */
  marks?: MarksPayload;
  /** D-148: the device that made the save (items queued before D-148 have none). */
  deviceId?: string;
  createdAt: number;
  status: QueueStatus;
  /** Sends tried so far (0 = never sent, so it may still be merged). */
  attempts: number;
  nextAttemptAt: number;
  error: string | null;
  applied: number;
  conflicts: SyncConflict[];
};

export type NewSave = Pick<
  QueueItem,
  "batchId" | "userId" | "kind" | "sectionId" | "label" | "date" | "rows" | "marks" | "deviceId"
>;

/** Merge key of a marks sheet in the queue. */
export const marksKey = (examSubjectId: string, sectionId: string | null) =>
  `${examSubjectId}:${sectionId ?? ""}`;

/** Later cells replace the same student and component; the rest are kept. */
export function mergeMarks(
  earlier: readonly QueuedMark[],
  later: readonly QueuedMark[],
): QueuedMark[] {
  const key = (row: QueuedMark) => `${row.studentId}:${row.component}`;
  const byKey = new Map(earlier.map((row) => [key(row), row]));
  for (const row of later) byKey.set(key(row), row);
  return Array.from(byKey.values());
}

const BASE_BACKOFF_MS = 5_000;
const MAX_BACKOFF_MS = 5 * 60_000;

/** Wait before the next try: 5 s, 10 s, 20 s … at most 5 minutes. */
export function backoffMs(attempts: number): number {
  return Math.min(MAX_BACKOFF_MS, BASE_BACKOFF_MS * 2 ** Math.max(0, attempts - 1));
}

const sameDay = (item: QueueItem, save: NewSave) =>
  item.userId === save.userId &&
  item.kind === save.kind &&
  item.sectionId === save.sectionId &&
  item.date === save.date;

/** Rows of `later` replace the same students in `earlier`; the rest are kept. */
export function mergeRows(earlier: readonly QueuedRow[], later: readonly QueuedRow[]): QueuedRow[] {
  const byId = new Map(earlier.map((row) => [row.id, row]));
  for (const row of later) byId.set(row.id, row);
  return Array.from(byId.values());
}

/**
 * Adds a save to the queue. A pending item of the same user, section and day that was
 * never sent takes the new rows (so the device sends one batch). `attempted` = the save
 * may already have reached the server (timeout): it keeps its own batchId and is not merged.
 */
export function enqueue(
  items: readonly QueueItem[],
  save: NewSave,
  now: number,
  attempted = false,
): QueueItem[] {
  if (!attempted) {
    const open = items.find(
      (item) => item.status === "pending" && item.attempts === 0 && sameDay(item, save),
    );
    if (open) {
      return items.map((item) =>
        item === open
          ? {
              ...item,
              rows: mergeRows(item.rows, save.rows),
              marks:
                item.marks && save.marks
                  ? {
                      ...save.marks,
                      rows: mergeMarks(item.marks.rows, save.marks.rows),
                    }
                  : item.marks,
              label: save.label,
              deviceId: item.deviceId ?? save.deviceId,
              nextAttemptAt: now,
            }
          : item,
      );
    }
  }
  const item: QueueItem = {
    ...save,
    createdAt: now,
    status: "pending",
    attempts: attempted ? 1 : 0,
    nextAttemptAt: now,
    error: null,
    applied: 0,
    conflicts: [],
  };
  return [...items, item];
}

/** Only the signed-in user's items: another user on the same PC never sees or syncs them. */
export const itemsOf = (items: readonly QueueItem[], userId: string) =>
  items.filter((item) => item.userId === userId);

/**
 * The next batch to send, or null. Strictly oldest first, one at a time (T7.2, D-140): when
 * the oldest waiting save is still in its backoff, nothing newer is sent before it. The
 * server applies a user's own marks whatever their age, so sending a newer save first would
 * let the older one overwrite it when it is retried.
 */
export function nextToSync(
  items: readonly QueueItem[],
  userId: string,
  now: number,
): QueueItem | null {
  const own = itemsOf(items, userId);
  if (own.some((item) => item.status === "syncing")) return null;
  const oldest = own
    .filter((item) => item.status === "pending")
    .sort((a, b) => a.createdAt - b.createdAt)[0];
  return oldest && oldest.nextAttemptAt <= now ? oldest : null;
}

/** When the oldest pending item becomes due (for the retry timer), or null (strict order). */
export function nextDueAt(items: readonly QueueItem[], userId: string): number | null {
  const oldest = itemsOf(items, userId)
    .filter((item) => item.status === "pending")
    .sort((a, b) => a.createdAt - b.createdAt)[0];
  return oldest ? oldest.nextAttemptAt : null;
}

export type SyncOutcome =
  | { kind: "ok"; result: SyncResult }
  | { kind: "retry"; message: string }
  | { kind: "rejected"; message: string }
  | { kind: "signed-out"; message: string };

/** How a failed send is handled: network trouble retries, a refusal stops. */
export function outcomeForError(code: ApiErrorCode, message: string): SyncOutcome {
  switch (code) {
    case "OFFLINE":
    case "TIMEOUT":
    case "NETWORK":
    case "INTERNAL":
    case "RATE_LIMITED":
      return { kind: "retry", message };
    case "UNAUTHENTICATED":
      return { kind: "signed-out", message };
    default:
      // 403 lost class, 409 locked day, 422 bad data: the server will not change its mind.
      return { kind: "rejected", message };
  }
}

/** The item after one send. */
export function afterSync(item: QueueItem, outcome: SyncOutcome, now: number): QueueItem {
  switch (outcome.kind) {
    case "ok": {
      const conflicts = outcome.result.conflicts ?? [];
      return {
        ...item,
        status: conflicts.length > 0 ? "conflict" : "synced",
        attempts: item.attempts + 1,
        error: null,
        applied: outcome.result.applied,
        conflicts,
      };
    }
    case "retry": {
      const attempts = item.attempts + 1;
      return {
        ...item,
        status: "pending",
        attempts,
        nextAttemptAt: now + backoffMs(attempts),
        error: outcome.message,
      };
    }
    case "signed-out":
      // Kept for the same user; sent again after signing in.
      return { ...item, status: "pending", attempts: item.attempts + 1, error: outcome.message };
    case "rejected":
      return { ...item, status: "failed", attempts: item.attempts + 1, error: outcome.message };
  }
}

/** A page closed during a send leaves "syncing": send it again (the server dedupes). */
export const resetStuck = (items: readonly QueueItem[]): QueueItem[] =>
  items.map((item) => (item.status === "syncing" ? { ...item, status: "pending" } : item));

/** Saves not on the server yet (the top-bar "N pending" and the logout warning). */
export const unsyncedCount = (items: readonly QueueItem[], userId: string) =>
  itemsOf(items, userId).filter(
    (item) => item.status === "pending" || item.status === "syncing" || item.status === "failed",
  ).length;

/** Items to drop on logout: everything finished (synced or conflict already shown). */
export const finishedIds = (items: readonly QueueItem[], userId: string) =>
  itemsOf(items, userId)
    .filter((item) => item.status === "synced" || item.status === "conflict")
    .map((item) => item.batchId);

/** Marks still waiting for this section and day, latest per student (shown on the roster). */
export function waitingMarks(
  items: readonly QueueItem[],
  userId: string,
  sectionId: string,
  date: string,
): QueuedRow[] {
  return itemsOf(items, userId)
    .filter(
      (item) =>
        item.kind !== "marks" &&
        item.sectionId === sectionId &&
        item.date === date &&
        (item.status === "pending" || item.status === "syncing"),
    )
    .sort((a, b) => a.createdAt - b.createdAt)
    .reduce<QueuedRow[]>((rows, item) => mergeRows(rows, item.rows), []);
}

/** Marks cells still waiting on the device for one sheet, latest per cell. */
export function waitingMarksCells(
  items: readonly QueueItem[],
  userId: string,
  examSubjectId: string,
  sectionId: string | null,
): QueuedMark[] {
  const key = marksKey(examSubjectId, sectionId);
  return itemsOf(items, userId)
    .filter(
      (item) =>
        item.kind === "marks" &&
        item.sectionId === key &&
        (item.status === "pending" || item.status === "syncing"),
    )
    .sort((a, b) => a.createdAt - b.createdAt)
    .reduce<QueuedMark[]>((rows, item) => mergeMarks(rows, item.marks?.rows ?? []), []);
}

/** What a request is built from (a queued item or a save about to be sent). */
export type RequestItem = Pick<
  QueueItem,
  "batchId" | "kind" | "sectionId" | "date" | "rows" | "marks" | "deviceId"
>;

/** D-148: the device id field of a request body (none for items queued before D-148). */
const deviceOf = (item: RequestItem): { deviceId?: string } =>
  item.deviceId ? { deviceId: item.deviceId } : {};

/** Endpoint and body of one item. */
export function requestFor(item: RequestItem): { url: string; body: unknown } {
  if (item.kind === "marks" && item.marks) {
    return {
      url: "/api/v1/marks/sheet",
      body: {
        batchId: item.batchId,
        examSubjectId: item.marks.examSubjectId,
        sectionId: item.marks.sectionId,
        reason: item.marks.reason,
        rows: item.marks.rows,
        ...deviceOf(item),
      },
    };
  }
  if (item.kind === "night") return { url: "/api/v1/hostel-night", body: nightRequestBody(item) };
  return { url: "/api/v1/attendance/students", body: requestBody(item) };
}

/**
 * D-148: endpoint and body of an online Save (sent straight away, not from the queue). The
 * same body without the device times: the server applies it whatever the other device
 * saved, and keeps the server time. When the send fails and the item is queued, the queue
 * sends it with its times (requestFor) and the offline rule judges it.
 */
export function liveRequestFor(item: RequestItem): { url: string; body: unknown } {
  const { url, body } = requestFor(item);
  const request = body as { rows: Record<string, unknown>[] };
  const rows = request.rows.map((row) =>
    item.kind === "marks"
      ? { ...row, clientMarkedAt: null }
      : Object.fromEntries(Object.entries(row).filter(([key]) => key !== "clientMarkedAt")),
  );
  return { url, body: { ...request, rows } };
}

/** PUT body of a night roll call item (T6.2): the hostel, the night and each status. */
export function nightRequestBody(item: RequestItem) {
  return {
    batchId: item.batchId,
    ...deviceOf(item),
    hostelId: item.sectionId,
    date: item.date,
    rows: item.rows.map((row) => ({
      studentId: row.id,
      status: row.typeId,
      remark: row.remark,
      clientMarkedAt: row.clientMarkedAt,
    })),
  };
}

/** How many values one item carries (Pending Sync screen). */
export const itemSize = (item: QueueItem) =>
  item.kind === "marks" ? (item.marks?.rows.length ?? 0) : item.rows.length;

/** PUT body for one item (API.md attendance rows). */
export function requestBody(item: RequestItem) {
  return {
    batchId: item.batchId,
    ...deviceOf(item),
    sectionId: item.sectionId,
    date: item.date,
    rows: item.rows.map((row) => ({
      studentId: row.id,
      typeId: row.typeId,
      remark: row.remark,
      clientMarkedAt: row.clientMarkedAt,
    })),
  };
}

/** Drops the offline pack when it belongs to someone else (shared PC). */
export const packFor = <T extends { user_id: string }>(
  pack: T | null | undefined,
  userId: string,
): T | null => (pack && pack.user_id === userId ? pack : null);
