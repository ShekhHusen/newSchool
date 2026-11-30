import { readFileSync } from "node:fs";
import { runInNewContext } from "node:vm";
import { describe, expect, it } from "vitest";
import { offlinePageCsp } from "@/lib/security-headers";

/*
 * T7.2 (D-140): public/sw.js run in a fake worker scope (fake caches and fetch). /api is never
 * answered or stored by the worker; static files are cache-first; the offline pages reload
 * from the last copy; other pages offline show /offline.html; a redirect (to the login page)
 * is never kept; logout deletes the page cache. D-149: the kept pages belong to one user;
 * another user, the login page and an ended session delete them.
 */
type Handler = (event: FakeEvent) => void;
type FakeEvent = {
  request?: FakeRequest;
  data?: unknown;
  respondWith?: (answer: Promise<FakeResponse>) => void;
  waitUntil: (work: Promise<unknown>) => void;
};
type FakeRequest = { url: string; method: string; mode: string; headers: Map<string, string> };
type FakeResponse = {
  ok: boolean;
  type: string;
  redirected: boolean;
  url?: string;
  body: string;
  text: () => Promise<string>;
  headers: { get: (name: string) => string | null };
  clone: () => FakeResponse;
};

const ORIGIN = "https://school.example";
const U1 = "6f1f6c3e-0000-4000-8000-00000000aa01";
const U2 = "6f1f6c3e-0000-4000-8000-00000000aa02";

function response(body: string, options: Partial<FakeResponse> & { contentType?: string } = {}): FakeResponse {
  const made: FakeResponse = {
    ok: options.ok ?? true,
    type: options.type ?? "basic",
    redirected: options.redirected ?? false,
    url: options.url,
    body,
    text: async () => body,
    headers: { get: (name) => (name.toLowerCase() === "content-type" ? (options.contentType ?? "text/html") : null) },
    clone: () => made,
  };
  return made;
}

function worker() {
  const stores = new Map<string, Map<string, FakeResponse>>();
  const keyOf = (request: string | FakeRequest) => {
    const url = new URL(typeof request === "string" ? request : request.url, ORIGIN);
    return url.pathname + url.search;
  };
  const cacheFor = (name: string) => {
    if (!stores.has(name)) stores.set(name, new Map());
    const store = stores.get(name)!;
    return {
      match: async (request: string | FakeRequest) => store.get(keyOf(request)),
      put: async (request: string | FakeRequest, value: FakeResponse) => void store.set(keyOf(request), value),
      addAll: async (urls: string[]) => urls.forEach((url) => store.set(url, response(`precached ${url}`))),
      keys: async () => [...store.keys()],
      delete: async (request: string) => store.delete(request),
    };
  };
  const caches = {
    open: async (name: string) => cacheFor(name),
    keys: async () => [...stores.keys()],
    delete: async (name: string) => stores.delete(name),
    match: async (request: string) => {
      for (const store of stores.values()) {
        const hit = store.get(keyOf(request));
        if (hit) return hit;
      }
      return undefined;
    },
  };
  const net = { online: true, calls: [] as string[], answer: (url: string) => response(`network ${url}`) };
  const handlers = new Map<string, Handler>();
  const self = {
    location: { origin: ORIGIN },
    addEventListener: (type: string, handler: Handler) => handlers.set(type, handler),
    skipWaiting: async () => undefined,
    clients: { claim: async () => undefined },
  };
  const fetch = async (request: FakeRequest) => {
    net.calls.push(new URL(request.url).pathname);
    if (!net.online) throw new TypeError("Failed to fetch");
    return net.answer(new URL(request.url).pathname);
  };
  const Response = function (body: string) {
    return response(body, { contentType: "text/plain" });
  };
  runInNewContext(readFileSync("public/sw.js", "utf8"), { self, caches, fetch, URL, Promise, Response });

  const pending: Promise<unknown>[] = [];
  const dispatch = async (type: string, event: Partial<FakeEvent>) => {
    let answer: Promise<FakeResponse> | undefined;
    handlers.get(type)?.({
      ...event,
      respondWith: (value) => (answer = value),
      waitUntil: (work) => void pending.push(work),
    } as FakeEvent);
    await Promise.all(pending.splice(0));
    const result = answer ? await answer : undefined;
    await new Promise((done) => setTimeout(done, 0)); // let cache puts finish
    return result;
  };
  const get = (path: string, mode = "no-cors", headers: [string, string][] = []) =>
    dispatch("fetch", { request: { url: ORIGIN + path, method: "GET", mode, headers: new Map(headers) } as FakeRequest });
  const signIn = (id: string) => dispatch("message", { data: { type: "user", id } });
  const pageCaches = () => [...stores.keys()].filter((name) => name.startsWith("sf-pages"));
  return { stores, net, dispatch, get, signIn, pageCaches };
}

