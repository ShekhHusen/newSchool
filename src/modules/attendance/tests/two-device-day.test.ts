import { describe, expect, it } from "vitest";
import {
  afterSync,
  enqueue,
  liveRequestFor,
  nextToSync,
  outcomeForError,
  requestFor,
  waitingMarks,
  type NewSave,
  type QueueItem,
  type SyncOutcome,
} from "../offline/queue";
import type { SyncConflict, SyncResult } from "../schemas";

/*
 * D-148 "one teacher, two devices, a dropping connection": the teacher marks the same
 * sections on a phone and on the office PC all day; each device has its own queue
 * (enqueue, nextToSync, afterSync, outcomeForError) and its own outages; answers are lost
 * after the server applied them; the server fails with 5xx; the office changes marks
 * online. The fake server reads the real request bodies (requestFor for the queue,
 * liveRequestFor for an online Save) and follows the database rules of
 * supabase/tests/two_device_offline.sql:
 *   - batch id dedupe;
 *   - the same values: skipped; the same user's later save moves the stored time and device;
 *   - the same user, another device, stored time newer: conflict "other_device";
 *   - someone else's later mark: conflict "other_user" (T2.2b);
 *   - an online Save (no device time) always applies and keeps the server time.
 * Done when: nothing lost (every student ends with the teacher's or the office's latest
 * intent, whichever device it came from), nothing duplicated, for many random days.
 * Device clocks are right here (the warning on Pending Sync covers wrong ones).
 * The office uses "leave" only, which the teacher never sets, and its page sends changed
 * rows only. A save of the same value over someone else's mark is a skip that does not
 * move that row's time (T2.2b, before D-148); that case is not simulated (D-148 known gaps).
 */
type Row = { typeId: string; markedAt: number; markedBy: string; clientAt: number | null; device: string | null };
type Intent = { typeId: string; at: number };
type Body = {
  batchId: string;
  deviceId?: string;
  sectionId: string;
  date: string;
  rows: { studentId: string; typeId: string; remark: string | null; clientMarkedAt?: string }[];
};

const TEACHER = "teacher-user";
const OFFICE = "office-user";
const DEVICES = ["phone", "pc"] as const;
type Device = (typeof DEVICES)[number];
const DATE = "2026-11-29";
const MINUTE = 60_000;
const DAY_START = Date.UTC(2026, 10, 29, 0, 15); // 06:00 Nepal time
const TEACHER_TYPES = ["present", "absent", "sick"];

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
  otherDevice = 0;

  receive(url: string, body: Body, user: string, now: number): SyncResult {
    expect(url).toBe("/api/v1/attendance/students");
    const seen = this.batches.get(body.batchId);
    if (seen) return { ...seen, duplicate: true };
    const device = body.deviceId ?? null;
    let applied = 0;
    let skipped = 0;
    const conflicts: SyncConflict[] = [];
    for (const row of body.rows) {
      const key = `${row.studentId}:${body.date}`;
      const stored = this.rows.get(key);
      const at = row.clientMarkedAt ? Math.min(Date.parse(row.clientMarkedAt), now) : null;
      const stamp = at ?? now;
      const conflict = (reason: "other_device" | "other_user") =>
        conflicts.push({
          id: row.studentId,
          type_id: stored!.typeId,
          remark: null,
          marked_at: new Date(stored!.markedAt).toISOString(),
          marked_by_name: stored!.markedBy,
          reason,
          client_marked_at: stored!.clientAt === null ? null : new Date(stored!.clientAt).toISOString(),
        });
      if (stored && stored.typeId === row.typeId) {
        if (device && stored.markedBy === user && (stored.clientAt === null || stamp > stored.clientAt)) {
          stored.clientAt = stamp;
          stored.device = device;
        }
        skipped += 1;
      } else if (
        stored && at !== null && device && stored.device && stored.clientAt !== null &&
        stored.markedBy === user && stored.device !== device && stored.clientAt > at
      ) {
        this.otherDevice += 1;
        conflict("other_device");
      } else if (stored && at !== null && stored.markedAt >= at && stored.markedBy !== user) {
        conflict("other_user");
      } else {
        this.rows.set(key, { typeId: row.typeId, markedAt: now, markedBy: user, clientAt: stamp, device });
        applied += 1;
      }
    }
    const result = { applied, skipped, conflicts, duplicate: false };
    this.batches.set(body.batchId, result);
    this.applied.set(body.batchId, (this.applied.get(body.batchId) ?? 0) + 1);
    return result;
  }

  /**
   * The office changes a mark online. Its page sends changed rows only, so a value that is
   * already stored is not sent (false = nothing happened).
   */
  officeMark(student: string, typeId: string, now: number): boolean {
    const key = `${student}:${DATE}`;
    const stored = this.rows.get(key);
    if (stored && stored.typeId === typeId) return false;
    this.rows.set(key, { typeId, markedAt: now, markedBy: OFFICE, clientAt: now, device: "office-pc" });
    return true;
  }
}

