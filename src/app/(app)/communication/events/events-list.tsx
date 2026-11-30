"use client";

import { useEffect, useState } from "react";
import { DataTable, type Column } from "@/components/ui/data-table";
import { Pager } from "@/components/ui/pager";
import { Select } from "@/components/ui/select";
import { apiFetch } from "@/lib/api-fetch";
import {
  AUDIENCE_LABELS,
  EVENT_TYPES,
  EVENT_TYPE_LABELS,
  eventWhen,
  type CalendarEvent,
} from "@/modules/events/calendar";
import { EventActionButtons, TypeBadge } from "./event-actions";

type Page = { rows: CalendarEvent[]; total: number };

/**
 * One server-paged list of events overlapping [from, to] (D-047). Used by the List tab
 * (date presets, Today by default) and by the Upcoming panel (today onwards).
 */
export function EventsTable({
  caption,
  from,
  to,
  q,
  type,
  view,
  page,
  pageSize,
  onPage,
  onPageSize,
  canEdit,
  version,
  onEdit,
  onOpen,
  onDone,
  emptyMessage,
  compact = false,
}: {
  caption: string;
  from: string;
  to: string;
  q?: string;
  type?: string;
  view?: string;
  page: number;
  pageSize: number;
  onPage: (page: number) => void;
  onPageSize: (size: number) => void;
  canEdit: boolean;
  version: number;
  onEdit: (event: CalendarEvent) => void;
  onOpen: (event: CalendarEvent) => void;
  onDone: (message: string) => void;
  emptyMessage: string;
  /** Upcoming panel: title and date only, no action column. */
  compact?: boolean;
}) {
  const [data, setData] = useState<Page>({ rows: [], total: 0 });
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [retry, setRetry] = useState(0);

  useEffect(() => {
    const controller = new AbortController();
    const query = new URLSearchParams({ from, to, page: String(page), pageSize: String(pageSize) });
    if (q) query.set("q", q);
    if (type) query.set("type", type);
    if (view) query.set("view", view);
    setStatus("loading");
    apiFetch<{ data: Page }>(`/api/v1/calendar-events?${query.toString()}`, {
      signal: controller.signal,
    })
      .then((body) => {
        setData(body.data);
        setStatus("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setStatus("error");
      });
    return () => controller.abort();
  }, [from, to, q, type, view, page, pageSize, version, retry]);

  const columns: Column<CalendarEvent>[] = [
    {
      key: "title",
      header: "Title",
      primary: true,
      cell: (row) => (
        <button
          type="button"
          className="text-left font-medium text-primary"
          onClick={() => onOpen(row)}
        >
          {row.title}
        </button>
      ),
    },
    { key: "when", header: "When (BS)", cell: (row) => eventWhen(row) },
    { key: "type", header: "Type", cell: (row) => <TypeBadge event={row} /> },
  ];
  if (!compact) {
    columns.push(
      {
        key: "audience",
        header: "Audience",
        lowPriority: true,
        cell: (row) => AUDIENCE_LABELS[row.applies_to] ?? "All",
      },
      { key: "note", header: "Note", lowPriority: true, cell: (row) => row.note ?? "—" },
    );
    if (canEdit) {
      columns.push({
        key: "actions",
        header: "",
        cell: (row) => (
          <EventActionButtons event={row} onEdit={() => onEdit(row)} onDone={onDone} />
        ),
      });
    }
  }

  return (
    <DataTable
      caption={caption}
      columns={columns}
      rows={data.rows}
      rowKey={(row) => row.id}
      status={status}
      onRetry={() => setRetry((value) => value + 1)}
      emptyMessage={emptyMessage}
      footer={
        <Pager
          mode="offset"
          total={data.total}
          page={page}
          pageSize={pageSize}
          onPageChange={onPage}
          onPageSizeChange={onPageSize}
        />
      }
    />
  );
}

/** Type and (O/M) view filters of the List tab. */
export function ListFilters({
  type,
  view,
  canEdit,
  onChange,
}: {
  type: string;
  view: string;
  canEdit: boolean;
  onChange: (patch: { type?: string; view?: string }) => void;
}) {
  return (
    <div className="grid grid-cols-1 gap-2 sm:grid-cols-3">
      <Select
        label="Type"
        value={type}
        onChange={(change) => onChange({ type: change.target.value })}
        options={[
          { value: "", label: "All types" },
          ...EVENT_TYPES.map((value) => ({ value, label: EVENT_TYPE_LABELS[value] })),
        ]}
      />
      {canEdit && (
        <Select
          label="Show"
          value={view}
          onChange={(change) => onChange({ view: change.target.value })}
          options={[
            { value: "active", label: "Active" },
            { value: "drafts", label: "Holiday drafts (new year)" },
            { value: "archived", label: "Archived" },
          ]}
        />
      )}
    </div>
  );
}
