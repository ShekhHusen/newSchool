"use client";

import { useState } from "react";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { Input } from "@/components/ui/input";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch, newIdempotencyKey } from "@/lib/api-fetch";
import { SMS_DISABLED_MESSAGE, type PublicSmsSettings } from "@/modules/sms/schemas";

/** Delivery report address and a new secret (shown once). */
export function WebhookPanel({
  settings,
  onChange,
}: {
  settings: PublicSmsSettings;
  onChange: (settings: PublicSmsSettings) => void;
}) {
  const toast = useToast();
  const [secret, setSecret] = useState<string | null>(null);
  const [confirm, setConfirm] = useState(false);
  const origin = typeof window === "undefined" ? "" : window.location.origin;

  async function rotate() {
    try {
      const body = await apiFetch<{
        data: { settings: PublicSmsSettings; secretShownOnce: string };
      }>("/api/v1/integrations/sms/webhook-secret", { method: "POST" });
      onChange(body.data.settings);
      setSecret(body.data.secretShownOnce);
      toast.show("New webhook secret made.");
    } catch (cause) {
      toast.show(cause instanceof ApiError ? cause.message : "Could not make a secret.", "alert");
    } finally {
      setConfirm(false);
    }
  }

  return (
    <section className="flex flex-col gap-2 border-t border-line pt-4">
      <h2 className="text-base font-medium">Delivery reports (webhook)</h2>
      <p className="text-sm text-ink-muted">
        Give this address and the secret to the provider. Each report is signed: header
        X-SMS-Timestamp (unix seconds) and X-SMS-Signature (HMAC-SHA256 of
        &quot;timestamp.body&quot; with the secret). Old or unsigned reports are refused.
      </p>
      <p className="break-all rounded border border-line bg-bg p-2 text-sm">
        {origin}
        {settings.webhookPath || "(save the settings first)"}
      </p>
      <p className="text-sm">
        Secret: {settings.webhookSecretSaved ? "saved (never shown again)" : "not made yet"}
      </p>
      {secret && (
        <p className="break-all rounded border border-primary p-2 text-sm">
          Copy it now, it is shown only once: <span className="font-medium">{secret}</span>
        </p>
      )}
      <div>
        <Button variant="secondary" onClick={() => setConfirm(true)}>
          {settings.webhookSecretSaved ? "Make a new secret" : "Make the secret"}
        </Button>
      </div>
      <ConfirmDialog
        open={confirm}
        title="Make a new webhook secret?"
        summary="The old secret stops working at once; give the new one to the provider."
        confirmLabel="Make secret"
        tone="primary"
        onConfirm={rotate}
        onCancel={() => setConfirm(false)}
      />
    </section>
  );
}

/** Test-send to one number (Owner, at most 3 per 10 minutes), then "Process queue now". */
export function TestSendPanel({ enabled }: { enabled: boolean }) {
  const toast = useToast();
  const [to, setTo] = useState("");
  const [confirm, setConfirm] = useState(false);
  const [result, setResult] = useState<string | null>(null);
  const [key, setKey] = useState(newIdempotencyKey);

  async function send() {
    try {
      const body = await apiFetch<{ data: { status: string; recipient: string } }>(
        "/api/v1/integrations/sms/test",
        { method: "POST", json: { to }, idempotencyKey: key },
      );
      setResult(`Test message to ${body.data.recipient}: ${body.data.status}.`);
      setKey(newIdempotencyKey());
    } catch (cause) {
      setResult(cause instanceof ApiError ? cause.message : "Could not queue the test message.");
    } finally {
      setConfirm(false);
    }
  }

  async function processNow() {
    try {
      const body = await apiFetch<{
        data: { sent: number; delivered: number; failed: number; retry: number };
      }>("/api/v1/sms/process", { method: "POST" });
      const d = body.data;
      toast.show(
        `Queue processed: ${d.sent} sent, ${d.delivered} delivered, ${d.failed} failed, ${d.retry} to retry.`,
      );
    } catch (cause) {
      toast.show(
        cause instanceof ApiError ? cause.message : "Could not process the queue.",
        "alert",
      );
    }
  }

  return (
    <section className="flex flex-col gap-2 border-t border-line pt-4">
      <h2 className="text-base font-medium">Test-send</h2>
      {!enabled && <p className="text-sm text-alert">{SMS_DISABLED_MESSAGE}</p>}
      <div className="flex flex-wrap items-end gap-2">
        <Input
          label="Mobile number"
          placeholder="98XXXXXXXX"
          value={to}
          maxLength={20}
          onChange={(event) => setTo(event.target.value)}
          className="w-56"
        />
        <Button
          onClick={() => setConfirm(true)}
          disabled={!enabled || to.trim().length < 10}
          disabledReason={enabled ? "Enter the number." : SMS_DISABLED_MESSAGE}
        >
          Send test
        </Button>
        <Button
          variant="secondary"
          onClick={processNow}
          disabled={!enabled}
          disabledReason={SMS_DISABLED_MESSAGE}
        >
          Process queue now
        </Button>
      </div>
      <p className="text-xs text-ink-muted">
        At most 3 tests in 10 minutes. The scheduled worker sends the queue every minute;
        &quot;Process queue now&quot; does it at once for this school. Status: Messages &gt;
        History.
      </p>
      {result && <p className="text-sm">{result}</p>}
      <ConfirmDialog
        open={confirm}
        title="Send a test SMS?"
        summary={`One test message to ${to.trim()}.`}
        confirmLabel="Send test"
        tone="primary"
        onConfirm={send}
        onCancel={() => setConfirm(false)}
      />
    </section>
  );
}
