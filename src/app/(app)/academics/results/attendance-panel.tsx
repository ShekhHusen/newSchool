"use client";

import { useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { controlClass } from "@/components/ui/field";
import { Pager } from "@/components/ui/pager";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";
import type { AttendanceRow, SectionAttendance } from "@/modules/results/marksheet";

type Draft = Record<string, { working: string; present: string }>;

/**
 * Working and present days typed for the marksheet (attendance box "Entered", GRADING §7).
 * With `sectionId` it shows one section (C4: the class teacher's screen) and reports the
 * section's class and exams through `onSection`.
 */
export function AttendancePanel({
  yearId,
  classId,
  examId,
  sectionId,
  onSection,
}: {
  yearId: string;
  classId: string;
  examId: string | null;
  sectionId?: string;
  onSection?: (section: Omit<SectionAttendance, "rows" | "total">) => void;
}) {
  const toast = useToast();
  const [rows, setRows] = useState<AttendanceRow[]>([]);
  const [total, setTotal] = useState(0);
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);
  const [draft, setDraft] = useState<Draft>({});
  const [version, setVersion] = useState(0);
  const [confirm, setConfirm] = useState(false);
  const [sectionClass, setSectionClass] = useState("");
  const [error, setError] = useState<string | null>(null);
  const saveClassId = sectionId ? sectionClass : classId;

  useEffect(() => {
    const query = new URLSearchParams({
      yearId,
      page: String(page),
      pageSize: String(pageSize),
    });
    if (sectionId) query.set("sectionId", sectionId);
    else query.set("classId", classId);
    if (examId) query.set("examId", examId);
    setError(null);
    apiFetch<{ data: SectionAttendance }>(
      `/api/v1/results/attendance${sectionId ? "/section" : ""}?${query.toString()}`,
    )
      .then((body) => {
        setRows(body.data.rows);
        setTotal(body.data.total);
        if (sectionId) {
          const data = body.data;
          setSectionClass(data.class_id);
          onSection?.({
            section_id: data.section_id,
            section_name: data.section_name,
            class_id: data.class_id,
            class_name: data.class_name,
            exams: data.exams,
          });
        }
      })
      .catch((cause) => {
        setRows([]);
        setTotal(0);
        setError(cause instanceof ApiError ? cause.message : "Could not load the students.");
      });
    // onSection is a callback from the parent; reloading on its identity is not wanted.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [yearId, classId, sectionId, examId, page, pageSize, version]);

  const changed = Object.entries(draft);
  const text = (row: AttendanceRow, key: "working" | "present") =>
    draft[row.student_id]?.[key] ??
    String((key === "working" ? row.working_days : row.present_days) ?? "");
  const set = (row: AttendanceRow, key: "working" | "present", value: string) =>
    setDraft((current) => ({
      ...current,
      [row.student_id]: {
        working: text(row, "working"),
        present: text(row, "present"),
        [key]: value,
      },
    }));

  async function save() {
    try {
      await apiFetch("/api/v1/results/attendance", {
        method: "PUT",
        json: {
          yearId,
          classId: saveClassId,
          examId,
          rows: changed.map(([studentId, value]) => ({
            studentId,
            workingDays: value.working.trim() === "" ? null : Number(value.working),
            presentDays: value.present.trim() === "" ? null : Number(value.present),
          })),
        },
      });
    } catch (cause) {
      throw new Error(
        cause instanceof ApiError ? (cause.details[0]?.issue ?? cause.message) : "Could not save.",
      );
    }
    setDraft({});
    setConfirm(false);
    setVersion((value) => value + 1);
    toast.show("Attendance days saved.");
  }

  return (
    <section className="flex flex-col gap-2 rounded border border-line bg-surface p-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 className="text-lg font-medium">Attendance days for the marksheet</h2>
        <Button onClick={() => setConfirm(true)} disabled={changed.length === 0 || !saveClassId}>
          Save ({changed.length})
        </Button>
      </div>
      {error && <p className="text-sm text-alert">{error}</p>}
      <table className="w-full text-sm">
        <caption className="sr-only">Working and present days</caption>
        <thead>
          <tr className="text-left text-ink-muted">
            <th className="py-1 font-medium">Roll</th>
            <th className="py-1 font-medium">Student</th>
            <th className="py-1 font-medium">Working days</th>
            <th className="py-1 font-medium">Present days</th>
          </tr>
        </thead>
        <tbody>
          {rows.map((row) => (
            <tr key={row.student_id} className="border-t border-line">
              <td className="py-1">{row.roll_no ?? "—"}</td>
              <td className="py-1">
                {row.full_name}
                {row.section_name ? ` · ${row.section_name}` : ""}
              </td>
              {(["working", "present"] as const).map((key) => (
                <td key={key} className="py-1">
                  <input
                    aria-label={`${row.full_name} ${key} days`}
                    inputMode="numeric"
                    className={`${controlClass(false)} w-20`}
                    value={text(row, key)}
                    onChange={(event) => set(row, key, event.target.value)}
                  />
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
      <Pager
        mode="offset"
        total={total}
        page={page}
        pageSize={pageSize}
        onPageChange={setPage}
        onPageSizeChange={(size) => {
          setPageSize(size);
          setPage(1);
        }}
      />
      <ConfirmDialog
        open={confirm}
        title="Save attendance days"
        summary={`Save the days of ${changed.length} student(s)? They print in the attendance box.`}
        confirmLabel="Save"
        onCancel={() => setConfirm(false)}
        onConfirm={save}
      />
    </section>
  );
}
