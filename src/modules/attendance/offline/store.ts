import { openDB, type DBSchema, type IDBPDatabase } from "idb";
import type { OfflinePack } from "../schemas";
import type { QueueItem } from "./queue";

// IndexedDB storage for the offline attendance queue and the read-only offline pack
// (D-022, D-101). Browser only; every call fails soft when storage is blocked.

interface OfflineDb extends DBSchema {
  queue: { key: string; value: QueueItem };
  pack: { key: string; value: OfflinePack };
}

const DB_NAME = "schoolflow-offline";
let dbPromise: Promise<IDBPDatabase<OfflineDb>> | null = null;

function db(): Promise<IDBPDatabase<OfflineDb>> {
  if (!dbPromise) {
    dbPromise = openDB<OfflineDb>(DB_NAME, 1, {
      upgrade(database) {
        database.createObjectStore("queue", { keyPath: "batchId" });
        database.createObjectStore("pack", { keyPath: "user_id" });
      },
    });
    dbPromise.catch(() => {
      dbPromise = null;
    });
  }
  return dbPromise;
}

export async function loadQueue(): Promise<QueueItem[]> {
  return (await db()).getAll("queue");
}

/** Writes the whole queue in one transaction (rows removed from the list are deleted). */
export async function saveQueue(items: readonly QueueItem[]): Promise<void> {
  const tx = (await db()).transaction("queue", "readwrite");
  const keep = new Set(items.map((item) => item.batchId));
  const keys = await tx.store.getAllKeys();
  await Promise.all([
    ...keys.filter((key) => !keep.has(key)).map((key) => tx.store.delete(key)),
    ...items.map((item) => tx.store.put(item)),
  ]);
  await tx.done;
}

export async function loadPack(userId: string): Promise<OfflinePack | null> {
  return (await (await db()).get("pack", userId)) ?? null;
}

/** Stores the user's pack and removes any other user's pack from this PC. */
export async function savePack(pack: OfflinePack): Promise<void> {
  const tx = (await db()).transaction("pack", "readwrite");
  const keys = await tx.store.getAllKeys();
  await Promise.all([
    ...keys.filter((key) => key !== pack.user_id).map((key) => tx.store.delete(key)),
    tx.store.put(pack),
  ]);
  await tx.done;
}

/** Removes other users' packs (their queue stays for them; packs can be fetched again). */
export async function dropOtherPacks(userId: string): Promise<void> {
  const tx = (await db()).transaction("pack", "readwrite");
  const keys = await tx.store.getAllKeys();
  await Promise.all(keys.filter((key) => key !== userId).map((key) => tx.store.delete(key)));
  await tx.done;
}

/** Logout: the pack goes, finished items go; unsynced items stay for the same user. */
export async function clearOnLogout(userId: string, finished: readonly string[]): Promise<void> {
  const database = await db();
  const tx = database.transaction(["pack", "queue"], "readwrite");
  await Promise.all([
    tx.objectStore("pack").delete(userId),
    ...finished.map((id) => tx.objectStore("queue").delete(id)),
  ]);
  await tx.done;
}

/** The T2.2 localStorage helper is replaced by this queue: remove its leftovers. */
export function removeOldUnsavedMarks(): void {
  try {
    const old: string[] = [];
    for (let index = 0; index < window.localStorage.length; index++) {
      const key = window.localStorage.key(index);
      if (key && key.startsWith("sf-att-unsaved:")) old.push(key);
    }
    for (const key of old) window.localStorage.removeItem(key);
  } catch {
    // Storage blocked: nothing to clean.
  }
}
