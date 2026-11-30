"use client";

import { useRouter } from "next/navigation";
import { useEffect, useState } from "react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { PROVISIONAL_TEXT, type CalendarStatus, type CalendarYearStatus } from "@/lib/calendar-status";
import { BS_MONTHS_EN, adToBs } from "@/lib/dates-bs";
import { bsYearSources } from "@/lib/dates-bs-data";

/** The confirmation sentence the Owner agrees to (D-150). */
export const confirmStatement = (year: number) =>
  `I checked BS ${year} month lengths against the official calendar`;

/**
 * D-150: the go-live year's BS calendar. A provisional year (no official calendar yet) is a
 * Problem in the checks until the Owner compares its 12 month lengths with the official
 * calendar and confirms them; who and when are saved and audited with the 12 lengths.
 */
export function CalendarConfirm({ goLiveDate, isOwner, onConfirmed }: { goLiveDate: string | null; isOwner: boolean; onConfirmed: () => void }) {
  const toast = useToast();
  const router = useRouter();
  const [status, setStatus] = useState<CalendarStatus | null>(null);
  const [version, setVersion] = useState(0);
  const [confirming, setConfirming] = useState(false);

  useEffect(() => {
    apiFetch<{ data: CalendarStatus }>("/api/v1/calendar/status")
      .then((body) => setStatus(body.data))
      .catch(() => setStatus(null));
  }, [version]);

  let year: number | null = null;
  try {
    year = goLiveDate ? Number(adToBs(goLiveDate).slice(0, 4)) : null;
  } catch {
    year = null; // outside the calendar: the readiness check says so
  }
  const row: CalendarYearStatus | undefined = status?.years.find((item) => item.bs_year === year);
  if (!year || !row) return null;

  return (
    <section className="flex flex-col gap-2 rounded border border-line bg-surface p-4 text-sm">
      <h2 className="font-medium">BS {year} calendar</h2>
      {row.provisional ? (
        <p className="text-alert">{PROVISIONAL_TEXT}</p>
      ) : (
        <p>
          <Badge tone="primary">Confirmed</Badge> by {row.confirmed_by_name ?? "the Owner"}
          {row.confirmed_at ? ` on ${adToBs(row.confirmed_at.slice(0, 10))}` : ""}.
        </p>
      )}
      <div className="overflow-x-auto">
        <table className="border-collapse">
          <thead>
            <tr>
              {BS_MONTHS_EN.map((name) => (
                <th key={name} className="border border-line px-2 py-1 font-medium">
                  {name}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            <tr>
              {row.month_days.map((days, index) => (
                <td key={index} className="border border-line px-2 py-1 text-center">
                  {days}
                </td>
              ))}
            </tr>
          </tbody>
        </table>
      </div>
      <p className="text-ink-muted">Source: {bsYearSources(year) ?? "—"}</p>
      {row.provisional &&
        (isOwner ? (
          <Button className="self-start" onClick={() => setConfirming(true)}>
            Confirm BS {year} month lengths
          </Button>
        ) : (
          <p className="text-ink-muted">The Owner checks these lengths against the official calendar and confirms them.</p>
        ))}
      <ConfirmDialog
        open={confirming}
        tone="primary"
        title={`Confirm BS ${year} calendar`}
        summary={
          <div className="flex flex-col gap-2">
            <p>{confirmStatement(year)}:</p>
            <p>{row.month_days.map((days, index) => `${BS_MONTHS_EN[index]} ${days}`).join(" · ")}</p>
            <p className="text-sm text-ink-muted">Your name, the date and these 12 lengths are saved in the audit trail.</p>
          </div>
        }
        confirmLabel="I checked them"
        onCancel={() => setConfirming(false)}
        onConfirm={async () => {
          try {
            await apiFetch("/api/v1/calendar/confirm", { json: { year } });
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not save.");
          }
          setConfirming(false);
          setVersion((value) => value + 1);
          onConfirmed();
          router.refresh(); // the layout's provisional years (notes on dates) drop this year
          toast.show(`BS ${year} calendar confirmed.`);
        }}
      />
    </section>
  );
}
