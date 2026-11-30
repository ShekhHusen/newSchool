"use client";

import { useEffect, useState } from "react";
import { Badge } from "@/components/ui/badge";
import { BsDatePicker } from "@/components/ui/bs-date-picker";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { Pager } from "@/components/ui/pager";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { adToBs, bsToAd, formatBs, todayAd } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import {
  DAY_STATUS_LABEL,
  FIGURE_STATUS_LABEL,
  reversedLine,
  type DayStatus,
  type FigureRow,
  type ParallelDay,
  type ParallelDays,
} from "@/modules/parallel-run/schemas";

const dayTone = (status: DayStatus | FigureRow["status"]) =>
  status === "match" ? "primary" : status === "differs" ? "alert" : "neutral";
const shown = (row: FigureRow, value: number | null) =>
  value === null ? "—" : row.kind === "count" ? String(value) : formatRs(value);
const minusDays = (ad: string, days: number) => {
  const date = new Date(`${ad}T00:00:00Z`);
  date.setUTCDate(date.getUTCDate() - days);
  return date.toISOString().slice(0, 10);
};
/** The AD date of a BS date being typed, or null while it is not a valid date yet. */
const adOf = (bs: string) => {
  try {
    return bs ? bsToAd(bs) : null;
  } catch {
    return null;
  }
};
const bsLabel = (ad: string) => formatBs(adToBs(ad), "D MMMM YYYY");

/**
 * Parallel run: for one month the old software and SchoolFlow run side by side. Every
 * working day the Accountant enters the old software's money figures; SchoolFlow shows its
 * own figures and the difference. A difference is found the same day and explained in the
 * note (wrong entry in one system, a cheque entered on another day…).
 */