function simulateDay(seed: number) {
  const rand = random(seed);
  const server = new FakeServer();
  const sections = Array.from({ length: 3 }, (_, s) => ({
    id: `section-${s}`,
    students: Array.from({ length: 20 }, (_, i) => `student-${s}-${i}`),
  }));
  const intents = new Map<string, Intent>();
  const want = (student: string, typeId: string, at: number) => {
    const before = intents.get(student);
    if (!before || at > before.at) intents.set(student, { typeId, at });
  };
  const queues: Record<Device, QueueItem[]> = { phone: [], pc: [] };
  let batch = 0;
  const stats = { direct: 0, lostAnswers: 0, offline: 0, serverErrors: 0, duplicates: 0, conflicts: 0 };

  // The phone loses the line for long stretches (the hostel corridor); the PC less often.
  const outages: Record<Device, [number, number][]> = {
    phone: [
      [DAY_START + 60 * MINUTE, DAY_START + 240 * MINUTE],
      [DAY_START + 420 * MINUTE, DAY_START + 560 * MINUTE],
    ],
    pc: [
      [DAY_START + 150 * MINUTE, DAY_START + 300 * MINUTE],
      [DAY_START + 500 * MINUTE, DAY_START + 620 * MINUTE],
    ],
  };
  const online = (device: Device, now: number) =>
    now >= DAY_START + 15 * 60 * MINUTE ||
    (!outages[device].some(([from, to]) => now >= from && now < to) && rand() > 0.05);

  const send = (device: Device, request: { url: string; body: unknown }, now: number): SyncOutcome => {
    if (!online(device, now)) {
      stats.offline += 1;
      return outcomeForError("OFFLINE", "No internet connection.");
    }
    const roll = rand();
    if (roll < 0.05) {
      stats.serverErrors += 1;
      return outcomeForError("INTERNAL", "Server error.");
    }
    const result = server.receive(request.url, request.body as Body, TEACHER, now);
    if (result.duplicate) stats.duplicates += 1;
    stats.conflicts += result.conflicts.length;
    if (roll < 0.15) {
      stats.lostAnswers += 1;
      return outcomeForError("TIMEOUT", "The server took too long.");
    }
    return { kind: "ok", result };
  };

  // Like the pages: online with nothing of the sheet waiting on THIS device = an online Save
  // (no device times); a lost answer or no line = queued on this device.
  const save = (device: Device, sectionId: string, rows: { id: string; typeId: string }[], now: number) => {
    batch += 1;
    const at = new Date(now).toISOString();
    const entry: NewSave = {
      batchId: `batch-${seed}-${batch}`,
      userId: TEACHER,
      kind: "students",
      sectionId,
      label: sectionId,
      date: DATE,
      deviceId: `device-${device}`,
      rows: rows.map((row) => ({ id: row.id, typeId: row.typeId, remark: null, clientMarkedAt: at })),
    };
    for (const row of rows) want(row.id, row.typeId, now);
    const waiting = waitingMarks(queues[device], TEACHER, sectionId, DATE).length > 0;
    if (!waiting && online(device, now)) {
      stats.direct += 1;
      const outcome = send(device, liveRequestFor(entry), now);
      if (outcome.kind === "ok") return;
      if (outcome.kind === "retry") {
        queues[device] = enqueue(queues[device], entry, now, !outcome.message.startsWith("No internet"));
        return;
      }
    }
    queues[device] = enqueue(queues[device], entry, now);
  };

  const sync = (device: Device, now: number) => {
    for (let guard = 0; guard < 200; guard += 1) {
      const item = nextToSync(queues[device], TEACHER, now);
      if (!item) return;
      const outcome = send(device, requestFor(item), now);
      queues[device] = queues[device].map((row) =>
        row.batchId === item.batchId ? afterSync(item, outcome, now) : row,
      );
      if (outcome.kind === "retry") return;
    }
  };

  for (let minute = 0; minute <= 15 * 60; minute += 1) {
    const now = DAY_START + minute * MINUTE;
    const device: Device = rand() < 0.5 ? "phone" : "pc";
    if (minute === 4 * 60) {
      // Morning marking on the phone, every section.
      for (const section of sections) {
        save("phone", section.id, section.students.map((id) => ({ id, typeId: rand() < 0.9 ? "present" : "absent" })), now);
      }
    } else if (minute > 4 * 60 && minute < 13 * 60) {
      const roll = rand();
      if (roll < 0.15) {
        // The teacher corrects a few students on either device.
        const section = sections[Math.floor(rand() * sections.length)]!;
        const changed = section.students
          .filter(() => rand() < 0.2)
          .map((id) => ({ id, typeId: TEACHER_TYPES[Math.floor(rand() * TEACHER_TYPES.length)]! }));
        if (changed.length) save(device, section.id, changed, now);
      } else if (roll < 0.18) {
        const section = sections[Math.floor(rand() * sections.length)]!;
        const student = section.students[Math.floor(rand() * section.students.length)]!;
        if (server.officeMark(student, "leave", now)) want(student, "leave", now);
      }
    }
    for (const each of DEVICES) sync(each, now);
  }
  // Evening: both devices are online; whatever still waits syncs.
  for (let minute = 15 * 60; minute <= 16 * 60; minute += 1) {
    for (const each of DEVICES) sync(each, DAY_START + minute * MINUTE);
  }
  return { server, queues, intents, stats };
}

