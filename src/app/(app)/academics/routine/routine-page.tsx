"use client";

import { useEffect, useState } from "react";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { Input } from "@/components/ui/input";
import { Modal } from "@/components/ui/modal";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import type { ClassDetail } from "@/modules/academics/schemas";
import { routineFallbackLine, type RoutineYearChoice } from "@/modules/routine/routine-year";
import {
  WEEKDAY_LABELS,
  bellTimeFor,
  clashText,
  periodRows,
  type Bell,
  type Clash,
  type Slot,
} from "@/modules/routine/schemas";
import { BellsDialog } from "./bells-dialog";
import { PrintLink, TeacherWeekView } from "./teacher-week-view";

type ClassOption = { value: string; label: string; sections: { value: string; label: string }[] };
type Editing = { id: string | null; weekday: number; period_no: number };
type Draft = {
  subjectId: string;
  teacher: AsyncOption | null;
  room: string;
  start: string;
  end: string;
};

/**
 * Week grid of one class section; click a cell to add or change a period (O/M). The
 * Teacher view shows one teacher's week (C2): a Teacher only their own. A new period
 * starts with the school's bell timings; the times can still be changed.
 */
export function RoutinePage({ canEdit }: { canEdit: boolean }) {
  const toast = useToast();
  const [years, setYears] = useState<{ value: string; label: string }[]>([]);
  const [choice, setChoice] = useState<RoutineYearChoice | null>(null);
  const [classes, setClasses] = useState<ClassOption[]>([]);
  const [pick, setPick] = useState({ yearId: "", classId: "", sectionId: "" });
  const [slots, setSlots] = useState<Slot[]>([]);
  const [subjects, setSubjects] = useState<ClassDetail["subjects"]>([]);
  const [version, setVersion] = useState(0);
  const [editing, setEditing] = useState<Editing | null>(null);
  const [draft, setDraft] = useState<Draft>({
    subjectId: "",
    teacher: null,
    room: "",
    start: "",
    end: "",
  });
  const [error, setError] = useState<string | null>(null);
  const [clashes, setClashes] = useState<Clash[] | null>(null);
  const [removing, setRemoving] = useState<Slot | null>(null);
  const [view, setView] = useState<"class" | "teacher">("class");
  const [bells, setBells] = useState<Bell[]>([]);
  const [bellsOpen, setBellsOpen] = useState(false);

  useEffect(() => {
    // D-163: open on this year, or on last year while this year has no routine yet (D-039).
    Promise.all([
      apiFetch<{ data: { rows: { id: string; label_bs: string }[] } }>("/api/v1/academic-years"),
      apiFetch<{ data: RoutineYearChoice }>("/api/v1/routine/year").then(
        (body) => body.data,
        () => null,
      ),
    ])
      .then(([body, opening]) => {
        const list = body.data.rows.map((row) => ({ value: row.id, label: row.label_bs }));
        setYears(list);
        setChoice(opening);
        const start = opening?.yearId && list.some((row) => row.value === opening.yearId)
          ? opening.yearId
          : (list[0]?.value ?? "");
        setPick((current) => ({ ...current, yearId: current.yearId || start }));
      })
      .catch(() => setYears([]));
    apiFetch<{ data: { rows: ClassOption[] } }>("/api/v1/classes/options")
      .then((body) => setClasses(body.data.rows))
      .catch(() => setClasses([]));
  }, []);

  const sections = classes.find((row) => row.value === pick.classId)?.sections ?? [];
  const ready = Boolean(pick.yearId && pick.classId && (sections.length === 0 || pick.sectionId));

  useEffect(() => {
    if (!ready) return;
    const query = new URLSearchParams({ yearId: pick.yearId, classId: pick.classId });
    if (pick.sectionId) query.set("sectionId", pick.sectionId);
    apiFetch<{ data: { slots: Slot[] } }>(`/api/v1/routine?${query.toString()}`)
      .then((body) => setSlots(body.data.slots))
      .catch(() => setSlots([]));
  }, [ready, pick, version]);

  useEffect(() => {
    if (!canEdit) return;
    apiFetch<{ data: { bells: Bell[] } }>("/api/v1/routine/bells")
      .then((body) => setBells(body.data.bells))
      .catch(() => setBells([]));
  }, [canEdit]);

  useEffect(() => {
    if (!pick.classId || !canEdit) return;
    apiFetch<{ data: ClassDetail }>(`/api/v1/classes/${pick.classId}/detail`)
      .then((body) => setSubjects(body.data.subjects))
      .catch(() => setSubjects([]));
  }, [pick.classId, canEdit]);

  const printQuery = new URLSearchParams({
    yearId: pick.yearId,
    classId: pick.classId,
    ...(pick.sectionId ? { sectionId: pick.sectionId } : {}),
  }).toString();

  const slotAt = (weekday: number, period: number) =>
    slots.find((slot) => slot.weekday === weekday && slot.period_no === period);

  function openCell(weekday: number, period: number) {
    if (!canEdit) return;
    const slot = slotAt(weekday, period);
    setError(null);
    setDraft(
      slot
        ? {
            subjectId: slot.class_subject_id,
            teacher:
              slot.teacher_employee_id && slot.teacher_name
                ? { value: slot.teacher_employee_id, label: slot.teacher_name }
                : null,
            room: slot.room ?? "",
            start: slot.start_time,
            end: slot.end_time,
          }
        : { subjectId: "", teacher: null, room: "", ...bellTimeFor(bells, period) },
    );
    setEditing({ id: slot?.id ?? null, weekday, period_no: period });
  }

  const body = (confirmClash: boolean) => ({
    id: editing?.id ?? null,
    confirmClash,
    slot: {
      academic_year_id: pick.yearId,
      class_id: pick.classId,
      section_id: pick.sectionId || null,
      weekday: editing?.weekday ?? 0,
      period_no: editing?.period_no ?? 1,
      start_time: draft.start,
      end_time: draft.end,
      class_subject_id: draft.subjectId,
      teacher_employee_id: draft.teacher?.value ?? null,
      room: draft.room || null,
    },
  });

  async function save(confirmClash: boolean) {
    setError(null);
    try {
      if (!confirmClash) {
        const check = await apiFetch<{ data: { clashes: Clash[] } }>("/api/v1/routine/check", {
          json: body(false),
        });
        if (check.data.clashes.length > 0) {
          setClashes(check.data.clashes);
          return;
        }
      }
      await apiFetch("/api/v1/routine", { method: "PUT", json: body(confirmClash) });
      setEditing(null);
      setClashes(null);
      setVersion((value) => value + 1);
      toast.show("Period saved.");
    } catch (cause) {
      setClashes(null);
      setError(
        cause instanceof ApiError ? (cause.details[0]?.issue ?? cause.message) : "Could not save.",
      );
    }
  }

  return (
    <div className="flex flex-col gap-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Class Routine</h1>
        <div className="flex flex-wrap gap-2">
          <Button
            size="sm"
            variant={view === "class" ? "primary" : "secondary"}
            aria-pressed={view === "class"}
            onClick={() => setView("class")}
          >
            Class
          </Button>
          <Button
            size="sm"
            variant={view === "teacher" ? "primary" : "secondary"}
            aria-pressed={view === "teacher"}
            onClick={() => setView("teacher")}
          >
            {canEdit ? "Teacher" : "My routine"}
          </Button>
          {canEdit && (
            <Button size="sm" variant="secondary" onClick={() => setBellsOpen(true)}>
              Bell timings
            </Button>
          )}
        </div>
      </div>
      <div className="flex flex-wrap items-end gap-3">
        <Select
          label="Academic year"
          className="w-full sm:w-40"
          options={years}
          value={pick.yearId}
          onChange={(event) => setPick({ ...pick, yearId: event.target.value })}
        />
        {view === "class" && (
          <Select
            label="Class"
            className="w-full sm:w-48"
            options={classes}
            placeholder="Choose"
            value={pick.classId}
            onChange={(event) => setPick({ ...pick, classId: event.target.value, sectionId: "" })}
          />
        )}
        {view === "class" && sections.length > 0 && (
          <Select
            label="Section"
            className="w-full sm:w-32"
            options={sections}
            placeholder="Choose"
            value={pick.sectionId}
            onChange={(event) => setPick({ ...pick, sectionId: event.target.value })}
          />
        )}
      </div>
      {view === "class" && choice?.fallback && choice.previous && choice.current &&
        pick.yearId === choice.previous.id && (
          <p role="status" className="rounded border border-alert bg-alert-soft px-3 py-2 text-sm text-ink">
            {routineFallbackLine(choice.previous.label, choice.current.label)}
          </p>
        )}
      {view === "teacher" ? (
        <TeacherWeekView yearId={pick.yearId} canPickAny={canEdit} choice={choice} />
      ) : !ready ? (
        <p className="text-sm text-ink-muted">Choose the year, class and section.</p>
      ) : (
        <>
          <div className="flex justify-end">
            <PrintLink href={`/academics/routine/print?${printQuery}`} />
          </div>
          <div className="overflow-x-auto rounded border border-line bg-surface">
            <table className="w-full min-w-max text-sm">
              <caption className="sr-only">Weekly routine</caption>
              <thead>
                <tr className="border-b border-line text-left text-ink-muted">
                  <th className="px-2 py-2 font-medium">Period</th>
                  {WEEKDAY_LABELS.map((day) => (
                    <th key={day} className="px-2 py-2 font-medium">
                      {day}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {periodRows(slots).map((period) => (
                  <tr key={period} className="border-b border-line align-top">
                    <th className="px-2 py-2 font-medium">{period}</th>
                    {WEEKDAY_LABELS.map((day, weekday) => {
                      const slot = slotAt(weekday, period);
                      return (
                        <td key={day} className="px-1 py-1">
                          <button
                            type="button"
                            disabled={!canEdit && !slot}
                            onClick={() => openCell(weekday, period)}
                            aria-label={`${day} period ${period}${slot ? `: ${slot.subject_name}` : ": empty"}`}
                            className="flex min-h-12 w-36 flex-col items-start rounded border border-line px-2 py-1 text-left hover:bg-bg disabled:hover:bg-surface"
                          >
                            {slot ? (
                              <>
                                <span className="font-medium">{slot.subject_name}</span>
                                <span className="text-xs text-ink-muted">
                                  {slot.start_time}–{slot.end_time}
                                  {slot.room ? ` · ${slot.room}` : ""}
                                </span>
                                <span className="text-xs">{slot.teacher_name ?? "No teacher"}</span>
                                {slot.clashes > 0 && <Badge tone="alert">Clash</Badge>}
                              </>
                            ) : (
                              <span className="text-xs text-ink-muted">{canEdit ? "Add" : ""}</span>
                            )}
                          </button>
                        </td>
                      );
                    })}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </>
      )}

      <Modal
        open={editing !== null}
        onClose={() => setEditing(null)}
        title={editing ? `${WEEKDAY_LABELS[editing.weekday]}, period ${editing.period_no}` : ""}
        footer={
          <>
            {editing?.id && (
              <Button
                variant="danger"
                onClick={() => setRemoving(slotAt(editing.weekday, editing.period_no) ?? null)}
              >
                Remove
              </Button>
            )}
            <Button variant="secondary" onClick={() => setEditing(null)}>
              Cancel
            </Button>
            <Button onClick={() => save(false)}>Save</Button>
          </>
        }
      >
        <div className="grid gap-3 sm:grid-cols-2">
          <Select
            label="Subject"
            required
            className="sm:col-span-2"
            options={subjects.map((row) => ({ value: row.id, label: row.subject_name }))}
            placeholder="Choose"
            value={draft.subjectId}
            onChange={(event) => setDraft({ ...draft, subjectId: event.target.value })}
          />
          <div className="sm:col-span-2">
            <AsyncSelect
              label="Teacher (empty = the subject teacher)"
              endpoint="/api/v1/employees/lookup"
              value={draft.teacher}
              onChange={(teacher) => setDraft({ ...draft, teacher })}
            />
          </div>
          <Input
            label="Start time"
            type="time"
            required
            value={draft.start}
            onChange={(event) => setDraft({ ...draft, start: event.target.value })}
          />
          <Input
            label="End time"
            type="time"
            required
            value={draft.end}
            onChange={(event) => setDraft({ ...draft, end: event.target.value })}
          />
          <Input
            label="Room"
            value={draft.room}
            maxLength={30}
            onChange={(event) => setDraft({ ...draft, room: event.target.value })}
          />
          {error && <p className="text-sm text-alert sm:col-span-2">{error}</p>}
        </div>
      </Modal>

      <BellsDialog
        open={bellsOpen}
        bells={bells}
        onClose={() => setBellsOpen(false)}
        onSaved={(saved) => {
          setBells(saved);
          setBellsOpen(false);
          toast.show("Bell timings saved.");
        }}
      />
      <ConfirmDialog
        open={clashes !== null}
        title="Clash"
        tone="danger"
        summary={
          <div className="flex flex-col gap-1">
            <p>This period overlaps with:</p>
            <ul className="list-disc pl-5">
              {(clashes ?? []).map((clash) => (
                <li key={`${clash.kind}-${clash.id}`}>{clashText(clash)}</li>
              ))}
            </ul>
            <p>Save anyway?</p>
          </div>
        }
        confirmLabel="Save anyway"
        onCancel={() => setClashes(null)}
        onConfirm={() => save(true)}
      />
      <ConfirmDialog
        open={removing !== null}
        title="Remove period"
        tone="danger"
        summary={
          removing
            ? `Remove ${removing.subject_name} from ${WEEKDAY_LABELS[removing.weekday]}, period ${removing.period_no}?`
            : ""
        }
        confirmLabel="Remove"
        onCancel={() => setRemoving(null)}
        onConfirm={async () => {
          if (!removing) return;
          try {
            await apiFetch(`/api/v1/routine/${removing.id}`, { method: "DELETE" });
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not remove.");
          }
          setRemoving(null);
          setEditing(null);
          setVersion((value) => value + 1);
          toast.show("Period removed.");
        }}
      />
    </div>
  );
}
