import http from "node:http";
import type { AddressInfo } from "node:net";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { installPerfHook } from "@/lib/perf/node-hook";
import { timed } from "@/lib/perf/request-timing";

/*
 * The PERF_TIMING=1 hook of the Node server (src/lib/perf/node-hook.ts), on real HTTP
 * servers: each request gets its own steps; a fetch to the Supabase URL is one step named
 * by its function; the middleware's part of the header is kept; the log line has the path
 * without the query. This file installs the hook in its own test worker.
 */
const listen = (server: http.Server) =>
  new Promise<string>((resolve) =>
    server.listen(0, "127.0.0.1", () => resolve(`http://127.0.0.1:${(server.address() as AddressInfo).port}`)),
  );

let supabase: http.Server;
let app: http.Server;
let supabaseUrl = "";
let appUrl = "";
const lines: string[] = [];

beforeAll(async () => {
  supabase = http.createServer((_req, res) => setTimeout(() => res.end("{}"), 15));
  supabaseUrl = await listen(supabase);
  installPerfHook(supabaseUrl, (line) => lines.push(line));
  app = http.createServer(async (req, res) => {
    if (req.url?.startsWith("/implicit")) {
      res.end("plain"); // no writeHead: Node writes the head itself
      return;
    }
    res.setHeader("Server-Timing", "mw.get_me;dur=4, mw.total;dur=5"); // what the middleware sent
    await fetch(`${supabaseUrl}/rest/v1/rpc/get_me?token=SECRET-TOKEN`, { method: "POST" });
    await timed("layout.listYears", () => fetch(`${supabaseUrl}/rest/v1/fiscal_years?id=eq.SECRET-ID`));
    // Another URL (same server, other name): not a Supabase step.
    await fetch(`${supabaseUrl.replace("127.0.0.1", "localhost")}/rest/v1/rpc/not_counted`).catch(() => undefined);
    res.writeHead(200, { "content-type": "text/plain" });
    res.end("ok");
  });
  appUrl = await listen(app);
});

afterAll(() => {
  app.close();
  supabase.close();
});

describe("perf hook", () => {
  it("adds the steps after the middleware's part; no token, id or query", async () => {
    const res = await fetch(`${appUrl}/people/students?q=SECRET-QUERY`);
    const header = res.headers.get("server-timing") ?? "";
    expect(header).toMatch(
      /^mw\.get_me;dur=4, mw\.total;dur=5, db\.get_me;dur=[\d.]+, db\.table\.fiscal_years;dur=[\d.]+, layout\.listYears;dur=[\d.]+, total;dur=[\d.]+$/,
    );
    expect(header).not.toMatch(/SECRET/);
    expect(Number(/db\.get_me;dur=([\d.]+)/.exec(header)![1])).toBeGreaterThanOrEqual(10);
    const line = lines.find((l) => l.includes("/people/students"))!;
    expect(line).toMatch(/^\[perf\] GET \/people\/students 200 head=\d+ms done=\d+ms calls=2 /);
    expect(line).not.toMatch(/SECRET/);
  });

  it("two requests at once keep their own steps", async () => {
    const [a, b] = await Promise.all([fetch(`${appUrl}/a`), fetch(`${appUrl}/b`)]);
    for (const res of [a, b]) {
      const header = res.headers.get("server-timing") ?? "";
      expect(header.match(/db\.get_me;/g)).toHaveLength(1);
    }
  });

  it("an answer without writeHead still gets its total", async () => {
    const res = await fetch(`${appUrl}/implicit`);
    expect(res.headers.get("server-timing")).toMatch(/^total;dur=[\d.]+$/);
    expect(await res.text()).toBe("plain");
  });
});
