import http from "node:http";
import { currentTimings, timed, withRequestTimings } from "./request-timing";
import { formatServerTiming, mergeServerTiming, supabaseStep } from "./server-timing";

// PERF_TIMING=1 only (src/instrumentation.ts installs it; never imported otherwise):
//  - every request of the Node server runs with its own list of steps;
//  - every fetch to the Supabase URL is one step (function / table name and ms);
//  - before the head is written, the steps and "total" (ms from the request reaching the
//    server to the first byte) are added to the Server-Timing header (after the
//    middleware's own steps); when the answer ends one log line is printed.
// It reads nothing from the request (no header, cookie or body) and changes no answer
// apart from that one header.

let installed = false;

type Emit = (this: http.Server, event: string | symbol, ...args: unknown[]) => boolean;

export function installPerfHook(supabaseUrl: string, log: (line: string) => void = console.log): void {
  if (installed) return;
  installed = true;

  const emit = http.Server.prototype.emit as Emit;
  http.Server.prototype.emit = function perfEmit(this: http.Server, event: string | symbol, ...args: unknown[]) {
    if (event !== "request") return emit.call(this, event, ...args);
    const [request, response] = args as [http.IncomingMessage, http.ServerResponse];
    return withRequestTimings(() => {
      watchResponse(request, response, log);
      return emit.call(this, event, ...args);
    });
  } as typeof http.Server.prototype.emit;

  const fetchBefore = globalThis.fetch;
  globalThis.fetch = function perfFetch(input: RequestInfo | URL, init?: RequestInit) {
    const step = supabaseStep(urlOf(input), supabaseUrl);
    if (!step || !currentTimings()) return fetchBefore(input, init);
    return timed(step, () => fetchBefore(input, init));
  } as typeof fetch;
}

function urlOf(input: RequestInfo | URL): string {
  if (typeof input === "string") return input;
  if (input instanceof URL) return input.href;
  return input.url;
}

function watchResponse(request: http.IncomingMessage, response: http.ServerResponse, log: (line: string) => void) {
  const timings = currentTimings();
  if (!timings) return;
  const writeHead = response.writeHead;
  let headTotal = 0;
  response.writeHead = function perfWriteHead(this: http.ServerResponse, ...args: unknown[]) {
    if (!this.headersSent) {
      headTotal = performance.now() - timings.start;
      const own = formatServerTiming([...timings.entries, { name: "total", dur: headTotal }]);
      const existing = this.getHeader("server-timing");
      const merged = mergeServerTiming(Array.isArray(existing) ? existing.join(", ") : existing?.toString(), own);
      if (merged) this.setHeader("Server-Timing", merged);
    }
    return (writeHead as (...a: unknown[]) => http.ServerResponse).apply(this, args);
  } as typeof response.writeHead;
  response.once("finish", () => {
    const path = (request.url ?? "").split("?")[0] ?? "";
    if (path.startsWith("/_next/static") || path.startsWith("/fonts/")) return;
    const done = performance.now() - timings.start;
    const steps = timings.entries.map((entry) => `${entry.name}=${Math.round(entry.dur)}`).join(" ");
    log(
      `[perf] ${request.method ?? "GET"} ${path} ${response.statusCode} head=${Math.round(headTotal)}ms done=${Math.round(done)}ms calls=${timings.entries.filter((entry) => entry.name.startsWith("db.") || entry.name.startsWith("auth.")).length} ${steps}`,
    );
  });
}
