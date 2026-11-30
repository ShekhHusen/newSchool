"use client";

import { useState } from "react";
import { Plus } from "lucide-react";
import { ConfigureFields } from "@/components/form-config/configure-fields";
import { RecordForm } from "@/components/form-config/record-form";
import { useFormConfig } from "@/components/form-config/use-form-config";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import type { Column } from "@/components/ui/data-table";
import { useToast } from "@/components/ui/toast";
import { EXAM_TYPES } from "@/config/form-fields";
import { apiFetch } from "@/lib/api-fetch";
import type { SubjectRow } from "@/modules/academics/schemas";
import { AcademicList } from "../academic-list";
import { RowActions } from "../row-actions";
import { useRecordActions } from "../use-record-actions";

const EXAM_LABEL = Object.fromEntries(EXAM_TYPES.map((type) => [type.value, type.label]));
const marks = (full: unknown, pass: unknown) =>
  full === null || full === undefined
    ? "—"
    : `${full}${pass !== null && pass !== undefined ? ` / ${pass}` : ""}`;

/** Subjects with their defaults (D-049): name, code and the optional Configure fields. */
export function SubjectsList({ canEdit }: { canEdit: boolean }) {
  const toast = useToast();
  const { config, replace } = useFormConfig("subjects");
  const [version, setVersion] = useState(0);
  const [editing, setEditing] = useState<SubjectRow | null>(null);
  const [formOpen, setFormOpen] = useState(false);
  const refresh = () => setVersion((value) => value + 1);
  const actions = useRecordActions(refresh);
  const shown = new Set(config?.fields.filter((field) => field.enabled).map((field) => field.key));

  const columns: Column<SubjectRow>[] = [
    { key: "code", header: "Code", cell: (row) => row.code },
    {
      key: "name",
      header: "Subject",
      primary: true,
      cell: (row) => (
        <span className="flex flex-wrap items-center gap-1">
          {row.name}
          {row.archived_at && <Badge>Archived</Badge>}
          {row.subject_type === "optional" && <Badge tone="primary">Optional</Badge>}
        </span>
      ),
    },
    ...(shown.has("exam_type")
      ? [
          {
            key: "exam",
            header: "Exam type",
            lowPriority: true,
            cell: (row: SubjectRow) => EXAM_LABEL[String(row.exam_type)] ?? "—",
          },
        ]
      : []),
    ...(shown.has("theory_full_marks")
      ? [
          {
            key: "theory",
            header: "Theory full / pass",
            cell: (row: SubjectRow) => marks(row.theory_full_marks, row.theory_pass_marks),
          },
        ]
      : []),
    ...(shown.has("practical_full_marks")
      ? [
          {
            key: "practical",
            header: "Practical full / pass",
            lowPriority: true,
            cell: (row: SubjectRow) => marks(row.practical_full_marks, row.practical_pass_marks),
          },
        ]
      : []),
    ...(shown.has("credit_hours")
      ? [
          {
            key: "credit",
            header: "Credit hours",
            numeric: true,
            lowPriority: true,
            cell: (row: SubjectRow) =>
              row.credit_hours === null || row.credit_hours === undefined
                ? "—"
                : String(Number(row.credit_hours)),
          },
        ]
      : []),
    ...(canEdit
      ? [
          {
            key: "actions",
            header: "",
            cell: (row: SubjectRow) => (
              <RowActions
                label={`Actions for ${row.name}`}
                items={[
                  {
                    label: "Edit",
                    run: () => {
                      setEditing(row);
                      setFormOpen(true);
                    },
                  },
                  {
                    label: row.archived_at ? "Restore" : "Archive",
                    run: () =>
                      actions.setPending({
                        kind: row.archived_at ? "restore" : "archive",
                        url: `/api/v1/subjects/${row.id}`,
                        name: row.name,
                      }),
                  },
                  {
                    label: "Delete",
                    run: () =>
                      actions.setPending({
                        kind: "delete",
                        url: `/api/v1/subjects/${row.id}`,
                        name: row.name,
                      }),
                  },
                ]}
              />
            ),
          },
        ]
      : []),
  ];

  return (
    <div className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Subjects</h1>
        {canEdit && config && (
          <div className="flex gap-2">
            <ConfigureFields config={config} onSaved={replace} />
            <Button
              onClick={() => {
                setEditing(null);
                setFormOpen(true);
              }}
            >
              <Plus className="size-4" aria-hidden />
              New subject
            </Button>
          </div>
        )}
      </div>
      <AcademicList<SubjectRow>
        endpoint="/api/v1/subjects"
        caption="Subjects"
        columns={columns}
        version={version}
        emptyMessage="No subjects yet."
      />
      {config && (
        <RecordForm
          open={formOpen}
          title={editing ? `Edit ${editing.name}` : "New subject"}
          fields={config.fields}
          record={editing}
          submitLabel={editing ? "Save" : "Add subject"}
          onClose={() => setFormOpen(false)}
          onSubmit={async (body) => {
            await apiFetch(editing ? `/api/v1/subjects/${editing.id}` : "/api/v1/subjects", {
              method: editing ? "PATCH" : "POST",
              json: body,
            });
            setFormOpen(false);
            refresh();
            toast.show(editing ? "Subject saved." : "Subject added.");
          }}
        />
      )}
      <ConfirmDialog
        open={actions.pending !== null}
        title={actions.text?.title ?? ""}
        summary={actions.text?.summary ?? ""}
        confirmLabel={actions.text?.title ?? ""}
        tone={actions.pending?.kind === "restore" ? "primary" : "danger"}
        onCancel={() => actions.setPending(null)}
        onConfirm={actions.confirm}
      />
    </div>
  );
}
