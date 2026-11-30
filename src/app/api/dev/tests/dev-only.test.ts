import { NextRequest } from "next/server";
import { afterEach, describe, expect, it, vi } from "vitest";

// /api/dev endpoints serve sample data and must not exist in production (D-066).
vi.mock("@/modules/dev-demo/server/list-demo-entries", () => ({
  listDemoEntries: vi.fn(async () => ({ rows: [], total: 0, totalPaisa: "0", nextCursor: null })),
  lookupDemoParties: vi.fn(async () => []),
}));

const request = (path: string) => new NextRequest(new URL(path, "http://localhost"));

describe("/api/dev endpoints", () => {
  afterEach(() => {
    vi.unstubAllEnvs();
  });

  it("answer 404 in production", async () => {
    vi.stubEnv("NODE_ENV", "production");
    const entries = await import("../demo-entries/route");
    const parties = await import("../demo-parties/route");
    const listResponse = await entries.GET(
      request("/api/dev/demo-entries?from=2026-11-25&to=2026-11-25"),
    );
    const lookupResponse = await parties.GET(request("/api/dev/demo-parties?q=1"));
    expect(listResponse.status).toBe(404);
    expect(lookupResponse.status).toBe(404);
    expect(await listResponse.json()).toEqual({
      error: { code: "NOT_FOUND", message: "Not found." },
    });
  });

  it("validate the query in development", async () => {
    vi.stubEnv("NODE_ENV", "development");
    const entries = await import("../demo-entries/route");
    const bad = await entries.GET(request("/api/dev/demo-entries?from=2026-12-02&to=2026-12-01"));
    expect(bad.status).toBe(422);
    const body = await bad.json();
    expect(body.error.code).toBe("VALIDATION_ERROR");
    const ok = await entries.GET(request("/api/dev/demo-entries?from=2026-11-25&to=2026-11-25"));
    expect(ok.status).toBe(200);
    expect(await ok.json()).toMatchObject({
      data: { rows: [], total: 0 },
      meta: { page: 1, pageSize: 50 },
    });
  });
});

describe("/api/dev/echo", () => {
  afterEach(() => {
    vi.unstubAllEnvs();
  });

  const post = (key: string | null, query = "") =>
    new NextRequest(new URL(`/api/dev/echo${query}`, "http://localhost"), {
      method: "POST",
      body: JSON.stringify({ amount: "100" }),
      headers: key ? { "Idempotency-Key": key } : {},
    });

  it("answers 404 in production", async () => {
    vi.stubEnv("NODE_ENV", "production");
    const echo = await import("../echo/route");
    expect((await echo.POST(post("k"))).status).toBe(404);
    expect((await echo.GET()).status).toBe(404);
  });

  it("creates once per key, then replays", async () => {
    vi.stubEnv("NODE_ENV", "development");
    const echo = await import("../echo/route");
    const before = (await (await echo.GET()).json()).data.records as number;
    const first = await echo.POST(post("same-key-test"));
    const again = await echo.POST(post("same-key-test"));
    expect(first.status).toBe(201);
    expect(again.status).toBe(200);
    expect((await again.json()).data.replayed).toBe(true);
    expect((await (await echo.GET()).json()).data.records).toBe(before + 1);
  });

  it("simulates outages with 503", async () => {
    vi.stubEnv("NODE_ENV", "development");
    const echo = await import("../echo/route");
    expect((await echo.POST(post("k2", "?fail=1"))).status).toBe(503);
    expect((await echo.POST(post("k3", "?failTimes=1"))).status).toBe(503);
    expect((await echo.POST(post("k3", "?failTimes=1"))).status).toBe(201);
  });
});
