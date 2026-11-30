"use client";

import { useEffect, useRef } from "react";
import { apiFetch } from "@/lib/api-fetch";
import { AUTH_LIMITS } from "@/modules/auth/config";
import { useOfflineSync } from "@/modules/attendance/offline/sync-provider";

const ACTIVITY_EVENTS = ["pointerdown", "keydown", "wheel", "touchstart"] as const;

/**
 * Shared school PCs (SECURITY §2): after the idle setting (default 60 minutes) without input the browser
 * signs out and shows the login page. While the user is active it tells the server
 * every few minutes, so a long form does not hit the server-side idle limit.
 */
export function IdleLogout({ idleMinutes }: { idleMinutes: number }) {
  // Idle sign-out keeps unsynced attendance for the same user but drops the class list (T2.2b).
  const { prepareLogout } = useOfflineSync();
  const prepare = useRef(prepareLogout);
  useEffect(() => {
    prepare.current = prepareLogout;
  }, [prepareLogout]);
  useEffect(() => {
    const idleMs = idleMinutes * 60_000;
    const beatMs = AUTH_LIMITS.heartbeatMinutes * 60_000;
    let lastActivity = Date.now();
    let lastBeat = Date.now();

    const onActivity = () => {
      lastActivity = Date.now();
      if (lastActivity - lastBeat > beatMs) {
        lastBeat = lastActivity;
        apiFetch("/api/v1/auth/heartbeat", { method: "POST", retries: 0 }).catch(() => undefined);
      }
    };

    const timer = window.setInterval(() => {
      if (Date.now() - lastActivity < idleMs) return;
      window.clearInterval(timer);
      prepare
        .current()
        .then(() => apiFetch("/api/v1/auth/logout", { method: "POST", retries: 0 }))
        .catch(() => undefined)
        .finally(() => window.location.assign("/login?reason=idle"));
    }, 30_000);

    for (const name of ACTIVITY_EVENTS) {
      window.addEventListener(name, onActivity, { passive: true });
    }
    return () => {
      window.clearInterval(timer);
      for (const name of ACTIVITY_EVENTS) window.removeEventListener(name, onActivity);
    };
  }, [idleMinutes]);
  return null;
}
