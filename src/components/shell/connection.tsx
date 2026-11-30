"use client";

import { useSyncExternalStore } from "react";
import Link from "@/components/ui/app-link";
import { CloudUpload, RefreshCw, Wifi, WifiOff } from "lucide-react";
import { useOfflineSync } from "@/modules/attendance/offline/sync-provider";

function subscribe(onChange: () => void) {
  window.addEventListener("online", onChange);
  window.addEventListener("offline", onChange);
  return () => {
    window.removeEventListener("online", onChange);
    window.removeEventListener("offline", onChange);
  };
}

/** Browser connection state; assumes online during server rendering. */
export function useOnline(): boolean {
  return useSyncExternalStore(
    subscribe,
    () => navigator.onLine,
    () => true,
  );
}

// DESIGN §8 / D-067: attendance is kept on the device (T2.2b); money never is (D-024).
export const OFFLINE_MESSAGE = "No internet. Attendance is saved on this device.";

/** Top bar indicator (DESIGN §8): Online, Offline, Syncing, N pending; opens Pending Sync. */
export function ConnectionIndicator() {
  const online = useOnline();
  const { unsynced, conflicts, syncing } = useOfflineSync();
  const pending =
    unsynced > 0 ? `${unsynced} pending` : conflicts > 0 ? `${conflicts} to review` : null;
  const text = !online ? "Offline" : syncing ? "Syncing" : (pending ?? "Online");
  const Icon = !online ? WifiOff : syncing ? RefreshCw : pending ? CloudUpload : Wifi;
  const quiet = online && !syncing && !pending;
  return (
    <Link
      href="/sync"
      role="status"
      className="flex items-center gap-1 whitespace-nowrap rounded px-1 text-xs text-ink-muted hover:bg-bg"
      title={!online && pending ? `Offline · ${pending}` : text}
    >
      <Icon className={quiet ? "size-4 text-primary" : "size-4"} aria-hidden />
      <span className={quiet ? "sr-only sm:not-sr-only" : undefined}>
        {text}
        {!online && pending ? ` · ${pending}` : ""}
      </span>
    </Link>
  );
}

/** Neutral dark line under the top bar while offline (D-067). */
export function OfflineBanner() {
  const online = useOnline();
  if (online) return null;
  return (
    <div
      role="alert"
      className="sticky top-topbar z-20 -mx-3 flex items-center gap-2 bg-ink px-3 py-2 text-sm text-surface"
    >
      <WifiOff className="size-4 shrink-0" aria-hidden />
      {OFFLINE_MESSAGE}
    </div>
  );
}
