"use client";

import { useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Modal } from "@/components/ui/modal";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch, newIdempotencyKey } from "@/lib/api-fetch";

/**
 * Reverse a posted entry (T1.16, FR-19): reason required; the original keeps its number
 * and shows REVERSED; the reversal is dated today. Owner and Accountant only (API 403).
 */
export function ReverseDialog({
  entryId,
  title,
  summary,
  onClose,
  onDone,
}: {
  entryId: string | null;
  title: string;
  summary: string;
  onClose: () => void;
  onDone: () => void;
}) {
  const toast = useToast();
  const [reason, setReason] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const [key, setKey] = useState(newIdempotencyKey());
  // The entry is in a closed fiscal year: it is corrected in the open year instead (D-119).
  const [closedYear, setClosedYear] = useState(false);

  useEffect(() => {
    setReason("");
    setError(null);
    setClosedYear(false);
    setKey(newIdempotencyKey());
  }, [entryId]);

  async function reverse() {
    if (!entryId) return;
    setSaving(true);
    setError(null);
    try {
      const result = await apiFetch<{ data: { pending?: boolean } }>(
        `/api/v1/entries/${entryId}/reverse`,
        { money: true, idempotencyKey: key, json: { reason } },
      );
      // Owner-approval setting on (D-027): the reversal waits for the Owner.
      toast.show(result.data.pending ? "Sent to the Owner for approval." : "Reversed.");
      onDone();
    } catch (cause) {
      if (
        cause instanceof ApiError &&
        cause.details.some((detail) => detail.issue === "CLOSED_PERIOD")
      ) {
        setClosedYear(true);
        setKey(newIdempotencyKey());
        setError(null);
      } else {
        setError(cause instanceof ApiError ? cause.message : "Could not reverse. Try again.");
      }
    } finally {
      setSaving(false);
    }
  }

  async function correct() {
    if (!entryId) return;
    setSaving(true);
    setError(null);
    try {
      await apiFetch(`/api/v1/entries/${entryId}/correct-closed`, {
        money: true,
        idempotencyKey: key,
        json: { reason },
      });
      toast.show("Correction posted today in the open year.");
      onDone();
    } catch (cause) {
      setError(
        cause instanceof ApiError ? cause.message : "Could not post the correction. Try again.",
      );
    } finally {
      setSaving(false);
    }
  }

  return (
    <Modal
      open={entryId !== null}
      onClose={onClose}
      dismissible={!saving}
      title={title}
      footer={
        <>
          <Button variant="secondary" onClick={onClose} disabled={saving}>
            Cancel
          </Button>
          <Button
            variant="danger"
            loading={saving}
            disabled={reason.trim().length < 3}
            onClick={() => void (closedYear ? correct() : reverse())}
          >
            {closedYear ? "Post correction in the open year" : "Reverse"}
          </Button>
        </>
      }
    >
      <div className="flex flex-col gap-3">
        <p className="text-base text-ink">{summary} Nothing is deleted.</p>
        {closedYear && (
          <p className="text-sm text-alert">
            This entry is in a closed fiscal year and cannot be reversed. The Owner can post its
            opposite as a correction dated today in the open year, linked to it. Check the reason
            and confirm.
          </p>
        )}
        <Input
          label="Reason"
          required
          value={reason}
          maxLength={300}
          onChange={(event) => setReason(event.target.value)}
        />
        {error && (
          <p role="alert" className="text-sm text-alert">
            {error}
          </p>
        )}
      </div>
    </Modal>
  );
}
