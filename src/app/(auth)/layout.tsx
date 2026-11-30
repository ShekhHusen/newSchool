import type { ReactNode } from "react";

/** Sign-in screens (DESIGN §11): one small centred card, no menu. */
export default function AuthLayout({ children }: { children: ReactNode }) {
  return (
    <main className="flex min-h-screen items-start justify-center bg-bg px-4 py-12 sm:items-center">
      <div className="w-full max-w-sm rounded border border-line bg-surface p-5">{children}</div>
    </main>
  );
}
