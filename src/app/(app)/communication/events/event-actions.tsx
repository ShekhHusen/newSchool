"use client";

import { useState } from "react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { Modal } from "@/components/ui/modal";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import {
  AUDIENCE_LABELS,
  EVENT_TYPE_LABELS,
  eventWhen,
  type CalendarEvent,
} from "@/modules/events/calendar";

type Action = "archive" | "delete" | "confirm";

const COPY: Record<Action, { title: string; label: string; done: string }> = {
  archive: { title: "Archive event", label: "Archive", done: "Archived." },
  delete: { title: "Delete event", label: "Delete", done: "Deleted." },
  confirm: {
    title: "Confirm holiday",
    label: "Confirm",
    done: "Confirmed. It now counts as a holiday.",
  },
};

function summaryOf(action: Action, event: CalendarEvent) {
  const what = `${event.title} (${eventWhen(event)})`;
  if (action === "confirm") {
    return `Confirm ${what}? From now on attendance is not taken on these days and they are not working days.`;
  }
  if (action === "archive") {
    return `Archive ${what}? It leaves the calendar${event.is_holiday ? " and stops counting as a holiday" : ""}. Attendance already marked stays as it is.`;
  }
  return `Delete ${what}? This cannot be undone from the screen.`;
}

/** Type badge: holidays in the alert colour (school closed), the rest neutral. */
export function TypeBadge({ event }: { event: CalendarEvent }) {
  return (
    <Badge tone={event.is_holiday ? "alert" : "neutral"}>
      {EVENT_TYPE_LABELS[event.event_type]}
      {event.is_draft ? " · Draft" : ""}
    </Badge>
  );
}

/** Edit / Archive / Delete / Confirm buttons with their confirmation dialogs (O, M). */
export function EventActionButtons({
  event,
  onEdit,
  onDone,
}: {
  event: CalendarEvent;
  onEdit?: () => void;
  onDone: (message: string) => void;
}) {
  const [action, setAction] = useState<Action | null>(null);
  const active = !event.is_draft && !event.archived;
  return (
    <span className="flex flex-wrap gap-1">
      {active && onEdit && (
        <Button size="sm" variant="ghost" onClick={onEdit}>
          Edit
        </Button>
      )}
      {event.is_draft && (
        <Button size="sm" variant="ghost" onClick={() => setAction("confirm")}>
          Confirm
        </Button>
      )}
      {active && (
        <Button size="sm" variant="ghost" onClick={() => setAction("archive")}>
          Archive
        </Button>
      )}
      {(active || event.is_draft) && event.used !== true && (
        <Button size="sm" variant="ghost" onClick={() => setAction("delete")}>
          Delete
        </Button>
      )}
      {action && (
        <ConfirmDialog
          open
          title={COPY[action].title}
          summary={summaryOf(action, event)}
          confirmLabel={COPY[action].label}
          tone={action === "confirm" ? "primary" : "danger"}
          onCancel={() => setAction(null)}
          onConfirm={async () => {
            try {
              await apiFetch(
                `/api/v1/calendar-events/${event.id}${action === "delete" ? "" : `/${action}`}`,
                action === "delete" ? { method: "DELETE" } : { method: "POST", json: {} },
              );
            } catch (cause) {
              throw new Error(cause instanceof ApiError ? cause.message : "Could not save.");
            }
            const done = COPY[action].done;
            setAction(null);
            onDone(done);
          }}
        />
      )}
    </span>
  );
}

/** One event in full, opened from the month view or a list. */
export function EventDetails({
  event,
  canEdit,
  onClose,
  onEdit,
  onDone,
}: {
  event: CalendarEvent | null;
  canEdit: boolean;
  onClose: () => void;
  onEdit: (event: CalendarEvent) => void;
  onDone: (message: string) => void;
}) {
  return (
    <Modal
      open={event !== null}
      onClose={onClose}
      title={event?.title ?? "Event"}
      footer={
        <Button variant="secondary" onClick={onClose}>
          Close
        </Button>
      }
    >
      {event && (
        <dl className="grid grid-cols-[7rem_1fr] gap-x-3 gap-y-2 text-sm">
          <dt className="text-ink-muted">Type</dt>
          <dd>
            <TypeBadge event={event} />
          </dd>
          <dt className="text-ink-muted">When</dt>
          <dd>{eventWhen(event)}</dd>
          <dt className="text-ink-muted">Audience</dt>
          <dd>{AUDIENCE_LABELS[event.applies_to] ?? "All"}</dd>
          {event.note && (
            <>
              <dt className="text-ink-muted">Note</dt>
              <dd className="whitespace-pre-line">{event.note}</dd>
            </>
          )}
          {event.used && (
            <>
              <dt className="text-ink-muted">In use</dt>
              <dd>
                Attendance or salary already uses this holiday, so it can be archived, not deleted.
              </dd>
            </>
          )}
          {canEdit && (
            <dd className="col-span-2 pt-2">
              <EventActionButtons event={event} onEdit={() => onEdit(event)} onDone={onDone} />
            </dd>
          )}
        </dl>
      )}
    </Modal>
  );
}
