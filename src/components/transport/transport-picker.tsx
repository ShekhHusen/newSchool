"use client";

import { useEffect, useState } from "react";
import { Select } from "@/components/ui/select";
import { apiFetch } from "@/lib/api-fetch";
import { BS_MONTHS_EN, todayBs } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import { seatsNote, type TransportOption } from "@/modules/transport/schemas";

export type TransportValue = { stopId: string; startBsYear: number; startBsMonth: number };

const MONTHS = BS_MONTHS_EN.map((name, index) => ({ value: String(index + 1), label: name }));

/** This BS year and month from today's BS date. */
export function currentBsMonth() {
  const [year, month] = todayBs().split("-").map(Number);
  return { year: year ?? 2083, month: month ?? 1 };
}

/**
 * Route → stop (with its monthly fee) → fee start month (BS), D-050. Shows the route's
 * seats and warns when it is full or over; saving is never blocked by seats.
 */
export function TransportPicker({
  value,
  onChange,
  disabled = false,
}: {
  value: TransportValue | null;
  onChange: (value: TransportValue | null) => void;
  disabled?: boolean;
}) {
  const [routes, setRoutes] = useState<TransportOption[]>([]);
  const [routeId, setRouteId] = useState("");
  const [failed, setFailed] = useState(false);
  const now = currentBsMonth();

  useEffect(() => {
    apiFetch<{ data: { rows: TransportOption[] } }>("/api/v1/transport/options")
      .then((body) => setRoutes(body.data.rows))
      .catch(() => setFailed(true));
  }, []);

  // Keep the route select on the route of the chosen stop.
  useEffect(() => {
    if (!value) return;
    const owner = routes.find((route) => route.stops.some((stop) => stop.id === value.stopId));
    if (owner) setRouteId(owner.id);
  }, [routes, value]);

  const route = routes.find((item) => item.id === routeId) ?? null;
  const stop = route?.stops.find((item) => item.id === value?.stopId) ?? null;
  const seats = route ? seatsNote(route.students_count, route.capacity) : null;
  const year = value?.startBsYear ?? now.year;
  const month = value?.startBsMonth ?? now.month;

  if (failed) return <p className="text-sm text-alert">Could not load the routes.</p>;
  if (routes.length === 0) {
    return (
      <p className="text-sm text-ink-muted sm:col-span-2">
        No transport routes yet (Setup &gt; Transport).
      </p>
    );
  }
  return (
    <>
      <Select
        label="Transport route"
        placeholder="No transport"
        value={routeId}
        disabled={disabled}
        options={routes.map((item) => ({
          value: item.id,
          label: item.vehicle_no ? `${item.name} · ${item.vehicle_no}` : item.name,
        }))}
        hint={seats?.text}
        onChange={(event) => {
          setRouteId(event.target.value);
          onChange(null);
        }}
      />
      {route && (
        <Select
          label="Pickup stop"
          required
          placeholder="Choose…"
          value={value?.stopId ?? ""}
          disabled={disabled}
          options={route.stops.map((item) => ({
            value: item.id,
            label: `${item.name} · ${formatRs(item.fee_paisa)} a month`,
          }))}
          onChange={(event) =>
            onChange(
              event.target.value
                ? { stopId: event.target.value, startBsYear: year, startBsMonth: month }
                : null,
            )
          }
        />
      )}
      {route && value && (
        <>
          <Select
            label="Fee start month"
            value={String(month)}
            disabled={disabled}
            options={MONTHS}
            onChange={(event) => onChange({ ...value, startBsMonth: Number(event.target.value) })}
          />
          <Select
            label="Fee start year (BS)"
            value={String(year)}
            disabled={disabled}
            options={[now.year - 1, now.year, now.year + 1].map((item) => ({
              value: String(item),
              label: String(item),
            }))}
            onChange={(event) => onChange({ ...value, startBsYear: Number(event.target.value) })}
          />
        </>
      )}
      {stop && (
        <p className="text-sm sm:col-span-2">
          {formatRs(stop.fee_paisa)} a month is added to the fee plan from {BS_MONTHS_EN[month - 1]}{" "}
          {year}; the next dues run bills it.
        </p>
      )}
      {seats?.warn && (
        <p role="status" className="text-sm text-alert sm:col-span-2">
          {route?.name} is {seats.text}. You can still save.
        </p>
      )}
    </>
  );
}
