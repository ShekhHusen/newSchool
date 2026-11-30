"use client";

import { useCallback, useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { ApiError, apiFetch } from "@/lib/api-fetch";

type Row = { id: number; recipient: string; body: string; created_at: string };

/** Development only: the mock outbox (last day, newest first). Never in production. */
export function SmsOutbox() {
  const [rows, setRows] = useState<Row[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const load = useCallback(() => {
    apiFetch<{ data: Row[] }>("/api/dev/sms-outbox")
      .then((body) => setRows(body.data))
      .catch((cause) => setError(cause instanceof ApiError ? cause.message : "Could not load."));
  }, []);
  useEffect(load, [load]);
  return (
    <div className="flex max-w-3xl flex-col gap-3">
      <div className="flex items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Mock SMS outbox (development)</h1>
        <Button size="sm" variant="secondary" onClick={load}>
          Refresh
        </Button>
      </div>
      <p className="text-sm text-ink-muted">
        Messages appear here after the queue is processed (SMS Settings &gt; Process queue now).
      </p>
      {error && <p className="text-sm text-alert">{error}</p>}
      <ul className="divide-y divide-line rounded border border-line bg-surface text-sm">
        {(rows ?? []).map((row) => (
          <li key={row.id} className="flex flex-col px-3 py-2">
            <span className="text-ink-muted">
              {new Date(row.created_at).toLocaleString("en-GB", { timeZone: "Asia/Kathmandu" })} ·{" "}
              {row.recipient}
            </span>
            <span>{row.body}</span>
          </li>
        ))}
        {rows?.length === 0 && <li className="px-3 py-2 text-ink-muted">Nothing yet.</li>}
      </ul>
    </div>
  );
}
