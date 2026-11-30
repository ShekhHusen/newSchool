"use client";

import { useEffect, useState } from "react";
import { Printer } from "lucide-react";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { WeekTable } from "@/modules/routine/components/week-table";
import {
  routineFallbackLine,
  teacherWeekFallbackYear,
  type RoutineYearChoice,
} from "@/modules/routine/routine-year";
import type { TeacherWeek } from "@/modules/routine/schemas";

/**
 * Teacher-wise week (C2, D-121). Owner and Manager pick any teacher; everyone else sees
 * only the employee linked to their own login (the database refuses another id).
 */
export function TeacherWeekView({
  yearId,
  canPickAny,
  choice = null,
}: {
  yearId: string;
  canPickAny: boolean;
  /** D-163: this year and last year, so an empty week this year can show last year's. */
  choice?: RoutineYearChoice | null;
}) {
  const [teacher, setTeacher] = useState<AsyncOption | null>(null);
  const [week, setWeek] = useState<TeacherWeek | null>(null);
  const [shownYear, setShownYear] = useState(yearId);
  const [message, setMessage] = useState<string | null>(null);
  const teacherId = canPickAny ? (teacher?.value ?? "") : "";
  const ready = Boolean(yearId && (!canPickAny || teacherId));

  useEffect(() => {
    if (!ready) return;
    const load = (year: string) => {
      const query = new URLSearchParams({ yearId: year });
      if (teacherId) query.set("teacherId", teacherId);
      return apiFetch<{ data: TeacherWeek }>(`/api/v1/routine/teacher?${query.toString()}`);
    };
    setMessage(null);
    load(yearId)
      .then(async (body) => {
        // D-163: no period this year yet → last year's week (one year back), with the line.
        const back = teacherWeekFallbackYear(choice, yearId, body.data.slots.length);
        if (back) {
          const last = await load(back);
          if (last.data.slots.length > 0) {
            setShownYear(back);
            setWeek(last.data);
            return;
          }
        }
        setShownYear(yearId);
        setWeek(body.data);
      })
      .catch((cause) => {
        setWeek(null);
        setMessage(cause instanceof ApiError ? cause.message : "Could not load the routine.");
      });
  }, [ready, yearId, teacherId, choice]);

  const lastYear =
    // Only when last year is shown because this year is empty (school-wide or for this
    // teacher), not when someone picked last year on purpose.
    choice?.previous && choice.current && shownYear === choice.previous.id && Boolean(week) &&
    (choice.fallback || shownYear !== yearId)
      ? routineFallbackLine(choice.previous.label, choice.current.label)
      : null;
  const printQuery = new URLSearchParams({ yearId: shownYear });
  if (teacherId) printQuery.set("teacherId", teacherId);

  return (
    <div className="flex flex-col gap-3">
      {canPickAny && (
        <div className="w-full sm:w-72">
          <AsyncSelect
            label="Teacher"
            endpoint="/api/v1/employees/lookup"
            value={teacher}
            onChange={setTeacher}
          />
        </div>
      )}
      {!ready ? (
        <p className="text-sm text-ink-muted">Choose the year and the teacher.</p>
      ) : message ? (
        <p className="text-sm text-ink-muted">{message}</p>
      ) : week ? (
        <>
          {lastYear && (
            <p role="status" className="rounded border border-alert bg-alert-soft px-3 py-2 text-sm text-ink">
              {lastYear}
            </p>
          )}
          <div className="flex flex-wrap items-center justify-between gap-2">
            <p className="text-sm">
              <span className="font-medium">{week.teacher.full_name}</span> · {week.slots.length}{" "}
              period(s) a week
            </p>
            <PrintLink href={`/academics/routine/print/teacher?${printQuery.toString()}`} />
          </div>
          {week.slots.length === 0 ? (
            <p className="text-sm text-ink-muted">No periods for this teacher yet.</p>
          ) : (
            <div className="overflow-x-auto rounded border border-line bg-surface">
              <div className="min-w-max">
                <WeekTable
                  cells={week.slots.map((slot) => ({
                    ...slot,
                    title: slot.subject_name,
                    detail: `${slot.class_name}${slot.section_name ? ` ${slot.section_name}` : ""}`,
                  }))}
                />
              </div>
            </div>
          )}
        </>
      ) : null}
    </div>
  );
}

/** Opens an A4 print page in a new tab. */
export function PrintLink({ href }: { href: string }) {
  return (
    <a
      href={href}
      target="_blank"
      rel="noreferrer"
      className="inline-flex h-tap items-center gap-2 rounded border border-line-strong bg-surface px-3 text-sm font-medium text-ink hover:bg-bg sm:h-8"
    >
      <Printer className="size-4" aria-hidden />
      Print
    </a>
  );
}
