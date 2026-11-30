import type { NextConfig } from "next";
import { offlinePageCsp, staticSecurityHeaders } from "./src/lib/security-headers";

const nextConfig: NextConfig = {
  reactStrictMode: true,
  poweredByHeader: false,
  // T7.4 (SECURITY §6): on every response; the CSP with its nonce comes from the middleware.
  async headers() {
    return [
      { source: "/:path*", headers: staticSecurityHeaders(process.env.NODE_ENV === "production") },
      // D-149: the static offline page gets its own strict CSP (no middleware runs for it).
      { source: "/offline.html", headers: [{ key: "Content-Security-Policy", value: offlinePageCsp() }] },
    ];
  },
};

export default nextConfig;
