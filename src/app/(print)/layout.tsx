import type { ReactNode } from "react";

/** A4 print pages (PRD §7, DESIGN): no menu; the browser's Print prints just the page. */
export default function PrintLayout({ children }: { children: ReactNode }) {
  return (
    <main className="mx-auto w-full max-w-[210mm] bg-surface p-4 text-ink print:max-w-none print:p-0">
      {children}
    </main>
  );
}
