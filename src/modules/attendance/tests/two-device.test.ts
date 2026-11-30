import { readFileSync } from "node:fs";
import { afterEach, describe, expect, it, vi } from "vitest";
import { apiFetch, watchServerClock } from "@/lib/api-fetch";
import { CLOCK_LIMIT_MS, clockSkewMs, clockWarning } from "../offline/clock";
import { loadDeviceId, resolveDeviceId, type DeviceStorage } from "../offline/device";
import { otherDeviceMessage, shortTime } from "../offline/messages";
import {
  afterSync,
  enqueue,
  liveRequestFor,
  nextToSync,
  outcomeForError,
  requestFor,
  type NewSave,
  type QueueItem,
} from "../offline/queue";

/*
 * D-148 on the client: the device id (made once, kept across logins, a session id when
 * IndexedDB is blocked), the device id in every queued request, the online Save without
 * device times, the strict queue order kept, the server clock check and the Pending Sync
 * text. The server rule itself is proven in supabase/tests/two_device_offline.sql.
 */
const USER = "6f1f6c3e-0000-4000-8000-0000000000a1";
const SECTION = "6f1f6c3e-0000-4000-8000-0000000000a2";
const STUDENT = "6f1f6c3e-0000-4000-8000-0000000000a3";
const PHONE = "6f1f6c3e-0000-4000-8000-00000000d001";
const PC = "6f1f6c3e-0000-4000-8000-00000000d002";
const AT = "2026-11-29T03:15:00.000Z"; // 09:00 in Nepal

const save = (batchId: string, extra: Partial<NewSave> = {}): NewSave => ({
  batchId,
  userId: USER,
  kind: "students",
  sectionId: SECTION,
  label: "Class 4 A",
  date: "2026-11-29",
  rows: [{ id: STUDENT, typeId: "absent", remark: null, clientMarkedAt: AT }],
  deviceId: PHONE,
  ...extra,
});

/** An in-memory stand-in for the IndexedDB store (claim = keep or store, one step). */
function fakeStorage(start: unknown = undefined) {
  let value = start;
  const storage: DeviceStorage = {
    claim: async (candidate) => {
      if (typeof value !== "string" || !/^[0-9a-f-]{36}$/.test(value)) value = candidate;
      return value;
    },
  };
  return { storage, read: () => value };
}

describe("device id (made once per device)", () => {
  it("is made once and then always read back", async () => {
    const { storage, read } = fakeStorage();
    const first = await resolveDeviceId(storage, () => PHONE);
    const second = await resolveDeviceId(storage, () => PC);
    expect(first).toEqual({ id: PHONE, persisted: true });
    expect(second).toEqual({ id: PHONE, persisted: true });
    expect(read()).toBe(PHONE);
  });

  it("a broken stored value is replaced by a new id", async () => {
    const { storage } = fakeStorage("not-a-uuid");
    expect(await resolveDeviceId(storage, () => PC)).toEqual({ id: PC, persisted: true });
  });

  it("IndexedDB blocked (private window): a session id, marked as not kept", async () => {
    const blocked: DeviceStorage = {
      claim: async () => {
        throw new Error("InvalidStateError");
      },
    };
    expect(await resolveDeviceId(blocked, () => PC)).toEqual({ id: PC, persisted: false });
    expect(await resolveDeviceId(null, () => PC)).toEqual({ id: PC, persisted: false });
  });

  it("the session id stays the same for the whole session (one promise)", async () => {
    const first = await loadDeviceId();
    const second = await loadDeviceId();
    expect(second.id).toBe(first.id);
    expect(first.id).toMatch(/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/);
  });

  it("indexedDB that throws on access (blocked storage) still gives a session id", async () => {
    vi.resetModules();
    const descriptor = Object.getOwnPropertyDescriptor(globalThis, "indexedDB");
    Object.defineProperty(globalThis, "indexedDB", {
      configurable: true,
      get() {
        throw new Error("SecurityError");
      },
    });
    try {
      const fresh = await import("../offline/device");
      const result = await fresh.loadDeviceId();
      expect(result.persisted).toBe(false);
      expect((await fresh.loadDeviceId()).id).toBe(result.id);
    } finally {
      if (descriptor) Object.defineProperty(globalThis, "indexedDB", descriptor);
      else delete (globalThis as { indexedDB?: unknown }).indexedDB;
    }
  });

  it("logout and the page cache never touch the device id (own database, not cleared)", () => {
    const device = readFileSync("src/modules/attendance/offline/device.ts", "utf8");
    const store = readFileSync("src/modules/attendance/offline/store.ts", "utf8");
    const provider = readFileSync("src/modules/attendance/offline/sync-provider.tsx", "utf8");
    const worker = readFileSync("src/modules/pwa/service-worker.ts", "utf8");
    const sw = readFileSync("public/sw.js", "utf8");
    expect(device).toContain('const DB_NAME = "schoolflow-device"');
    for (const source of [store, provider, worker, sw]) {
      expect(source).not.toContain("schoolflow-device");
      expect(source).not.toMatch(/deleteDatabase/);
    }
    // Logout clears the pack and finished queue items of the queue database only.
    const logout = store.slice(store.indexOf("export async function clearOnLogout"));
    expect(logout.slice(0, logout.indexOf("\n}\n"))).toMatch(/\["pack", "queue"\]/);
  });
});

