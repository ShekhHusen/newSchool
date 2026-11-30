import http from "node:http";
import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { registerPerfTiming } from "@/lib/perf/register-node";

/*
 * Speed measuring is off by default: without PERF_TIMING=1 the server start changes
 * nothing (no patched http server, no patched fetch), and the perf code never reads a
 * request header, cookie or body.
 */
describe("PERF_TIMING off", () => {
  it("the server start leaves http and fetch alone", async () => {
    const emit = http.Server.prototype.emit;
    const fetchBefore = globalThis.fetch;
    for (const value of [undefined, "0", "true", "yes"]) {
      if (value === undefined) delete process.env.PERF_TIMING;
      else process.env.PERF_TIMING = value;
      await registerPerfTiming();
      expect(http.Server.prototype.emit).toBe(emit);
      expect(globalThis.fetch).toBe(fetchBefore);
    }
    delete process.env.PERF_TIMING;
  });

  it("instrumentation loads the Node part only on the Node runtime", () => {
    const source = readFileSync("src/instrumentation.ts", "utf8");
    expect(source).toContain('if (process.env.NEXT_RUNTIME === "nodejs")');
    expect(source).toContain('await import("./lib/perf/register-node")');
  });

  it("the perf code never reads request headers, cookies or bodies", () => {
    for (const file of ["node-hook.ts", "request-timing.ts", "server-timing.ts", "register-node.ts"]) {
      const source = readFileSync(`src/lib/perf/${file}`, "utf8");
      expect(source, file).not.toMatch(/request\.headers|req\.headers|\.cookies|getHeader\(["']cookie|on\("data"/);
    }
  });
});
