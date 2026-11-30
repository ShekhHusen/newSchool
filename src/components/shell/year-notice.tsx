import { CalendarClock, CalendarX } from "lucide-react";
import { adToBs, formatBs } from "@/lib/dates-bs";
import type { YearsNotice } from "@/modules/organization/server/years";

/**
 * Owner and Accountant (D-039): the next year was created as draft, or the BS calendar
 * has no data for it yet (D-060, Field Sheet Q4). Never blocks work.
 */
export function YearNotice({ notice }: { notice: YearsNotice }) {
  if (!notice) return null;
  if (notice.calendarMissing) {
    return (
      <div
        role="alert"
        className="mb-3 flex items-start gap-2 rounded border border-alert bg-alert-soft px-3 py-2 text-sm text-ink"
      >
        <CalendarX className="mt-0.5 size-4 shrink-0 text-alert" aria-hidden />
        <p>
          The next BS year is missing from the calendar table, so the next fiscal year cannot be
          created yet. Ask the maintainer to add it before the year ends. Today&apos;s work is not
          affected.
        </p>
      </div>
    );
  }
  if (notice.next?.status === "draft") {
    return (
      <div
        role="status"
        className="mb-3 flex items-start gap-2 rounded border border-line bg-surface px-3 py-2 text-sm text-ink"
      >
        <CalendarClock className="mt-0.5 size-4 shrink-0 text-primary" aria-hidden />
        <p>
          Next year {notice.next.label} created as draft; it opens on{" "}
          {formatBs(adToBs(notice.next.startDate))}.
        </p>
      </div>
    );
  }
  return null;
}
