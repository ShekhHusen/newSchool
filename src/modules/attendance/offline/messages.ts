import type { SyncConflict } from "../schemas";

// D-148: Pending Sync texts of the two-device rule.

/** "09:05" in Nepal time (the school's day), from an ISO timestamp; null when unreadable. */
export function shortTime(iso: string | null | undefined): string | null {
  if (!iso) return null;
  const at = new Date(iso);
  if (Number.isNaN(at.getTime())) return null;
  return at.toLocaleTimeString("en-GB", {
    hour: "2-digit",
    minute: "2-digit",
    hour12: false,
    timeZone: "Asia/Kathmandu",
  });
}

export const isOtherDevice = (conflict: SyncConflict) => conflict.reason === "other_device";

/** The text for a conflict with the same user's other device: only the time it saved. */
export function otherDeviceMessage(conflict: SyncConflict): string {
  const time = shortTime(conflict.client_marked_at);
  return time
    ? `Your other device saved a newer mark (${time}).`
    : "Your other device saved a newer mark.";
}

/** Shown when this browser cannot keep the device id (and the queue) in IndexedDB. */
export const SESSION_DEVICE_WARNING =
  "This browser is not keeping data (a private window?). Saves made here are kept only until the page is closed. Use a normal window for offline marking.";
