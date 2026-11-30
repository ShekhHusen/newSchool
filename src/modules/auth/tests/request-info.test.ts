import { describe, expect, it } from "vitest";
import { UNKNOWN_IP, clientIpFrom, normalizeIp, trustedProxyMode } from "../server/request-info";

const h = (values: Record<string, string>) => new Headers(values);

describe("trustedProxyMode", () => {
  it("accepts vercel and nginx in any case", () => {
    expect(trustedProxyMode({ TRUSTED_PROXY: "vercel" })).toBe("vercel");
    expect(trustedProxyMode({ TRUSTED_PROXY: " NGINX " })).toBe("nginx");
  });
  it("is none when unset or unknown", () => {
    expect(trustedProxyMode({})).toBe("none");
    expect(trustedProxyMode({ TRUSTED_PROXY: "cloudflare" })).toBe("none");
    expect(trustedProxyMode({ TRUSTED_PROXY: "true" })).toBe("none");
  });
});

describe("normalizeIp", () => {
  it("keeps valid IPv4 and IPv6", () => {
    expect(normalizeIp(" 203.0.113.7 ")).toBe("203.0.113.7");
    expect(normalizeIp("2001:DB8::1")).toBe("2001:db8::1");
    expect(normalizeIp("::ffff:198.51.100.4")).toBe("198.51.100.4");
  });
  it("refuses junk, ports, names and oversized values", () => {
    for (const bad of [
      "",
      "unknown",
      "256.1.1.1",
      "1.2.3",
      "1.2.3.4:80",
      "evil.com",
      "1.2.3.4; drop table",
      "1::2::3",
      "a".repeat(60),
      "<script>",
    ]) {
      expect(normalizeIp(bad)).toBeNull();
    }
  });
});

describe("clientIpFrom", () => {
  const spoofed = { "x-forwarded-for": "1.1.1.1, 9.9.9.9", "x-real-ip": "1.1.1.1" };

  it("none: never believes a header (development / variable missing)", () => {
    expect(clientIpFrom(h(spoofed), "none")).toBe(UNKNOWN_IP);
    expect(clientIpFrom(h({}), "none")).toBe(UNKNOWN_IP);
  });

  it("nginx: takes only the last x-forwarded-for entry (the one Nginx wrote)", () => {
    // Client sent "x-forwarded-for: 1.1.1.1"; Nginx appended the real 9.9.9.9.
    expect(clientIpFrom(h(spoofed), "nginx")).toBe("9.9.9.9");
    expect(clientIpFrom(h({ "x-forwarded-for": "9.9.9.9" }), "nginx")).toBe("9.9.9.9");
  });

  it("nginx: ignores x-real-ip, which the client can send", () => {
    expect(clientIpFrom(h({ "x-real-ip": "1.1.1.1" }), "nginx")).toBe(UNKNOWN_IP);
  });

  it("vercel: uses x-real-ip, else the last x-forwarded-for entry", () => {
    expect(
      clientIpFrom(h({ "x-real-ip": "9.9.9.9", "x-forwarded-for": "9.9.9.9" }), "vercel"),
    ).toBe("9.9.9.9");
    expect(clientIpFrom(h({ "x-forwarded-for": "1.1.1.1, 9.9.9.9" }), "vercel")).toBe("9.9.9.9");
  });

  it("a garbage trusted header gives unknown, not the raw text", () => {
    expect(clientIpFrom(h({ "x-forwarded-for": "1.1.1.1, not-an-ip" }), "nginx")).toBe(UNKNOWN_IP);
    expect(clientIpFrom(h({ "x-real-ip": "x".repeat(500) }), "vercel")).toBe(UNKNOWN_IP);
  });

  it("a client cannot pick a new lock bucket by changing the left entries", () => {
    const a = clientIpFrom(h({ "x-forwarded-for": "10.0.0.1, 9.9.9.9" }), "nginx");
    const b = clientIpFrom(h({ "x-forwarded-for": "10.0.0.2, 9.9.9.9" }), "nginx");
    expect(a).toBe(b);
  });
});
