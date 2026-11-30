"use client";

import { useEffect, useMemo, useState } from "react";
import Link from "@/components/ui/app-link";
import { ChevronLeft, ChevronRight, Printer } from "lucide-react";
import { Button } from "@/components/ui/button";
import { EmptyState } from "@/components/ui/empty-state";
import { Select } from "@/components/ui/select";
import { apiFetch } from "@/lib/api-fetch";
import { cn } from "@/lib/cn";
import { BS_MAX_YEAR, BS_MIN_YEAR, BS_MONTHS_EN, todayAd } from "@/lib/dates-bs";
import {
  BEYOND_CALENDAR,
  eventWhen,
  holidayDays,
  monthCells,
  monthParam,
  monthTitle,
  stepMonth,
  type BsMonth,
  type CalendarEvent,
} from "@/modules/events/calendar";
import { TypeBadge } from "./event-actions";

const WEEKDAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
const MONTH_LIMIT = 100;

/**
 * BS month view, Sunday first (T5.1). One server call per month (up to 100 events; the
 * screen says so when a month has more). O/M click a day to add an event on it.
 */
export function MonthView({
  month,
  onMonth,
  canEdit,
  version,
  onOpen,
  onAdd,
}: {
  /** null = outside the BS table (the message replaces the grid). */
  month: BsMonth | null;
  onMonth: (month: BsMonth) => void;
  canEdit: boolean;
  version: number;
  onOpen: (event: CalendarEvent) => void;
  onAdd: (dayAd: string) => void;
}) {
  const [events, setEvents] = useState<CalendarEvent[]>([]);
  const [total, setTotal] = useState(0);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [beyond, setBeyond] = useState(false);
  const [retry, setRetry] = useState(0);
  const layout = useMemo(() => (month ? monthCells(month, events) : null), [month, events]);
  const range = useMemo(() => (month ? monthCells(month, []) : null), [month]);
  const today = todayAd();

  useEffect(() => {
    if (!range) return;
    const controller = new AbortController();
    const query = new URLSearchParams({
      from: range.from,
      to: range.to,
      page: "1",
      pageSize: String(MONTH_LIMIT),
    });
    setStatus("loading");
    apiFetch<{ data: { rows: CalendarEvent[]; total: number } }>(
      `/api/v1/calendar-events?${query.toString()}`,
      { signal: controller.signal },
    )
      .then((body) => {
        setEvents(body.data.rows);
        setTotal(body.data.total);
        setStatus("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setStatus("error");
      });
    return () => controller.abort();
  }, [range, version, retry]);

  const go = (delta: number) => {
    if (!month) return;
    const next = stepMonth(month, delta);
    setBeyond(next === null);
    if (next) onMonth(next);
  };

  if (!month || !layout) {
    return <p className="rounded border border-alert p-3 text-sm text-alert">{BEYOND_CALENDAR}</p>;
  }

  const years: number[] = [];
  for (let year = Math.max(BS_MIN_YEAR, month.year - 5); year <= BS_MAX_YEAR; year++)
    years.push(year);

  return (
    <section className="flex flex-col gap-2" aria-label={`Calendar of ${monthTitle(month)}`}>
      <div className="flex flex-wrap items-end gap-2">
        <Button variant="secondary" size="icon" aria-label="Previous month" onClick={() => go(-1)}>
          <ChevronLeft className="size-4" aria-hidden />
        </Button>
        <Select
          label="Month"
          value={String(month.month)}
          onChange={(change) => onMonth({ ...month, month: Number(change.target.value) })}
          options={BS_MONTHS_EN.map((name, index) => ({ value: String(index + 1), label: name }))}
        />
        <Select
          label="Year (BS)"
          value={String(month.year)}
          onChange={(change) => onMonth({ ...month, year: Number(change.target.value) })}
          options={years.map((year) => ({ value: String(year), label: String(year) }))}
        />
        <Button variant="secondary" size="icon" aria-label="Next month" onClick={() => go(1)}>
          <ChevronRight className="size-4" aria-hidden />
        </Button>
        <Link
          className="ml-auto inline-flex h-tap items-center gap-2 rounded border border-line-strong px-3 text-sm font-medium sm:h-row"
          href={`/communication/events/print?month=${monthParam(month)}`}
          target="_blank"
        >
          <Printer className="size-4" aria-hidden />
          Print month
        </Link>
      </div>
      {beyond && (
        <p className="rounded border border-alert p-2 text-sm text-alert">{BEYOND_CALENDAR}</p>
      )}
      {status === "error" && (
        <EmptyState
          message="Could not load the events of this month."
          action={<Button onClick={() => setRetry((value) => value + 1)}>Try again</Button>}
        />
      )}
      {status !== "error" && (
        <>
          <div className="grid grid-cols-7 overflow-hidden rounded border border-line bg-surface text-sm">
            {WEEKDAYS.map((day) => (
              <div
                key={day}
                className="border-b border-line px-1 py-1 text-center text-xs font-medium text-ink-muted"
              >
                {day}
              </div>
            ))}
            {Array.from({ length: layout.blanks }, (_, index) => (
              <div
                key={`blank-${index}`}
                className="min-h-[4.5rem] border-b border-r border-line"
              />
            ))}
            {layout.cells.map((cell) => (
              <div
                key={cell.ad}
                className={cn(
                  "flex min-h-[4.5rem] min-w-0 flex-col gap-0.5 border-b border-r border-line p-1",
                  cell.ad === today && "outline outline-2 -outline-offset-2 outline-primary",
                )}
              >
                <button
                  type="button"
                  className="flex items-baseline justify-between text-left disabled:cursor-default"
                  disabled={!canEdit}
                  onClick={() => onAdd(cell.ad)}
                  aria-label={
                    canEdit
                      ? `Add an event on ${cell.day} ${BS_MONTHS_EN[month.month - 1]}`
                      : undefined
                  }
                >
                  <span
                    className={cn(
                      "font-medium",
                      cell.events.some((e) => e.is_holiday) && "text-alert",
                    )}
                  >
                    {cell.day}
                  </span>
                  <span className="text-xs text-ink-muted">{cell.adDay}</span>
                </button>
                {cell.events.slice(0, 3).map((event) => (
                  <button
                    key={event.id}
                    type="button"
                    onClick={() => onOpen(event)}
                    className={cn(
                      "truncate rounded px-1 text-left text-xs",
                      event.is_holiday
                        ? "bg-alert-soft text-alert"
                        : "bg-primary-soft text-primary",
                    )}
                    title={event.title}
                  >
                    {event.title}
                  </button>
                ))}
                {cell.events.length > 3 && (
                  <span className="text-xs text-ink-muted">+{cell.events.length - 3} more</span>
                )}
              </div>
            ))}
          </div>
          <p className="text-xs text-ink-muted">
            {status === "loading"
              ? "Loading…"
              : `${total} event(s) · ${holidayDays(layout.cells)} holiday day(s) in ${monthTitle(month)}.`}
            {total > MONTH_LIMIT && ` Showing the first ${MONTH_LIMIT}; use the List to see all.`}
          </p>
          {status === "ready" && events.length > 0 && (
            <ul className="divide-y divide-line rounded border border-line bg-surface">
              {events.map((event) => (
                <li key={event.id}>
                  <button
                    type="button"
                    className="flex w-full flex-wrap items-center gap-2 px-3 py-2 text-left text-sm"
                    onClick={() => onOpen(event)}
                  >
                    <TypeBadge event={event} />
                    <span className="font-medium">{event.title}</span>
                    <span className="text-ink-muted">{eventWhen(event)}</span>
                  </button>
                </li>
              ))}
            </ul>
          )}
        </>
      )}
    </section>
  );
}
