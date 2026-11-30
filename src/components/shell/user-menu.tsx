"use client";

import { useState } from "react";
import { LogOut, UserRound } from "lucide-react";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { apiFetch } from "@/lib/api-fetch";
import { useOfflineSync } from "@/modules/attendance/offline/sync-provider";

/** Top-bar user name and Sign out (T1.2); warns first when attendance is not synced (T2.2b). */
export function UserMenu({ fullName, username }: { fullName: string; username: string }) {
  const [busy, setBusy] = useState(false);
  const [warn, setWarn] = useState(false);
  const { unsynced, prepareLogout } = useOfflineSync();

  async function signOut() {
    setWarn(false);
    setBusy(true);
    await prepareLogout();
    await apiFetch("/api/v1/auth/logout", { method: "POST" }).catch(() => undefined);
    window.location.assign("/login?reason=signedout");
  }

  return (
    <div className="flex items-center gap-1">
      <span className="hidden items-center gap-1 text-sm text-ink md:flex" title={username}>
        <UserRound className="size-4 text-ink-muted" aria-hidden />
        <span className="max-w-40 truncate">{fullName}</span>
      </span>
      <Button
        variant="ghost"
        size="sm"
        onClick={() => (unsynced > 0 ? setWarn(true) : void signOut())}
        loading={busy}
        aria-label="Sign out"
      >
        <LogOut className="size-4" aria-hidden />
        <span className="hidden sm:inline">Sign out</span>
      </Button>
      <ConfirmDialog
        open={warn}
        title="Attendance not sent yet"
        summary={`${unsynced} attendance save(s) are still on this device. They stay here and are sent when you sign in again on this PC. Open Pending Sync to send them now, or sign out anyway.`}
        confirmLabel="Sign out anyway"
        onConfirm={signOut}
        onCancel={() => setWarn(false)}
      />
    </div>
  );
}
