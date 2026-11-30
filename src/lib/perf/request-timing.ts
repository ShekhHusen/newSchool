import { AsyncLocalStorage } from "node:async_hooks";
import type { TimingEntry } from "./server-timing";

// Steps of one request (Node server only), kept in an AsyncLocalStorage that only the perf
// hook opens (src/instrumentation.ts, PERF_TIMING=1). With the switch off nothing opens
// it, so `timed()` just runs the work: no clock, no list, no header.

export type RequestTimings = { start: number; entries: TimingEntry[] };

// One store for the whole server process: the hook (loaded by instrumentation) and the
// app's route and page bundles each get their own copy of this module, so the store
// lives on globalThis under a private symbol (it holds only step names and times).
const KEY = Symbol.for("schoolflow.perf.request-timings");
const holder = globalThis as unknown as Record<symbol, AsyncLocalStorage<RequestTimings> | undefined>;
const storage: AsyncLocalStorage<RequestTimings> = holder[KEY] ?? (holder[KEY] = new AsyncLocalStorage<RequestTimings>());

/** Runs one request with a fresh list of steps (called by the perf hook only). */
export function withRequestTimings<T>(work: () => T): T {
  return storage.run({ start: performance.now(), entries: [] }, work);
}

/** The steps of the request running now, or undefined (switch off / outside a request). */
export function currentTimings(): RequestTimings | undefined {
  return storage.getStore();
}

/**
 * Times `work` as one step of the current request. The answer and any error are passed
 * on unchanged; with the switch off the work just runs.
 */
export async function timed<T>(label: string, work: () => PromiseLike<T> | T): Promise<T> {
  const timings = storage.getStore();
  if (!timings) return await work();
  const begin = performance.now();
  try {
    return await work();
  } finally {
    timings.entries.push({ name: label, dur: performance.now() - begin });
  }
}
