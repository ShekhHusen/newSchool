"use client";

import { useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch, newIdempotencyKey } from "@/lib/api-fetch";
import { formatRs } from "@/lib/format";
import { SMS_DISABLED_MESSAGE } from "@/modules/sms/schemas";
import type { OutstandingRow } from "./message-modal";

/** Is SMS on for this school? (null while loading) */
export function useSmsEnabled(): boolean | null {
  const [enabled, setEnabled] = useState<boolean | null>(null);
  useEffect(() => {
    apiFetch<{ data: { enabled: boolean } }>("/api/v1/sms/status")
      .then((body) => setEnabled(body.data.enabled))
      .catch(() => setEnabled(false));
  }, []);
  return enabled;
}

/**
 * "Send by SMS" for one student (T4.3 + T5.2): confirm, then the server reads the amount,
 * queues the SMS through the same queue and logs the reminder (channel sms).
 */
export function SmsReminderButton({
  row,
  enabled,
  onSent,
}: {
  row: OutstandingRow;
  enabled: boolean;
  onSent: () => void;
}) {
  const toast = useToast();
  const [confirm, setConfirm] = useState(false);
  const [key, setKey] = useState(newIdempotencyKey);

  async function send() {
    try {
      await apiFetch("/api/v1/collection-reminders/sms", {
        method: "POST",
        idempotencyKey: key,
        json: { studentId: row.student_id },
      });
      toast.show(`SMS queued for ${row.full_name}'s guardian.`);
      setKey(newIdempotencyKey());
      onSent();
    } catch (cause) {
      toast.show(cause instanceof ApiError ? cause.message : "Could not queue the SMS.", "alert");
    } finally {
      setConfirm(false);
    }
  }

  return (
    <>
      <Button
        size="sm"
        variant="secondary"
        onClick={() => setConfirm(true)}
        disabled={!enabled || !row.has_mobile}
        disabledReason={!enabled ? SMS_DISABLED_MESSAGE : "The guardian has no mobile number."}
      >
        Send by SMS
      </Button>
      <ConfirmDialog
        open={confirm}
        title="Send the reminder by SMS?"
        summary={`${row.full_name} (${row.student_no}): due ${formatRs(row.due_paisa)}, to ${row.guardian_phone ?? ""}. The amount is checked again when it is sent.`}
        confirmLabel="Send SMS"
        tone="primary"
        onConfirm={send}
        onCancel={() => setConfirm(false)}
      />
    </>
  );
}
