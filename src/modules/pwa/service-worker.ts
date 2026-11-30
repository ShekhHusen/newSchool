"use client";

/**
 * T7.2 (D-140): the service worker in public/sw.js caches static files and the last copy of
 * the offline pages (attendance, night roll call, marks, Pending Sync); /api is never cached.
 * Registered only in production builds (a dev worker would serve stale code).
 * D-149: the kept pages belong to one user ("sf-pages-<user id>"); the app names the user,
 * and logout or the login page deletes every kept page.
 */
export const PAGE_CACHE_PREFIX = "sf-pages";
export const META_CACHE = "sf-meta";

export function registerServiceWorker(env: string | undefined = process.env.NODE_ENV): boolean {
  if (env !== "production" || typeof navigator === "undefined" || !("serviceWorker" in navigator)) return false;
  navigator.serviceWorker.register("/sw.js", { scope: "/" }).catch(() => undefined);
  return true;
}

/** Tells the worker who is signed in, so it keeps and serves only this user's pages. */
export function announceUser(userId: string): void {
  try {
    navigator.serviceWorker?.ready
      .then((registration) => registration.active?.postMessage({ type: "user", id: userId }))
      .catch(() => undefined);
  } catch {
    // No worker (development, or blocked): nothing is kept anyway.
  }
}

/**
 * Logout, the login page and a session that ended: every kept page goes (all users), and the
 * worker forgets the user (the offline queue is handled by the sync provider).
 */
export async function clearPageCache(reason: "logout" | "clear-pages" = "logout"): Promise<void> {
  try {
    if (typeof caches !== "undefined") {
      const names = await caches.keys();
      await Promise.all(
        names
          .filter((name) => name.startsWith(PAGE_CACHE_PREFIX) || name === META_CACHE)
          .map((name) => caches.delete(name)),
      );
    }
    navigator.serviceWorker?.controller?.postMessage({ type: reason });
  } catch {
    // Storage blocked: nothing to clear.
  }
}
