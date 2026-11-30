import { redirect } from "next/navigation";
import type { SupabaseClient } from "@supabase/supabase-js";
import { PrintButton } from "@/components/money/print-button";
import { currentBsMonth, formatAd, todayAd } from "@/lib/dates-bs";
import { createServerSupabase } from "@/lib/supabase/server";
import { fetchMe } from "@/modules/auth/server/me";
import {
  AUDIENCE_LABELS,
  BEYOND_CALENDAR,
  EVENT_TYPE_LABELS,
  eventWhen,
  holidayDays,
  monthCells,
  monthTitle,
  parseBsMonth,
  type BsMonth,
  type CalendarEvent,
} from "@/modules/events/calendar";

export const metadata = { title: "Events calendar · SchoolFlow" };
export const dynamic = "force-dynamic";

const CHUNK = 100;
const MAX_PARTS = 5;
const WEEKDAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];

function monthOf(text: string | undefined): BsMonth | null {
  if (text) return parseBsMonth(text);
  try {
    return currentBsMonth();
  } catch {
    return null;
  }
}

/** Every event of the month, read 100 at a time (D-047); the reader's own audience only. */
async function readMonth(supabase: SupabaseClient, from: string, to: string) {
  const events: CalendarEvent[] = [];
  for (let part = 0; part < MAX_PARTS; part++) {
    const { data, error } = await supabase.rpc("list_calendar_events", {
      p_from: from,
      p_to: to,
      p_limit: CHUNK,
      p_offset: part * CHUNK,
    });
    if (error || !data) return null;
    const page = data as { rows: CalendarEvent[]; total: number };
    events.push(...page.rows);
    if (events.length >= page.total || page.rows.length < CHUNK) break;
  }
  return events;
}

/** A4 portrait month page: the BS grid (Sunday first) and the list of the month's events. */
export default async function EventsMonthPrint({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | undefined>>;
}) {
  const supabase = await createServerSupabase();
  const me = await fetchMe(supabase);
  if (!me) redirect("/login");
  const month = monthOf((await searchParams).month);
  const empty = month ? monthCells(month, []) : null;
  if (!month || !empty) return <p>{BEYOND_CALENDAR}</p>;
  const events = await readMonth(supabase as unknown as SupabaseClient, empty.from, empty.to);
  if (!events) return <p>You cannot print this calendar.</p>;
  const layout = monthCells(month, events);
  if (!layout) return <p>{BEYOND_CALENDAR}</p>;

  return (
    <div className="text-xs">
      <PrintButton />
      <h1 className="text-base font-semibold">
        {me.school.name} · Events and Holidays · {monthTitle(month)}
      </h1>
      <p className="mb-2">
        {events.length} event(s) · {holidayDays(layout.cells)} holiday day(s) · AD{" "}
        {formatAd(layout.from)} to {formatAd(layout.to)}
      </p>
      <table className="w-full table-fixed border-collapse">
        <thead>
          <tr>
            {WEEKDAYS.map((day) => (
              <th key={day} className="border border-line-strong px-1 py-0.5">
                {day}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {weeks(layout.blanks, layout.cells).map((week, index) => (
            <tr key={index}>
              {week.map((cell, slot) => (
                <td
                  key={cell?.ad ?? `blank-${slot}`}
                  className="h-16 border border-line-strong p-1 align-top"
                >
                  {cell && (
                    <>
                      <div className="flex justify-between">
                        <span className="font-semibold">{cell.day}</span>
                        <span>{cell.adDay}</span>
                      </div>
                      {cell.events.map((event) => (
                        <div key={event.id} className="truncate">
                          {event.is_holiday ? "H: " : ""}
                          {event.title}
                        </div>
                      ))}
                    </>
                  )}
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
      <h2 className="mb-1 mt-3 text-sm font-semibold">Events of {monthTitle(month)}</h2>
      {events.length === 0 ? (
        <p>No holiday or event in this month.</p>
      ) : (
        <table className="w-full border-collapse">
          <thead>
            <tr>
              <th className="border border-line-strong px-1 text-left">When (BS)</th>
              <th className="border border-line-strong px-1 text-left">Title</th>
              <th className="border border-line-strong px-1 text-left">Type</th>
              <th className="border border-line-strong px-1 text-left">Audience</th>
              <th className="border border-line-strong px-1 text-left">Note</th>
            </tr>
          </thead>
          <tbody>
            {events.map((event) => (
              <tr key={event.id}>
                <td className="border border-line-strong px-1">{eventWhen(event)}</td>
                <td className="border border-line-strong px-1">{event.title}</td>
                <td className="border border-line-strong px-1">
                  {EVENT_TYPE_LABELS[event.event_type]}
                </td>
                <td className="border border-line-strong px-1">
                  {AUDIENCE_LABELS[event.applies_to] ?? "All"}
                </td>
                <td className="border border-line-strong px-1">{event.note ?? ""}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
      <p className="mt-2">H = holiday (school closed). Printed on {formatAd(todayAd())}.</p>
    </div>
  );
}

/** Rows of seven cells: leading blanks, the days, trailing blanks. */
function weeks<T>(blanks: number, cells: readonly T[]): (T | null)[][] {
  const slots: (T | null)[] = [...Array<null>(blanks).fill(null), ...cells];
  while (slots.length % 7 !== 0) slots.push(null);
  const rows: (T | null)[][] = [];
  for (let index = 0; index < slots.length; index += 7) rows.push(slots.slice(index, index + 7));
  return rows;
}
