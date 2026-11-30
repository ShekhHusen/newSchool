"use client";

import { useEffect, useState } from "react";
import { MoreHorizontal, UserPlus } from "lucide-react";
import { ConfigureFields } from "@/components/form-config/configure-fields";
import { ImportDialog } from "@/components/import/import-dialog";
import { useFormConfig } from "@/components/form-config/use-form-config";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { DataTable, type Column } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { Pager } from "@/components/ui/pager";
import { Popover } from "@/components/ui/popover";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { apiFetch } from "@/lib/api-fetch";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";
import type { StudentListRow } from "@/modules/students/schemas";
import { DeactivateDialog, ReadmitDialog } from "./status-dialogs";
import { StudentDetailDialog } from "./student-detail";
import { StudentForm } from "./student-form";
import { REASON_LABEL, classLabel, showBs } from "./student-labels";
import { sectionsOf, useClassOptions } from "./use-class-options";

/**
 * Students list (T1.8): server-paged (D-047), search by number or name, class and
 * section filters. `status` fixes the list to active (People > Students) or inactive
 * (Inactive lists). A Teacher's list holds only own classes (RLS).
 */
export function StudentsList({
  canEdit,
  canTransport = false,
  status,
}: {
  canEdit: boolean;
  canTransport?: boolean;
  status: "active" | "inactive";
}) {
  const toast = useToast();
  const { config, replace } = useFormConfig("students");
  const guardianSettings = useFormConfig("guardians");
  const classes = useClassOptions();
  const [rows, setRows] = useState<StudentListRow[]>([]);
  const [total, setTotal] = useState(0);
  const [listStatus, setListStatus] = useState<"loading" | "error" | "ready">("loading");
  const [version, setVersion] = useState(0);
  const [q, setQ] = useState("");
  const [search, setSearch] = useState("");
  const [classId, setClassId] = useState("");
  const [sectionId, setSectionId] = useState("");
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);
  const [formOpen, setFormOpen] = useState(false);
  const [editingId, setEditingId] = useState<string | null>(null);
  const [viewingId, setViewingId] = useState<string | null>(null);
  const [deactivating, setDeactivating] = useState<StudentListRow | null>(null);
  const [readmitting, setReadmitting] = useState<StudentListRow | null>(null);
  const [importing, setImporting] = useState(false);

  useEffect(() => {
    const controller = new AbortController();
    const query = new URLSearchParams({ page: String(page), pageSize: String(pageSize), status });
    if (search) query.set("q", search);
    if (classId) query.set("classId", classId);
    if (sectionId) query.set("sectionId", sectionId);
    setListStatus("loading");
    apiFetch<{ data: { rows: StudentListRow[]; total: number } }>(
      `/api/v1/students?${query.toString()}`,
      { signal: controller.signal },
    )
      .then((body) => {
        setRows(body.data.rows);
        setTotal(body.data.total);
        setListStatus("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setListStatus("error");
      });
    return () => controller.abort();
  }, [page, pageSize, search, classId, sectionId, status, version]);

  const refresh = (message?: string) => {
    setVersion((value) => value + 1);
    if (message) toast.show(message);
  };
  const openEdit = (id: string | null) => {
    setEditingId(id);
    setFormOpen(true);
  };

  const columns: Column<StudentListRow>[] = [
    { key: "no", header: "Student no.", cell: (row) => row.student_no },
    {
      key: "name",
      header: "Name",
      primary: true,
      cell: (row) => (
        <button type="button" className="text-left" onClick={() => setViewingId(row.id)}>
          <span className="font-medium text-primary">{row.full_name}</span>
          {row.guardian_name && (
            <span className="block text-xs text-ink-muted">{row.guardian_name}</span>
          )}
        </button>
      ),
    },
    {
      key: "class",
      header: "Class",
      cell: (row) => classLabel(row.class_name, row.section_name),
    },
    { key: "roll", header: "Roll", numeric: true, cell: (row) => row.roll_no ?? "—" },
    {
      key: "phone",
      header: "Guardian phone",
      lowPriority: true,
      cell: (row) => row.guardian_phone ?? "—",
    },
    status === "active"
      ? { key: "joined", header: "Joined", lowPriority: true, cell: (row) => showBs(row.joined_on) }
      : {
          key: "left",
          header: "Inactive since",
          cell: (row) => (
            <span>
              {showBs(row.status_date)}
              <span className="block text-xs text-ink-muted">
                {REASON_LABEL[row.status_reason ?? ""] ?? ""}
                {row.tc_no ? ` · TC ${row.tc_no}` : ""}
              </span>
            </span>
          ),
        },
    ...familyColumn(),
    ...(canEdit
      ? [
          {
            key: "actions",
            header: "",
            cell: (row: StudentListRow) => (
              <RowActions
                row={row}
                onView={() => setViewingId(row.id)}
                onEdit={() => openEdit(row.id)}
                onStatus={() =>
                  row.status === "active" ? setDeactivating(row) : setReadmitting(row)
                }
              />
            ),
          },
        ]
      : []),
  ];

  return (
    <div className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">
          {status === "active" ? "Students" : "Inactive students"}
        </h1>
        {canEdit && status === "active" && (
          <div className="flex gap-2">
            {config && <ConfigureFields config={config} onSaved={replace} />}
            {guardianSettings.config && (
              <ConfigureFields
                config={guardianSettings.config}
                onSaved={guardianSettings.replace}
              />
            )}
            <Button variant="secondary" onClick={() => setImporting(true)}>
              Import CSV
            </Button>
            <Button onClick={() => openEdit(null)} disabled={!config || !guardianSettings.config}>
              <UserPlus className="size-4" aria-hidden />
              Admit student
            </Button>
          </div>
        )}
      </div>

      <form
        className="flex flex-wrap items-end gap-3"
        onSubmit={(event) => {
          event.preventDefault();
          setPage(1);
          setSearch(q.trim());
        }}
      >
        <Input
          label="Search"
          placeholder="Student number or name"
          value={q}
          onChange={(event) => setQ(event.target.value)}
          className="w-full sm:w-64"
        />
        <Select
          label="Class"
          className="w-36"
          value={classId}
          onChange={(event) => {
            setPage(1);
            setClassId(event.target.value);
            setSectionId("");
          }}
          options={[{ value: "", label: "All" }, ...classes]}
        />
        <Select
          label="Section"
          className="w-28"
          value={sectionId}
          disabled={!classId}
          onChange={(event) => {
            setPage(1);
            setSectionId(event.target.value);
          }}
          options={[{ value: "", label: "All" }, ...sectionsOf(classes, classId)]}
        />
        <Button type="submit" variant="secondary">
          Search
        </Button>
      </form>

      <DataTable
        caption={status === "active" ? "Students" : "Inactive students"}
        columns={columns}
        rows={rows}
        rowKey={(row) => row.id}
        status={listStatus}
        onRetry={() => refresh()}
        emptyMessage={status === "active" ? "No students found." : "No inactive students."}
        footer={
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
        }
      />

      {config && guardianSettings.config && (
        <StudentForm
          open={formOpen}
          studentId={editingId}
          config={config}
          guardianConfig={guardianSettings.config}
          classes={classes}
          showBoarding={canTransport}
          onClose={() => setFormOpen(false)}
          onSaved={(message) => {
            setFormOpen(false);
            refresh(message);
          }}
        />
      )}
      <StudentDetailDialog
        studentId={viewingId}
        canEdit={canEdit}
        canTransport={canTransport}
        onClose={() => setViewingId(null)}
        onChanged={(message) => refresh(message)}
      />
      <DeactivateDialog
        student={deactivating}
        onClose={() => setDeactivating(null)}
        onDone={(message) => {
          setDeactivating(null);
          refresh(message);
        }}
      />
      <ImportDialog
        kind="students"
        open={importing}
        onClose={() => setImporting(false)}
        onImported={(message) => {
          setImporting(false);
          refresh(message);
        }}
      />
      <ReadmitDialog
        student={readmitting}
        classes={classes}
        onClose={() => setReadmitting(null)}
        onDone={(message) => {
          setReadmitting(null);
          refresh(message);
        }}
      />
    </div>
  );
}

