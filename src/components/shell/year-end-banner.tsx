"use client";

import { useEffect, useState } from "react";
import Link from "@/components/ui/app-link";
import { Button } from "@/components/ui/button";
import { todayAd } from "@/lib/dates-bs";

export type Reminder = {
  fiscal_year_id: string;
  label: string;
  end_date: string;
  days_left: number;
  after_end: boolean;
};
const KEY = "sf-year-end-dismissed";

/** Banner text from the days left (D-041); display only, the database decides who sees it. */
export function reminderText(reminder: Reminder): string {
  if (reminder.after_end) return `The year ${reminder.label} has ended and is not closed yet.`;
  if (reminder.days_left === 0) return `The year ${reminder.label} ends today.`;
  return `The year ${reminder.label} ends in ${reminder.days_left} day${reminder.days_left === 1 ? "" : "s"}.`;
}

/**
 * Year-end reminder for Owner, Manager and Accountant (D-041): from the reminder days
 * before the end until the year is closed; "Hide for today" per browser; never blocks.
 * Perf phase 2: the signed-in layout reads `year_end_reminder()` with its other reads and
 * passes it in (before, every page load made its own API call for it).
 */
export function YearEndBanner({
  canOpenYearEnd,
  reminder,
}: {
  canOpenYearEnd: boolean;
  reminder: Reminder | null;
}) {
  const [hidden, setHidden] = useState(true);

  useEffect(() => {
    let dismissed: string | null = null;
    try {
      dismissed = window.localStorage.getItem(KEY);
    } catch {
      dismissed = null;
    }
    setHidden(dismissed === todayAd());
  }, []);

  if (!reminder || hidden) return null;
  const urgent = reminder.after_end || reminder.days_left <= 3;
  return (
    <div
      role="status"
      className={`flex flex-wrap items-center justify-between gap-2 border-b px-4 py-2 text-sm ${
        urgent
          ? "border-alert bg-alert-soft text-alert"
          : "border-line bg-primary-soft text-primary"
      }`}
    >
      <span>
        {reminderText(reminder)} Close the Day Book, verify salary runs and publish the yearly
        results before the close.
        {canOpenYearEnd && (
          <>
            {" "}
            <Link href="/generation/year-end" className="font-medium underline">
              Open Year-End
            </Link>
          </>
        )}
      </span>
      <Button
        size="sm"
        variant="ghost"
        onClick={() => {
          try {
            window.localStorage.setItem(KEY, todayAd());
          } catch {
            // Storage blocked: hide for this page view only.
          }
          setHidden(true);
        }}
      >
        Hide for today
      </Button>
    </div>
  );
}
