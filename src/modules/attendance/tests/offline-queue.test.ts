import { describe, expect, it } from "vitest";
import {
  afterSync,
  backoffMs,
  enqueue,
  finishedIds,
  itemsOf,
  nextDueAt,
  nextToSync,
  outcomeForError,
  packFor,
  requestBody,
  resetStuck,
  unsyncedCount,
  waitingMarks,
  type NewSave,
  type QueueItem,
} from "../offline/queue";
import { overlayMarks, packHoliday, packSections, packSheet } from "../offline/pack";
import type { OfflinePack } from "../schemas";

const T1 = "teacher-1";
const T2 = "teacher-2";
const save = (over: Partial<NewSave> = {}): NewSave => ({
  batchId: "b1",
  userId: T1,
  kind: "students",
  sectionId: "sec-a",
  label: "Class 5 A",
  date: "2026-11-26",
  rows: [{ id: "s1", typeId: "P", remark: null, clientMarkedAt: "2026-11-26T03:00:00.000Z" }],
  ...over,
});

describe("enqueue", () => {
  it("adds a pending item that was never sent", () => {
    const [item] = enqueue([], save(), 1000);
    expect(item).toMatchObject({
      batchId: "b1",
      status: "pending",
      attempts: 0,
      nextAttemptAt: 1000,
    });
  });

  it("merges a second save of the same section and day into the unsent item (later row wins)", () => {
    const first = enqueue([], save(), 1000);
    const next = enqueue(
      first,
      save({
        batchId: "b2",
        rows: [
          { id: "s1", typeId: "A", remark: "Fever", clientMarkedAt: "2026-11-26T03:05:00.000Z" },
          { id: "s2", typeId: "P", remark: null, clientMarkedAt: "2026-11-26T03:05:00.000Z" },
        ],
      }),
      2000,
    );
    expect(next).toHaveLength(1);
    expect(next[0]?.batchId).toBe("b1");
    expect(next[0]?.rows).toEqual([
      { id: "s1", typeId: "A", remark: "Fever", clientMarkedAt: "2026-11-26T03:05:00.000Z" },
      { id: "s2", typeId: "P", remark: null, clientMarkedAt: "2026-11-26T03:05:00.000Z" },
    ]);
  });

  it("never merges into an item already sent, another day or another user", () => {
    const sent = enqueue([], save(), 1000).map((item) => ({ ...item, attempts: 1 }));
    expect(enqueue(sent, save({ batchId: "b2" }), 2000)).toHaveLength(2);
    const base = enqueue([], save(), 1000);
    expect(enqueue(base, save({ batchId: "b2", date: "2026-11-25" }), 2000)).toHaveLength(2);
    expect(enqueue(base, save({ batchId: "b2", userId: T2 }), 2000)).toHaveLength(2);
  });

  it("a save that may have reached the server keeps its own batchId", () => {
    const base = enqueue([], save(), 1000);
    const next = enqueue(base, save({ batchId: "b-timeout" }), 2000, true);
    expect(next.map((item) => item.batchId)).toEqual(["b1", "b-timeout"]);
    expect(next[1]?.attempts).toBe(1);
  });
});

describe("sync order and user scope", () => {
  const items = [
    ...enqueue([], save({ batchId: "old" }), 1000),
    ...enqueue([], save({ batchId: "new", date: "2026-11-25" }), 2000),
    ...enqueue([], save({ batchId: "other", userId: T2 }), 500),
  ];

  it("sends the oldest due batch of the signed-in user only", () => {
    expect(nextToSync(items, T1, 5000)?.batchId).toBe("old");
    expect(nextToSync(items, T2, 5000)?.batchId).toBe("other");
    expect(itemsOf(items, T1).map((item) => item.batchId)).toEqual(["old", "new"]);
  });

  it("sends one batch at a time", () => {
    const busy = items.map((item) =>
      item.batchId === "old" ? { ...item, status: "syncing" as const } : item,
    );
    expect(nextToSync(busy, T1, 5000)).toBeNull();
  });

  it("waits for the backoff time", () => {
    const later = items.map((item) =>
      item.userId === T1 ? { ...item, nextAttemptAt: 9000 } : item,
    );
    expect(nextToSync(later, T1, 5000)).toBeNull();
    expect(nextDueAt(later, T1)).toBe(9000);
  });

  it("strict order (T7.2): a newer save never goes before an older one still in its backoff", () => {
    const backingOff = items.map((item) =>
      item.batchId === "old" ? { ...item, attempts: 1, nextAttemptAt: 9000 } : item,
    );
    expect(nextToSync(backingOff, T1, 5000)).toBeNull();
    expect(nextDueAt(backingOff, T1)).toBe(9000);
    expect(nextToSync(backingOff, T1, 9000)?.batchId).toBe("old");
    // A failed (refused) save does not hold the others back.
    const failed = items.map((item) =>
      item.batchId === "old" ? { ...item, status: "failed" as const } : item,
    );
    expect(nextToSync(failed, T1, 5000)?.batchId).toBe("new");
  });

  it("a page closed during a send sends it again", () => {
    const stuck = items.map((item) => ({ ...item, status: "syncing" as const }));
    expect(resetStuck(stuck).every((item) => item.status === "pending")).toBe(true);
  });
});

