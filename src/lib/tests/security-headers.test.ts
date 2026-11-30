import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { contentSecurityPolicy, crossSiteWrite, makeNonce, staticSecurityHeaders } from "../security-headers";

/* T7.4 (SECURITY §6, D-142): CSP, the static headers and the cross-site write check. */
const policy = (dev = false) =>
  contentSecurityPolicy({ nonce: "abc123==", dev, supabaseUrl: "https://example-project.supabase.co" });
const directive = (text: string, name: string) =>
  text.split("; ").find((part) => part.startsWith(`${name} `)) ?? "";

describe("Content-Security-Policy", () => {
  it("production: nonce scripts only, no eval, no inline scripts, no plugins, no foreign framing", () => {
    const csp = policy();
    expect(directive(csp, "script-src")).toBe("script-src 'self' 'nonce-abc123==' 'strict-dynamic'");
    expect(csp).not.toContain("unsafe-eval");
    expect(directive(csp, "script-src")).not.toContain("unsafe-inline");
    expect(directive(csp, "object-src")).toBe("object-src 'none'");
    expect(directive(csp, "frame-ancestors")).toBe("frame-ancestors 'self'");
    expect(directive(csp, "form-action")).toBe("form-action 'self'");
    expect(directive(csp, "base-uri")).toBe("base-uri 'self'");
    expect(directive(csp, "connect-src")).toBe("connect-src 'self'");
    expect(directive(csp, "img-src")).toBe("img-src 'self' data: blob: https://example-project.supabase.co");
    expect(csp.endsWith("upgrade-insecure-requests")).toBe(true);
  });
  it("development adds only eval and the reload socket", () => {
    expect(directive(policy(true), "script-src")).toContain("'unsafe-eval'");
    expect(directive(policy(true), "connect-src")).toBe("connect-src 'self' ws:");
  });
  it("a new nonce every time (16 random bytes, base64)", () => {
    const nonces = new Set(Array.from({ length: 50 }, makeNonce));
    expect(nonces.size).toBe(50);
    for (const nonce of nonces) expect(nonce).toMatch(/^[A-Za-z0-9+/]{22}==$/);
  });
});

describe("static security headers", () => {
  it("nosniff, referrer, framing, opener, permissions; HSTS only in production", () => {
    const keys = (production: boolean) => staticSecurityHeaders(production).map((header) => header.key);
    expect(keys(false)).toEqual(
      expect.arrayContaining(["X-Content-Type-Options", "Referrer-Policy", "X-Frame-Options", "Cross-Origin-Opener-Policy", "Permissions-Policy"]),
    );
    expect(keys(false)).not.toContain("Strict-Transport-Security");
    expect(staticSecurityHeaders(true).find((header) => header.key === "Strict-Transport-Security")?.value).toBe(
      "max-age=63072000; includeSubDomains",
    );
  });
  it("next.config.ts sends them on every path and hides the X-Powered-By header", () => {
    const config = readFileSync("next.config.ts", "utf8");
    expect(config).toContain('source: "/:path*"');
    expect(config).toContain("poweredByHeader: false");
  });
  it("the middleware sets the CSP and the request nonce", () => {
    const middleware = readFileSync("src/middleware.ts", "utf8");
    expect(middleware).toContain('headers.set("Content-Security-Policy", csp)');
    expect(middleware).toContain("crossSiteWrite(request.method, request.headers)");
  });
});

describe("cross-site writes (CSRF)", () => {
  const headers = (entries: Record<string, string>) => new Headers(entries);
  it("reads are never blocked", () => {
    expect(crossSiteWrite("GET", headers({ "sec-fetch-site": "cross-site" }))).toBe(false);
  });
  it("browsers with Sec-Fetch-Site: only same-origin writes pass (a sibling subdomain is refused)", () => {
    expect(crossSiteWrite("POST", headers({ "sec-fetch-site": "same-origin" }))).toBe(false);
    expect(crossSiteWrite("POST", headers({ "sec-fetch-site": "same-site" }))).toBe(true);
    expect(crossSiteWrite("DELETE", headers({ "sec-fetch-site": "cross-site" }))).toBe(true);
  });
  it("older Safari: the Origin header must match the host (also behind the VPS proxy)", () => {
    expect(crossSiteWrite("POST", headers({ origin: "https://school.example", host: "school.example" }))).toBe(false);
    expect(crossSiteWrite("POST", headers({ origin: "https://school.example", host: "localhost:3000", "x-forwarded-host": "school.example" }))).toBe(false);
    expect(crossSiteWrite("PUT", headers({ origin: "https://evil.example", host: "school.example" }))).toBe(true);
    expect(crossSiteWrite("POST", headers({ origin: "null", host: "school.example" }))).toBe(true);
  });
  it("server-to-server calls (SMS webhook, worker cron) have neither header and check their own secret", () => {
    expect(crossSiteWrite("POST", headers({ host: "school.example" }))).toBe(false);
  });
});
