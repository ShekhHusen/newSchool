"use client";

import { useCallback, useEffect, useState, type FormEvent } from "react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { useFormDraft } from "@/components/ui/use-form-draft";
import { ApiError, apiFetch, newIdempotencyKey } from "@/lib/api-fetch";
import { toPaisa } from "@/lib/money";

type EchoReply = { data: { record: { id: number }; replayed: boolean } };
type CountReply = { data: { records: number } };

const BEHAVIOURS = [
  { value: "", label: "Server works normally" },
  { value: "failTimes=2", label: "Server fails twice, then works" },
  { value: "fail=1", label: "Server always fails" },
  { value: "delay=8000", label: "Server is slow (8 s, timeout 3 s)" },
];

const BLANK = { payer: "", amount: "" };
type Payload = { payer: string; amountPaisa: string };

export function ResilienceDemo() {
  const toast = useToast();
  const draft = useFormDraft("dev-resilience", BLANK);
  const [behaviour, setBehaviour] = useState("");
  // One key per action, kept until the server confirms, so a retry cannot post twice.
  const [key, setKey] = useState(newIdempotencyKey);
  const [last, setLast] = useState<{ key: string; payload: Payload } | null>(null);
  const [busy, setBusy] = useState(false);
  const [result, setResult] = useState<string | null>(null);
  const [records, setRecords] = useState<number | null>(null);
  const [amountError, setAmountError] = useState<string | undefined>();

  const refreshCount = useCallback(async () => {
    try {
      setRecords((await apiFetch<CountReply>("/api/dev/echo")).data.records);
    } catch {
      setRecords(null);
    }
  }, []);

  useEffect(() => {
    void refreshCount();
  }, [refreshCount]);

  async function send(useKey: string, payload: Payload) {
    setBusy(true);
    setResult(null);
    try {
      const reply = await apiFetch<EchoReply>(`/api/dev/echo${behaviour ? `?${behaviour}` : ""}`, {
        json: payload,
        money: true,
        idempotencyKey: useKey,
        timeoutMs: behaviour.startsWith("delay") ? 3000 : undefined,
      });
      const { record, replayed } = reply.data;
      setResult(
        replayed
          ? `Already saved (same key): record #${record.id}. Nothing new was created.`
          : `Saved to server: record #${record.id}.`,
      );
      if (!replayed) {
        draft.clear();
        setLast({ key: useKey, payload });
        setKey(newIdempotencyKey());
      }
    } catch (cause) {
      toast.show(cause instanceof ApiError ? cause.message : "Could not save. Try again.", "alert");
    } finally {
      setBusy(false);
      void refreshCount();
    }
  }

  function submit(event: FormEvent) {
    event.preventDefault();
    let amountPaisa: bigint;
    try {
      amountPaisa = toPaisa(draft.values.amount);
      setAmountError(undefined);
    } catch {
      setAmountError("Use a number with up to 2 decimals.");
      return;
    }
    void send(key, { payer: draft.values.payer, amountPaisa: String(amountPaisa) });
  }

  return (
    <div className="max-w-md">
      <h1 className="mb-3 text-xl font-semibold">Resilience demo</h1>
      <form
        onSubmit={submit}
        className="flex flex-col gap-3 rounded border border-line bg-surface p-4"
      >
        <Input
          label="Paid by"
          value={draft.values.payer}
          onChange={(event) => draft.setField("payer", event.target.value)}
          required
        />
        <Input
          label="Amount (Rs.)"
          inputMode="decimal"
          value={draft.values.amount}
          onChange={(event) => draft.setField("amount", event.target.value)}
          error={amountError}
          required
        />
        <Select
          label="Server behaviour (dev only)"
          value={behaviour}
          onChange={(event) => setBehaviour(event.target.value)}
          options={BEHAVIOURS}
        />
        <p className="min-h-4 text-xs text-ink-muted">
          {draft.restored ? "Draft restored. " : ""}
          {draft.savedLocally ? "Saved on this device (not yet on the server)." : ""}
        </p>
        <div className="flex flex-wrap gap-2">
          <Button type="submit" loading={busy}>
            Save
          </Button>
          <Button
            variant="secondary"
            disabled={!last || busy}
            disabledReason="Save something first."
            onClick={() => last && void send(last.key, last.payload)}
          >
            Send the same key again
          </Button>
        </div>
        {result && (
          <p role="status" className="text-sm text-primary">
            {result}
          </p>
        )}
        <p className="text-sm text-ink-muted">
          Records on the server: {records === null ? "unknown" : records}
        </p>
      </form>
    </div>
  );
}
