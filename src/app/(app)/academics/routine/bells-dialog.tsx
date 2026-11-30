"use client";

import { useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { controlClass } from "@/components/ui/field";
import { Modal } from "@/components/ui/modal";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { MAX_PERIODS, type Bell } from "@/modules/routine/schemas";

type Row = { start: string; end: string };
const emptyRows = (): Row[] => Array.from({ length: MAX_PERIODS }, () => ({ start: "", end: "" }));

/**
 * Common bell timings (C2, D-121), Owner and Manager: a default start and end per period
 * number. A new period on the grid starts with these times; it can still be changed, and
 * saving the bells never changes periods already saved. Empty rows are not saved.
 */
export function BellsDialog({
  open,
  bells,
  onClose,
  onSaved,
}: {
  open: boolean;
  bells: readonly Bell[];
  onClose: () => void;
  onSaved: (bells: Bell[]) => void;
}) {
  const [rows, setRows] = useState<Row[]>(emptyRows);
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    if (!open) return;
    const next = emptyRows();
    for (const bell of bells)
      next[bell.period_no - 1] = { start: bell.start_time, end: bell.end_time };
    setRows(next);
    setError(null);
  }, [open, bells]);

  const setRow = (index: number, patch: Partial<Row>) =>
    setRows((current) => current.map((row, at) => (at === index ? { ...row, ...patch } : row)));

  async function save() {
    setError(null);
    const half = rows.findIndex((row) => Boolean(row.start) !== Boolean(row.end));
    if (half >= 0) {
      setError(`Period ${half + 1}: enter both times or leave both empty.`);
      return;
    }
    const list = rows
      .map((row, index) => ({ period_no: index + 1, start_time: row.start, end_time: row.end }))
      .filter((row) => row.start_time && row.end_time);
    setSaving(true);
    try {
      const body = await apiFetch<{ data: { bells: Bell[] } }>("/api/v1/routine/bells", {
        method: "PUT",
        json: { bells: list },
      });
      onSaved(body.data.bells);
    } catch (cause) {
      setError(
        cause instanceof ApiError ? (cause.details[0]?.issue ?? cause.message) : "Could not save.",
      );
    } finally {
      setSaving(false);
    }
  }

  return (
    <Modal
      open={open}
      onClose={onClose}
      dismissible={!saving}
      title="Bell timings"
      footer={
        <>
          <Button variant="secondary" onClick={onClose} disabled={saving}>
            Cancel
          </Button>
          <Button onClick={save} loading={saving}>
            Save
          </Button>
        </>
      }
    >
      <div className="flex flex-col gap-2">
        <p className="text-sm text-ink-muted">
          Default times for each period. A new period starts with these; saved periods keep their
          own time.
        </p>
        <table className="w-full text-sm">
          <thead>
            <tr className="text-left text-ink-muted">
              <th className="py-1 font-medium">Period</th>
              <th className="py-1 font-medium">Start</th>
              <th className="py-1 font-medium">End</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((row, index) => (
              <tr key={index}>
                <th className="py-1 pr-2 text-left font-medium">{index + 1}</th>
                <td className="py-1 pr-2">
                  <input
                    type="time"
                    aria-label={`Period ${index + 1} start`}
                    className={controlClass(false)}
                    value={row.start}
                    onChange={(event) => setRow(index, { start: event.target.value })}
                  />
                </td>
                <td className="py-1">
                  <input
                    type="time"
                    aria-label={`Period ${index + 1} end`}
                    className={controlClass(false)}
                    value={row.end}
                    onChange={(event) => setRow(index, { end: event.target.value })}
                  />
                </td>
              </tr>
            ))}
          </tbody>
        </table>
        {error && <p className="text-sm text-alert">{error}</p>}
      </div>
    </Modal>
  );
}