describe("queued requests carry the device id", () => {
  it("students, night and marks bodies have deviceId and the device times", () => {
    const [students] = enqueue([], save("b1"), 1);
    expect(requestFor(students!).body).toMatchObject({
      batchId: "b1",
      deviceId: PHONE,
      rows: [{ studentId: STUDENT, clientMarkedAt: AT }],
    });
    const [night] = enqueue([], save("b2", { kind: "night" }), 1);
    expect(requestFor(night!)).toMatchObject({
      url: "/api/v1/hostel-night",
      body: { deviceId: PHONE, hostelId: SECTION, rows: [{ status: "absent", clientMarkedAt: AT }] },
    });
    const [marks] = enqueue(
      [],
      save("b3", {
        kind: "marks",
        rows: [],
        marks: {
          examSubjectId: SECTION,
          sectionId: null,
          reason: null,
          rows: [{ studentId: STUDENT, component: "theory", marks: 40, absent: false, clientMarkedAt: AT }],
        },
      }),
      1,
    );
    expect(requestFor(marks!)).toMatchObject({
      url: "/api/v1/marks/sheet",
      body: { deviceId: PHONE, rows: [{ marks: 40, clientMarkedAt: AT }] },
    });
  });

  it("an item queued before D-148 (no device id) is sent without one (old rule on the server)", () => {
    const [old] = enqueue([], save("b1", { deviceId: undefined }), 1);
    expect(requestFor(old!).body).not.toHaveProperty("deviceId");
  });

  it("a merged save keeps one device id", () => {
    const first = enqueue([], save("b1"), 1);
    const merged = enqueue(first, save("b2", { rows: [{ id: STUDENT, typeId: "present", remark: null, clientMarkedAt: AT }] }), 2);
    expect(merged).toHaveLength(1);
    expect(merged[0]?.deviceId).toBe(PHONE);
  });
});

describe("online Save (D-148 rule 4)", () => {
  it("attendance and night: no clientMarkedAt, the device id and batch id stay", () => {
    for (const kind of ["students", "night"] as const) {
      const live = liveRequestFor(save("b1", { kind }));
      const body = live.body as { batchId: string; deviceId: string; rows: Record<string, unknown>[] };
      expect(body.batchId).toBe("b1");
      expect(body.deviceId).toBe(PHONE);
      expect(body.rows).toHaveLength(1);
      expect(body.rows[0]).not.toHaveProperty("clientMarkedAt");
      expect(live.url).toBe(requestFor(save("b1", { kind }) as QueueItem).url);
    }
  });

  it("marks: clientMarkedAt null (the schema's empty value)", () => {
    const live = liveRequestFor(
      save("b1", {
        kind: "marks",
        rows: [],
        marks: {
          examSubjectId: SECTION,
          sectionId: null,
          reason: null,
          rows: [{ studentId: STUDENT, component: "theory", marks: 60, absent: false, clientMarkedAt: AT }],
        },
      }),
    );
    expect(live.body).toMatchObject({ deviceId: PHONE, rows: [{ marks: 60, clientMarkedAt: null }] });
  });

  it("the queued copy of a failed online Save keeps its times (judged by the offline rule)", () => {
    const item = save("b1");
    const [queued] = enqueue([], item, 1, true);
    expect(requestFor(queued!).body).toMatchObject({ rows: [{ clientMarkedAt: AT }] });
    expect(queued?.batchId).toBe("b1");
  });

  it("the pages send their online Save through liveRequestFor", () => {
    for (const page of [
      "src/app/(app)/attendance/student-attendance-page.tsx",
      "src/app/(app)/boarding/hostel/night-tab.tsx",
      "src/app/(app)/academics/marks/marks-grid.tsx",
    ]) {
      const source = readFileSync(page, "utf8");
      expect(source, page).toContain("liveRequestFor(item)");
      expect(source, page).toContain("deviceId: offline.deviceId");
      expect(source, page).not.toMatch(/clientMarkedAt: row\.clientMarkedAt/);
    }
  });
});

