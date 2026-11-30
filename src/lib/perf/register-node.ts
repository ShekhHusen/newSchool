import { perfTimingOn } from "./server-timing";

/** Node server start (src/instrumentation.ts): installs the perf hook only with PERF_TIMING=1. */
export async function registerPerfTiming(): Promise<void> {
  if (!perfTimingOn()) return;
  const { installPerfHook } = await import("./node-hook");
  installPerfHook(process.env.NEXT_PUBLIC_SUPABASE_URL ?? "");
  console.log("[perf] PERF_TIMING=1: Server-Timing header and one log line per request are on.");
}
