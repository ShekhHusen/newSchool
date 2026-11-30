import { describe, expect, it } from "vitest";
import {
  afterSync,
  enqueue,
  nextToSync,
  outcomeForError,
  requestFor,
  waitingMarks,
  type QueueItem,
  type SyncOutcome,
} from "../offline/queue";
import type { SyncResult } from "../schemas";

/*
 * T7.2 (D-140) "a day of queued attendance on a dropping connection": the real offline queue
 * (enqueue, nextToSync, afterSync, outcomeForError, requestFor) against a fake server that
 * follows the database rules (batch id dedupe; a queued mark older than a later mark by
 * someone else is not applied, T2.2b / D-101 — proven in attendance_offline_sync.sql).
 * The connection goes away for long stretches, answers are lost after the server applied
 * them (timeouts), and the server fails with 5xx. The teacher marks every section in the
 * morning and corrects marks all day; the office changes some marks online in between.
 * Done when: nothing lost (the server ends with the latest intent of every student) and
 * nothing duplicated (every batch applied at most once), for many random days.
 */
type Row = { typeId: string; remark: string | null; markedAt: number; markedBy: string };
type Intent = { typeId: string; at: number };

const TEACHER = "teacher-user";
const OFFICE = "office-user";
const DATE = "2026-11-28";
const MINUTE = 60_000;
const DAY_START = Date.UTC(2026, 10, 28, 0, 15); // 06:00 Nepal time
const TYPES = ["present", "absent", "leave", "sick"];

/** Small seeded random numbers so a failing day can be replayed. */
function random(seed: number) {
  let state = seed >>> 0 || 1;
  return () => {
    state ^= state << 13;
    state ^= state >>> 17;
    state ^= state << 5;
    return (state >>> 0) / 4294967296;
  };
}

class FakeServer {
  rows = new Map<string, Row>();
  batches = new Map<string, SyncResult>();
  applied = new Map<string, number>();

  receive(item: QueueItem, user: string, now: number): SyncResult {
    const seen = this.batches.get(item.batchId);
    if (seen) return { ...seen, duplicate: true };
    const request = requestFor(item);
    expect(request.url).toBe("/api/v1/attendance/students");
    let applied = 0;
    let skipped = 0;
    const conflicts: SyncResult["conflicts"] = [];
    for (const row of item.rows) {
      const key = `${row.id}:${item.date}`;
      const stored = this.rows.get(key);
      const at = Math.min(Date.parse(row.clientMarkedAt), now);
      if (stored && stored.typeId === row.typeId && stored.remark === row.remark) skipped += 1;
      else if (stored && stored.markedAt >= at && stored.markedBy !== user) {
        conflicts.push({
          id: row.id,
          type_id: stored.typeId,
          remark: stored.remark,
          marked_at: new Date(stored.markedAt).toISOString(),
          marked_by_name: stored.markedBy,
        });
      } else {
        this.rows.set(key, { typeId: row.typeId, remark: row.remark, markedAt: now, markedBy: user });
        applied += 1;
      }
    }
    const result = { applied, skipped, conflicts, duplicate: false };
    this.batches.set(item.batchId, result);
    this.applied.set(item.batchId, (this.applied.get(item.batchId) ?? 0) + 1);
    return result;
  }

  /** The office marks online (immediately on the server). */
  officeMark(student: string, typeId: string, now: number) {
    this.rows.set(`${student}:${DATE}`, { typeId, remark: null, markedAt: now, markedBy: OFFICE });
  }
}

