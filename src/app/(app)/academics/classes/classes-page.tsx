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
import { CLASS_GROUPS } from "@/config/form-fields";
import { apiFetch } from "@/lib/api-fetch";
import type { ClassRow } from "@/modules/academics/schemas";
import { AcademicList } from "../academic-list";
import { RowActions } from "../row-actions";
import { useRecordActions } from "../use-record-actions";
import { ClassPanel } from "./class-panel";

const GROUP_LABEL = Object.fromEntries(CLASS_GROUPS.map((group) => [group.value, group.label]));

export function ClassesPage({ canEdit }: { canEdit: boolean }) {
  const toast = useToast();
  const { config, replace } = useFormConfig("classes");
  const [version, setVersion] = useState(0);
  const [editing, setEditing] = useState<ClassRow | null>(null);
  const [formOpen, setFormOpen] = useState(false);
  const [openClass, setOpenClass] = useState<ClassRow | null>(null);
  const refresh = () => setVersion((value) => value + 1);
  const actions = useRecordActions(refresh);
  const showGroup = config?.fields.some((field) => field.key === "class_group" && field.enabled);

  const columns: Column<ClassRow>[] = [
    { key: "order", header: "Order", numeric: true, cell: (row) => row.display_order },
    {
      key: "name",
      header: "Class",
      primary: true,
      cell: (row) => (
        <button
          type="button"
          className="flex items-center gap-1 text-left text-primary hover:underline"
          onClick={() => setOpenClass(row)}
        >
          {row.name}
          {row.archived_at && <Badge>Archived</Badge>}
        </button>
      ),
    },
    ...(showGroup
      ? [
          {
            key: "group",
            header: "Group",
            cell: (row: ClassRow) => GROUP_LABEL[String(row.class_group)] ?? "—",
          },
        ]
      : []),
    {
      key: "actions",
      header: "",
      cell: (row) => (
        <RowActions
          label={`Actions for ${row.name}`}
          items={[
            { label: "Sections and subjects", run: () => setOpenClass(row) },
            ...(canEdit
              ? [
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
                        url: `/api/v1/classes/${row.id}`,
                        name: row.name,
                      }),
                  },
                  {
                    label: "Delete",
                    run: () =>
                      actions.setPending({
                        kind: "delete",
                        url: `/api/v1/classes/${row.id}`,
                        name: row.name,
                      }),
                  },
                ]
              : []),
          ]}
        />
      ),
    },
  ];

  return (
    <div className="flex flex-col gap-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Classes</h1>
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
              New class
            </Button>
          </div>
        )}
      </div>
      <AcademicList<ClassRow>
        endpoint="/api/v1/classes"
        caption="Classes"
        columns={columns}
        version={version}
        emptyMessage="No classes yet."
      />
      {openClass && (
        <ClassPanel
          key={openClass.id}
          classRow={openClass}
          canEdit={canEdit}
          onClose={() => setOpenClass(null)}
        />
      )}
      {config && (
        <RecordForm
          open={formOpen}
          title={editing ? `Edit ${editing.name}` : "New class"}
          fields={config.fields}
          record={editing}
          submitLabel={editing ? "Save" : "Add class"}
          onClose={() => setFormOpen(false)}
          onSubmit={async (body) => {
            await apiFetch(editing ? `/api/v1/classes/${editing.id}` : "/api/v1/classes", {
              method: editing ? "PATCH" : "POST",
              json: body,
            });
            setFormOpen(false);
            refresh();
            toast.show(editing ? "Class saved." : "Class added.");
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
