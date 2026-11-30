/* SchoolFlow service worker (T7.2, D-140, D-149; ARCHITECTURE §6 and §14, SECURITY §5-§6).
 * - Static files (/_next/static, /fonts, /icons) are cache-first: their names change with
 *   every build, so a cached copy is never stale.
 * - The pages that work offline (attendance, night roll call, marks entry, Pending Sync)
 *   are network-first; the last copy opened online is kept so they reload offline. Every
 *   other page offline shows /offline.html.
 * - D-149: the kept pages belong to ONE user. The app tells the worker who is signed in
 *   ({ type: "user", id }); pages go into that user's own cache ("sf-pages-<id>") and only
 *   that user's copies are served. A new user, logout, the login page ({ type: "clear-pages" })
 *   or a page answered with the login page (session ended) delete every kept page. The user
 *   is kept in the "sf-meta" cache, read on every page request (a worker may be restarted).
 * - /api is NEVER cached (no personal or financial answer is stored by the worker); the
 *   offline data is the app's own IndexedDB queue and pack (D-022).
 * Plain ES2017 for Chrome 109 and iOS Safari. */
var VERSION = "sf-v2";
var STATIC_CACHE = VERSION + "-static";
var PAGE_PREFIX = "sf-pages-";
var META_CACHE = "sf-meta";
var USER_KEY = "/__sf-user";
var PRECACHE = ["/offline.html", "/offline.css", "/manifest.webmanifest", "/icons/icon-192.png", "/icons/icon-512.png"];
var OFFLINE_PAGES = ["/attendance", "/boarding/hostel", "/academics/marks", "/sync"];
var STATIC_LIMIT = 400;

self.addEventListener("install", function (event) {
  event.waitUntil(
    caches.open(STATIC_CACHE).then(function (cache) {
      return cache.addAll(PRECACHE);
    }).then(function () {
      return self.skipWaiting();
    })
  );
});

self.addEventListener("activate", function (event) {
  event.waitUntil(
    caches.keys().then(function (keys) {
      return Promise.all(
        keys.filter(function (key) {
          return key !== STATIC_CACHE && key !== META_CACHE && key.indexOf(PAGE_PREFIX) !== 0;
        }).map(function (key) {
          return caches.delete(key);
        })
      );
    }).then(function () {
      return self.clients.claim();
    })
  );
});

function isStatic(url) {
  return url.pathname.indexOf("/_next/static/") === 0 || url.pathname.indexOf("/fonts/") === 0 ||
    url.pathname.indexOf("/icons/") === 0;
}

function isOfflinePage(url) {
  return OFFLINE_PAGES.indexOf(url.pathname) >= 0;
}

/** The signed-in user the app last named, or "" (then no page is kept or served). */
function currentUser() {
  return caches.open(META_CACHE).then(function (cache) {
    return cache.match(USER_KEY);
  }).then(function (hit) {
    return hit ? hit.text() : "";
  }).then(function (id) {
    return /^[0-9a-f-]{36}$/.test(id) ? id : "";
  });
}

/** Deletes the kept pages of every user except `keep` (a user id, or "" for all). */
function clearPages(keep) {
  return caches.keys().then(function (keys) {
    return Promise.all(keys.filter(function (key) {
      return key.indexOf(PAGE_PREFIX) === 0 && key !== PAGE_PREFIX + keep;
    }).map(function (key) {
      return caches.delete(key);
    }));
  });
}

function forgetUser() {
  return caches.delete(META_CACHE).then(function () {
    return clearPages("");
  });
}

function setUser(id) {
  if (!/^[0-9a-f-]{36}$/.test(id || "")) return forgetUser();
  return clearPages(id).then(function () {
    return caches.open(META_CACHE);
  }).then(function (cache) {
    return cache.put(USER_KEY, new Response(id));
  });
}

function trim(cache) {
  return cache.keys().then(function (keys) {
    var extra = keys.length - STATIC_LIMIT;
    return Promise.all(keys.slice(0, Math.max(0, extra)).map(function (key) {
      return cache.delete(key);
    }));
  });
}

function cacheFirst(request) {
  return caches.open(STATIC_CACHE).then(function (cache) {
    return cache.match(request).then(function (hit) {
      if (hit) return hit;
      return fetch(request).then(function (response) {
        if (response.ok && response.type === "basic") {
          cache.put(request, response.clone()).then(function () { return trim(cache); });
        }
        return response;
      });
    });
  });
}

function offlineFallback() {
  return caches.match("/offline.html");
}

function sentToLogin(response) {
  if (!response.redirected || !response.url) return false;
  return new URL(response.url).pathname === "/login";
}

function pageNetworkFirst(request, url) {
  return fetch(request).then(function (response) {
    if (sentToLogin(response)) {
      // The session ended: nobody's kept pages stay on this device.
      return forgetUser().then(function () { return response; });
    }
    var html = (response.headers.get("content-type") || "").indexOf("text/html") >= 0;
    // Only a real page of the signed-in user (not a redirect, not an error page) is kept.
    if (response.ok && !response.redirected && html && isOfflinePage(url)) {
      var copy = response.clone();
      return currentUser().then(function (user) {
        if (user) caches.open(PAGE_PREFIX + user).then(function (cache) { cache.put(url.pathname, copy); });
        return response;
      });
    }
    return response;
  }).catch(function () {
    if (!isOfflinePage(url)) return offlineFallback();
    return currentUser().then(function (user) {
      if (!user) return offlineFallback();
      return caches.open(PAGE_PREFIX + user).then(function (cache) {
        return cache.match(url.pathname);
      }).then(function (hit) {
        return hit || offlineFallback();
      });
    });
  });
}

self.addEventListener("fetch", function (event) {
  var request = event.request;
  if (request.method !== "GET") return;
  var url = new URL(request.url);
  if (url.origin !== self.location.origin) return;
  if (url.pathname.indexOf("/api/") === 0) return; // never cached
  if (request.headers.get("RSC") || url.searchParams.has("_rsc")) return; // Next.js data requests
  if (isStatic(url)) {
    event.respondWith(cacheFirst(request));
    return;
  }
  if (request.mode === "navigate") {
    event.respondWith(pageNetworkFirst(request, url));
  }
});

self.addEventListener("message", function (event) {
  var data = event.data || {};
  if (data.type === "logout" || data.type === "clear-pages") {
    event.waitUntil(forgetUser());
  } else if (data.type === "user") {
    event.waitUntil(setUser(String(data.id || "")));
  }
});
