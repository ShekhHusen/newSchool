"use client";

import { useCallback, useMemo, useState } from "react";
import { useSearchParams } from "next/navigation";
import { Plus } from "lucide-react";
import { ConfigureFields } from "@/components/form-config/configure-fields";
import { useFormConfig } from "@/components/form-config/use-form-config";
import { Button } from "@/components/ui/button";
import { ReportToolbar } from "@/components/ui/report-toolbar";
import { useListParams } from "@/components/ui/use-list-params";
import { useToast } from "@/components/ui/toast";
import { cn } from "@/lib/cn";
import { BS_MAX_YEAR, bsMonthRange, currentBsMonth, todayAd } from "@/lib/dates-bs";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";
import {
  BEYOND_CALENDAR,
  monthParam,
  parseBsMonth,
  type BsMonth,
  type CalendarEvent,
} from "@/modules/events/calendar";
import { EventDetails } from "./event-actions";
import { EventForm } from "./event-form";
import { EventsTable, ListFilters } from "./events-list";
import { MonthView } from "./month-view";

const CALENDAR_END = bsMonthRange(BS_MAX_YEAR, 12).to;

/** The current BS month, or null when today is beyond the BS table. */
function thisMonth(): BsMonth | null {
  try {
    return currentBsMonth();
  } catch {
    return null;
  }
}

/**
 * Communication > Events (T5.1, FR-80, D-128): BS month view with an Upcoming list, and a
 * List tab that opens on Today with the date presets (D-046). O/M add, edit, archive,
 * delete and confirm holiday drafts; everyone else reads events meant for them.
 */
export function EventsPage({ canEdit }: { canEdit: boolean }) {
  const toast = useToast();
  const { config, replace } = useFormConfig("calendar_events");
  const search = useSearchParams();
  const { params, update } = useListParams();
  const tab = search.get("tab") === "list" ? "list" : "month";
  const monthText = search.get("month");
  const month = useMemo(() => (monthText ? parseBsMonth(monthText) : thisMonth()), [monthText]);
  const type = search.get("type") ?? "";
  const view = canEdit ? (search.get("view") ?? "active") : "active";
  const [version, setVersion] = useState(0);
  const [formOpen, setFormOpen] = useState(false);
  const [editing, setEditing] = useState<CalendarEvent | null>(null);
  const [dayAd, setDayAd] = useState<string | null>(null);
  const [open, setOpen] = useState<CalendarEvent | null>(null);
  const [upcomingPage, setUpcomingPage] = useState(1);
  const [upcomingSize, setUpcomingSize] = useState(25);
  const today = todayAd();

  const done = useCallback(
    (message: string) => {
      toast.show(message);
      setOpen(null);
      setVersion((value) => value + 1);
    },
    [toast],
  );
  const startAdd = (day: string | null) => {
    setEditing(null);
    setDayAd(day);
    setFormOpen(true);
  };
  const startEdit = (event: CalendarEvent) => {
    setOpen(null);
    setEditing(event);
    setDayAd(null);
    setFormOpen(true);
  };
  // Drafts come from the new-year copy (next year): they are listed from today onwards.
  const listRange =
    view === "drafts" ? { from: today, to: CALENDAR_END } : { from: params.from, to: params.to };

  return (
    <div className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Events and Holidays</h1>
        {canEdit && (
          <div className="flex gap-2">
            {config && <ConfigureFields config={config} onSaved={replace} />}
            <Button size="sm" onClick={() => startAdd(null)}>
              <Plus className="size-4" aria-hidden />
              Add holiday or event
            </Button>
          </div>
        )}
      </div>
      <div role="tablist" aria-label="Calendar view" className="flex gap-1 border-b border-line">
        {(["month", "list"] as const).map((name) => (
          <button
            key={name}
            role="tab"
            type="button"
            aria-selected={tab === name}
            className={cn(
              "-mb-px border-b-2 px-3 py-2 text-sm font-medium",
              tab === name ? "border-primary text-primary" : "border-transparent text-ink-muted",
            )}
            onClick={() => update({ tab: name === "list" ? "list" : null })}
          >
            {name === "month" ? "Month" : "List"}
          </button>
        ))}
      </div>

      {tab === "month" ? (
        <div className="grid grid-cols-1 gap-4 lg:grid-cols-[1fr_20rem]">
          <MonthView
            month={month}
            onMonth={(next) => update({ month: monthParam(next) })}
            canEdit={canEdit}
            version={version}
            onOpen={setOpen}
            onAdd={(day) => startAdd(day)}
          />
          <section className="flex flex-col gap-2" aria-label="Upcoming">
            <h2 className="text-base font-medium">Upcoming</h2>
            {today > CALENDAR_END ? (
              <p className="text-sm text-alert">{BEYOND_CALENDAR}</p>
            ) : (
              <EventsTable
                caption="Upcoming events"
                from={today}
                to={CALENDAR_END}
                page={upcomingPage}
                pageSize={upcomingSize}
                onPage={setUpcomingPage}
                onPageSize={(size) => {
                  setUpcomingSize(size);
                  setUpcomingPage(1);
                }}
                canEdit={canEdit}
                version={version}
                onEdit={startEdit}
                onOpen={setOpen}
                onDone={done}
                emptyMessage="Nothing coming up."
                compact
              />
            )}
          </section>
        </div>
      ) : (
        <div className="flex flex-col gap-2">
          {view === "drafts" ? (
            <p className="text-sm text-ink-muted">
              Holiday drafts copied by the new-year setup, from today onwards. A draft counts as a
              holiday only after Confirm.
            </p>
          ) : (
            <ReportToolbar searchPlaceholder="Search title" />
          )}
          <ListFilters
            type={type}
            view={view}
            canEdit={canEdit}
            onChange={(patch) => update(patch)}
          />
          <EventsTable
            caption="Events"
            from={listRange.from}
            to={listRange.to}
            q={view === "drafts" ? undefined : params.q}
            type={type || undefined}
            view={view}
            page={params.page}
            pageSize={params.pageSize || DEFAULT_PAGE_SIZE}
            onPage={(page) => update({ page })}
            onPageSize={(pageSize) => update({ pageSize })}
            canEdit={canEdit}
            version={version}
            onEdit={startEdit}
            onOpen={setOpen}
            onDone={done}
            emptyMessage="No holiday or event in this range."
          />
        </div>
      )}

      <EventDetails
        event={open}
        canEdit={canEdit}
        onClose={() => setOpen(null)}
        onEdit={startEdit}
        onDone={done}
      />
      {canEdit && (
        <EventForm
          open={formOpen}
          config={config}
          event={editing}
          dayAd={dayAd}
          onClose={() => setFormOpen(false)}
          onSaved={(message) => {
            setFormOpen(false);
            done(message);
          }}
        />
      )}
    </div>
  );
}
