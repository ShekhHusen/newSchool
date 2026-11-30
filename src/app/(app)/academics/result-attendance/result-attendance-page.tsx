"use client";

import { useCallback, useEffect, useState } from "react";
import { Select } from "@/components/ui/select";
import { apiFetch } from "@/lib/api-fetch";
import type { SectionAttendance } from "@/modules/results/marksheet";
import { AttendancePanel } from "../results/attendance-panel";

type SectionOption = {
  section_id: string;
  class_name: string;
  section_name: string;
  is_class_teacher: boolean;
};
type Meta = Omit<SectionAttendance, "rows" | "total">;

/** Pick year, own section and exam (or the yearly report card), then type the days. */
export function ResultAttendancePage({ isOffice }: { isOffice: boolean }) {
  const [years, setYears] = useState<{ value: string; label: string }[]>([]);
  const [sections, setSections] = useState<SectionOption[] | null>(null);
  const [pick, setPick] = useState({ yearId: "", sectionId: "", examId: "" });
  const [meta, setMeta] = useState<Meta | null>(null);

  useEffect(() => {
    apiFetch<{ data: { rows: { id: string; label_bs: string }[] } }>("/api/v1/academic-years")
      .then((body) => {
        const list = body.data.rows.map((row) => ({ value: row.id, label: row.label_bs }));
        setYears(list);
        setPick((current) => ({ ...current, yearId: current.yearId || list[0]?.value || "" }));
      })
      .catch(() => setYears([]));
    apiFetch<{ data: { rows: SectionOption[] } }>("/api/v1/attendance/sections")
      .then((body) =>
        setSections(
          isOffice ? body.data.rows : body.data.rows.filter((row) => row.is_class_teacher),
        ),
      )
      .catch(() => setSections([]));
  }, [isOffice]);

  const onSection = useCallback((next: Meta) => setMeta(next), []);
  const ready = Boolean(pick.yearId && pick.sectionId);

  return (
    <div className="flex flex-col gap-4">
      <h1 className="text-xl font-semibold">Result Attendance</h1>
      <p className="text-sm text-ink-muted">
        Working and present days printed in the attendance box of the marksheet when Settings &gt;
        Academics sets the box to Entered.{" "}
        {isOffice
          ? "You can enter them for any section."
          : "You enter them for the sections you are class teacher of."}
      </p>
      {sections !== null && sections.length === 0 ? (
        <p className="text-sm text-ink-muted">
          You are not the class teacher of any section this year.
        </p>
      ) : (
        <div className="flex flex-wrap items-end gap-3">
          <Select
            label="Academic year"
            className="w-full sm:w-40"
            options={years}
            value={pick.yearId}
            onChange={(event) => {
              setMeta(null);
              setPick({ ...pick, yearId: event.target.value, examId: "" });
            }}
          />
          <Select
            label="Section"
            className="w-full sm:w-56"
            placeholder="Choose"
            options={(sections ?? []).map((row) => ({
              value: row.section_id,
              label: `${row.class_name} ${row.section_name}`,
            }))}
            value={pick.sectionId}
            onChange={(event) => {
              setMeta(null);
              setPick({ ...pick, sectionId: event.target.value, examId: "" });
            }}
          />
          <Select
            label="For"
            className="w-full sm:w-56"
            options={[
              { value: "", label: "Yearly report card" },
              ...(meta?.exams ?? []).map((exam) => ({ value: exam.id, label: exam.name })),
            ]}
            value={pick.examId}
            onChange={(event) => setPick({ ...pick, examId: event.target.value })}
          />
        </div>
      )}
      {ready ? (
        <AttendancePanel
          yearId={pick.yearId}
          classId={meta?.class_id ?? ""}
          sectionId={pick.sectionId}
          examId={pick.examId || null}
          onSection={onSection}
        />
      ) : (
        sections !== null &&
        sections.length > 0 && (
          <p className="text-sm text-ink-muted">Choose the year and section.</p>
        )
      )}
    </div>
  );
}
