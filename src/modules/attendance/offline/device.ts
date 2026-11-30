import { openDB } from "idb";
import { newIdempotencyKey } from "@/lib/api-fetch";

// D-148: a random id for this device (browser profile), made once and kept in its own
// IndexedDB database. Logout and the page cache never touch it (they clear the queue
// database's finished items, the offline pack and the worker's page cache only). When
// IndexedDB does not work (some private windows), the id lives in memory for this
// session and Pending Sync says so.

export type DeviceId = { id: string; persisted: boolean };

const DB_NAME = "schoolflow-device";
const STORE = "device";
const KEY = "id";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/**
 * Storage used by the id (IndexedDB in the browser, a fake in tests). `claim` keeps the
 * stored id, or stores the candidate when there is none, in one transaction (two tabs
 * opening at once end with the same id), and answers the id now stored.
 */
export type DeviceStorage = {
  claim: (candidate: string) => Promise<unknown>;
};

/** The stored id when it is a valid one; otherwise a new one, stored. Never throws. */
export async function resolveDeviceId(
  storage: DeviceStorage | null,
  make: () => string = newIdempotencyKey,
): Promise<DeviceId> {
  const candidate = make();
  if (storage) {
    try {
      const stored = await storage.claim(candidate);
      if (typeof stored === "string" && UUID.test(stored)) return { id: stored, persisted: true };
    } catch {
      // Storage blocked: fall through to a session id.
    }
  }
  return { id: candidate, persisted: false };
}

function browserStorage(): DeviceStorage | null {
  // Some browsers throw on the very access to indexedDB when storage is blocked.
  try {
    if (typeof indexedDB === "undefined" || !indexedDB) return null;
  } catch {
    return null;
  }
  return {
    claim: async (candidate) => {
      const database = await openDB(DB_NAME, 1, {
        upgrade(db) {
          db.createObjectStore(STORE);
        },
      });
      const tx = database.transaction(STORE, "readwrite");
      const stored: unknown = await tx.store.get(KEY);
      const keep = typeof stored === "string" && UUID.test(stored) ? stored : candidate;
      if (keep !== stored) await tx.store.put(keep, KEY);
      await tx.done;
      database.close();
      return keep;
    },
  };
}

let current: Promise<DeviceId> | null = null;

/** This device's id; made once per device, the same promise for the whole session. */
export function loadDeviceId(): Promise<DeviceId> {
  if (!current) current = resolveDeviceId(browserStorage());
  return current;
}
