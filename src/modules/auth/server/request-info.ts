// Client IP for the login lockout, rate limits and the audit trail (D-152).
// The only place that reads forwarding headers. Which header is believed depends on
// TRUSTED_PROXY, because a header the client can set itself is not an address:
// - "vercel": Vercel's edge overwrites x-real-ip and x-forwarded-for with the address
//   it saw, so a client cannot spoof them.
// - "nginx": one Nginx in front (GO-LIVE §5). Only the last x-forwarded-for entry was
//   written by our proxy ($remote_addr); anything to its left came from the client.
// - unset / "none" (development, or a forgotten variable): no header is believed and
//   every request is "unknown". Fail-safe: a spoofed header never picks the lock bucket.

export type TrustedProxy = "vercel" | "nginx" | "none";

export const UNKNOWN_IP = "unknown";

let warned = false;

/** The proxy mode from TRUSTED_PROXY. Anything unrecognised is "none". */
export function trustedProxyMode(
  env: Record<string, string | undefined> = process.env,
): TrustedProxy {
  const value = env.TRUSTED_PROXY?.trim().toLowerCase();
  if (value === "vercel" || value === "nginx") return value;
  if (env.NODE_ENV === "production" && !warned) {
    warned = true;
    console.error("TRUSTED_PROXY is not set to vercel or nginx: client IPs are 'unknown'.");
  }
  return "none";
}

const IPV4 = /^(25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(\.(25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)){3}$/;
const IPV6 = /^[0-9a-f:]+(:\d{1,3}(\.\d{1,3}){3})?$/;

/** A plain IPv4 or IPv6 address in canonical-enough form, or null for anything else. */
export function normalizeIp(raw: string | null | undefined): string | null {
  const value = raw?.trim().toLowerCase();
  if (!value || value.length > 45) return null;
  const mapped = value.startsWith("::ffff:") ? value.slice(7) : value;
  if (IPV4.test(mapped)) return mapped;
  if (value.includes(":") && IPV6.test(value) && (value.match(/::/g) ?? []).length <= 1)
    return value;
  return null;
}

/** The last x-forwarded-for entry: the one the nearest proxy wrote. */
function lastForwarded(headers: Headers): string | null {
  const list = headers.get("x-forwarded-for");
  if (!list) return null;
  const parts = list.split(",");
  return parts[parts.length - 1] ?? null;
}

/** Client IP for the given proxy mode; UNKNOWN_IP when the trusted header is missing or bad. */
export function clientIpFrom(headers: Headers, mode: TrustedProxy): string {
  if (mode === "vercel") {
    return (
      normalizeIp(headers.get("x-real-ip")) ?? normalizeIp(lastForwarded(headers)) ?? UNKNOWN_IP
    );
  }
  if (mode === "nginx") return normalizeIp(lastForwarded(headers)) ?? UNKNOWN_IP;
  return UNKNOWN_IP;
}

/** Client IP for this deployment (TRUSTED_PROXY). Use this everywhere. */
export function clientIp(headers: Headers): string {
  return clientIpFrom(headers, trustedProxyMode());
}

/** Session cookies are Secure everywhere except plain-http development. */
export function secureCookies(): boolean {
  return process.env.NODE_ENV === "production";
}
