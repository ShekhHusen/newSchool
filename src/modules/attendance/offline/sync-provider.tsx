"use client";

import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useRef,
  useState,
  type ReactNode,
} from "react";
import { ApiError, apiFetch, watchServerClock } from "@/lib/api-fetch";
import { announceUser, clearPageCache, registerServiceWorker } from "@/modules/pwa/service-worker";
import type { OfflinePack, SyncResult } from "../schemas";
import {
  afterSync,
  enqueue,
  finishedIds,
  itemsOf,
  nextDueAt,
  nextToSync,
  outcomeForError,
  packFor,
  requestFor,
  resetStuck,
  unsyncedCount,
  type NewSave,
  type QueueItem,
  type SyncOutcome,
} from "./queue";
import {
  clearOnLogout,
  dropOtherPacks,
  loadPack,
  loadQueue,
  removeOldUnsavedMarks,
  savePack,
  saveQueue,
} from "./store";
import { clockSkewMs } from "./clock";
import { loadDeviceId } from "./device";
import { packNeedsRefresh } from "./pack";
import { todayAd } from "@/lib/dates-bs";

// Runs the offline queue (attendance and marks) for the signed-in user (D-022, D-101): sync on load,
// on reconnect and on app focus, one batch at a time, backoff retry. The server dedupes
// by batchId, so a send that is repeated after a lost answer is safe.

type OfflineSync = {
  userId: string;
  /** The signed-in user's items only. */
  items: QueueItem[];
  unsynced: number;
  conflicts: number;
  syncing: boolean;
  pack: OfflinePack | null;
  /** Goes up after every batch the server accepted (pages reload their data). */
  version: number;
  /** D-148: this device's id (null for a moment while it loads). */
  deviceId: string | null;
  /** D-148: false = IndexedDB does not work here; the id is for this session only. */
  devicePersisted: boolean | null;
  /** D-148: this device's clock minus the server's, in whole minutes as ms (null = not known yet). */
  clockSkewMs: number | null;
  syncNow: () => void;
  enqueueSave: (save: Omit<NewSave, "userId">, attempted?: boolean) => Promise<void>;
  retry: (batchId: string) => void;
  remove: (batchId: string) => void;
  /** Before sign out: drops the pack and finished items; unsynced items stay. */
  prepareLogout: () => Promise<void>;
};

const OfflineSyncContext = createContext<OfflineSync | null>(null);

export function useOfflineSync(): OfflineSync {
  const value = useContext(OfflineSyncContext);
  if (!value) throw new Error("useOfflineSync needs OfflineSyncProvider.");
  return value;
}

const isOnline = () => typeof navigator === "undefined" || navigator.onLine !== false;

async function send(item: QueueItem): Promise<SyncOutcome> {
  try {
    const request = requestFor(item);
    const body = await apiFetch<{ data: SyncResult }>(request.url, {
      method: "PUT",
      json: request.body,
      idempotencyKey: item.batchId,
      retries: 1,
    });
    return { kind: "ok", result: body.data };
  } catch (cause) {
    if (cause instanceof ApiError) return outcomeForError(cause.code, cause.message);
    return { kind: "retry", message: "Could not reach the server." };
  }
}