function simulateDay(seed: number) {
  const rand = random(seed);
  const server = new FakeServer();
  const sections = Array.from({ length: 4 }, (_, s) => ({
    id: `section-${s}`,
    students: Array.from({ length: 30 }, (_, i) => `student-${s}-${i}`),
  }));
  const intents = new Map<string, Intent>(); // oracle: the latest intent per student
  // A tie (same moment) goes to the mark already on the server: the office's (the database
  // applies a queued mark only when it is newer than the stored one).
  const want = (student: string, typeId: string, at: number, office = false) => {
    const before = intents.get(student);
    if (!before || at > before.at || (office && at === before.at)) intents.set(student, { typeId, at });
  };
  let items: QueueItem[] = [];
  let batch = 0;
  const stats = { sends: 0, direct: 0, lostAnswers: 0, offline: 0, serverErrors: 0, duplicates: 0, conflicts: 0 };

  // Outages: three long ones and short flickers; from 21:00 the line is good again.
  const outages: [number, number][] = [
    [DAY_START + 60 * MINUTE, DAY_START + 200 * MINUTE],
    [DAY_START + 330 * MINUTE, DAY_START + 420 * MINUTE],
    [DAY_START + 600 * MINUTE, DAY_START + 700 * MINUTE],
  ];
  const online = (now: number) =>
    now >= DAY_START + 15 * 60 * MINUTE || (!outages.some(([from, to]) => now >= from && now < to) && rand() > 0.05);

  // Like the attendance page: online, with nothing of this sheet waiting on the device, the
  // Save goes straight to the server; a lost answer or no network puts it in the queue (a
  // timeout keeps its batch id, it may have reached the server). Otherwise it is queued
  // behind the saves already waiting (T7.2 fix).
  const save = (sectionId: string, rows: { id: string; typeId: string }[], now: number) => {
    batch += 1;
    const at = new Date(now).toISOString();
    const entry = {
      batchId: `batch-${seed}-${batch}`,
      userId: TEACHER,
      kind: "students" as const,
      sectionId,
      label: sectionId,
      date: DATE,
      rows: rows.map((row) => ({ id: row.id, typeId: row.typeId, remark: null, clientMarkedAt: at })),
    };
    for (const row of rows) want(row.id, row.typeId, now);
    const waiting = waitingMarks(items, TEACHER, sectionId, DATE).length > 0;
    if (!waiting && online(now)) {
      stats.direct += 1;
      const probe = enqueue([], entry, now)[0]!;
      const outcome = send(probe, now);
      if (outcome.kind === "ok") return;
      if (outcome.kind === "retry") {
        items = enqueue(items, entry, now, !outcome.message.startsWith("No internet"));
        return;
      }
    }
    items = enqueue(items, entry, now);
  };

  const send = (item: QueueItem, now: number): SyncOutcome => {
    stats.sends += 1;
    if (!online(now)) {
      stats.offline += 1;
      return outcomeForError("OFFLINE", "No internet connection.");
    }
    const roll = rand();
    if (roll < 0.05) {
      stats.serverErrors += 1;
      return outcomeForError("INTERNAL", "Server error.");
    }
    const result = server.receive(item, TEACHER, now);
    if (result.duplicate) stats.duplicates += 1;
    stats.conflicts += result.conflicts.length;
    if (roll < 0.15) {
      stats.lostAnswers += 1; // applied, but the answer never arrived
      return outcomeForError("TIMEOUT", "The server took too long.");
    }
    return { kind: "ok", result };
  };

  const sync = (now: number) => {
    for (let guard = 0; guard < 200; guard += 1) {
      const item = nextToSync(items, TEACHER, now);
      if (!item) return;
      const outcome = send(item, now);
      items = items.map((row) => (row.batchId === item.batchId ? afterSync(item, outcome, now) : row));
      if (outcome.kind === "retry") return; // like the provider: wait for the backoff
    }
  };

  for (let minute = 0; minute <= 17 * 60; minute += 1) {
    const now = DAY_START + minute * MINUTE;
    // 10:00 morning marking of every section (one Save each).
    if (minute === 4 * 60) {
      for (const section of sections) {
        save(section.id, section.students.map((id) => ({ id, typeId: rand() < 0.9 ? "present" : "absent" })), now);
      }
    }
    // Corrections by the teacher during the day.
    if (minute > 4 * 60 && minute < 14 * 60 && rand() < 0.12) {
      const section = sections[Math.floor(rand() * sections.length)]!;
      const changed = section.students
        .filter(() => rand() < 0.15)
        .map((id) => ({ id, typeId: TYPES[Math.floor(rand() * TYPES.length)]! }));
      if (changed.length) save(section.id, changed, now);
    }
    // The office changes a mark online now and then.
    if (minute > 4 * 60 && minute < 14 * 60 && rand() < 0.04) {
      const section = sections[Math.floor(rand() * sections.length)]!;
      const student = section.students[Math.floor(rand() * section.students.length)]!;
      const typeId = TYPES[Math.floor(rand() * TYPES.length)]!;
      server.officeMark(student, typeId, now);
      want(student, typeId, now, true);
    }
    sync(now);
  }
  // Evening: the line is good; whatever is still waiting syncs (backoff at most 5 minutes).
  for (let minute = 17 * 60; minute <= 18 * 60; minute += 1) sync(DAY_START + minute * MINUTE);
  return { server, items, intents, stats };
}

describe("T7.2: a day of queued attendance on a dropping connection", () => {
  it.each(Array.from({ length: 25 }, (_, index) => index + 1))("day %i: nothing lost, nothing duplicated", (seed) => {
    const { server, items, intents, stats } = simulateDay(seed);
    // Every save reached the server (synced, or synced with conflicts already shown).
    expect(items.filter((item) => item.status !== "synced" && item.status !== "conflict")).toEqual([]);
    // Nothing duplicated: every batch was applied at most once, however often it was sent.
    expect([...server.applied.values()].every((count) => count === 1)).toBe(true);
    // Nothing lost: every student ends with the latest intent (teacher or office).
    for (const [student, intent] of intents) {
      expect(server.rows.get(`${student}:${DATE}`)?.typeId, `${student} (day ${seed})`).toBe(intent.typeId);
    }
    expect(server.rows.size).toBe(intents.size);
    // The day really was rough.
    expect(stats.offline).toBeGreaterThan(5);
    expect(stats.lostAnswers + stats.serverErrors).toBeGreaterThan(0);
    expect(stats.direct).toBeGreaterThan(0);
  });

  it("a lost answer is resent with the same batch id and answered from the server's record", () => {
    const totals = Array.from({ length: 25 }, (_, index) => simulateDay(index + 1).stats).reduce(
      (sum, stats) => ({ lost: sum.lost + stats.lostAnswers, duplicates: sum.duplicates + stats.duplicates }),
      { lost: 0, duplicates: 0 },
    );
    expect(totals.lost).toBeGreaterThan(10);
    expect(totals.duplicates).toBeGreaterThan(10);
  });
});
