/*
 * T7.4 (SECURITY §6, D-142): HTTP security headers.
 * - Content-Security-Policy with a fresh nonce per request (set by the middleware): only
 *   our own scripts and Next.js's nonce'd inline scripts run; no eval in production; no
 *   plugins; no framing by other sites; forms post only to us. Styles allow inline
 *   attributes (React style={...}); images also from the Supabase project (signed URLs).
 * - The other headers go on every response (next.config.ts), static files included.
 * Pure functions, unit-tested; no secrets here (the Supabase URL is public).
 */

export function makeNonce(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(16));
  let text = "";
  for (const byte of bytes) text += String.fromCharCode(byte);
  return btoa(text);
}

export function contentSecurityPolicy(input: { nonce: string; dev: boolean; supabaseUrl: string }): string {
  const supabase = new URL(input.supabaseUrl).origin;
  const directives: [string, string[]][] = [
    ["default-src", ["'self'"]],
    // 'strict-dynamic': scripts loaded by a trusted (nonce'd) script may run; React dev
    // needs eval for its error overlay only in development.
    ["script-src", ["'self'", `'nonce-${input.nonce}'`, "'strict-dynamic'", ...(input.dev ? ["'unsafe-eval'"] : [])]],
    ["style-src", ["'self'", "'unsafe-inline'"]],
    ["img-src", ["'self'", "data:", "blob:", supabase]],
    ["font-src", ["'self'"]],
    ["connect-src", ["'self'", ...(input.dev ? ["ws:"] : [])]],
    ["worker-src", ["'self'"]],
    ["manifest-src", ["'self'"]],
    ["frame-src", ["'self'"]],
    ["object-src", ["'none'"]],
    ["base-uri", ["'self'"]],
    ["form-action", ["'self'"]],
    ["frame-ancestors", ["'self'"]],
  ];
  const text = directives.map(([name, values]) => `${name} ${values.join(" ")}`).join("; ");
  return input.dev ? text : `${text}; upgrade-insecure-requests`;
}

/**
 * D-149 (B6): the policy of public/offline.html (a static file, no middleware, no nonce). It
 * is the production policy made stricter: no script at all and no inline style, so the page
 * must take its style from /offline.css. The worker serves its cached copy with this header.
 */
export function offlinePageCsp(): string {
  return [
    "default-src 'self'",
    "script-src 'none'",
    "style-src 'self'",
    "img-src 'self'",
    "font-src 'self'",
    "connect-src 'none'",
    "object-src 'none'",
    "base-uri 'self'",
    "form-action 'self'",
    "frame-ancestors 'self'",
  ].join("; ");
}

/** Headers for every response, including static files (next.config.ts headers()). */
export function staticSecurityHeaders(production: boolean): { key: string; value: string }[] {
  return [
    { key: "X-Content-Type-Options", value: "nosniff" },
    { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
    { key: "X-Frame-Options", value: "SAMEORIGIN" },
    { key: "Cross-Origin-Opener-Policy", value: "same-origin" },
    // The attendance and marks pages use none of these; photos are picked as files.
    { key: "Permissions-Policy", value: "camera=(), microphone=(), geolocation=(), payment=(), usb=()" },
    { key: "X-DNS-Prefetch-Control", value: "off" },
    // HTTPS only, for two years, once the school's domain is on HTTPS (production).
    ...(production ? [{ key: "Strict-Transport-Security", value: "max-age=63072000; includeSubDomains" }] : []),
  ];
}

/**
 * CSRF (SECURITY §6): a state-changing request to /api must come from our own pages.
 * Browsers send Sec-Fetch-Site (Chrome 76+, Safari 16.4+) and Origin on POST/PUT/
 * PATCH/DELETE; another site's page is refused even on the same parent domain. Requests
 * with neither header are not from a browser page (SMS provider webhook, the worker's
 * cron): they carry no session cookie of a user's browser and check their own secret.
 */
export function crossSiteWrite(method: string, headers: Headers): boolean {
  if (["GET", "HEAD", "OPTIONS"].includes(method.toUpperCase())) return false;
  const site = headers.get("sec-fetch-site");
  if (site) return site !== "same-origin";
  const origin = headers.get("origin");
  if (!origin) return false;
  const host = headers.get("x-forwarded-host")?.split(",")[0]?.trim() || headers.get("host");
  try {
    return !host || new URL(origin).host !== host;
  } catch {
    return true;
  }
}
