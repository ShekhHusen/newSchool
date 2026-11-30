"use client";

import { useId, useState, type FormEvent, type ReactNode } from "react";
import { Button } from "./button";
import { Modal } from "./modal";

export type ConfirmDialogProps = {
  open: boolean;
  title: string;
  /** What will happen, e.g. "Reverse receipt SR-2083-000124, Rs. 3,000.00, Ram Shrestha?" */
  summary: ReactNode;
  confirmLabel: string;
  tone?: "primary" | "danger";
  /** Ask for a reason (reverse, adjust, back-dated entries). */
  reasonRequired?: boolean;
  onConfirm: (reason: string) => Promise<void> | void;
  onCancel: () => void;
};

const MIN_REASON = 3;

/** Confirmation for delete, reverse, adjust, verify and run actions (DESIGN §4). */
export function ConfirmDialog({
  open,
  title,
  summary,
  confirmLabel,
  tone = "danger",
  reasonRequired = false,
  onConfirm,
  onCancel,
}: ConfirmDialogProps) {
  const reasonId = useId();
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const reasonMissing = reasonRequired && reason.trim().length < MIN_REASON;

  function close() {
    setReason("");
    setError(null);
    onCancel();
  }

  async function submit(event: FormEvent) {
    event.preventDefault();
    if (reasonMissing || busy) return;
    setBusy(true);
    setError(null);
    try {
      await onConfirm(reason.trim());
      setReason("");
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "Could not complete. Try again.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <Modal open={open} onClose={close} title={title} dismissible={!busy}>
      <form onSubmit={submit} className="flex flex-col gap-3">
        <div className="text-base text-ink">{summary}</div>
        {reasonRequired && (
          <div className="flex flex-col gap-1">
            <label htmlFor={reasonId} className="text-sm font-medium">
              Reason <span className="text-alert">*</span>
            </label>
            <textarea
              id={reasonId}
              data-autofocus
              rows={2}
              value={reason}
              onChange={(event) => setReason(event.target.value)}
              className="w-full rounded border border-line-strong bg-surface px-3 py-2 text-base focus:border-primary focus:outline-none"
            />
          </div>
        )}
        {error && (
          <p role="alert" className="text-sm text-alert">
            {error}
          </p>
        )}
        <div className="flex justify-end gap-2 pt-1">
          <Button variant="secondary" onClick={close} disabled={busy}>
            Cancel
          </Button>
          <Button
            type="submit"
            variant={tone === "danger" ? "danger" : "primary"}
            loading={busy}
            disabled={reasonMissing}
            disabledReason="Enter a reason first."
            data-autofocus={reasonRequired ? undefined : true}
          >
            {confirmLabel}
          </Button>
        </div>
      </form>
    </Modal>
  );
}