export function OfflineSyncProvider({ userId, children }: { userId: string; children: ReactNode }) {
  const [items, setItems] = useState<QueueItem[]>([]);
  const [pack, setPack] = useState<OfflinePack | null>(null);
  const [syncing, setSyncing] = useState(false);
  const [version, setVersion] = useState(0);
  const [device, setDevice] = useState<{ id: string; persisted: boolean } | null>(null);
  const [clockSkew, setClockSkew] = useState<number | null>(null);
  const itemsRef = useRef<QueueItem[]>([]);
  const busy = useRef(false);
  const loaded = useRef(false);
  const timer = useRef<number | null>(null);

  const persist = useCallback((next: QueueItem[]) => {
    itemsRef.current = next;
    setItems(next);
    saveQueue(next).catch(() => undefined);
  }, []);

  const runSync = useCallback(async () => {
    if (busy.current || !loaded.current) return;
    busy.current = true;
    setSyncing(true);
    try {
      for (;;) {
        if (!isOnline()) break;
        const item = nextToSync(itemsRef.current, userId, Date.now());
        if (!item) break;
        persist(
          itemsRef.current.map((row) =>
            row.batchId === item.batchId ? { ...row, status: "syncing" } : row,
          ),
        );
        const outcome = await send(item);
        persist(
          itemsRef.current.map((row) =>
            row.batchId === item.batchId ? afterSync(item, outcome, Date.now()) : row,
          ),
        );
        if (outcome.kind === "ok") setVersion((value) => value + 1);
        if (outcome.kind === "signed-out" || outcome.kind === "retry") break;
      }
    } finally {
      busy.current = false;
      setSyncing(false);
      if (timer.current !== null) window.clearTimeout(timer.current);
      const due = nextDueAt(itemsRef.current, userId);
      if (due !== null) {
        timer.current = window.setTimeout(() => void runSync(), Math.max(1_000, due - Date.now()));
      }
    }
  }, [persist, userId]);

  const refreshPack = useCallback(() => {
    if (!isOnline()) return;
    apiFetch<{ data: OfflinePack }>("/api/v1/me/offline-pack")
      .then((body) => {
        if (body.data.user_id !== userId) return;
        setPack(body.data);
        return savePack(body.data);
      })
      .catch(() => undefined);
  }, [userId]);

  useEffect(() => {
    registerServiceWorker();
  }, []);

  // D-148: the device id (made once, kept across logins) and the server clock.
  useEffect(() => {
    loadDeviceId()
      .then(setDevice)
      .catch(() => undefined);
    return watchServerClock((sample) => {
      const skew = clockSkewMs(sample);
      // Whole minutes, so the provider re-renders only when the difference really moves.
      if (skew !== null) setClockSkew(Math.round(skew / 60_000) * 60_000);
    });
  }, []);

  // D-149: the worker keeps and serves only this user's offline pages.
  useEffect(() => {
    announceUser(userId);
  }, [userId]);

  useEffect(() => {
    removeOldUnsavedMarks();
    dropOtherPacks(userId).catch(() => undefined);
    // Perf phase 2: an empty pack of today (nothing to mark offline) younger than 15
    // minutes is not asked for again; any other pack is refreshed on every start, as before.
    loadPack(userId)
      .then((stored) => {
        const own = packFor(stored, userId);
        setPack((current) => current ?? own);
        if (packNeedsRefresh(own, Date.now(), todayAd())) refreshPack();
      })
      .catch(() => refreshPack());
    loadQueue()
      .then((stored) => persist(resetStuck(stored)))
      .catch(() => undefined)
      .finally(() => {
        loaded.current = true;
        void runSync();
      });

    const onOnline = () => {
      void runSync();
      refreshPack();
    };
    const onFocus = () => void runSync();
    const onVisible = () => {
      if (document.visibilityState === "visible") void runSync();
    };
    window.addEventListener("online", onOnline);
    window.addEventListener("focus", onFocus);
    document.addEventListener("visibilitychange", onVisible);
    return () => {
      window.removeEventListener("online", onOnline);
      window.removeEventListener("focus", onFocus);
      document.removeEventListener("visibilitychange", onVisible);
      if (timer.current !== null) window.clearTimeout(timer.current);
    };
  }, [userId, persist, runSync, refreshPack]);

  const value = useMemo<OfflineSync>(() => {
    const own = itemsOf(items, userId);
    return {
      userId,
      items: own,
      unsynced: unsyncedCount(items, userId),
      conflicts: own.filter((item) => item.status === "conflict").length,
      syncing,
      pack: packFor(pack, userId),
      version,
      deviceId: device?.id ?? null,
      devicePersisted: device?.persisted ?? null,
      clockSkewMs: clockSkew,
      syncNow: () => void runSync(),
      enqueueSave: async (save, attempted = false) => {
        // D-148: every queued save carries this device's id.
        const { id: deviceId } = await loadDeviceId();
        const next = enqueue(
          itemsRef.current,
          { ...save, deviceId: save.deviceId ?? deviceId, userId },
          Date.now(),
          attempted,
        );
        itemsRef.current = next;
        setItems(next);
        // Awaited: the page says "Saved on this device" only once it is stored.
        await saveQueue(next);
        void runSync();
      },
      retry: (batchId) => {
        persist(
          itemsRef.current.map((item) =>
            item.batchId === batchId && item.userId === userId
              ? { ...item, status: "pending", nextAttemptAt: Date.now(), error: null }
              : item,
          ),
        );
        void runSync();
      },
      remove: (batchId) =>
        persist(
          itemsRef.current.filter((item) => !(item.batchId === batchId && item.userId === userId)),
        ),
      prepareLogout: async () => {
        await clearPageCache();
        const finished = finishedIds(itemsRef.current, userId);
        const done = new Set(finished);
        const next = itemsRef.current.filter((item) => !done.has(item.batchId));
        itemsRef.current = next;
        setItems(next);
        setPack(null);
        await clearOnLogout(userId, finished).catch(() => undefined);
      },
    };
  }, [items, pack, syncing, version, device, clockSkew, userId, runSync, persist]);

  return <OfflineSyncContext.Provider value={value}>{children}</OfflineSyncContext.Provider>;
}
