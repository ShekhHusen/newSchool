import { describe, expect, it } from "vitest";
import { recordEcho, type EchoRecord } from "../server/echo-store";

const freshStore = () => ({
  records: [] as EchoRecord[],
  byKey: new Map<string, EchoRecord>(),
  failuresLeft: new Map<string, number>(),
});

describe("echo store (D-068)", () => {
  it("the same Idempotency-Key twice creates one record", () => {
    const store = freshStore();
    const first = recordEcho(store, { amount: "100" }, "key-1");
    const second = recordEcho(store, { amount: "100" }, "key-1");
    expect(first.kind).toBe("created");
    expect(second).toMatchObject({ kind: "replayed" });
    expect(store.records).toHaveLength(1);
    if (first.kind !== "failed" && second.kind !== "failed")
      expect(second.record).toBe(first.record);
  });

  it("different keys and requests without a key each create a record", () => {
    const store = freshStore();
    recordEcho(store, {}, "key-1");
    recordEcho(store, {}, "key-2");
    recordEcho(store, {}, null);
    recordEcho(store, {}, null);
    expect(store.records.map((record) => record.id)).toEqual([1, 2, 3, 4]);
  });

  it("simulated failures end with exactly one record for the key", () => {
    const store = freshStore();
    const outcomes = [1, 2, 3, 4].map(() => recordEcho(store, {}, "retry-key", 2).kind);
    expect(outcomes).toEqual(["failed", "failed", "created", "replayed"]);
    expect(store.records).toHaveLength(1);
  });
});
