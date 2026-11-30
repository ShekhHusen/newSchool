import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { ApiError, apiFetch, newIdempotencyKey } from "@/lib/api-fetch";

const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

const fast = { backoffMs: () => 0 };
let fetchMock: ReturnType<typeof vi.fn>;

beforeEach(() => {
  fetchMock = vi.fn();
  vi.stubGlobal("fetch", fetchMock);
});

afterEach(() => {
  vi.unstubAllGlobals();
});

const sentKeys = () =>
  fetchMock.mock.calls.map(([, init]) =>
    new Headers((init as RequestInit).headers).get("Idempotency-Key"),
  );

describe("apiFetch", () => {
  it("returns the parsed body", async () => {
    fetchMock.mockResolvedValueOnce(json(200, { data: { ok: true } }));
    await expect(apiFetch("/api/x")).resolves.toEqual({ data: { ok: true } });
    expect(fetchMock.mock.calls[0]?.[1]).toMatchObject({ method: "GET" });
  });

  it("retries a GET after a network failure and a 503", async () => {
    fetchMock
      .mockRejectedValueOnce(new TypeError("Failed to fetch"))
      .mockResolvedValueOnce(json(503, {}))
      .mockResolvedValueOnce(json(200, { data: 1 }));
    await expect(apiFetch("/api/x", fast)).resolves.toEqual({ data: 1 });
    expect(fetchMock).toHaveBeenCalledTimes(3);
  });

  it("never retries a plain POST (it could post twice)", async () => {
    fetchMock.mockRejectedValue(new TypeError("Failed to fetch"));
    await expect(apiFetch("/api/x", { ...fast, json: { a: 1 } })).rejects.toMatchObject({
      code: "NETWORK",
    });
    expect(fetchMock).toHaveBeenCalledTimes(1);
  });

  it("gives a money POST one Idempotency-Key and reuses it on every retry", async () => {
    fetchMock
      .mockRejectedValueOnce(new TypeError("Failed to fetch"))
      .mockResolvedValueOnce(json(502, {}))
      .mockResolvedValueOnce(json(201, { data: { id: 7 } }));
    await apiFetch("/api/pay", { ...fast, json: { amount: "100" }, money: true });
    const keys = sentKeys();
    expect(keys).toHaveLength(3);
    expect(keys[0]).toMatch(/^[0-9a-f-]{36}$/);
    expect(new Set(keys).size).toBe(1);
  });

  it("uses a key the caller keeps for a user-initiated retry", async () => {
    fetchMock.mockImplementation(async () => json(201, {}));
    await apiFetch("/api/pay", { json: {}, money: true, idempotencyKey: "kept-key" });
    await apiFetch("/api/pay", { json: {}, money: true, idempotencyKey: "kept-key" });
    expect(sentKeys()).toEqual(["kept-key", "kept-key"]);
  });

  it("does not retry a validation error and keeps the server message and details", async () => {
    fetchMock.mockResolvedValue(
      json(422, {
        error: {
          code: "VALIDATION_ERROR",
          message: "Some values are not valid.",
          details: [{ path: "amount_paisa", issue: "min 1" }],
        },
      }),
    );
    const error = (await apiFetch("/api/pay", { ...fast, json: {}, money: true }).catch(
      (e) => e,
    )) as ApiError;
    expect(error).toBeInstanceOf(ApiError);
    expect(error).toMatchObject({ code: "VALIDATION_ERROR", status: 422 });
    expect(error.details).toEqual([{ path: "amount_paisa", issue: "min 1" }]);
    expect(fetchMock).toHaveBeenCalledTimes(1);
  });

  it("hides server internals behind a plain message", async () => {
    fetchMock.mockResolvedValue(
      json(500, { error: { code: "INTERNAL", message: "relation x does not exist" } }),
    );
    await expect(apiFetch("/api/x", fast)).rejects.toMatchObject({
      code: "INTERNAL",
      message: "Could not save. Your data is kept. Try again.",
    });
  });

  it("times out, retries, then reports a timeout", async () => {
    fetchMock.mockImplementation(
      (_url, init: RequestInit) =>
        new Promise((_resolve, reject) => {
          init.signal?.addEventListener("abort", () =>
            reject(new DOMException("aborted", "AbortError")),
          );
        }),
    );
    await expect(apiFetch("/api/slow", { ...fast, timeoutMs: 20 })).rejects.toMatchObject({
      code: "TIMEOUT",
    });
    expect(fetchMock).toHaveBeenCalledTimes(3);
  });

  it("fails at once when the browser is offline", async () => {
    vi.stubGlobal("navigator", { onLine: false });
    await expect(apiFetch("/api/pay", { json: {}, money: true })).rejects.toMatchObject({
      code: "OFFLINE",
      message: "No internet. Nothing was recorded.",
    });
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("makes version 4 UUIDs", () => {
    expect(newIdempotencyKey()).toMatch(
      /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/,
    );
  });
});
