import type { Metadata, Viewport } from "next";
import { connection } from "next/server";
import type { ReactNode } from "react";
import { ToastProvider } from "@/components/ui/toast";
import "@/styles/globals.css";

export const metadata: Metadata = {
  title: "SchoolFlow",
  description: "Boarding school ERP",
  // T7.2 (D-140): installable on Android, iOS and desktop Chrome.
  manifest: "/manifest.webmanifest",
  icons: { icon: "/icons/icon-192.png", apple: "/icons/apple-touch-icon.png" },
  appleWebApp: { capable: true, title: "SchoolFlow", statusBarStyle: "default" },
};

// The browser bar colour comes from the manifest's theme_color (no colour literal here, D-031).
export const viewport: Viewport = {
  width: "device-width",
  initialScale: 1,
};

/**
 * Every page is rendered per request (T7.4): the Content-Security-Policy nonce is new each
 * time and Next.js adds it to its scripts; a prerendered page would carry none and be blocked.
 */
export default async function RootLayout({ children }: { children: ReactNode }) {
  await connection();
  return (
    <html lang="en">
      <body className="min-h-screen bg-bg font-ui text-ink">
        <ToastProvider>{children}</ToastProvider>
      </body>
    </html>
  );
}