/** A small "Sibling" tag when the student is in a family. */
function familyColumn(): Column<StudentListRow>[] {
  return [
    {
      key: "family",
      header: "",
      lowPriority: true,
      cell: (row) => (row.family_id ? <Badge>Sibling</Badge> : null),
    },
  ];
}

function RowActions({
  row,
  onView,
  onEdit,
  onStatus,
}: {
  row: StudentListRow;
  onView: () => void;
  onEdit: () => void;
  onStatus: () => void;
}) {
  const [open, setOpen] = useState(false);
  const items = [
    { label: "View", run: onView },
    ...(row.status === "active" ? [{ label: "Edit", run: onEdit }] : []),
    { label: row.status === "active" ? "Deactivate / TC" : "Re-admit", run: onStatus },
  ];
  return (
    <Popover
      open={open}
      onOpenChange={setOpen}
      align="end"
      label={`Actions for ${row.full_name}`}
      anchor={
        <Button
          variant="ghost"
          size="icon"
          aria-label={`Actions for ${row.full_name}`}
          aria-expanded={open}
          onClick={() => setOpen((value) => !value)}
        >
          <MoreHorizontal className="size-4" aria-hidden />
        </Button>
      }
    >
      <ul className="flex min-w-40 flex-col py-1">
        {items.map((item) => (
          <li key={item.label}>
            <button
              type="button"
              className="w-full px-3 py-2 text-left text-sm hover:bg-bg"
              onClick={() => {
                setOpen(false);
                item.run();
              }}
            >
              {item.label}
            </button>
          </li>
        ))}
      </ul>
    </Popover>
  );
}
