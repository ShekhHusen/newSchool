import type { ReactNode } from "react";

/** Student / guardian portal (T5.3): its own frame, no staff menu, phone first. */
export default function PortalLayout({ children }: { children: ReactNode }) {
  return <main className="mx-auto flex w-full max-w-3xl flex-col gap-4 px-4 py-4">{children}</main>;
}
