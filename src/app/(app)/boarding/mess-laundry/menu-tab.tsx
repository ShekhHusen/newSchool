"use client";

import { useEffect, useMemo, useState } from "react";
import { Button } from "@/components/ui/button";
import { controlClass } from "@/components/ui/field";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { MEALS, WEEKDAYS, changedMenu, menuCell } from "@/modules/mess/schemas";

type Cell = { weekday: number; meal: string; items: string };

/** The school's weekly menu, Sunday first: Owner and Manager edit; office and wardens view. */
export function MenuTab({ canEdit }: { canEdit: boolean }) {
  const toast = useToast();
  const [saved, setSaved] = useState<Cell[]>([]);
  const [cells, setCells] = useState<Cell[]>([]);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [saving, setSaving] = useState(false);
  const [version, setVersion] = useState(0);

  useEffect(() => {
    apiFetch<{ data: { rows: Cell[] } }>("/api/v1/mess-menu")
      .then((body) => {
        setSaved(body.data.rows);
        const all: Cell[] = [];
        for (let day = 0; day < 7; day += 1) {
          for (const meal of MEALS) all.push({ weekday: day, meal: meal.value, items: menuCell(body.data.rows, day, meal.value) });
        }
        setCells(all);
        setStatus("ready");
      })
      .catch(() => setStatus("error"));
  }, [version]);
  const toSave = useMemo(() => changedMenu(saved, cells), [saved, cells]);
  const set = (weekday: number, meal: string, items: string) =>
    setCells((all) => all.map((cell) => (cell.weekday === weekday && cell.meal === meal ? { ...cell, items } : cell)));

  if (status === "loading") return <p className="text-sm text-ink-muted">Loading…</p>;
  if (status === "error") return <p className="text-sm text-alert">Could not load the menu.</p>;
  return (
    <section className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <p className="text-sm text-ink-muted">One menu for the whole week, used by every hostel.</p>
        <a className="text-sm text-primary underline" href="/boarding/mess-laundry/menu-print" target="_blank" rel="noreferrer">
          Print menu (A4)
        </a>
      </div>
      <div className="overflow-x-auto">
        <table className="w-full min-w-[40rem] border-collapse text-sm">
          <thead>
            <tr>
              <th className="border border-line px-2 py-1 text-left">Day</th>
              {MEALS.map((meal) => (
                <th key={meal.value} className="border border-line px-2 py-1 text-left">
                  {meal.label}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {WEEKDAYS.map((day, index) => (
              <tr key={day}>
                <th className="border border-line px-2 py-1 text-left font-medium">{day}</th>
                {MEALS.map((meal) => {
                  const value = menuCell(cells, index, meal.value);
                  return (
                    <td key={meal.value} className="border border-line p-1 align-top">
                      {canEdit ? (
                        <textarea
                          aria-label={`${day} ${meal.label}`}
                          className={`${controlClass(false)} min-h-[3.5rem] w-full`}
                          maxLength={300}
                          value={value}
                          onChange={(event) => set(index, meal.value, event.target.value)}
                        />
                      ) : (
                        <span className="whitespace-pre-line">{value || "—"}</span>
                      )}
                    </td>
                  );
                })}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {canEdit && (
        <div className="flex items-center gap-2">
          <Button
            loading={saving}
            disabled={toSave.length === 0}
            onClick={async () => {
              setSaving(true);
              try {
                await apiFetch("/api/v1/mess-menu", {
                  method: "PUT",
                  json: { rows: toSave.map((cell) => ({ ...cell, items: cell.items.trim() })) },
                });
                toast.show("Menu saved.");
                setVersion((value) => value + 1);
              } catch (cause) {
                toast.show(cause instanceof ApiError ? cause.message : "Could not save.", "alert");
              } finally {
                setSaving(false);
              }
            }}
          >
            Save menu
          </Button>
          <span className="text-sm text-ink-muted">
            {toSave.length ? `${toSave.length} change(s) to save` : "No changes"}
          </span>
        </div>
      )}
    </section>
  );
}
