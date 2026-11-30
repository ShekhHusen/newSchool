"use client";

import { useCallback, useEffect, useState, type FormEvent } from "react";
import { Plus, X } from "lucide-react";
import { ConfigureFields } from "@/components/form-config/configure-fields";
import { MarksSetupDialog } from "@/components/grading/marks-setup-dialog";
import { RecordForm } from "@/components/form-config/record-form";
import { useFormConfig } from "@/components/form-config/use-form-config";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable, type Column } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import type { ClassDetail, ClassRow } from "@/modules/academics/schemas";
import type { ComponentMarks } from "@/modules/grading/components";
import {
  BASE_COMPONENTS,
  componentLabel,
  type Component,
  type GradingConfig,
} from "@/modules/grading/settings";
import { RowActions } from "../row-actions";
import { useRecordActions } from "../use-record-actions";

type SubjectLine = ClassDetail["subjects"][number];

/** "Theory 75/27 · Practical 25/10" */
export const componentsSummary = (rows: readonly ComponentMarks[] | undefined) =>
  rows && rows.length > 0
    ? rows
        .map(
          (row) =>
            `${componentLabel(row.component)} ${Number(row.full_marks)}/${Number(row.pass_marks)}`,
        )
        .join(" · ")
    : "Not set";
const teacherOption = (
  id: string | null,
  name: string | null,
  code: string | null,
): AsyncOption | null =>
  id && name ? { value: id, label: `${name}${code ? ` (${code})` : ""}` } : null;