export function ParallelRunPage({ canEnter, canReview = false }: { canEnter: boolean; canReview?: boolean }) {
  const toast = useToast();
  const today = todayAd();
  const [dayBs, setDayBs] = useState(adToBs(today));
  const [day, setDay] = useState<ParallelDay | null>(null);
  const [dayState, setDayState] = useState<"loading" | "error" | "ready">("loading");
  const [values, setValues] = useState<Record<string, string>>({});
  const [notes, setNotes] = useState<Record<string, string>>({});
  const [savingKey, setSavingKey] = useState<string | null>(null);
  const [clearing, setClearing] = useState<FigureRow | null>(null);
  /** D-149: the Owner marks the day reviewed (true) or takes the mark back (false). */
  const [reviewing, setReviewing] = useState<boolean | null>(null);
  const [version, setVersion] = useState(0);
  const [days, setDays] = useState<ParallelDays | null>(null);
  const [daysState, setDaysState] = useState<"loading" | "error" | "ready">("loading");
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(25);
  const dayAd = adOf(dayBs);
  const from = minusDays(today, 30);

  useEffect(() => {
    if (!dayAd) return;
    setDayState("loading");
    apiFetch<{ data: ParallelDay }>(`/api/v1/parallel-run?day=${dayAd}`)
      .then((body) => {
        setDay(body.data);
        setValues({});
        setNotes(Object.fromEntries(body.data.rows.map((row) => [row.key, row.note ?? ""])));
        setDayState("ready");
      })
      .catch(() => setDayState("error"));
  }, [dayAd, version]);

  useEffect(() => {
    setDaysState("loading");
    apiFetch<{ data: ParallelDays }>(`/api/v1/parallel-run/days?from=${from}&to=${today}&page=${page}&pageSize=${pageSize}`)
      .then((body) => {
        setDays(body.data);
        setDaysState("ready");
      })
      .catch(() => setDaysState("error"));
  }, [from, today, page, pageSize, version]);

  async function save(row: FigureRow, value: string) {
    setSavingKey(row.key);
    try {
      await apiFetch("/api/v1/parallel-run", {
        method: "PUT",
        json: { day: dayAd, key: row.key, value, note: notes[row.key] ?? "" },
      });
      setVersion((count) => count + 1);
      toast.show(value ? "Saved." : "Removed.");
    } catch (cause) {
      toast.show(cause instanceof ApiError ? cause.message : "Could not save.", "alert");
    } finally {
      setSavingKey(null);
    }
  }

  return (
    <div className="flex flex-col gap-4">
      <div>
        <h1 className="text-xl font-semibold">Parallel Run</h1>
        <p className="text-sm text-ink-muted">
          Enter the old software&apos;s figures at the end of each day. SchoolFlow shows its own and the
          difference. Student dues: at least at every month end.
        </p>
      </div>
      <div className="flex flex-wrap items-end gap-3">
        <BsDatePicker label="Day" value={dayBs} onChange={setDayBs} required />
        {day && (
          <p className="pb-2 text-sm">
            <Badge tone={dayTone(day.status)}>{DAY_STATUS_LABEL[day.status]}</Badge>{" "}
            {day.differs > 0 && `${day.differs} figure(s) differ. `}
            {day.missing > 0 && `${day.missing} figure(s) to enter.`}
          </p>
        )}
        {day && (
          <p className="flex flex-wrap items-center gap-2 pb-2 text-sm">
            {day.reviewed ? (
              <Badge tone="primary">
                Reviewed{day.reviewed.by ? ` by ${day.reviewed.by}` : ""}
              </Badge>
            ) : (
              <span className="text-ink-muted">Not reviewed by the Owner</span>
            )}
            {canReview && (
              <Button size="sm" variant="secondary" onClick={() => setReviewing(!day.reviewed)}>
                {day.reviewed ? "Undo reviewed" : "Mark reviewed"}
              </Button>
            )}
          </p>
        )}
      </div>
      <DataTable
        caption={`Figures for ${dayAd ? bsLabel(dayAd) : "the day"}`}
        rows={day?.rows ?? []}
        rowKey={(row) => row.key}
        status={dayState}
        onRetry={() => setVersion((count) => count + 1)}
        emptyMessage="No figure."
        columns={[
          { key: "figure", header: "Figure", primary: true, cell: (row) => row.label },
          { key: "old", header: "Old software", numeric: true, cell: (row) => shown(row, row.old) },
          { key: "new", header: "SchoolFlow", numeric: true, cell: (row) => shown(row, row.new) },
          {
            key: "difference",
            header: "Difference",
            numeric: true,
            cell: (row) => (row.difference === null ? "" : shown(row, row.difference)),
          },
          {
            key: "status",
            header: "Status",
            cell: (row) => <Badge tone={dayTone(row.status)}>{FIGURE_STATUS_LABEL[row.status]}</Badge>,
          },
          ...(canEnter
            ? [
                {
                  key: "enter",
                  header: "Enter old figure",
                  cell: (row: FigureRow) => (
                    <span className="flex flex-wrap items-end gap-1">
                      <Input
                        label={row.kind === "count" ? "How many" : "Rupees"}
                        inputMode="decimal"
                        value={values[row.key] ?? ""}
                        onChange={(event) => setValues((all) => ({ ...all, [row.key]: event.target.value }))}
                      />
                      <Input
                        label="Note"
                        maxLength={200}
                        value={notes[row.key] ?? ""}
                        onChange={(event) => setNotes((all) => ({ ...all, [row.key]: event.target.value }))}
                      />
                      <Button
                        size="sm"
                        variant="secondary"
                        loading={savingKey === row.key}
                        disabled={!values[row.key] && row.old === null}
                        onClick={() => (values[row.key] ? save(row, values[row.key]!) : setClearing(row))}
                      >
                        {values[row.key] ? "Save" : "Clear"}
                      </Button>
                    </span>
                  ),
                },
              ]
            : [{ key: "note", header: "Note", cell: (row: FigureRow) => row.note ?? "" }]),
        ]}
      />
      {day && reversedLine(day.reversed, formatRs) && (
        <p className="text-sm text-ink-muted">{reversedLine(day.reversed, formatRs)}</p>
      )}
      <section className="flex flex-col gap-2">
        <h2 className="font-medium">Last 31 days</h2>
        {days && (
          <p className="text-sm text-ink-muted">
            {days.counts.match} match · {days.counts.differs} differ · {days.counts.incomplete} incomplete ·{" "}
            {days.counts.not_entered} not entered (holidays need nothing) · {days.counts.reviewed ?? 0} reviewed by the Owner
          </p>
        )}
        <DataTable
          caption="Days"
          rows={days?.rows ?? []}
          rowKey={(row) => row.day}
          status={daysState}
          onRetry={() => setVersion((count) => count + 1)}
          emptyMessage="No day."
          columns={[
            {
              key: "day",
              header: "Day",
              primary: true,
              cell: (row) => (
                <button type="button" className="text-primary underline" onClick={() => setDayBs(adToBs(row.day))}>
                  {bsLabel(row.day)}
                </button>
              ),
            },
            {
              key: "status",
              header: "Status",
              cell: (row) => <Badge tone={dayTone(row.status)}>{DAY_STATUS_LABEL[row.status]}</Badge>,
            },
            { key: "differs", header: "Differ", numeric: true, cell: (row) => String(row.differs) },
            { key: "missing", header: "To enter", numeric: true, cell: (row) => String(row.missing) },
            { key: "reviewed", header: "Reviewed", cell: (row) => (row.reviewed ? "Yes" : "") },
          ]}
        />
        {days && (
          <Pager
            mode="offset"
            total={days.total}
            page={page}
            pageSize={pageSize}
            onPageChange={setPage}
            onPageSizeChange={(size) => {
              setPageSize(size);
              setPage(1);
            }}
          />
        )}
      </section>
      <ConfirmDialog
        open={reviewing !== null}
        tone="primary"
        title={reviewing ? "Mark the day reviewed" : "Undo reviewed"}
        summary={`${dayAd ? bsLabel(dayAd) : "This day"}: ${reviewing ? "you checked the figures and the notes of this day." : "the review mark is taken back."} The change is in the audit trail.`}
        confirmLabel={reviewing ? "Mark reviewed" : "Undo reviewed"}
        onCancel={() => setReviewing(null)}
        onConfirm={async () => {
          if (reviewing === null || !dayAd) return;
          try {
            await apiFetch("/api/v1/parallel-run/review", { method: "PUT", json: { day: dayAd, reviewed: reviewing } });
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not save.");
          }
          setReviewing(null);
          setVersion((count) => count + 1);
          toast.show("Saved.");
        }}
      />
      <ConfirmDialog
        open={clearing !== null}
        tone="danger"
        title="Remove the old figure"
        summary={clearing ? `${clearing.label} for ${dayAd ? bsLabel(dayAd) : "this day"} is removed. The change is in the audit trail.` : ""}
        confirmLabel="Remove"
        onCancel={() => setClearing(null)}
        onConfirm={async () => {
          const row = clearing;
          setClearing(null);
          if (row) await save(row, "");
        }}
      />
    </div>
  );
}
