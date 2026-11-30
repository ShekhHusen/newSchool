// Next.js calls register() once when the server starts. Speed measuring only: with
// PERF_TIMING=1 the Node server adds a Server-Timing header and one log line per request
// (src/lib/perf/node-hook.ts). Off (the default, and always in production) nothing is
// changed. The NEXT_RUNTIME check is the form Next.js removes from the Edge build.
export async function register() {
  if (process.env.NEXT_RUNTIME === "nodejs") {
    const { registerPerfTiming } = await import("./lib/perf/register-node");
    await registerPerfTiming();
  }
}
