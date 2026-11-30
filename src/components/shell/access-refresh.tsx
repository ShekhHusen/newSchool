"use client";

import { usePathname, useRouter } from "next/navigation";
import { useEffect, useRef } from "react";
import { accessSignature } from "@/config/modules";
import { apiFetch } from "@/lib/api-fetch";
import type { Role } from "@/lib/roles";

/** At most one check a minute (each one is a request, which the idle clock counts). */
const MIN_GAP_MS = 60_000;

type Me = { roles: Role[]; isWarden?: boolean; isHealthStaff?: boolean };

/**
 * D-147 (A4): the menu is built by the layout, which a click inside the app does not reload.
 * When the user moves to another page or comes back to the tab (never on a timer, so the idle
 * logout still works), get_me() is asked again; if the Owner named this user health room
 * staff or a warden (or removed them) since, the layout is fetched again and the menu item
 * appears or goes, with no new sign-in. Renders nothing.
 */
export function AccessRefresh({ roles, warden, health }: { roles: readonly Role[]; warden: boolean; health: boolean }) {
  const router = useRouter();
  const pathname = usePathname();
  const shown = accessSignature({ roles, isWarden: warden, isHealthStaff: health });
  const lastCheck = useRef(Date.now());

  useEffect(() => {
    const check = () => {
      if (document.visibilityState !== "visible" || Date.now() - lastCheck.current < MIN_GAP_MS) return;
      lastCheck.current = Date.now();
      apiFetch<{ data: Me }>("/api/v1/me", { retries: 0 })
        .then((body) => {
          if (accessSignature(body.data) !== shown) router.refresh();
        })
        .catch(() => undefined);
    };
    check();
    document.addEventListener("visibilitychange", check);
    return () => document.removeEventListener("visibilitychange", check);
  }, [pathname, router, shown]);

  return null;
}
