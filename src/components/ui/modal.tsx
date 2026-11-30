"use client";

import { useEffect, useRef, useState, type ReactNode } from "react";
import { createPortal } from "react-dom";
import { X } from "lucide-react";
import { cn } from "@/lib/cn";
import { focusableIn, trapTab } from "./focus";

export type ModalProps = {
  open: boolean;
  onClose: () => void;
  title: string;
  children: ReactNode;
  footer?: ReactNode;
  /** false while saving, so Esc and the backdrop cannot close it. */
  dismissible?: boolean;
  size?: "md" | "lg";
};

/**
 * Dialog over a dimmed page: Esc closes, Tab stays inside, focus returns after.
 * Built with a div overlay instead of <dialog>, whose ::backdrop cannot read
 * theme variables in Chrome 109.
 */
export function Modal({
  open,
  onClose,
  title,
  children,
  footer,
  dismissible = true,
  size = "md",
}: ModalProps) {
  const panelRef = useRef<HTMLDivElement>(null);
  const [mounted, setMounted] = useState(false);
  // Latest onClose without re-running the focus effect when the parent re-renders.
  const onCloseRef = useRef(onClose);
  const dismissibleRef = useRef(dismissible);
  useEffect(() => {
    onCloseRef.current = onClose;
    dismissibleRef.current = dismissible;
  });
  useEffect(() => setMounted(true), []);

  useEffect(() => {
    if (!open || !mounted || !panelRef.current) return;
    const panel = panelRef.current;
    const returnFocus = document.activeElement as HTMLElement | null;
    const preferred = panel.querySelector<HTMLElement>("[data-autofocus]");
    (preferred ?? focusableIn(panel)[0] ?? panel).focus();
    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";

    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape" && dismissibleRef.current) onCloseRef.current();
      trapTab(event, panel);
    };
    document.addEventListener("keydown", onKeyDown);
    return () => {
      document.removeEventListener("keydown", onKeyDown);
      document.body.style.overflow = previousOverflow;
      returnFocus?.focus();
    };
  }, [open, mounted]);

  if (!open || !mounted) return null;
  return createPortal(
    <div
      className="fixed inset-0 z-50 flex items-end justify-center bg-overlay sm:items-center sm:p-4"
      onMouseDown={(event) => {
        if (event.target === event.currentTarget && dismissible) onClose();
      }}
    >
      <div
        ref={panelRef}
        role="dialog"
        aria-modal="true"
        aria-label={title}
        tabIndex={-1}
        className={cn(
          "flex max-h-[90vh] w-full flex-col rounded-t bg-surface shadow-pop focus:outline-none sm:rounded",
          size === "lg" ? "sm:max-w-2xl" : "sm:max-w-md",
        )}
      >
        <div className="flex items-center justify-between border-b border-line px-4 py-1">
          <h2 className="text-lg font-medium text-ink">{title}</h2>
          <button
            type="button"
            onClick={onClose}
            disabled={!dismissible}
            aria-label="Close"
            className="flex h-tap w-11 items-center justify-center rounded text-ink-muted hover:bg-bg disabled:opacity-50 sm:h-8 sm:w-8"
          >
            <X className="size-4" aria-hidden />
          </button>
        </div>
        <div className="overflow-y-auto px-4 py-3">{children}</div>
        {footer && (
          <div className="flex justify-end gap-2 border-t border-line px-4 py-2">{footer}</div>
        )}
      </div>
    </div>,
    document.body,
  );
}
