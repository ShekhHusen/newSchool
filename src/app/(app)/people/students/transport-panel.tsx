"use client";

import { useEffect, useState } from "react";
import {
  TransportPicker,
  currentBsMonth,
  type TransportValue,
} from "@/components/transport/transport-picker";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { BS_MONTHS_EN } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import type { StudentTransport } from "@/modules/transport/schemas";

const month = (year: number | null, value: number | null) =>
  year && value ? `${BS_MONTHS_EN[value - 1]} ${year}` : "";

/**
 * A student's transport on the detail view (O, M, A): current route and stop, change it
 * from a fee start month, or end it after this month; history below.
 */
export function TransportPanel({
  studentId,
  onChanged,
}: {
  studentId: string;
  onChanged: (message: string) => void;
}) {
  const [detail, setDetail] = useState<StudentTransport | null>(null);
  const [editing, setEditing] = useState(false);
  const [value, setValue] = useState<TransportValue | null>(null);
  const [ending, setEnding] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [version, setVersion] = useState(0);

  useEffect(() => {
    apiFetch<{ data: StudentTransport }>(`/api/v1/students/${studentId}/transport`)
      .then((body) => setDetail(body.data))
      .catch(() => setError("Could not load the transport."));
  }, [studentId, version]);

  async function save() {
    if (!value) return;
    setBusy(true);
    setError(null);
    try {
      const answer = await apiFetch<{
        data: {
          over_capacity: boolean;
          route_students: number;
          capacity: number | null;
          start_moved?: boolean;
          start_bs_year?: number;
          start_bs_month?: number;
        };
      }>(`/api/v1/students/${studentId}/transport`, { json: value });
      setEditing(false);
      setVersion((current) => current + 1);
      const moved = answer.data.start_moved
        ? ` The new stop starts in ${month(answer.data.start_bs_year ?? 0, answer.data.start_bs_month ?? 1)}, the first month not yet billed, so no month is left without transport.`
        : "";
      onChanged(
        (answer.data.over_capacity
          ? `Transport saved. The route now has ${answer.data.route_students} students for ${answer.data.capacity} seats.`
          : "Transport saved; the fee is in the fee plan.") + moved,
      );
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : "Could not save. Try again.");
    } finally {
      setBusy(false);
    }
  }

  const current = detail?.current ?? null;
  const now = currentBsMonth();
  return (
    <section className="flex flex-col gap-2">
      <h2 className="text-sm font-medium">Transport</h2>
      {current ? (
        <p className="text-sm">
          {current.route_name} · {current.stop_name} · from{" "}
          {month(current.start_bs_year, current.start_bs_month)} ·{" "}
          {formatRs(current.plan_amount_paisa ?? current.fee_paisa)} a month
        </p>
      ) : (
        <p className="text-sm text-ink-muted">No transport.</p>
      )}
      {editing ? (
        <div className="grid gap-3 sm:grid-cols-2">
          <TransportPicker value={value} onChange={setValue} disabled={busy} />
          <div className="flex gap-2 sm:col-span-2">
            <Button size="sm" onClick={() => void save()} disabled={!value || busy} loading={busy}>
              Save transport
            </Button>
            <Button size="sm" variant="secondary" onClick={() => setEditing(false)} disabled={busy}>
              Cancel
            </Button>
          </div>
        </div>
      ) : (
        <div className="flex gap-2">
          <Button
            size="sm"
            variant="secondary"
            onClick={() => {
              setValue(
                current
                  ? {
                      stopId: current.stop_id,
                      startBsYear: current.start_bs_year,
                      startBsMonth: current.start_bs_month,
                    }
                  : null,
              );
              setEditing(true);
            }}
          >
            {current ? "Change stop" : "Give transport"}
          </Button>
          {current && (
            <Button size="sm" variant="ghost" onClick={() => setEnding(true)}>
              End transport
            </Button>
          )}
        </div>
      )}
      {detail && detail.history.length > 1 && (
        <ul className="text-sm text-ink-muted">
          {detail.history
            .filter((row) => row.status === "ended")
            .map((row, index) => (
              <li key={index}>
                {row.route_name} · {row.stop_name} · {month(row.start_bs_year, row.start_bs_month)}{" "}
                to {month(row.end_bs_year, row.end_bs_month)} · {formatRs(row.fee_paisa)}
              </li>
            ))}
        </ul>
      )}
      {error && (
        <p role="alert" className="text-sm text-alert">
          {error}
        </p>
      )}
      <ConfirmDialog
        open={ending}
        title="End transport"
        summary={`The last month billed is ${month(now.year, now.month)}; the transport fee stops from next month.`}
        confirmLabel="End transport"
        onCancel={() => setEnding(false)}
        onConfirm={async () => {
          try {
            await apiFetch(`/api/v1/students/${studentId}/transport/end`, {
              json: { endBsYear: now.year, endBsMonth: now.month },
            });
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not save.");
          }
          setEnding(false);
          setVersion((value) => value + 1);
          onChanged("Transport ended.");
        }}
      />
    </section>
  );
}