/** One class: sections with their class teacher, and subjects with their teacher. */
export function ClassPanel({
  classRow,
  canEdit,
  onClose,
}: {
  classRow: ClassRow;
  canEdit: boolean;
  onClose: () => void;
}) {
  const toast = useToast();
  const { config, replace } = useFormConfig("class_subjects");
  const [detail, setDetail] = useState<ClassDetail | null>(null);
  const [loadError, setLoadError] = useState(false);
  const [sectionName, setSectionName] = useState("");
  const [sectionError, setSectionError] = useState<string | null>(null);
  const [subjectForm, setSubjectForm] = useState<{ line: SubjectLine | null } | null>(null);
  const [subject, setSubject] = useState<AsyncOption | null>(null);
  const [teacher, setTeacher] = useState<AsyncOption | null>(null);
  const [removing, setRemoving] = useState<SubjectLine | null>(null);
  const [marksFor, setMarksFor] = useState<SubjectLine | null>(null);
  const [allowed, setAllowed] = useState<readonly Component[]>(BASE_COMPONENTS);

  useEffect(() => {
    if (!canEdit) return;
    apiFetch<{ data: GradingConfig }>("/api/v1/grading")
      .then((body) => setAllowed([...BASE_COMPONENTS, ...body.data.settings.extra_components]))
      .catch(() => setAllowed(BASE_COMPONENTS));
  }, [canEdit]);

  const load = useCallback(() => {
    apiFetch<{ data: ClassDetail }>(`/api/v1/classes/${classRow.id}/detail`)
      .then((body) => {
        setDetail(body.data);
        setLoadError(false);
      })
      .catch(() => setLoadError(true));
  }, [classRow.id]);
  useEffect(load, [load]);
  const sectionActions = useRecordActions(load);

  async function addSection(event: FormEvent) {
    event.preventDefault();
    setSectionError(null);
    try {
      await apiFetch("/api/v1/sections", { json: { class_id: classRow.id, name: sectionName } });
      setSectionName("");
      load();
    } catch (cause) {
      setSectionError(cause instanceof ApiError ? cause.message : "Could not add. Try again.");
    }
  }

  async function setClassTeacher(sectionId: string, option: AsyncOption | null) {
    try {
      await apiFetch("/api/v1/class-teachers", {
        method: "PUT",
        json: { sectionId, teacherEmployeeId: option?.value ?? null },
      });
      toast.show(option ? "Class teacher saved." : "Class teacher removed.");
      load();
    } catch (cause) {
      toast.show(cause instanceof ApiError ? cause.message : "Could not save.", "alert");
    }
  }

  const subjectColumns: Column<SubjectLine>[] = [
    {
      key: "subject",
      header: "Subject",
      primary: true,
      cell: (line) => `${line.subject_name} (${line.subject_code})`,
    },
    { key: "teacher", header: "Teacher", cell: (line) => line.teacher_name ?? "—" },
    {
      key: "marks",
      header: "Full / pass marks",
      cell: (line) => componentsSummary(line.components),
    },
    {
      key: "credit",
      header: "Credit hours",
      numeric: true,
      cell: (line) =>
        line.credit_hours_in_force === null || line.credit_hours_in_force === undefined
          ? "—"
          : String(Number(line.credit_hours_in_force)),
    },
    {
      key: "periods",
      header: "Periods / week",
      numeric: true,
      lowPriority: true,
      cell: (line) => String(line.periods_per_week ?? "—"),
    },
    {
      key: "optional",
      header: "Optional",
      lowPriority: true,
      cell: (line) => (line.is_optional ? "Yes" : "—"),
    },
    ...(canEdit
      ? [
          {
            key: "actions",
            header: "",
            cell: (line: SubjectLine) => (
              <RowActions
                label={`Actions for ${line.subject_name}`}
                items={[
                  {
                    label: "Edit",
                    run: () => {
                      setTeacher(
                        teacherOption(
                          line.teacher_employee_id,
                          line.teacher_name,
                          line.teacher_code,
                        ),
                      );
                      setSubjectForm({ line });
                    },
                  },
                  { label: "Marks and credit hours", run: () => setMarksFor(line) },
                  { label: "Remove from class", run: () => setRemoving(line) },
                ]}
              />
            ),
          },
        ]
      : []),
  ];

  return (
    <section className="flex flex-col gap-4 rounded border border-line bg-surface p-4">
      <div className="flex items-center justify-between gap-2">
        <h2 className="text-lg font-semibold">{classRow.name}</h2>
        <Button variant="ghost" size="icon" aria-label="Close class" onClick={onClose}>
          <X className="size-4" aria-hidden />
        </Button>
      </div>
      {loadError && (
        <p className="text-sm text-alert">Could not load this class. Close and open it again.</p>
      )}
      {detail && (
        <>
          <div className="flex flex-col gap-2">
            <h3 className="font-medium">Sections and class teachers ({detail.sections.length})</h3>
            {detail.sections.length === 0 && (
              <p className="text-sm text-ink-muted">No sections yet.</p>
            )}
            <ul className="flex flex-col divide-y divide-line">
              {detail.sections.map((section) => (
                <li key={section.id} className="flex flex-wrap items-end gap-3 py-2">
                  <span className="w-24 font-medium">
                    Section {section.name}
                    {section.archived_at && <Badge>Archived</Badge>}
                  </span>
                  {canEdit ? (
                    <div className="w-full sm:w-72">
                      <AsyncSelect
                        label="Class teacher (this year)"
                        endpoint="/api/v1/employees/lookup"
                        value={teacherOption(
                          section.teacher?.id ?? null,
                          section.teacher?.name ?? null,
                          section.teacher?.code ?? null,
                        )}
                        onChange={(option) => setClassTeacher(section.id, option)}
                      />
                    </div>
                  ) : (
                    <span className="text-sm text-ink-muted">
                      Class teacher: {section.teacher?.name ?? "—"}
                    </span>
                  )}
                  {canEdit && (
                    <Button
                      variant="ghost"
                      size="sm"
                      onClick={() =>
                        sectionActions.setPending({
                          kind: "delete",
                          url: `/api/v1/sections/${section.id}`,
                          name: `Section ${section.name}`,
                        })
                      }
                    >
                      Delete
                    </Button>
                  )}
                </li>
              ))}
            </ul>
            {canEdit && (
              <form onSubmit={addSection} className="flex flex-wrap items-end gap-2">
                <Input
                  label="New section"
                  value={sectionName}
                  maxLength={30}
                  onChange={(event) => setSectionName(event.target.value)}
                  error={sectionError ?? undefined}
                  className="w-40"
                />
                <Button type="submit" variant="secondary" disabled={!sectionName.trim()}>
                  <Plus className="size-4" aria-hidden />
                  Add section
                </Button>
              </form>
            )}
          </div>

          <div className="flex flex-col gap-2">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <h3 className="font-medium">Subjects and teachers ({detail.subjects.length})</h3>
              {canEdit && config && (
                <div className="flex gap-2">
                  <ConfigureFields config={config} onSaved={replace} />
                  <Button
                    variant="secondary"
                    size="sm"
                    onClick={() => {
                      setSubject(null);
                      setTeacher(null);
                      setSubjectForm({ line: null });
                    }}
                  >
                    <Plus className="size-4" aria-hidden />
                    Add subject
                  </Button>
                </div>
              )}
            </div>
            <DataTable
              caption={`Subjects of ${classRow.name}`}
              columns={subjectColumns}
              rows={detail.subjects}
              rowKey={(line) => line.id}
              emptyMessage="No subjects in this class yet."
            />
          </div>
        </>
      )}

      {config && subjectForm && (
        <RecordForm
          open
          title={
            subjectForm.line
              ? `Edit ${subjectForm.line.subject_name}`
              : `Add a subject to ${classRow.name}`
          }
          fields={config.fields}
          record={subjectForm.line}
          submitLabel={subjectForm.line ? "Save" : "Add subject"}
          onClose={() => setSubjectForm(null)}
          extraBody={() => ({ teacher_employee_id: teacher?.value ?? null })}
          onSubmit={async (body) => {
            if (subjectForm.line) {
              await apiFetch(`/api/v1/class-subjects/${subjectForm.line.id}`, {
                method: "PATCH",
                json: body,
              });
            } else {
              await apiFetch("/api/v1/class-subjects", {
                json: { ...body, class_id: classRow.id, subject_id: subject?.value ?? "" },
              });
            }
            setSubjectForm(null);
            load();
            toast.show("Class subject saved.");
          }}
        >
          {!subjectForm.line && (
            <div className="sm:col-span-2">
              <AsyncSelect
                label="Subject"
                endpoint="/api/v1/subjects/lookup"
                value={subject}
                onChange={setSubject}
              />
            </div>
          )}
          <div className="sm:col-span-2">
            <AsyncSelect
              label="Subject teacher"
              endpoint="/api/v1/employees/lookup"
              value={teacher}
              onChange={setTeacher}
            />
          </div>
          <p className="text-xs text-ink-muted sm:col-span-2">
            Marks and credit hours start from the subject&apos;s defaults; change them with
            &quot;Marks and credit hours&quot;.
          </p>
        </RecordForm>
      )}

      {marksFor && (
        <MarksSetupDialog
          open
          title={`Marks and credit hours: ${marksFor.subject_name}`}
          value={{
            credit_hours:
              marksFor.credit_hours_in_force === null ||
              marksFor.credit_hours_in_force === undefined
                ? null
                : Number(marksFor.credit_hours_in_force),
            components: (marksFor.components ?? []).map((row) => ({
              component: row.component,
              full_marks: Number(row.full_marks),
              pass_marks: Number(row.pass_marks),
            })),
          }}
          allowed={allowed}
          onClose={() => setMarksFor(null)}
          onSave={async (value) => {
            await apiFetch(`/api/v1/class-subjects/${marksFor.id}/marks`, {
              method: "PUT",
              json: value,
            });
            setMarksFor(null);
            load();
            toast.show("Marks and credit hours saved.");
          }}
        />
      )}

      <ConfirmDialog
        open={removing !== null}
        title="Remove subject"
        summary={removing ? `Remove ${removing.subject_name} from ${classRow.name}?` : ""}
        confirmLabel="Remove"
        onCancel={() => setRemoving(null)}
        onConfirm={async () => {
          if (!removing) return;
          try {
            await apiFetch(`/api/v1/class-subjects/${removing.id}`, { method: "DELETE" });
          } catch (cause) {
            throw new Error(
              cause instanceof ApiError ? cause.message : "Could not remove. Try again.",
            );
          }
          setRemoving(null);
          load();
          toast.show("Subject removed from the class.");
        }}
      />
      <ConfirmDialog
        open={sectionActions.pending !== null}
        title={sectionActions.text?.title ?? ""}
        summary={sectionActions.text?.summary ?? ""}
        confirmLabel={sectionActions.text?.title ?? ""}
        onCancel={() => sectionActions.setPending(null)}
        onConfirm={sectionActions.confirm}
      />
    </section>
  );
}
