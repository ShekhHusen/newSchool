// In-memory store behind /api/dev/echo (D-068). Development only: it proves that a
// repeated Idempotency-Key returns the first result instead of creating a record.
// Real money tables use a unique idempotency_key column per school instead.

export type EchoRecord = { id: number; receivedAt: string; body: unknown };

type EchoStore = {
  records: EchoRecord[];
  byKey: Map<string, EchoRecord>;
  /** Failures still to simulate per key (for retry tests). */
  failuresLeft: Map<string, number>;
};

const globalStore = globalThis as typeof globalThis & { __sfEchoStore?: EchoStore };

/** One store per server process; kept on globalThis so dev hot reload does not reset it. */
export function echoStore(): EchoStore {
  globalStore.__sfEchoStore ??= { records: [], byKey: new Map(), failuresLeft: new Map() };
  return globalStore.__sfEchoStore;
}

export type EchoOutcome =
  | { kind: "created"; record: EchoRecord }
  | { kind: "replayed"; record: EchoRecord }
  | { kind: "failed" };

/**
 * Records a request. With a key: the first call creates a record and later calls
 * replay it. `failTimes` makes the first N calls for that key fail (server error).
 */
export function recordEcho(
  store: EchoStore,
  body: unknown,
  key: string | null,
  failTimes = 0,
  now = new Date(),
): EchoOutcome {
  if (key) {
    const existing = store.byKey.get(key);
    if (existing) return { kind: "replayed", record: existing };
    if (!store.failuresLeft.has(key) && failTimes > 0) store.failuresLeft.set(key, failTimes);
    const left = store.failuresLeft.get(key) ?? 0;
    if (left > 0) {
      store.failuresLeft.set(key, left - 1);
      return { kind: "failed" };
    }
  }
  const record = { id: store.records.length + 1, receivedAt: now.toISOString(), body };
  store.records.push(record);
  if (key) store.byKey.set(key, record);
  return { kind: "created", record };
}
