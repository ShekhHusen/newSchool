"use client";

import { useEffect, useState, type FormEvent } from "react";
import { BsDatePicker } from "@/components/ui/bs-date-picker";
import { Button } from "@/components/ui/button";
import { Field, controlClass } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { Modal } from "@/components/ui/modal";
import { Select } from "@/components/ui/select";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import type { ScreenConfig } from "@/modules/form-config/field-config";
import { adToBs, bsToAd } from "@/lib/dates-bs";
import {
  EVENT_TYPES,
  EVENT_TYPE_LABELS,
  type CalendarEvent,
  type EventType,
} from "@/modules/events/calendar";

type Values = {
  title: string;
  type: EventType;
  startBs: string;
  endBs: string;
  allDay: boolean;
  startTime: string;
  endTime: string;
  audience: string;
  note: string;
};

const safeBs = (ad: string | null | undefined) => {
  if (!ad) return "";
  try {
    return adToBs(ad);
  } catch {
    return "";
  }
};

const fromEvent = (event: CalendarEvent | null, dayAd: string | null): Values => ({
  title: event?.title ?? "",
  type: event?.event_type ?? "holiday",
  startBs: safeBs(event?.start_date ?? dayAd),
  endBs: safeBs(event?.end_date ?? dayAd),
  allDay: event?.all_day ?? true,
  startTime: event?.start_time ?? "",
  endTime: event?.end_time ?? "",
  audience: event?.applies_to ?? "both",
  note: event?.note ?? "",
});

/**
 * Add or edit one holiday or event (FIELDS §34, D-128). Dates are picked in BS and sent
 * in AD. A holiday is always all day. Times and the note follow Configure.
 */
export function EventForm({
  open,
  event,
  dayAd,
  onClose,
  onSaved,
  config,
}: {
  open: boolean;
  /** The event being edited, or null for a new one. */
  event: CalendarEvent | null;
  /** The day clicked on the month view (AD), for a new event. */
  dayAd: string | null;
  onClose: () => void;
  onSaved: (message: string) => void;
  /** The Configure screen `calendar_events` (D-045): times and note can be switched off. */
  config: ScreenConfig | null;
}) {
  const enabled = (key: string) =>
    Boolean(config?.fields.some((field) => field.key === key && field.enabled));
  const [values, setValues] = useState<Values>(() => fromEvent(event, dayAd));
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const set = (patch: Partial<Values>) => setValues((current) => ({ ...current, ...patch }));
  const holiday = values.type === "holiday";
  const timed = !holiday && !values.allDay;

  useEffect(() => {
    if (!open) return;
    setValues(fromEvent(event, dayAd));
    setError(null);
  }, [open, event, dayAd]);

  async function submit(form: FormEvent) {
    form.preventDefault();
    if (!values.startBs) {
      setError("Choose the start date.");
      return;
    }
    const body: Record<string, string | boolean | null> = {
      title: values.title,
      event_type: values.type,
      start_date: bsToAd(values.startBs),
      end_date: values.endBs ? bsToAd(values.endBs) : bsToAd(values.startBs),
      all_day: holiday || values.allDay,
      applies_to: values.audience,
    };
    if (enabled("start_time"))
      body.start_time = timed && values.startTime ? values.startTime : null;
    if (enabled("end_time")) body.end_time = timed && values.endTime ? values.endTime : null;
    if (enabled("note")) body.note = values.note.trim() || null;
    setSaving(true);
    setError(null);
    try {
      if (event) {
        await apiFetch(`/api/v1/calendar-events/${event.id}`, { method: "PATCH", json: body });
      } else {
        await apiFetch("/api/v1/calendar-events", { json: body });
      }
      onSaved(event ? "Saved." : holiday ? "Holiday added." : "Event added.");
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : "Could not save. Try again.");
    } finally {
      setSaving(false);
    }
  }

  return (
    <Modal
      open={open}
      onClose={onClose}
      dismissible={!saving}
      size="lg"
      title={event ? "Edit event" : "Add holiday or event"}
      footer={
        <>
          <Button variant="secondary" onClick={onClose} disabled={saving}>
            Cancel
          </Button>
          <Button type="submit" form="event-form" loading={saving}>
            {event ? "Save" : "Add"}
          </Button>
        </>
      }
    >
      <form id="event-form" className="grid grid-cols-1 gap-3 sm:grid-cols-2" onSubmit={submit}>
        <Input
          label="Title"
          required
          maxLength={100}
          value={values.title}
          onChange={(change) => set({ title: change.target.value })}
          className="sm:col-span-2"
        />
        <Select
          label="Type"
          required
          value={values.type}
          onChange={(change) => set({ type: change.target.value as EventType })}
          options={EVENT_TYPES.map((type) => ({
            value: type,
            label: type === "holiday" ? "Holiday (school closed)" : EVENT_TYPE_LABELS[type],
          }))}
          hint={
            holiday
              ? "School closed: no attendance is taken, and these days are not working days for results and salary."
              : undefined
          }
        />
        <Select
          label="Audience"
          required
          value={values.audience}
          onChange={(change) => set({ audience: change.target.value })}
          options={[
            { value: "both", label: "All" },
            { value: "staff", label: "Staff" },
            { value: "students", label: "Students" },
          ]}
        />
        <BsDatePicker
          label="Start date"
          required
          value={values.startBs}
          onChange={(bs) => set({ startBs: bs, endBs: values.endBs < bs ? bs : values.endBs })}
        />
        <BsDatePicker
          label="End date"
          value={values.endBs}
          min={values.startBs || undefined}
          onChange={(bs) => set({ endBs: bs })}
        />
        <label className="flex items-center gap-2 text-sm font-medium sm:col-span-2">
          <input
            type="checkbox"
            checked={holiday || values.allDay}
            disabled={holiday}
            onChange={(change) => set({ allDay: change.target.checked })}
          />
          All day{holiday ? " (a holiday is always all day)" : ""}
        </label>
        {timed && enabled("start_time") && (
          <Input
            label="Start time"
            type="time"
            required
            value={values.startTime}
            onChange={(change) => set({ startTime: change.target.value })}
          />
        )}
        {timed && enabled("end_time") && (
          <Input
            label="End time"
            type="time"
            value={values.endTime}
            onChange={(change) => set({ endTime: change.target.value })}
          />
        )}
        {enabled("note") && (
          <Field label="Note" className="sm:col-span-2">
            {({ id, describedBy, invalid }) => (
              <textarea
                id={id}
                aria-describedby={describedBy}
                maxLength={500}
                rows={3}
                className={`${controlClass(invalid)} h-auto py-2`}
                value={values.note}
                onChange={(change) => set({ note: change.target.value })}
              />
            )}
          </Field>
        )}
        {error && <p className="text-sm text-alert sm:col-span-2">{error}</p>}
      </form>
    </Modal>
  );
}
