"use client";

import { useId, useMemo, useState } from "react";
import { CalendarDays, ChevronLeft, ChevronRight, X } from "lucide-react";
import {
  BS_MAX_YEAR,
  BS_MIN_YEAR,
  BS_MONTHS_EN,
  bsMonthGrid,
  bsToAd,
  formatAd,
  isValidBs,
  normalizeBsInput,
  parseBs,
  todayBs,
} from "@/lib/dates-bs";
import { cn } from "@/lib/cn";
import { Button } from "./button";
import { controlClass } from "./field";
import { Popover } from "./popover";
import { ProvisionalNote } from "./provisional-note";
import { bsYearOf } from "@/lib/calendar-status";

const WEEKDAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"] as const;
const YEARS_BACK = 10;
const YEARS_AHEAD = 2;

type Props = {
  label: string;
  /** BS date "YYYY-MM-DD", or "" when empty. */
  value: string;
  onChange: (bs: string) => void;
  error?: string;
  required?: boolean;
  disabled?: boolean;
  /** Inclusive BS limits. */
  min?: string;
  max?: string;
};

/**
 * BS date field (DESIGN §4): type "2083/8/9" or pick from a month grid that also
 * shows the AD day. The AD date is shown under the field. English month names only.
 */
export function BsDatePicker({
  label,
  value,
  onChange,
  error,
  required,
  disabled,
  min,
  max,
}: Props) {
  const id = useId();
  const [open, setOpen] = useState(false);
  const [text, setText] = useState(value);
  const [lastValue, setLastValue] = useState(value);
  if (value !== lastValue) {
    // Parent changed the value: sync the text box during render (no effect needed).
    setLastValue(value);
    setText(value);
  }

  const today = safeTodayBs();
  const start = parseBs(isValidBs(value) ? value : (today ?? `${BS_MAX_YEAR}-12-01`));
  const [view, setView] = useState({ year: start.year, month: start.month });
  const grid = useMemo(() => bsMonthGrid(view.year, view.month), [view]);
  const outside = (bs: string) => Boolean((min && bs < min) || (max && bs > max));

  const years = useMemo(() => {
    const now = today ? parseBs(today).year : BS_MAX_YEAR;
    const list: number[] = [];
    for (
      let y = Math.max(BS_MIN_YEAR, now - YEARS_BACK);
      y <= Math.min(BS_MAX_YEAR, now + YEARS_AHEAD);
      y++
    ) {
      list.push(y);
    }
    return list;
  }, [today]);

  function commitText(typed: string) {
    if (typed.trim() === "") return onChange("");
    const bs = normalizeBsInput(typed);
    if (bs && !outside(bs)) {
      onChange(bs);
      const { year, month } = parseBs(bs);
      setView({ year, month });
    }
  }

  function step(delta: number) {
    setView(({ year, month }) => {
      const index = year * 12 + (month - 1) + delta;
      const next = { year: Math.floor(index / 12), month: (index % 12) + 1 };
      return next.year < BS_MIN_YEAR || next.year > BS_MAX_YEAR ? { year, month } : next;
    });
  }

  function pick(bs: string) {
    onChange(bs);
    setOpen(false);
  }

  const typedInvalid = text !== "" && normalizeBsInput(text) === null;
  const message =
    error ??
    (typedInvalid
      ? "Not a valid BS date."
      : isValidBs(value)
        ? `AD ${formatAd(bsToAd(value))}`
        : "");

  return (
    <div className="flex flex-col gap-1">
      <label htmlFor={id} className="text-sm font-medium text-ink">
        {label}
        {required && <span className="text-alert"> *</span>}
      </label>
      <div className="flex gap-1">
        <input
          id={id}
          inputMode="numeric"
          placeholder="YYYY-MM-DD"
          value={text}
          disabled={disabled}
          required={required}
          aria-invalid={Boolean(error) || typedInvalid || undefined}
          aria-describedby={`${id}-message`}
          onChange={(event) => {
            setText(event.target.value);
            commitText(event.target.value);
          }}
          onBlur={() => setText(value)}
          className={cn(controlClass(Boolean(error) || typedInvalid), "tabular-nums")}
        />
        <Popover
          open={open}
          onOpenChange={setOpen}
          align="end"
          label="BS calendar"
          className="w-72"
          anchor={
            <Button
              variant="secondary"
              size="icon"
              disabled={disabled}
              aria-label="Open BS calendar"
              aria-expanded={open}
              onClick={() => setOpen((isOpen) => !isOpen)}
            >
              <CalendarDays className="size-4" aria-hidden />
            </Button>
          }
        >
          <div className="mb-2 flex items-center justify-between gap-1">
            <Button
              variant="ghost"
              size="icon"
              onClick={() => step(-1)}
              aria-label="Previous month"
            >
              <ChevronLeft className="size-4" aria-hidden />
            </Button>
            <div className="flex gap-1">
              <select
                aria-label="Month"
                value={view.month}
                onChange={(event) => setView((v) => ({ ...v, month: Number(event.target.value) }))}
                className="rounded border border-line-strong bg-surface px-1 py-1 text-sm"
              >
                {BS_MONTHS_EN.map((name, index) => (
                  <option key={name} value={index + 1}>
                    {name}
                  </option>
                ))}
              </select>
              <select
                aria-label="Year"
                value={view.year}
                onChange={(event) => setView((v) => ({ ...v, year: Number(event.target.value) }))}
                className="rounded border border-line-strong bg-surface px-1 py-1 text-sm"
              >
                {years.map((year) => (
                  <option key={year} value={year}>
                    {year}
                  </option>
                ))}
              </select>
            </div>
            <Button variant="ghost" size="icon" onClick={() => step(1)} aria-label="Next month">
              <ChevronRight className="size-4" aria-hidden />
            </Button>
          </div>
          <div className="grid grid-cols-7 gap-1 text-center text-xs text-ink-muted">
            {WEEKDAYS.map((day) => (
              <div key={day}>{day}</div>
            ))}
          </div>
          <div className="mt-1 grid grid-cols-7 gap-1">
            {Array.from({ length: grid.blanks }, (_, index) => (
              <div key={`blank-${index}`} />
            ))}
            {grid.days.map((cell) => (
              <button
                key={cell.bs}
                type="button"
                disabled={outside(cell.bs)}
                onClick={() => pick(cell.bs)}
                aria-label={`${cell.day} ${BS_MONTHS_EN[view.month - 1]} ${view.year}`}
                aria-pressed={cell.bs === value}
                className={cn(
                  "flex h-10 flex-col items-center justify-center rounded text-sm leading-none disabled:opacity-30",
                  cell.bs === value
                    ? "bg-primary text-on-primary"
                    : cell.bs === today
                      ? "border border-primary text-primary"
                      : "hover:bg-bg",
                )}
              >
                <span className="font-medium">{cell.day}</span>
                <span
                  className={cn(
                    "mt-0.5 text-xs",
                    cell.bs === value ? "opacity-80" : "text-ink-muted",
                  )}
                >
                  {cell.adDay}
                </span>
              </button>
            ))}
          </div>
          <div className="mt-2 flex justify-between">
            <Button
              variant="ghost"
              size="sm"
              disabled={!today || outside(today)}
              onClick={() => today && pick(today)}
            >
              Today
            </Button>
            {value && (
              <Button variant="ghost" size="sm" onClick={() => pick("")}>
                <X className="size-3" aria-hidden /> Clear
              </Button>
            )}
          </div>
        </Popover>
      </div>
      <p
        id={`${id}-message`}
        className={cn("min-h-4 text-xs", error || typedInvalid ? "text-alert" : "text-ink-muted")}
      >
        {message}
      </p>
      {isValidBs(value) && <ProvisionalNote year={bsYearOf(value)} />}
    </div>
  );
}

/** Today's BS date, or null after the supported calendar ends (D-060). */
function safeTodayBs(): string | null {
  try {
    return todayBs();
  } catch {
    return null;
  }
}