const pagesOf = (sw: ReturnType<typeof worker>, user: string) => sw.stores.get(`sf-pages-${user}`);

describe("service worker (public/sw.js)", () => {
  it("never answers or stores /api, POST or Next.js data requests", async () => {
    const sw = worker();
    await sw.dispatch("install", {});
    await sw.signIn(U1);
    expect(await sw.get("/api/v1/attendance/students?sectionId=x&date=2026-11-28")).toBeUndefined();
    expect(await sw.dispatch("fetch", { request: { url: `${ORIGIN}/api/v1/hostel-night`, method: "PUT", mode: "cors", headers: new Map() } })).toBeUndefined();
    expect(await sw.get("/attendance?_rsc=abc")).toBeUndefined();
    expect(await sw.get("/attendance", "cors", [["RSC", "1"]])).toBeUndefined();
    const stored = [...sw.stores.values()].flatMap((store) => [...store.keys()]);
    expect(stored.some((key) => key.startsWith("/api/"))).toBe(false);
  });

  it("static files are cache-first: the second request does not go to the network", async () => {
    const sw = worker();
    await sw.get("/_next/static/chunks/app-123.js");
    sw.net.online = false;
    expect((await sw.get("/_next/static/chunks/app-123.js"))?.body).toBe("network /_next/static/chunks/app-123.js");
    expect(sw.net.calls.filter((path) => path.endsWith("app-123.js"))).toHaveLength(1);
  });

  it("offline pages reload from the signed-in user's last copy; others show /offline.html", async () => {
    const sw = worker();
    await sw.dispatch("install", {});
    await sw.signIn(U1);
    await sw.get("/attendance", "navigate");
    await sw.get("/money-in/fees", "navigate");
    sw.net.online = false;
    expect((await sw.get("/attendance", "navigate"))?.body).toBe("network /attendance");
    expect((await sw.get("/money-in/fees", "navigate"))?.body).toBe("precached /offline.html");
    expect((await sw.get("/boarding/hostel", "navigate"))?.body).toBe("precached /offline.html");
    expect(pagesOf(sw, U1)?.has("/money-in/fees")).toBe(false);
    expect(sw.stores.has("sf-pages")).toBe(false);
  });

  it("D-149: with no user named, no page is kept or served", async () => {
    const sw = worker();
    await sw.dispatch("install", {});
    await sw.get("/attendance", "navigate");
    expect(sw.pageCaches()).toEqual([]);
    sw.net.online = false;
    expect((await sw.get("/attendance", "navigate"))?.body).toBe("precached /offline.html");
  });

  it("D-149: another user on the same device never gets the first user's pages", async () => {
    const sw = worker();
    await sw.dispatch("install", {});
    await sw.signIn(U1);
    await sw.get("/attendance", "navigate");
    expect(pagesOf(sw, U1)?.has("/attendance")).toBe(true);
    await sw.signIn(U2);
    expect(pagesOf(sw, U1)).toBeUndefined();
    sw.net.online = false;
    expect((await sw.get("/attendance", "navigate"))?.body).toBe("precached /offline.html");
    sw.net.online = true;
    await sw.get("/sync", "navigate");
    expect([...(pagesOf(sw, U2)?.keys() ?? [])]).toEqual(["/sync"]);
  });

  it("D-149: the same user signing in again keeps their own pages", async () => {
    const sw = worker();
    await sw.dispatch("install", {});
    await sw.signIn(U1);
    await sw.get("/attendance", "navigate");
    await sw.signIn(U1);
    sw.net.online = false;
    expect((await sw.get("/attendance", "navigate"))?.body).toBe("network /attendance");
  });

  it("an error page is never kept; a redirect to the login page (session ended) clears every page", async () => {
    const sw = worker();
    await sw.dispatch("install", {});
    await sw.signIn(U1);
    await sw.get("/attendance", "navigate");
    sw.net.answer = (url) => response(`error ${url}`, { ok: false });
    await sw.get("/academics/marks", "navigate");
    expect(pagesOf(sw, U1)?.has("/academics/marks")).toBe(false);
    sw.net.answer = (url) => response(`login for ${url}`, { redirected: true, url: `${ORIGIN}/login?next=${url}` });
    await sw.get("/sync", "navigate");
    expect(sw.pageCaches()).toEqual([]);
    expect(sw.stores.has("sf-meta")).toBe(false);
    sw.net.online = false;
    expect((await sw.get("/attendance", "navigate"))?.body).toBe("precached /offline.html");
  });

  it("a redirect elsewhere is not kept and clears nothing", async () => {
    const sw = worker();
    await sw.signIn(U1);
    await sw.get("/attendance", "navigate");
    sw.net.answer = (url) => response(`moved ${url}`, { redirected: true, url: `${ORIGIN}/sync` });
    await sw.get("/sync", "navigate");
    expect([...(pagesOf(sw, U1)?.keys() ?? [])]).toEqual(["/attendance"]);
  });

  it("logout and the login page (clear-pages) delete every kept page and forget the user", async () => {
    for (const type of ["logout", "clear-pages"]) {
      const sw = worker();
      await sw.dispatch("install", {});
      await sw.signIn(U1);
      await sw.get("/attendance", "navigate");
      await sw.dispatch("message", { data: { type } });
      expect(sw.pageCaches()).toEqual([]);
      expect(sw.stores.has("sf-meta")).toBe(false);
      await sw.get("/attendance", "navigate");
      expect(sw.pageCaches()).toEqual([]);
    }
  });

  it("a user id that is not a uuid is not taken (no cache name from page data)", async () => {
    const sw = worker();
    await sw.signIn("../evil");
    await sw.get("/attendance", "navigate");
    expect(sw.pageCaches()).toEqual([]);
  });

  it("a new version deletes old caches (the shared sf-pages of v1 too) and keeps the user's", async () => {
    const sw = worker();
    await sw.dispatch("install", {});
    await sw.signIn(U1);
    await sw.get("/attendance", "navigate");
    sw.stores.set("sf-v1-static", new Map());
    sw.stores.set("sf-pages", new Map());
    await sw.dispatch("activate", {});
    expect(sw.stores.has("sf-v1-static")).toBe(false);
    expect(sw.stores.has("sf-pages")).toBe(false);
    expect(sw.stores.has("sf-v2-static")).toBe(true);
    expect(pagesOf(sw, U1)?.has("/attendance")).toBe(true);
    expect(sw.stores.get("sf-v2-static")?.has("/offline.css")).toBe(true);
  });
});