describe("strict order and refusals are unchanged", () => {
  const items = () => {
    let list: QueueItem[] = [];
    list = enqueue(list, save("old"), 1);
    list = enqueue(list, save("new", { sectionId: "other-section" }), 2);
    return list;
  };

  it("oldest first, one at a time; an older item in backoff holds the newer one", () => {
    let list = items();
    expect(nextToSync(list, USER, 10)?.batchId).toBe("old");
    list = list.map((item) =>
      item.batchId === "old" ? afterSync(item, outcomeForError("TIMEOUT", "slow"), 10) : item,
    );
    expect(nextToSync(list, USER, 11)).toBeNull();
    expect(nextToSync(list, USER, 10 + 5_000)?.batchId).toBe("old");
  });

  it("a refused item is Not accepted and does not block the next one", () => {
    let list = items();
    list = list.map((item) =>
      item.batchId === "old" ? afterSync(item, outcomeForError("VALIDATION_ERROR", "bad"), 10) : item,
    );
    expect(list.find((item) => item.batchId === "old")?.status).toBe("failed");
    expect(nextToSync(list, USER, 11)?.batchId).toBe("new");
  });

  it("an other-device conflict ends as Conflict with the reason kept", () => {
    const [item] = enqueue([], save("b1"), 1);
    const done = afterSync(
      item!,
      {
        kind: "ok",
        result: {
          applied: 0,
          skipped: 0,
          conflicts: [
            {
              id: STUDENT,
              type_id: "present",
              remark: null,
              marked_at: AT,
              marked_by_name: "Fake Teacher",
              reason: "other_device",
              client_marked_at: "2026-11-29T03:20:00.000Z",
            },
          ],
        },
      },
      2,
    );
    expect(done.status).toBe("conflict");
    expect(done.conflicts[0]?.reason).toBe("other_device");
  });
});

describe("Pending Sync text", () => {
  it("the other device's conflict says only the time (Nepal time)", () => {
    const text = otherDeviceMessage({
      id: STUDENT,
      type_id: "present",
      remark: "private remark",
      marked_at: AT,
      marked_by_name: "Fake Teacher",
      reason: "other_device",
      client_marked_at: "2026-11-29T03:20:00.000Z",
    });
    expect(text).toBe("Your other device saved a newer mark (09:05).");
    expect(text).not.toMatch(/Fake Teacher|private|present/);
    expect(otherDeviceMessage({ id: STUDENT, type_id: "", remark: null, marked_at: "", marked_by_name: null })).toBe(
      "Your other device saved a newer mark.",
    );
    expect(shortTime("not a date")).toBeNull();
    expect(shortTime("2026-11-29T18:14:00.000Z")).toBe("23:59");
  });

  it("the page shows the other-device line apart from the other-user line", () => {
    const page = readFileSync("src/app/(app)/sync/pending-sync-page.tsx", "utf8");
    expect(page).toContain("isOtherDevice(conflict) ?");
    expect(page).toContain("otherDeviceMessage(conflict)");
    expect(page).toContain("clockWarning(clockSkewMs)");
    expect(page).toContain("devicePersisted === false");
  });
});

describe("device clock against the server's Date header", () => {
  const sample = (serverDate: string | null, sentAt: number, receivedAt = sentAt + 200) => ({
    serverDate,
    sentAt,
    receivedAt,
  });
  const server = Date.parse("2026-11-29T04:00:00.000Z");

  it("measures ahead (+) and behind (-) from the middle of the round trip", () => {
    expect(clockSkewMs(sample(new Date(server).toUTCString(), server + 400))).toBe(0);
    expect(clockSkewMs(sample(new Date(server).toUTCString(), server + 12 * 60_000))).toBe(12 * 60_000 - 400);
    expect(clockSkewMs(sample(new Date(server).toUTCString(), server - 15 * 60_000))).toBe(-15 * 60_000 - 400);
  });

  it("cannot tell without a Date header, with a bad one or after a very long round trip", () => {
    expect(clockSkewMs(sample(null, server))).toBeNull();
    expect(clockSkewMs(sample("yesterday-ish", server))).toBeNull();
    expect(clockSkewMs(sample(new Date(server).toUTCString(), server, server + 60_000))).toBeNull();
  });

  it("warns only beyond 10 minutes, saying ahead or behind", () => {
    expect(clockWarning(null)).toBeNull();
    expect(clockWarning(CLOCK_LIMIT_MS)).toBeNull();
    expect(clockWarning(-CLOCK_LIMIT_MS)).toBeNull();
    expect(clockWarning(11 * 60_000)).toMatch(/about 11 minutes ahead of the server/);
    expect(clockWarning(-25 * 60_000)).toMatch(/about 25 minutes behind the server/);
  });
});

describe("apiFetch reports the server's Date header", () => {
  afterEach(() => vi.unstubAllGlobals());

  it("on success and on a refusal; a throwing listener never breaks the request", async () => {
    const date = "Sun, 29 Nov 2026 04:00:00 GMT";
    vi.stubGlobal(
      "fetch",
      vi.fn(async (url: string) =>
        url.endsWith("/bad")
          ? new Response(JSON.stringify({ error: { code: "VALIDATION_ERROR", message: "No." } }), {
              status: 422,
              headers: { Date: date },
            })
          : new Response(JSON.stringify({ data: 1 }), { status: 200, headers: { Date: date } }),
      ),
    );
    const seen: (string | null)[] = [];
    const stop = watchServerClock((s) => seen.push(s.serverDate));
    const stopBroken = watchServerClock(() => {
      throw new Error("listener bug");
    });
    expect(await apiFetch<{ data: number }>("/api/v1/ok")).toEqual({ data: 1 });
    await expect(apiFetch("/api/v1/bad")).rejects.toMatchObject({ code: "VALIDATION_ERROR" });
    stop();
    stopBroken();
    await apiFetch("/api/v1/ok");
    expect(seen).toEqual([date, date]);
  });
});