describe("D-148: one teacher, two devices, a day on a dropping connection", () => {
  it.each(Array.from({ length: 25 }, (_, index) => index + 1))("day %i: nothing lost, nothing duplicated", (seed) => {
    const { server, queues, intents, stats } = simulateDay(seed);
    for (const device of DEVICES) {
      expect(queues[device].filter((item) => item.status !== "synced" && item.status !== "conflict")).toEqual([]);
      // Every queued request carried its device.
      for (const item of queues[device]) expect(item.deviceId).toBe(`device-${device}`);
    }
    expect([...server.applied.values()].every((count) => count === 1)).toBe(true);
    for (const [student, intent] of intents) {
      expect(server.rows.get(`${student}:${DATE}`)?.typeId, `${student} (day ${seed})`).toBe(intent.typeId);
    }
    expect(server.rows.size).toBe(intents.size);
    expect(stats.offline).toBeGreaterThan(5);
    expect(stats.direct).toBeGreaterThan(0);
  });

  it("the other device's older marks really came back as conflicts (the rule was used)", () => {
    const days = Array.from({ length: 25 }, (_, index) => simulateDay(index + 1));
    const otherDevice = days.reduce((sum, day) => sum + day.server.otherDevice, 0);
    const lost = days.reduce((sum, day) => sum + day.stats.lostAnswers, 0);
    expect(otherDevice).toBeGreaterThan(10);
    expect(lost).toBeGreaterThan(10);
  });

  it("without the device rule (old server) the same days lose the teacher's newer marks", () => {
    // Proof that the simulation can see the D-148 gap: a server that ignores deviceId.
    const lostDays = Array.from({ length: 25 }, (_, index) => index + 1).filter((seed) => {
      const original = FakeServer.prototype.receive;
      FakeServer.prototype.receive = function (url, body, user, now) {
        return original.call(this, url, { ...body, deviceId: undefined }, user, now);
      };
      try {
        const { server, intents } = simulateDay(seed);
        return [...intents].some(([student, intent]) => server.rows.get(`${student}:${DATE}`)?.typeId !== intent.typeId);
      } finally {
        FakeServer.prototype.receive = original;
      }
    });
    expect(lostDays.length).toBeGreaterThan(0);
  });
});
