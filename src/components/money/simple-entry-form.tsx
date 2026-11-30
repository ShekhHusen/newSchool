"use client";

import { useState, type FormEvent, type ReactNode } from "react";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch, newIdempotencyKey } from "@/lib/api-fetch";

/**
 * Wraps a money form: confirmation popup, one Idempotency-Key per document (a retry or
 * a double click posts once), clear error, reset after saving.
 */
export function SimpleEntryForm({
  endpoint,
  valid,
  body,
  summary,
  submitLabel,
  onSaved,
  children,
}: {
  endpoint: string;
  valid: boolean;
  body: () => unknown;
  summary: string;
  submitLabel: string;
  onSaved: (data: Record<string, unknown>) => void;
  children: ReactNode;
}) {
  const toast = useToast();
  const [confirming, setConfirming] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [key, setKey] = useState(newIdempotencyKey());

  async function save() {
    try {
      const result = await apiFetch<{ data: Record<string, unknown> }>(endpoint, {
        money: true,
        idempotencyKey: key,
        json: body(),
      });
      setConfirming(false);
      setKey(newIdempotencyKey());
      const number =
        result.data.receipt_no ??
        result.data.voucher_no ??
        result.data.purchase_no ??
        result.data.payment_no ??
        result.data.sale_no ??
        result.data.advance_no ??
        result.data.entry_no ??
        "";
      toast.show(`Saved ${String(number)}.`);
      onSaved(result.data);
    } catch (cause) {
      setConfirming(false);
      setError(
        cause instanceof ApiError
          ? cause.message
          : "Could not save. Nothing was recorded; try again.",
      );
    }
  }

  return (
    <form
      className="grid gap-3 rounded border border-line p-3 sm:grid-cols-2 lg:grid-cols-3"
      noValidate
      onSubmit={(event: FormEvent) => {
        event.preventDefault();
        setError(null);
        if (valid) setConfirming(true);
      }}
    >
      {children}
      {error && (
        <p role="alert" className="text-sm text-alert sm:col-span-2 lg:col-span-3">
          {error}
        </p>
      )}
      <div className="sm:col-span-2 lg:col-span-3">
        <Button type="submit" disabled={!valid}>
          {submitLabel}
        </Button>
      </div>
      <ConfirmDialog
        open={confirming}
        title={`${submitLabel}?`}
        summary={summary}
        confirmLabel={submitLabel}
        onCancel={() => setConfirming(false)}
        onConfirm={save}
      />
    </form>
  );
}