describe("PWA files", () => {
  it("the manifest is installable (name, standalone, 192 and 512 icons, maskable) and the files exist", () => {
    const manifest = JSON.parse(readFileSync("public/manifest.webmanifest", "utf8"));
    expect(manifest).toMatchObject({ name: "SchoolFlow", display: "standalone", start_url: "/" });
    const sizes = manifest.icons.map((icon: { sizes: string }) => icon.sizes);
    expect(sizes).toEqual(expect.arrayContaining(["192x192", "512x512"]));
    expect(manifest.icons.some((icon: { purpose: string }) => icon.purpose === "maskable")).toBe(true);
    for (const icon of manifest.icons) expect(() => readFileSync(`public${icon.src}`)).not.toThrow();
  });
  it("the middleware leaves the worker, manifest, offline page and its stylesheet public", () => {
    const middleware = readFileSync("src/middleware.ts", "utf8");
    for (const file of ["sw\\\\.js", "manifest\\\\.webmanifest", "offline\\\\.html", "offline\\\\.css"]) {
      expect(middleware).toContain(file);
    }
  });
  it("the worker is plain ES2017 (Chrome 109, iOS Safari): no modules, optional chaining or ??", () => {
    const source = readFileSync("public/sw.js", "utf8");
    expect(source).not.toMatch(/\?\.|\?\?|^\s*import |^\s*export /m);
  });
  it("D-149: the offline page has no inline style or script and takes /offline.css", () => {
    const html = readFileSync("public/offline.html", "utf8");
    expect(html).not.toMatch(/<style|<script|\sstyle=|\son[a-z]+=/i);
    expect(html).toContain('<link rel="stylesheet" href="/offline.css" />');
    expect(readFileSync("public/offline.css", "utf8")).toMatch(/body\s*\{/);
  });
  it("D-149: the offline page is served with a strict CSP (no inline style, no script)", () => {
    const csp = offlinePageCsp();
    expect(csp).toContain("style-src 'self'");
    expect(csp).toContain("script-src 'none'");
    expect(csp).not.toContain("unsafe-inline");
    const config = readFileSync("next.config.ts", "utf8");
    expect(config).toContain('source: "/offline.html"');
    expect(config).toContain("offlinePageCsp()");
  });
});
