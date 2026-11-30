"use client";

import { useEffect, useRef, type ReactNode } from "react";
import { cn } from "@/lib/cn";

type PopoverProps = {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  /** The trigger, usually a Button. It stays in the page flow. */
  anchor: ReactNode;
  children: ReactNode;
  align?: "start" | "end";
  label: string;
  className?: string;
};

/**
 * Our own popover (D-058): opens under its anchor, closes on outside click or
 * Escape, and gives focus back to the element that had it.
 */
export function Popover({
  open,
  onOpenChange,
  anchor,
  children,
  align = "start",
  label,
  className,
}: PopoverProps) {
  const rootRef = useRef<HTMLDivElement>(null);
  const panelRef = useRef<HTMLDivElement>(null);
  // Latest callback without re-running the effect when the parent re-renders.
  const onOpenChangeRef = useRef(onOpenChange);
  useEffect(() => {
    onOpenChangeRef.current = onOpenChange;
  });

  useEffect(() => {
    if (!open) return;
    const returnFocus = document.activeElement as HTMLElement | null;
    panelRef.current?.focus();

    const onPointerDown = (event: MouseEvent | TouchEvent) => {
      if (!rootRef.current?.contains(event.target as Node)) onOpenChangeRef.current(false);
    };
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key !== "Escape") return;
      event.stopPropagation();
      onOpenChangeRef.current(false);
      returnFocus?.focus();
    };
    document.addEventListener("mousedown", onPointerDown);
    document.addEventListener("touchstart", onPointerDown);
    document.addEventListener("keydown", onKeyDown);
    return () => {
      document.removeEventListener("mousedown", onPointerDown);
      document.removeEventListener("touchstart", onPointerDown);
      document.removeEventListener("keydown", onKeyDown);
    };
  }, [open]);

  return (
    <div ref={rootRef} className="relative inline-block">
      {anchor}
      {open && (
        <div
          ref={panelRef}
          role="dialog"
          aria-label={label}
          tabIndex={-1}
          className={cn(
            "absolute top-full z-40 mt-1 max-w-[calc(100vw-2rem)] rounded border border-line bg-surface p-2 shadow-pop focus:outline-none",
            align === "end" ? "right-0" : "left-0",
            className,
          )}
        >
          {children}
        </div>
      )}
    </div>
  );
}