describe("afterSync", () => {
  const [item] = enqueue([], save(), 1000) as [QueueItem];

  it("synced when the server applied everything", () => {
    const done = afterSync(
      item,
      { kind: "ok", result: { applied: 1, skipped: 0, conflicts: [] } },
      2000,
    );
    expect(done).toMatchObject({ status: "synced", applied: 1, error: null });
  });

  it("conflict when the Owner changed a row later; the reason is kept", () => {
    const conflict = {
      id: "s1",
      type_id: "A",
      remark: "Owner fix",
      marked_at: "2026-11-26T04:00:00Z",
      marked_by_name: "Owner",
    };
    const done = afterSync(
      item,
      { kind: "ok", result: { applied: 0, skipped: 0, conflicts: [conflict] } },
      2000,
    );
    expect(done.status).toBe("conflict");
    expect(done.conflicts).toEqual([conflict]);
  });

  it("network trouble retries with growing backoff", () => {
    const once = afterSync(item, outcomeForError("NETWORK", "No net"), 2000);
    expect(once).toMatchObject({ status: "pending", attempts: 1, nextAttemptAt: 2000 + 5000 });
    const twice = afterSync(once, outcomeForError("TIMEOUT", "Slow"), 10_000);
    expect(twice.nextAttemptAt).toBe(10_000 + 10_000);
    expect(backoffMs(20)).toBe(5 * 60_000);
  });

  it("a lost class (403) or a locked day (409) stops: failed with the reason", () => {
    expect(
      afterSync(item, outcomeForError("FORBIDDEN", "You can mark only your own class"), 2000),
    ).toMatchObject({
      status: "failed",
      error: "You can mark only your own class",
    });
    expect(
      afterSync(item, outcomeForError("CONFLICT", "The edit window has passed"), 2000).status,
    ).toBe("failed");
  });

  it("an expired session keeps the item for the same user", () => {
    const kept = afterSync(item, outcomeForError("UNAUTHENTICATED", "Sign in"), 2000);
    expect(kept).toMatchObject({ status: "pending", userId: T1 });
  });
});

describe("counts, logout and the roster overlay", () => {
  const items: QueueItem[] = [
    { ...enqueue([], save({ batchId: "p" }), 1)[0]!, status: "pending" },
    { ...enqueue([], save({ batchId: "f", date: "2026-11-20" }), 2)[0]!, status: "failed" },
    { ...enqueue([], save({ batchId: "s", date: "2026-11-21" }), 3)[0]!, status: "synced" },
    { ...enqueue([], save({ batchId: "c", date: "2026-11-22" }), 4)[0]!, status: "conflict" },
    { ...enqueue([], save({ batchId: "x", userId: T2 }), 5)[0]!, status: "pending" },
  ];

  it("counts unsynced saves of this user only", () => {
    expect(unsyncedCount(items, T1)).toBe(2);
    expect(unsyncedCount(items, T2)).toBe(1);
  });

  it("logout drops finished items only", () => {
    expect(finishedIds(items, T1)).toEqual(["s", "c"]);
  });

  it("waiting marks show on the roster, newest per student", () => {
    const two = enqueue(
      enqueue([], save(), 1),
      save({ batchId: "b2", rows: [{ id: "s1", typeId: "A", remark: null, clientMarkedAt: "x" }] }),
      2,
      true,
    );
    expect(waitingMarks(two, T1, "sec-a", "2026-11-26")).toEqual([
      { id: "s1", typeId: "A", remark: null, clientMarkedAt: "x" },
    ]);
    expect(waitingMarks(two, T2, "sec-a", "2026-11-26")).toEqual([]);
    const rows = [
      { id: "s1", typeId: null, remark: null },
      { id: "s9", typeId: "P", remark: null },
    ];
    expect(overlayMarks(rows, waitingMarks(two, T1, "sec-a", "2026-11-26"))).toEqual([
      { id: "s1", typeId: "A", remark: null },
      { id: "s9", typeId: "P", remark: null },
    ]);
  });

  it("builds the PUT body with batchId and clientMarkedAt per row", () => {
    expect(requestBody(items[0]!)).toEqual({
      batchId: "p",
      sectionId: "sec-a",
      date: "2026-11-26",
      rows: [
        { studentId: "s1", typeId: "P", remark: null, clientMarkedAt: "2026-11-26T03:00:00.000Z" },
      ],
    });
  });
});

describe("offline pack", () => {
  const pack: OfflinePack = {
    user_id: T1,
    today: "2026-11-26",
    generated_at: "2026-11-26T02:00:00Z",
    types: [
      { id: "P", code: "P", name: "Present", short_code: null, is_leave: false, display_order: 1 },
    ],
    sections: [
      {
        section_id: "sec-a",
        class_id: "c5",
        class_name: "Class 5",
        section_name: "A",
        students: [{ id: "s1", roll_no: 1, full_name: "Kid One" }],
      },
    ],
  };

  it("marks a holiday from the pack so nothing is queued on it (T5.4)", () => {
    const withHoliday: OfflinePack = {
      ...pack,
      holidays: [{ start_date: "2026-11-26", end_date: "2026-11-27", title: "Fake Festival" }],
    };
    expect(packSheet(withHoliday, "sec-a", "2026-11-26")?.holiday).toBe("Fake Festival");
    expect(packHoliday(withHoliday, "2026-11-28")).toBeNull();
    expect(packSheet(pack, "sec-a", "2026-11-26")?.holiday).toBeNull();
  });

  it("belongs to one user only", () => {
    expect(packFor(pack, T1)).toBe(pack);
    expect(packFor(pack, T2)).toBeNull();
  });

  it("opens only today's own section", () => {
    expect(packSheet(pack, "sec-a", "2026-11-26")?.rows).toHaveLength(1);
    expect(packSheet(pack, "sec-a", "2026-11-25")).toBeNull();
    expect(packSheet(pack, "sec-other", "2026-11-26")).toBeNull();
    expect(packSections(pack)).toEqual([
      {
        section_id: "sec-a",
        class_id: "c5",
        class_name: "Class 5",
        section_name: "A",
        is_class_teacher: true,
      },
    ]);
  });
});
